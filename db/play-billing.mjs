import { createCipheriv, createDecipheriv, createHash, createPrivateKey, randomBytes, randomUUID } from 'node:crypto';
import { JWT, OAuth2Client } from 'google-auth-library';

const packageName = 'com.vidlooma.vidlooma';
const productId = 'vidlooma_premium';
const plans = new Set(['monthly', 'three-months', 'six-months', 'annual']);
const terminalStates = new Set(['SUBSCRIPTION_STATE_EXPIRED', 'SUBSCRIPTION_STATE_PENDING_PURCHASE_CANCELED', 'REPLACED', 'GONE']);
const endpoint = 'https://androidpublisher.googleapis.com/androidpublisher/v3/applications/' + packageName + '/purchases/';
const refreshMs = 6 * 60 * 60 * 1000;
const retryMs = 60 * 1000;
const uuid = /^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$/;
const serviceEmail = /^[a-z0-9.-]+@[a-z0-9.-]+\.gserviceaccount\.com$/;
const free = Object.freeze({ premiumActive: false, expiresAtMs: null, basePlanId: null });

export class PlayBillingError extends Error {
  constructor(status, message) {
    super(message);
    this.name = 'PlayBillingError';
    this.status = status;
  }
}
const unavailable = () => new PlayBillingError(503, 'Could not verify Google Play right now. Please try again.');
const invalid = () => new PlayBillingError(400, 'This purchase is not a supported VidLooma subscription.');
const wrongViewer = () => new PlayBillingError(403, 'Sign in with the viewer account used for this purchase.');
const digest = token => createHash('sha256').update(token).digest('hex');

function validToken(token) {
  // Play tokens are opaque. Forbid control characters and URL dot segments.
  return typeof token === 'string' && /^[\x21-\x7e]{1,4096}$/.test(token) && token !== '.' && token !== '..';
}

function checkoutTesters(raw) {
  if (raw === undefined) return null;
  const ids = typeof raw === 'string' ? raw.split(',').map(id => id.trim()) : [];
  // An explicit blank or partially malformed list must never enable public sales.
  if (!ids.length || !ids.every(id => uuid.test(id))) {
    console.warn('Invalid VIDLOOMA_PLAY_TEST_VIEWER_IDS. Checkout is paused.');
    return new Set();
  }
  return new Set(ids);
}

function publisherCredentials(raw) {
  try {
    const account = JSON.parse(raw);
    if (account.type === 'service_account' && serviceEmail.test(account.client_email) &&
        typeof account.private_key === 'string' && createPrivateKey(account.private_key).asymmetricKeyType === 'rsa') {
      return new JWT({
        email: account.client_email, key: account.private_key,
        scopes: ['https://www.googleapis.com/auth/androidpublisher'], transporterOptions: { timeout: 8000 },
      });
    }
  } catch { /* Never include key material or JSON parse errors in diagnostics. */ }
  throw new Error('Invalid VIDLOOMA_PLAY_SERVICE_ACCOUNT_JSON.');
}

function seal(token, key, viewerId) {
  const nonce = randomBytes(12);
  const cipher = createCipheriv('aes-256-gcm', key, nonce);
  cipher.setAAD(Buffer.from(viewerId));
  const data = Buffer.concat([cipher.update(token, 'utf8'), cipher.final()]);
  return Buffer.concat([nonce, cipher.getAuthTag(), data]).toString('base64');
}

function unseal(row, key) {
  try {
    const data = Buffer.from(row.sealed_token, 'base64');
    const decipher = createDecipheriv('aes-256-gcm', key, data.subarray(0, 12));
    decipher.setAAD(Buffer.from(row.viewer_id));
    decipher.setAuthTag(data.subarray(12, 28));
    const token = Buffer.concat([decipher.update(data.subarray(28)), decipher.final()]).toString('utf8');
    if (digest(token) === row.token_hash) return token;
  } catch { /* Invalid or missing key. Do not log the payload. */ }
  throw unavailable();
}

function inspect(purchase, owner, knownViewer, now) {
  if (!purchase || typeof purchase !== 'object') throw unavailable();
  // Play Store resubscriptions after expiry can carry the old identity only
  // until acknowledgement. Never use an unverified client ID as the fallback.
  const viewerId = purchase?.externalAccountIdentifiers?.obfuscatedExternalAccountId ??
    purchase?.outOfAppPurchaseContext?.expiredExternalAccountIdentifiers?.obfuscatedExternalAccountId ?? knownViewer;
  if (typeof viewerId !== 'string' || !uuid.test(viewerId) || (owner && viewerId !== owner)) throw wrongViewer();
  const item = purchase.lineItems?.[0];
  const plan = item?.offerDetails?.basePlanId;
  if (purchase.lineItems?.length !== 1 || item?.productId !== productId || !plans.has(plan)) throw invalid();
  const expires = Date.parse(item.expiryTime);
  const state = purchase.subscriptionState;
  const accessState = ['SUBSCRIPTION_STATE_ACTIVE', 'SUBSCRIPTION_STATE_IN_GRACE_PERIOD', 'SUBSCRIPTION_STATE_CANCELED'].includes(state);
  const pending = state === 'SUBSCRIPTION_STATE_PENDING' || state === 'SUBSCRIPTION_STATE_PENDING_PURCHASE_CANCELED';
  const terminal = state === 'SUBSCRIPTION_STATE_EXPIRED' || state === 'SUBSCRIPTION_STATE_PENDING_PURCHASE_CANCELED';
  if (!accessState && !pending && !terminal &&
      state !== 'SUBSCRIPTION_STATE_PAUSED' && state !== 'SUBSCRIPTION_STATE_ON_HOLD') throw unavailable();
  if (accessState && !Number.isFinite(expires)) throw unavailable();

  const entitled = accessState && expires > now;
  const ack = entitled && purchase.acknowledgementState === 'ACKNOWLEDGEMENT_STATE_PENDING';
  if (entitled && !ack && purchase.acknowledgementState !== 'ACKNOWLEDGEMENT_STATE_ACKNOWLEDGED') throw unavailable();
  // A pending replacement has not been paid for. Its predecessor must stay usable.
  const linked = pending ? null : purchase.linkedPurchaseToken;
  if (linked != null && !validToken(linked)) throw unavailable();
  const nextCheck = terminal ? null : entitled ? Math.min(now + refreshMs, expires) : now + refreshMs;
  return { viewerId, plan, state, expires: Number.isFinite(expires) ? expires : null, ack, nextCheck,
    linkedHash: linked ? digest(linked) : null };
}

export function createPlayBilling(db, env = process.env, options = {}) {
  // Existing subscribers still need restores, acknowledgements and RTDN when sales are paused.
  const checkoutEnabled = env.VIDLOOMA_PLAY_BILLING === '1';
  if (!checkoutEnabled && env.VIDLOOMA_PLAY_VERIFICATION !== '1') return null;
  const testers = checkoutTesters(env.VIDLOOMA_PLAY_TEST_VIEWER_IDS);
  const audience = env.VIDLOOMA_PLAY_PUSH_AUDIENCE;
  const pushEmail = env.VIDLOOMA_PLAY_PUSH_EMAIL;
  if (!db || !/^[0-9a-f]{64}$/i.test(env.VIDLOOMA_PLAY_TOKEN_KEY || '') ||
      !URL.canParse(audience) || new URL(audience).protocol !== 'https:' || !serviceEmail.test(pushEmail)) {
    throw new Error('Play Billing requires D1, VIDLOOMA_PLAY_TOKEN_KEY, VIDLOOMA_PLAY_PUSH_AUDIENCE and VIDLOOMA_PLAY_PUSH_EMAIL.');
  }
  const key = Buffer.from(env.VIDLOOMA_PLAY_TOKEN_KEY, 'hex');
  const publisher = options.publisher ?? publisherCredentials(env.VIDLOOMA_PLAY_SERVICE_ACCOUNT_JSON);
  const verifier = options.verifier ?? new OAuth2Client({ transporterOptions: { timeout: 8000 } });
  const fetchImpl = options.fetchImpl ?? globalThis.fetch;
  const clock = options.now ?? Date.now;

  async function request(token, acknowledgement) {
    const acknowledge = !!acknowledgement;
    const path = acknowledge ? 'subscriptions/' + productId + '/tokens/' + encodeURIComponent(token) + ':acknowledge'
      : 'subscriptionsv2/tokens/' + encodeURIComponent(token);
    try {
      const { token: accessToken } = await publisher.getAccessToken();
      if (!accessToken) throw unavailable();
      const response = await fetchImpl(endpoint + path, {
        method: acknowledge ? 'POST' : 'GET', redirect: 'error', signal: AbortSignal.timeout(8000),
        headers: { Authorization: 'Bearer ' + accessToken, 'Content-Type': 'application/json' },
        body: acknowledge ? JSON.stringify(acknowledgement) : undefined,
      });
      if (!acknowledge && [400, 404, 410].includes(response.status)) return { missing: response.status };
      if (!response.ok) throw unavailable();
      if (!acknowledge) return { purchase: await response.json() };
    } catch (error) {
      if (error instanceof PlayBillingError) throw error;
      throw unavailable();
    }
  }

  async function refresh(owner, token, retries = 1) {
    if (!validToken(token)) throw invalid();
    const hash = digest(token);
    const [previous] = await db.query('SELECT viewer_id, revision, play_state FROM play_subscriptions WHERE token_hash = ?', [hash]);
    if (owner && previous && previous.viewer_id !== owner) throw wrongViewer();
    // Once expired or replaced, Play requires a new token to subscribe again.
    if (terminalStates.has(previous?.play_state)) return;
    const { purchase, missing } = await request(token);
    const now = clock();
    if (missing) {
      if (!previous) throw invalid();
      // Play eventually forgets old tokens. Retire known records so they do
      // not keep failing login or reconciliation. A later verified 200 can
      // recover a transient 404. A 410 is final.
      await db.query(`UPDATE play_subscriptions SET play_state = ?, verified_at_ms = ?, revision = ?,
        next_check_ms = NULL, sealed_token = NULL WHERE token_hash = ? AND revision = ?`,
        [missing === 410 ? 'GONE' : 'MISSING', now, randomUUID(), hash, previous.revision]);
      return;
    }
    const { viewerId, plan, state, expires, ack, nextCheck, linkedHash } =
      inspect(purchase, owner ?? previous?.viewer_id, previous?.viewer_id, now);
    if (hash === linkedHash) throw invalid();
    const revision = randomUUID();
    // Compare the pre-request revision in the same transaction as the write.
    // A late restore must never undo a more recent refund or replacement.
    const writes = [{
      sql: `INSERT INTO play_subscriptions
        (token_hash, viewer_id, sealed_token, base_plan_id, play_state, expires_at_ms,
         verified_at_ms, next_check_ms, linked_hash, revision)
        SELECT ?, id, ?, ?, ?, ?, ?, ?, ?, ? FROM viewers
        WHERE id = ? AND NOT EXISTS (SELECT 1 FROM play_subscriptions WHERE linked_hash = ?)
        ON CONFLICT(token_hash) DO UPDATE SET
          sealed_token = excluded.sealed_token, base_plan_id = excluded.base_plan_id,
          play_state = excluded.play_state, expires_at_ms = excluded.expires_at_ms,
          verified_at_ms = excluded.verified_at_ms, next_check_ms = excluded.next_check_ms,
          linked_hash = COALESCE(excluded.linked_hash, play_subscriptions.linked_hash), revision = excluded.revision
        WHERE play_subscriptions.viewer_id = excluded.viewer_id AND play_subscriptions.revision = ?
        RETURNING token_hash`,
      params: [hash, nextCheck ? seal(token, key, viewerId) : null, plan, state, expires, now,
        ack ? now + retryMs : nextCheck, linkedHash, revision, viewerId, hash, previous?.revision ?? null],
    }];
    if (linkedHash) writes.push({
      sql: `UPDATE play_subscriptions SET play_state = 'REPLACED', next_check_ms = NULL,
        sealed_token = NULL, revision = ? WHERE token_hash = ?
        AND EXISTS (SELECT 1 FROM play_subscriptions WHERE token_hash = ? AND revision = ?)`,
      params: [randomUUID(), linkedHash, hash, revision],
    });
    const [saved] = await db.batch(writes);
    if (!saved.results.length) {
      const [owned] = await db.query(`SELECT id FROM viewers WHERE id = ?
        AND NOT EXISTS (SELECT 1 FROM play_subscriptions WHERE linked_hash = ?)`, [viewerId, hash]);
      if (!owned) return; // Deleted viewer or a replacement arrived before its predecessor.
      if (retries) return refresh(owner, token, retries - 1);
      throw unavailable();
    }
    // Grant first. A failed acknowledgement leaves a durable, promptly due retry.
    if (ack) {
      await request(token, purchase.outOfAppPurchaseContext ?
        { externalAccountIds: { obfuscatedAccountId: viewerId } } : {});
      await db.query('UPDATE play_subscriptions SET next_check_ms = ? WHERE token_hash = ? AND revision = ?',
        [nextCheck, hash, revision]);
    }
  }

  async function benefits(viewerId) {
    const active = `SELECT token_hash, viewer_id, sealed_token, base_plan_id, expires_at_ms, verified_at_ms
      FROM play_subscriptions WHERE viewer_id = ?
      AND play_state IN ('SUBSCRIPTION_STATE_ACTIVE', 'SUBSCRIPTION_STATE_IN_GRACE_PERIOD', 'SUBSCRIPTION_STATE_CANCELED')
      ORDER BY expires_at_ms DESC LIMIT 1`;
    let [row] = await db.query(active, [viewerId]);
    // A sleeping instance can miss a scheduled refresh. Check again on demand.
    if (row && (row.verified_at_ms <= clock() - refreshMs ||
        (row.expires_at_ms <= clock() && row.verified_at_ms < row.expires_at_ms))) {
      await refresh(viewerId, unseal(row, key));
      [row] = await db.query(active, [viewerId]);
    }
    if (!row || row.expires_at_ms <= clock()) return free;
    return { premiumActive: true, expiresAtMs: row.expires_at_ms, basePlanId: row.base_plan_id };
  }

  async function restore(viewerId) {
    // Play may have collected a pending payment or lifted a hold while the
    // device was offline. Do not limit an explicit restore to active rows.
    const candidates = await db.query(`SELECT token_hash, viewer_id, sealed_token
      FROM play_subscriptions WHERE viewer_id = ? AND sealed_token IS NOT NULL
      ORDER BY expires_at_ms DESC, verified_at_ms DESC LIMIT 3`, [viewerId]);
    for (const row of candidates) await refresh(viewerId, unseal(row, key));
    return benefits(viewerId);
  }

  async function notification(authHeader, body) {
    const idToken = /^Bearer ([^\s]+)$/i.exec(authHeader)?.[1];
    const denied = new PlayBillingError(401, 'Invalid Google Play notification credentials.');
    if (!idToken) throw denied;
    let claims;
    try {
      const ticket = await verifier.verifyIdToken({ idToken, audience });
      claims = ticket.getPayload();
    } catch { throw denied; }
    if (claims?.aud !== audience || claims.email_verified !== true || claims.email !== pushEmail ||
        !['https://accounts.google.com', 'accounts.google.com'].includes(claims.iss)) throw denied;
    let data;
    try {
      data = JSON.parse(Buffer.from(body.message.data, 'base64').toString('utf8'));
    } catch { throw new PlayBillingError(400, 'Invalid Play notification.'); }
    if (data?.packageName !== packageName) throw new PlayBillingError(400, 'Unexpected Play package.');
    const event = data.subscriptionNotification ?? data.voidedPurchaseNotification;
    if (!event) {
      // Acknowledge delivery without writing message bodies or purchase tokens to logs.
      if (data.testNotification) console.info('VidLooma Play test notification authenticated.');
      return;
    }
    if (data.voidedPurchaseNotification && event.productType !== 1) return;
    // Voids can refer to a previous renewal. RTDN only triggers a fresh Play lookup.
    await refresh(null, event.purchaseToken);
  }

  async function reconcile() {
    const now = clock();
    const due = await db.query(`UPDATE play_subscriptions SET next_check_ms = ? WHERE token_hash IN (
      SELECT token_hash FROM play_subscriptions WHERE next_check_ms <= ?
      ORDER BY next_check_ms LIMIT 20
    ) RETURNING token_hash, viewer_id, sealed_token`, [now + 3 * retryMs, now]);
    let failed = 0;
    for (let i = 0; i < due.length; i += 4) {
      const results = await Promise.allSettled(due.slice(i, i + 4).map(async row =>
        refresh(row.viewer_id, unseal(row, key))));
      failed += results.filter(result => result.status === 'rejected').length;
    }
    return { checked: due.length, failed };
  }

  return {
    // Keep the public flag off during a limited rollout, including on malformed lists.
    checkoutEnabled: checkoutEnabled && testers === null,
    canCheckout(viewerId) {
      return checkoutEnabled && (testers === null || testers.has(viewerId));
    },
    async verify(viewerId, token) {
      if (!uuid.test(viewerId)) throw wrongViewer();
      await refresh(viewerId, token);
      return benefits(viewerId);
    },
    restore, benefits, notification, reconcile,
  };
}
