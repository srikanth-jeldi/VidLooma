import test from 'node:test';
import assert from 'node:assert/strict';
import { createServer } from 'node:http';
import { DatabaseSync } from 'node:sqlite';
import { readdirSync, readFileSync } from 'node:fs';
import { createD1Client } from '../db/d1.mjs';
import { createViewerAuth } from '../db/viewer-auth.mjs';
import { createViewerApi } from '../db/viewer-api.mjs';
import { createCreatorSite } from '../creator-site.mjs';
import { createPlayBilling } from '../db/play-billing.mjs';

const credentials = { displayName: 'Viewer', email: 'Viewer@example.org', password: 'local-only test password' };
const viewer = '/api/viewer/';
const payment = 'play.test-purchase';
const packageName = 'com.vidlooma.vidlooma';
const pushEmail = 'push@vidlooma.iam.gserviceaccount.com';
const audience = 'https://vidlooma.onrender.com/api/viewer/play/notifications';

async function setup(t, { accountsOnly = false, verificationOnly = false, secure = false, testViewerIds } = {}) {
  const sql = new DatabaseSync(':memory:');
  const dir = new URL('../db/migrations/', import.meta.url);
  for (const migration of readdirSync(dir).filter(file => file.endsWith('.sql')).sort()) {
    sql.exec(readFileSync(new URL(migration, dir), 'utf8'));
  }
  const db = createD1Client({
    D1_ACCOUNT_ID: 'a'.repeat(32), D1_DATABASE_ID: '11111111-1111-4111-8111-111111111111', D1_API_TOKEN: 'fixture',
  }, { fetchImpl: async (_, req) => {
    const body = JSON.parse(req.body);
    sql.exec('BEGIN');
    try {
      const result = (body.batch || [body]).map(item => ({
        success: true, results: sql.prepare(item.sql).all(...item.params),
      }));
      sql.exec('COMMIT');
      return Response.json({ success: true, result });
    } catch (error) {
      sql.exec('ROLLBACK');
      if (!error.message.includes('UNIQUE constraint failed: viewers.email')) throw error;
      return Response.json({ success: false, errors: [{ message: error.message }] }, { status: 400 });
    }
  } });
  const record = {
    subscriptionState: 'SUBSCRIPTION_STATE_ACTIVE', acknowledgementState: 'ACKNOWLEDGEMENT_STATE_PENDING',
    lineItems: [{ productId: 'vidlooma_premium', offerDetails: { basePlanId: 'three-months' },
      expiryTime: new Date(Date.now() + 86400000).toISOString() }],
  };
  const billing = accountsOnly ? null : createPlayBilling(db, {
    VIDLOOMA_PLAY_BILLING: verificationOnly ? '0' : '1',
    VIDLOOMA_PLAY_VERIFICATION: verificationOnly ? '1' : undefined,
    VIDLOOMA_PLAY_TEST_VIEWER_IDS: testViewerIds,
    VIDLOOMA_PLAY_TOKEN_KEY: 'de'.repeat(32),
    VIDLOOMA_PLAY_PUSH_AUDIENCE: audience, VIDLOOMA_PLAY_PUSH_EMAIL: pushEmail,
  }, {
    publisher: { getAccessToken: () => ({ token: 'fixture' }) },
    fetchImpl: async (url, options) => {
      assert.ok(url.includes(payment));
      if (options.method === 'POST') {
        record.acknowledgementState = 'ACKNOWLEDGEMENT_STATE_ACKNOWLEDGED';
        return new Response(null, { status: 204 });
      }
      return Response.json(record);
    },
    verifier: { verifyIdToken: ({ idToken }) => {
      assert.equal(idToken, 'fixture');
      return { getPayload: () => ({ iss: 'https://accounts.google.com', aud: audience, email: pushEmail, email_verified: true }) };
    } },
  });
  const viewerApi = createViewerApi(db, { secure, billing });
  const studio = createCreatorSite(db, { secure, viewerApi, sponsor: { name: 'Test campaign' } });
  const server = createServer(async (req, res) => {
    try {
      if (req.url.startsWith(viewer)) await viewerApi.route(req, res, req.url);
      else await studio(req, res, req.url, new URLSearchParams());
    } catch (error) {
      res.writeHead(500).end('{}');
      t.diagnostic(error.name);
    }
  });
  await new Promise(resolve => server.listen(0, '127.0.0.1', resolve));
  t.after(() => { server.close(); sql.close(); });
  const origin = 'http://127.0.0.1:' + server.address().port;
  async function call(path, { data, token, cookie, web, headers = {}, status = 200 } = {}) {
    const response = await fetch(origin + (path.startsWith('/') ? path : viewer + path), {
      method: data ? 'POST' : 'GET', body: data && JSON.stringify(data),
      headers: { 'Content-Type': 'application/json; charset=utf-8',
        ...(token ? { Authorization: 'Bearer ' + token } : {}),
        ...(web ? { Origin: secure ? 'https://vidlooma.onrender.com' : origin } : {}),
        ...(cookie ? { Cookie: cookie } : {}), ...headers },
    });
    assert.equal(response.status, status, path + ' returned ' + response.status);
    const setCookie = response.headers.get('set-cookie');
    return { body: status === 204 ? null : await response.json(), cookie: setCookie?.split(';')[0], setCookie };
  }
  return { db, record, call, billing };
}

const tester = 'b17a9dfa-3d06-4531-8218-d81d6d8413cf';

async function seedTester(db) {
  // Simulate a viewer whose existing account ID is known at deployment time.
  const auth = createViewerAuth(db);
  const existing = await auth.register(credentials);
  await auth.revoke(existing.token);
  await db.query('UPDATE viewers SET id = ? WHERE id = ?', [tester, existing.viewer.id]);
}

test('test checkout is private to authenticated listed viewers and other viewers can still restore', async t => {
  const { call, billing, db, record } = await setup(t, {
    testViewerIds: '11111111-1111-4111-8111-111111111111, ' + tester + ' ', secure: true,
  });
  await seedTester(db);
  assert.equal(billing.checkoutEnabled, false);
  assert.equal((await call('session')).body.billingAvailable, false);
  const login = await call('login', { data: credentials });
  assert.equal(login.body.viewer.id, tester);
  assert.equal(login.body.billingAvailable, true);
  assert.equal(login.body.premiumActive, false);
  const { token } = login.body;
  assert.equal((await call('session', { token })).body.billingAvailable, true);
  const { cookie } = await call('login', { data: credentials, web: true });
  assert.equal((await call('session', { cookie })).body.billingAvailable, true);
  await call('logout', { data: {}, token });
  assert.equal((await call('session', { token })).body.billingAvailable, false);

  const { body: other } = await call('register', {
    data: { ...credentials, email: 'other@example.org', id: tester, viewerId: tester, billingAvailable: true },
    status: 201,
  });
  assert.equal(other.billingAvailable, false);
  assert.equal(other.verificationAvailable, true);
  assert.ok(!JSON.stringify(other).includes(tester));
  record.externalAccountIdentifiers = { obfuscatedExternalAccountId: other.viewer.id };
  assert.equal((await call('verify', { token: other.token, data: { purchaseToken: payment } })).body.premiumActive, true);
  assert.equal((await call('restore', { token: other.token, data: {} })).body.premiumActive, true);
  const regular = await call('session', { token: other.token });
  assert.equal(regular.body.premiumActive, true);
  assert.equal(regular.body.billingAvailable, false);
});

test('billing off vetoes an otherwise eligible test viewer without disabling verification', async t => {
  const { call, db } = await setup(t, { testViewerIds: tester, verificationOnly: true });
  await seedTester(db);
  const { body } = await call('login', { data: credentials });
  assert.equal(body.verificationAvailable, true);
  assert.equal(body.billingAvailable, false);
});

test('blank or malformed test lists pause all offers without exposing viewer IDs', async t => {
  const warning = t.mock.method(console, 'warn', () => {});
  const invalid = ['', '   ', null, tester + ',', tester + ',*', 'viewer@example.org,' + tester];
  for (const testViewerIds of invalid) {
    const { call, billing } = await setup(t, { testViewerIds });
    assert.equal(billing.checkoutEnabled, false);
    assert.equal(billing.canCheckout(tester), false);
    const { body } = await call('session');
    assert.equal(body.billingAvailable, false);
    assert.equal(body.verificationAvailable, true);
  }
  assert.equal(warning.mock.calls.length, invalid.length);
  for (const { arguments: args } of warning.mock.calls) {
    assert.deepEqual(args, ['Invalid VIDLOOMA_PLAY_TEST_VIEWER_IDS. Checkout is paused.']);
  }
});

test('Android signup, web login, restore, ad suppression, refund and account deletion share a single verified identity', async t => {
  const { call, db, record } = await setup(t, { secure: true });
  const guest = await call('session');
  assert.equal(guest.body.viewer, null);
  assert.equal(guest.body.premiumActive, false);
  assert.equal(guest.body.billingAvailable, true);
  assert.equal(guest.body.verificationAvailable, true);
  const { body, cookie: nativeCookie } = await call('register', { data: { ...credentials, premiumActive: true }, status: 201 });
  assert.equal(nativeCookie, undefined);
  assert.match(body.token, /^[a-f0-9]{64}$/);
  assert.equal(body.viewer.email, 'viewer@example.org');
  assert.equal(body.premiumActive, false);
  assert.equal((await db.query('SELECT * FROM creators')).length, 0);
  const [user] = await db.query('SELECT * FROM viewers');
  assert.ok(!JSON.stringify(user).includes(credentials.password));
  assert.ok(!JSON.stringify(await db.query('SELECT * FROM viewer_sessions')).includes(body.token));
  const { cookie, setCookie, body: webLogin } = await call('login', { web: true, data: credentials });
  assert.match(setCookie, /^__Host-vidlooma_viewer=.+Path=\/; HttpOnly; SameSite=Lax; Max-Age=2592000; Secure$/);
  assert.equal(webLogin.token, undefined);
  assert.deepEqual(webLogin.viewer, body.viewer);
  const token = body.token;
  const data = { purchaseToken: payment };
  record.externalAccountIdentifiers = { obfuscatedExternalAccountId: user.id };
  await call('verify', { cookie, data, status: 403 });
  await call('verify', { data, status: 401 });
  assert.equal((await call('verify', { token, data })).body.premiumActive, true);
  assert.equal(record.acknowledgementState, 'ACKNOWLEDGEMENT_STATE_ACKNOWLEDGED');
  assert.equal((await call('verify', { token, data })).body.basePlanId, 'three-months');
  assert.equal((await call('restore', { token, data: {} })).body.premiumActive, true);
  assert.equal((await db.query('SELECT * FROM play_subscriptions')).length, 1);
  const adStatus = async cookie => (await call('/api/studio/viewer-benefits', { cookie })).body.premiumActive;
  assert.equal(await adStatus(cookie), true);
  assert.equal((await call('/api/studio/viewer-benefits', { cookie })).body.sponsor, undefined);
  assert.equal(await adStatus('__Host-vidlooma_viewer=' + token), true);
  assert.equal(await adStatus(), false);
  assert.equal((await call('session', { cookie })).body.premiumActive, true);
  const push = { message: { data: Buffer.from(JSON.stringify({
    packageName, voidedPurchaseNotification: { purchaseToken: payment, productType: 1 },
  })).toString('base64') } };
  await call('play/notifications', { data: push, status: 401 });
  record.subscriptionState = 'SUBSCRIPTION_STATE_EXPIRED';
  await call('play/notifications', { token: 'fixture', data: push, status: 204 });
  assert.equal(await adStatus(cookie), false);
  assert.equal((await call('/api/studio/viewer-benefits', { cookie })).body.sponsor.name, 'Test campaign');
  assert.equal((await call('session', { token })).body.premiumActive, false);
  await call('delete', { cookie, data: { password: 'wrong' }, status: 403 });
  await call('delete', { token, data: { password: credentials.password } });
  assert.equal((await call('session', { cookie })).body.viewer, null);
  for (const table of ['viewers', 'viewer_sessions', 'play_subscriptions']) {
    assert.deepEqual(await db.query('SELECT * FROM ' + table), []);
  }
});

test('verification-only sessions keep checkout disabled across RTDN tests, restores and revocation', async t => {
  const { call, db, record } = await setup(t, { verificationOnly: true, secure: true });
  const closed = ({ body }) => {
    assert.equal(body.verificationAvailable, true);
    assert.equal(body.billingAvailable, false);
    return body;
  };
  const notify = (payload, token = 'fixture', status = 204) => call('play/notifications', {
    token, status, data: { message: { data: Buffer.from(JSON.stringify({ packageName, ...payload })).toString('base64') } },
  });
  closed(await call('session'));
  const testPush = { testNotification: { version: '1.0' } };
  await notify(testPush, 'untrusted', 401);
  await notify(testPush);
  assert.deepEqual(await db.query('SELECT * FROM play_subscriptions'), []);
  const { token, viewer: owner } = closed(await call('register', {
    data: { ...credentials, billingAvailable: true, premiumActive: true }, status: 201,
  }));
  const login = await call('login', { web: true, data: credentials });
  assert.equal(closed(login).premiumActive, false);
  const { cookie } = login;
  const data = { purchaseToken: payment };
  record.externalAccountIdentifiers = { obfuscatedExternalAccountId: owner.id };
  await call('verify', { cookie, data, status: 403 });
  await call('restore', { data: {}, status: 401 });
  assert.equal((await call('verify', { token, data })).body.premiumActive, true);
  assert.equal((await call('restore', { token, data: {} })).body.premiumActive, true);
  assert.equal(closed(await call('session', { cookie })).premiumActive, true);
  assert.equal((await call('/api/studio/viewer-benefits', { cookie })).body.sponsor, undefined);
  const voided = { voidedPurchaseNotification: { purchaseToken: payment, productType: 1 } };
  await notify(voided);
  assert.equal(closed(await call('session', { token })).premiumActive, true);
  record.subscriptionState = 'SUBSCRIPTION_STATE_EXPIRED';
  await notify(voided);
  assert.equal(closed(await call('session', { token })).premiumActive, false);
  assert.equal((await call('/api/studio/viewer-benefits', { cookie })).body.sponsor.name, 'Test campaign');
});

test('separate sessions, registration validation, logout, expiry and same-origin protections', async t => {
  const { call, db } = await setup(t, { accountsOnly: true });
  await call('register', { data: { ...credentials, password: 'tiny' }, status: 400 });
  await call('register', { data: credentials, headers: { Origin: 'https://other.example.org' }, status: 403 });
  await call('login', { data: credentials, headers: { 'Content-Type': 'text/plain' }, status: 415 });
  await call('register', { data: { email: 'a'.repeat(8192) }, status: 413 });
  const account = await call('register', { data: credentials, status: 201 });
  const token = account.body.token;
  assert.equal(account.body.billingAvailable, false);
  assert.equal(account.body.verificationAvailable, false);
  await call('register', { data: { ...credentials, email: 'viewer@example.org' }, status: 409 });
  await call('login', { data: { ...credentials, password: 'invalid' }, status: 401 });
  const { cookie } = await call('login', { data: credentials, web: true });
  await call('verify', { data: { purchaseToken: payment }, token, status: 503 });
  await call('restore', { data: {}, token, status: 503 });
  await call('logout', { data: {}, cookie });
  assert.equal((await call('session', { cookie })).body.viewer, null);
  assert.deepEqual((await call('session', { token })).body.viewer, account.body.viewer);
  const later = createViewerAuth(db, () => Date.now() + 31 * 86400000);
  assert.equal(await later.read(token), null);
  await call('logout', { data: {}, token });
  assert.equal((await call('session', { token })).body.viewer, null);
});
