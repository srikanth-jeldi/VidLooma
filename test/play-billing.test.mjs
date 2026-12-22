import assert from 'node:assert/strict';
import test from 'node:test';
import { readFileSync } from 'node:fs';
import { DatabaseSync } from 'node:sqlite';
import { createPlayBilling, PlayBillingError } from '../db/play-billing.mjs';

const viewer = '11111111-1111-4111-8111-111111111111';
const other = '22222222-2222-4222-8222-222222222222';
const purchaseToken = 'opaque.vidlooma_test-token';
const packageName = 'com.vidlooma.vidlooma';
const endpoint = 'https://androidpublisher.googleapis.com/androidpublisher/v3/applications/' + packageName + '/purchases/';
const now = Date.UTC(2026, 11, 1);
const renewal = now + 86400000;
const env = {
  VIDLOOMA_PLAY_BILLING: '1',
  VIDLOOMA_PLAY_PUSH_AUDIENCE: 'https://example.org/push',
  VIDLOOMA_PLAY_PUSH_EMAIL: 'billing@test.iam.gserviceaccount.com',
  VIDLOOMA_PLAY_TOKEN_KEY: 'dc'.repeat(32),
};
const active = { premiumActive: true, expiresAtMs: renewal, basePlanId: 'monthly' };
const free = { premiumActive: false, expiresAtMs: null, basePlanId: null };
const pushAuth = 'Bearer signed-oidc-token';
const push = data => ({
  message: { data: Buffer.from(JSON.stringify({ packageName, ...data })).toString('base64') },
});
const event = push({ subscriptionNotification: { purchaseToken, notificationType: 4 } });

function fixture(t, flags = {}) {
  const sql = new DatabaseSync(':memory:');
  t.after(() => sql.close());
  for (const migration of ['0008_viewer_accounts', '0009_play_subscriptions']) {
    sql.exec(readFileSync(new URL('../db/migrations/' + migration + '.sql', import.meta.url), 'utf8'));
  }
  for (const id of [viewer, other]) {
    sql.prepare('INSERT INTO viewers VALUES(?, ?, ?, ?, ?)').run(id, id + '@example.org', 'Test', 'unused', now);
  }

  // Model D1's string bindings and transaction boundaries using the real schema.
  const query = (statement, params = []) => sql.prepare(statement).all(...params.map(x => x == null ? null : String(x)));
  const db = {
    query,
    batch(statements) {
      sql.exec('BEGIN');
      try {
        const results = statements.map(s => ({ results: query(s.sql, s.params) }));
        sql.exec('COMMIT');
        return results;
      } catch (error) {
        sql.exec('ROLLBACK');
        throw error;
      }
    },
  };
  const record = {
    subscriptionState: 'SUBSCRIPTION_STATE_ACTIVE',
    acknowledgementState: 'ACKNOWLEDGEMENT_STATE_PENDING',
    externalAccountIdentifiers: { obfuscatedExternalAccountId: viewer },
    lineItems: [{ productId: 'vidlooma_premium', expiryTime: new Date(renewal).toISOString(), offerDetails: { basePlanId: 'monthly' } }],
  };
  const f = {
    query, record, now, requests: [], ackStatus: 204,
    claims: { aud: env.VIDLOOMA_PLAY_PUSH_AUDIENCE, email_verified: true,
      email: env.VIDLOOMA_PLAY_PUSH_EMAIL, iss: 'https://accounts.google.com' },
  };
  f.billing = createPlayBilling(db, { ...env, ...flags }, {
    now: () => f.now,
    publisher: { async getAccessToken() { return { token: 'test-access-token' }; } },
    verifier: { async verifyIdToken(options) {
      if (options.idToken !== 'signed-oidc-token' || options.audience !== env.VIDLOOMA_PLAY_PUSH_AUDIENCE) throw Error();
      return { getPayload: () => f.claims };
    } },
    fetchImpl: async (url, options) => {
      f.requests.push({ url, ...options });
      if (options.method === 'POST') {
        f.beforeAck?.();
        if (f.ackStatus === 204) record.acknowledgementState = 'ACKNOWLEDGEMENT_STATE_ACKNOWLEDGED';
        return new Response(null, { status: f.ackStatus });
      }
      return f.read ? f.read() : Response.json(record);
    },
  });
  return f;
}

test('disabled by default and refuses missing secrets or malformed credentials without revealing them', () => {
  assert.equal(createPlayBilling(null, {}), null);
  assert.equal(createPlayBilling(null, { VIDLOOMA_PLAY_BILLING: '0', VIDLOOMA_PLAY_VERIFICATION: '0' }), null);
  assert.throws(() => createPlayBilling(null, env));
  assert.throws(() => createPlayBilling({}, { VIDLOOMA_PLAY_VERIFICATION: '1' }), /VIDLOOMA_PLAY_TOKEN_KEY/);
  assert.throws(() => createPlayBilling({}, { ...env, VIDLOOMA_PLAY_SERVICE_ACCOUNT_JSON: 'secret{' }),
    { message: 'Invalid VIDLOOMA_PLAY_SERVICE_ACCOUNT_JSON.' });
});

test('verification alone keeps Play recovery running without opting into sales', async t => {
  const f = fixture(t, { VIDLOOMA_PLAY_BILLING: undefined, VIDLOOMA_PLAY_VERIFICATION: '1' });
  assert.equal(f.billing.checkoutEnabled, false);
  await f.billing.notification(pushAuth, push({ testNotification: { version: '1.0' } }));
  assert.equal(f.requests.length, 0);
  await f.billing.notification(pushAuth, event);
  assert.deepEqual(await f.billing.benefits(viewer), active);
  assert.equal(f.requests.filter(request => request.method === 'POST').length, 1);
  f.record.subscriptionState = 'SUBSCRIPTION_STATE_ON_HOLD';
  f.now += 6 * 60 * 60 * 1000;
  assert.deepEqual(await f.billing.reconcile(), { checked: 1, failed: 0 });
  assert.deepEqual(await f.billing.benefits(viewer), free);
  f.record.subscriptionState = 'SUBSCRIPTION_STATE_ACTIVE';
  assert.deepEqual(await f.billing.restore(viewer), active);
  assert.equal(f.billing.checkoutEnabled, false);
  assert.equal(fixture(t, { VIDLOOMA_PLAY_VERIFICATION: '1' }).billing.checkoutEnabled, true);
});

test('Play verification grants once before ack, encrypts token, restores without a second ack and cascades on deletion', async t => {
  const f = fixture(t);
  const { billing, query, requests } = f;
  f.beforeAck = () => assert.equal(query('SELECT * FROM play_subscriptions')[0].viewer_id, viewer);
  assert.deepEqual(await billing.benefits(viewer), free);
  assert.deepEqual(await billing.verify(viewer, purchaseToken), active);
  assert.equal(requests[0].url, endpoint + 'subscriptionsv2/tokens/' + purchaseToken);
  assert.equal(requests[0].headers.Authorization, 'Bearer test-access-token');
  assert.equal(requests[0].redirect, 'error');
  assert.equal(requests[1].url, endpoint + 'subscriptions/vidlooma_premium/tokens/' + purchaseToken + ':acknowledge');
  assert.deepEqual(await billing.verify(viewer, purchaseToken), active);
  assert.equal(requests.filter(r => r.method === 'POST').length, 1);
  const rows = query('SELECT * FROM play_subscriptions');
  assert.equal(rows.length, 1);
  assert.equal(JSON.stringify(rows).includes(purchaseToken), false);
  assert.deepEqual(await billing.benefits(other), free);
  await assert.rejects(billing.verify(other, purchaseToken), { status: 403 });
  query('DELETE FROM viewers WHERE id = ?', [viewer]);
  await billing.notification(pushAuth, event);
  assert.deepEqual(query('SELECT * FROM play_subscriptions'), []);
});

test('rejects bad tokens, products, account mismatch, unknown state and unsupported base plans', async t => {
  const { billing, record, query, requests } = fixture(t);
  for (const token of ['', '..', 'x\n', 'x'.repeat(4097), null, [purchaseToken]]) {
    await assert.rejects(billing.verify(viewer, token), { status: 400 });
  }
  assert.equal(requests.length, 0);
  await assert.rejects(billing.verify(other, purchaseToken), { status: 403 });
  const item = record.lineItems[0];
  item.productId = 'other';
  await assert.rejects(billing.verify(viewer, purchaseToken), { status: 400 });
  item.productId = 'vidlooma_premium';
  item.offerDetails.basePlanId = 'unrecognized';
  await assert.rejects(billing.verify(viewer, purchaseToken), { status: 400 });
  item.offerDetails.basePlanId = 'annual';
  record.subscriptionState = 'UNKNOWN';
  await assert.rejects(billing.verify(viewer, purchaseToken), { status: 503 });
  record.externalAccountIdentifiers = null;
  await assert.rejects(billing.verify(viewer, purchaseToken), { status: 403 });
  assert.deepEqual(query('SELECT * FROM play_subscriptions'), []);
  assert.equal(requests.some(r => r.method === 'POST'), false);
});

test('pending, expired, paused and on-hold never grant. Grace period and cancellation respect paid expiry', async t => {
  const { billing, record, requests } = fixture(t);
  for (const state of ['PENDING', 'PENDING_PURCHASE_CANCELED', 'EXPIRED', 'PAUSED', 'ON_HOLD']) {
    record.subscriptionState = 'SUBSCRIPTION_STATE_' + state;
    assert.deepEqual(await billing.verify(viewer, purchaseToken + state), free);
  }
  assert.equal(requests.some(r => r.method === 'POST'), false);
  for (const state of ['ACTIVE', 'IN_GRACE_PERIOD', 'CANCELED']) {
    record.subscriptionState = 'SUBSCRIPTION_STATE_' + state;
    assert.deepEqual(await billing.verify(viewer, purchaseToken), active);
  }
  record.lineItems[0].expiryTime = new Date(now).toISOString();
  assert.deepEqual(await billing.verify(viewer, purchaseToken), free);
});

test('RTDN rejects forged claims and wrong package before any Play lookup', async t => {
  const { billing, claims, requests } = fixture(t);
  await assert.rejects(billing.notification('', event), { status: 401 });
  await assert.rejects(billing.notification('Bearer bad', event), { status: 401 });
  for (const [k, bad] of Object.entries({ aud: 'other', email_verified: false, email: 'other', iss: 'other' })) {
    const original = claims[k];
    claims[k] = bad;
    await assert.rejects(billing.notification(pushAuth, event), { status: 401 });
    claims[k] = original;
  }
  await assert.rejects(billing.notification(pushAuth, {}), { status: 400 });
  await assert.rejects(billing.notification(pushAuth, push({ packageName: 'other' })), { status: 400 });
  await billing.notification(pushAuth, push({ testNotification: {} }));
  await billing.notification(pushAuth, push({ voidedPurchaseNotification: { productType: 2, purchaseToken } }));
  assert.equal(requests.length, 0);
});

test('RTDN delivers after app exits and rechecks Play for voids, revocations and out-of-order notifications', async t => {
  const { billing, record, query } = fixture(t);
  await billing.notification(pushAuth, event);
  assert.deepEqual(await billing.benefits(viewer), active);
  const refund = push({ voidedPurchaseNotification: { productType: 1, purchaseToken, refundType: 1 } });
  await billing.notification(pushAuth, refund);
  assert.deepEqual(await billing.benefits(viewer), active); // Refund without revocation, or an old order.
  record.subscriptionState = 'SUBSCRIPTION_STATE_EXPIRED';
  await billing.notification(pushAuth, refund);
  record.subscriptionState = 'SUBSCRIPTION_STATE_ACTIVE'; // Stale response after a terminal revocation.
  await billing.notification(pushAuth, event);
  assert.deepEqual(await billing.verify(viewer, purchaseToken), free);
  assert.deepEqual(await billing.benefits(viewer), free);
  assert.equal(query('SELECT * FROM play_subscriptions')[0].sealed_token, null);
});

test('an unacknowledged purchase survives an ack outage. Reconciliation retries and catches missed refunds', async t => {
  const f = fixture(t);
  f.ackStatus = 503;
  await assert.rejects(f.billing.verify(viewer, purchaseToken), { status: 503 });
  assert.deepEqual(await f.billing.benefits(viewer), active);
  f.now += 60000;
  f.ackStatus = 204;
  assert.deepEqual(await f.billing.reconcile(), { checked: 1, failed: 0 });
  assert.equal(f.requests.filter(r => r.method === 'POST').length, 2);
  assert.deepEqual(await f.billing.reconcile(), { checked: 0, failed: 0 });
  f.record.subscriptionState = 'SUBSCRIPTION_STATE_EXPIRED';
  f.now += 6 * 3600000;
  assert.deepEqual(await f.billing.reconcile(), { checked: 1, failed: 0 });
  assert.deepEqual(await f.billing.benefits(viewer), free);
});

test('on-demand validation refreshes overdue renewals and fails closed on outages and corrupt storage', async t => {
  const f = fixture(t);
  await f.billing.verify(viewer, purchaseToken);
  f.now = renewal;
  f.record.lineItems[0].expiryTime = new Date(renewal + 86400000).toISOString();
  assert.deepEqual(await f.billing.benefits(viewer), { ...active, expiresAtMs: renewal + 86400000 });
  f.now += 6 * 3600000;
  f.read = () => { throw Error('do not leak ' + purchaseToken); };
  await assert.rejects(f.billing.benefits(viewer), error =>
    error instanceof PlayBillingError && error.status === 503 && !error.message.includes(purchaseToken));
  f.query("UPDATE play_subscriptions SET sealed_token = 'tampered'");
  assert.deepEqual(await f.billing.reconcile(), { checked: 1, failed: 1 });
  await assert.rejects(f.billing.benefits(viewer), { status: 503 });
});

test('an effective replacement retires the previous token, pending replacement does not', async t => {
  const { billing, record } = fixture(t);
  await billing.verify(viewer, purchaseToken);
  record.linkedPurchaseToken = purchaseToken;
  record.externalAccountIdentifiers.obfuscatedExternalAccountId = other;
  record.subscriptionState = 'SUBSCRIPTION_STATE_PENDING';
  record.lineItems[0].offerDetails.basePlanId = 'three-months';
  assert.deepEqual(await billing.verify(other, 'new-token'), free);
  assert.deepEqual(await billing.benefits(viewer), active);
  record.subscriptionState = 'SUBSCRIPTION_STATE_ACTIVE';
  assert.deepEqual(await billing.verify(other, 'new-token'), { ...active, basePlanId: 'three-months' });
  assert.deepEqual(await billing.benefits(viewer), free);
  assert.deepEqual(await billing.verify(viewer, purchaseToken), free);
});

test('a stale response cannot overwrite a concurrent refund', async t => {
  const f = fixture(t);
  await f.billing.verify(viewer, purchaseToken);
  f.read = async () => {
    const old = Response.json(f.record);
    f.read = null;
    f.record.subscriptionState = 'SUBSCRIPTION_STATE_EXPIRED';
    await f.billing.notification(pushAuth, event);
    return old;
  };
  assert.deepEqual(await f.billing.verify(viewer, purchaseToken), free);
  assert.deepEqual(await f.billing.benefits(viewer), free);
});

for (const status of [400, 404, 410]) {
  test('Play ' + status + ' stops retries for a known token, while an unknown token cannot be claimed', async t => {
    const f = fixture(t);
    await f.billing.verify(viewer, purchaseToken);
    f.now += 6 * 3600000;
    f.read = () => new Response(null, { status });
    assert.deepEqual(await f.billing.benefits(viewer), free);
    assert.equal(f.query('SELECT sealed_token FROM play_subscriptions')[0].sealed_token, null);
    assert.deepEqual(await f.billing.reconcile(), { checked: 0, failed: 0 });
    await assert.rejects(f.billing.verify(viewer, 'unknown'), { status: 400 });
    f.read = null;
    assert.deepEqual(await f.billing.verify(viewer, purchaseToken), status === 410 ? free : active);
  });
}

for (const state of ['ON_HOLD', 'PAUSED', 'PENDING']) {
  test('restore after ' + state + ' recovers without a device receipt or notification', async t => {
    const { billing, record, requests } = fixture(t);
    record.subscriptionState = 'SUBSCRIPTION_STATE_' + state;
    assert.deepEqual(await billing.verify(viewer, purchaseToken), free);
    record.subscriptionState = 'SUBSCRIPTION_STATE_ACTIVE';
    assert.deepEqual(await billing.restore(other), free);
    assert.equal(requests.length, 1);
    assert.deepEqual(await billing.restore(viewer), active);
    assert.equal(requests.filter(r => r.method === 'POST').length, 1);
    assert.deepEqual(await billing.benefits(viewer), active);
  });
}

test('explicit restore rechecks a recently revoked purchase even without a local receipt or RTDN', async t => {
  const { record, billing } = fixture(t);
  assert.deepEqual(await billing.verify(viewer, purchaseToken), active);
  record.subscriptionState = 'SUBSCRIPTION_STATE_EXPIRED';
  assert.deepEqual(await billing.restore(viewer), free);
  assert.deepEqual(await billing.benefits(viewer), free);
});

test('out-of-app resubscription uses the expired Play account identity and restores its mapping during acknowledgement', async t => {
  const { record, billing, requests } = fixture(t);
  record.outOfAppPurchaseContext = { expiredExternalAccountIdentifiers: record.externalAccountIdentifiers };
  delete record.externalAccountIdentifiers;
  await assert.rejects(billing.verify(other, purchaseToken), { status: 403 });
  await billing.notification(pushAuth, event);
  assert.deepEqual(JSON.parse(requests.at(-1).body), { externalAccountIds: { obfuscatedAccountId: viewer } });
  delete record.outOfAppPurchaseContext;
  assert.deepEqual(await billing.verify(viewer, purchaseToken), active);
  await assert.rejects(billing.verify(other, purchaseToken), { status: 403 });
});
