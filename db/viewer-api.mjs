import { CreatorAuthError as AuthError, sessionDigest } from './creator-auth.mjs';
import { createViewerAuth, viewerSessionSeconds } from './viewer-auth.mjs';
import { PlayBillingError } from './play-billing.mjs';

const free = Object.freeze({ premiumActive: false, expiresAtMs: null, basePlanId: null });

async function readJson(req, limit = 8192) {
  if (!/^application\/json(?:\s*;|$)/i.test(req.headers['content-type'] || '')) {
    throw new AuthError(415, 'Send JSON data.');
  }
  const chunks = [];
  let size = 0;
  for await (const chunk of req) {
    size += chunk.length;
    if (size > limit) throw new AuthError(413, 'Request too large.');
    chunks.push(chunk);
  }
  try {
    const data = JSON.parse(Buffer.concat(chunks).toString('utf8'));
    if (data && typeof data === 'object' && !Array.isArray(data)) return data;
  } catch { /* Return the same public error for all malformed JSON. */ }
  throw new AuthError(400, 'Invalid request.');
}

function json(res, status, data) {
  res.writeHead(status, { 'Content-Type': 'application/json', 'Cache-Control': 'no-store' });
  res.end(JSON.stringify(data));
}

// Cap both the number of tracked keys and the expensive work per process.
function limiter(total, perKey) {
  let until = 0;
  let attempts = 0;
  const counts = new Map();
  return key => {
    if (Date.now() >= until) {
      until = Date.now() + 60_000;
      attempts = 0;
      counts.clear();
    }
    const count = counts.get(key) || 0;
    if (attempts >= total || count >= perKey) throw new AuthError(429, 'Too many attempts. Try again in a minute.');
    attempts++;
    counts.set(key, count + 1);
  };
}

export function createViewerApi(db, { secure, billing, registrationOpen = true }) {
  const auth = createViewerAuth(db);
  const limitSignIn = limiter(150, 8);
  const limitVerify = limiter(300, 12);
  const cookie = secure ? '__Host-vidlooma_viewer' : 'vidlooma_viewer';
  const cookieToken = req => (req.headers.cookie || '').split(';').map(value => value.trim())
    .find(part => part.startsWith(cookie + '='))?.slice(cookie.length + 1);
  const writeCookie = (res, token) => res.setHeader('Set-Cookie', cookie + '=' + token
    + '; Path=/; HttpOnly; SameSite=Lax; Max-Age=' + (token ? viewerSessionSeconds : 0) + (secure ? '; Secure' : ''));
  const benefits = viewer => billing && viewer ? billing.benefits(viewer.id) : free;
  const session = async viewer => ({
    viewer, registrationOpen, ...await benefits(viewer),
    verificationAvailable: Boolean(billing), billingAvailable: billing?.canCheckout(viewer?.id) === true,
  });

  async function handle(req, res, path) {
    res.setHeader('Referrer-Policy', 'no-referrer');
    if (path === '/api/viewer/play/notifications' && req.method === 'POST' && billing) {
      await billing.notification(req.headers.authorization || '', await readJson(req, 65536));
      return res.writeHead(204).end();
    }
    const site = req.headers['sec-fetch-site'];
    const origin = req.headers.origin;
    const expected = secure ? 'https://vidlooma.onrender.com' : 'http://' + req.headers.host;
    if ((site && site !== 'same-origin') || (origin && origin !== expected)) {
      throw new AuthError(403, 'Use VidLooma to continue.');
    }
    const authorization = req.headers.authorization;
    const token = authorization === undefined ? cookieToken(req) : /^Bearer ([a-f0-9]{64})$/.exec(authorization)?.[1];
    if (req.method === 'GET' && path === '/api/viewer/session') {
      return json(res, 200, await session(await auth.read(token)));
    }
    if (req.method !== 'POST') throw new AuthError(404, 'Page unavailable.');
    const input = await readJson(req);
    if (path === '/api/viewer/login' || path === '/api/viewer/register') {
      const register = path === '/api/viewer/register';
      if (register && !registrationOpen) throw new AuthError(403, 'Registration is temporarily closed.');
      const email = typeof input.email === 'string' ? input.email.trim().toLowerCase().slice(0, 254) : '';
      limitSignIn(sessionDigest(email));
      const result = register ? await auth.register(input) : await auth.login(input);
      const data = await session(result.viewer);
      // Browser sessions stay in an HttpOnly cookie. The native client stores its bearer in Android Keystore.
      if (site || origin || req.headers['x-vidlooma-client'] === 'web') writeCookie(res, result.token);
      else data.token = result.token;
      return json(res, register ? 201 : 200, data);
    }
    if (path === '/api/viewer/logout') {
      await auth.revoke(token);
      if (!authorization) writeCookie(res, '');
      return json(res, 200, { ok: true });
    }
    const viewer = await auth.read(token);
    if (!viewer) throw new AuthError(401, 'Sign in to your viewer account.');
    if (path === '/api/viewer/delete') {
      limitSignIn(viewer.id);
      await auth.remove(token, input.password);
      if (!authorization) writeCookie(res, '');
      return json(res, 200, { ok: true });
    }
    if (path === '/api/viewer/verify' || path === '/api/viewer/restore') {
      if (!billing) throw new AuthError(503, 'Google Play verification is unavailable. Try Restore later.');
      if (!authorization) throw new AuthError(403, 'Use the VidLooma Android app to restore purchases.');
      limitVerify(viewer.id);
      if (path === '/api/viewer/restore') return json(res, 200, await billing.restore(viewer.id));
      return json(res, 200, await billing.verify(viewer.id, input.purchaseToken));
    }
    throw new AuthError(404, 'Page unavailable.');
  }

  return {
    async hasPremium(req) {
      if (!billing) return false;
      const viewer = await auth.read(cookieToken(req));
      return viewer && (await benefits(viewer)).premiumActive === true;
    },
    async route(req, res, path) {
      try {
        await handle(req, res, path);
      } catch (error) {
        if (!(error instanceof PlayBillingError || error instanceof AuthError)) throw error;
        if (error.status === 429 || error.status === 503) res.setHeader('Retry-After', '60');
        json(res, error.status, { error: error.message });
      }
    },
  };
}
