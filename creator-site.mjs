import { createHmac, randomBytes, timingSafeEqual } from 'node:crypto';
import { createCreatorAuth, CreatorAuthError, creatorSessionSeconds } from './db/creator-auth.mjs';
import { createExternalMedia } from './db/external-media.mjs';
import { createCreatorFolders } from './db/creator-folders.mjs';
import { createModeration } from './db/moderation.mjs';

const sessionCookie = 'vidlooma_studio';
const idPattern = '[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}';
export const sharedWatchRoute = new RegExp('^/s/(' + idPattern + ')$');
const mediaApi = new RegExp('^/api/studio/videos/(' + idPattern + ')$');
const folderApi = new RegExp('^/api/studio/folders/(' + idPattern + ')$');
const publicId = new RegExp('^' + idPattern + '$');
const shareApi = new RegExp('^/api/share/(' + idPattern + ')$');
const reportApi = new RegExp('^/api/share/(' + idPattern + ')/report$');
const moderationListApi = '/api/admin/moderation/reports';
const moderationItemApi = new RegExp('^/api/admin/moderation/(reports|videos|channels)/(' + idPattern + ')$');

function json(res, status, data) {
  res.writeHead(status, { 'Content-Type': 'application/json', 'Cache-Control': 'no-store' });
  return res.end(JSON.stringify(data));
}

async function readForm(req, maxBytes = 8192) {
  if (req.headers['content-type'] !== 'application/json') {
    throw new CreatorAuthError(415, 'Send JSON form data.');
  }
  const size = Number(req.headers['content-length']);
  if (!Number.isInteger(size) || size < 2 || size > maxBytes) {
    throw new CreatorAuthError(400, 'Invalid form size.');
  }
  const chunks = [];
  for await (const chunk of req) chunks.push(chunk);
  try {
    const data = JSON.parse(Buffer.concat(chunks).toString('utf8'));
    if (!data || typeof data !== 'object' || Array.isArray(data)) throw new Error();
    return data;
  } catch {
    throw new CreatorAuthError(400, 'Invalid form data.');
  }
}

export function createCreatorSite(db, {
  secure, inviteCode, registrationOpen = true, premiumEntitlements = false, moderationEnabled = false, qualityEnabled = false,
  reportKey = randomBytes(32), viewerApi = null, sponsor = null,
}) {
  const accounts = createCreatorAuth(db);
  const media = createExternalMedia(db, { qualityEnabled, moderationEnabled });
  const folders = createCreatorFolders(db);
  const moderation = moderationEnabled ? createModeration(db, { reportKey }) : null;
  const publicMedia = media.publicExternalMedia;
  let authWindowEnds = 0;
  let authAttempts = 0;
  let authInProgress = 0;
  const attemptsByEmail = new Map();

  function writeSession(res, token, maxAge) {
    res.setHeader('Set-Cookie', sessionCookie + '=' + token + '; Path=/api/studio; HttpOnly; SameSite=Strict; Max-Age='
      + maxAge + (secure ? '; Secure' : ''));
  }

  const readToken = req => (req.headers.cookie || '').split(';').map(part => part.trim())
    .find(part => part.startsWith(sessionCookie + '='))?.slice(sessionCookie.length + 1);

  function reportSignature(viewerId) {
    return createHmac('sha256', reportKey).update('vidlooma:report-cookie:' + viewerId).digest('hex');
  }

  function reportViewer(req) {
    const value = /(?:^|;\s*)vidlooma_reporter=([a-f0-9]{32})\.([a-f0-9]{64})(?:;|$)/.exec(req.headers.cookie || '');
    if (!value) return null;
    const [, viewerId, signature] = value;
    return timingSafeEqual(Buffer.from(signature, 'hex'), Buffer.from(reportSignature(viewerId), 'hex'))
      ? viewerId : null;
  }

  function writeReportViewer(res) {
    const viewerId = randomBytes(16).toString('hex');
    res.setHeader('Set-Cookie', 'vidlooma_reporter=' + viewerId + '.' + reportSignature(viewerId)
      + '; Path=/api/share; HttpOnly; SameSite=Strict; Max-Age=2592000' + (secure ? '; Secure' : ''));
  }

  async function hasPremium(session) {
    if (!premiumEntitlements || !session) return false;
    const [entitlement] = await db.query(
      'SELECT creator_id FROM viewer_premium_entitlements WHERE creator_id = ? AND access_until_ms > ? AND revoked_at_ms IS NULL',
      [session.creator.id, Date.now()],
    );
    return Boolean(entitlement);
  }

  async function authenticate(req, res, path) {
    const now = Date.now();
    if (now >= authWindowEnds) {
      authWindowEnds = now + 60_000;
      authAttempts = 0;
      attemptsByEmail.clear();
    }
    if (authAttempts >= 160 || authInProgress >= 4) {
      return json(res, 429, { error: 'Too many attempts. Try again in a minute.' });
    }
    authAttempts++;
    authInProgress++;
    try {
      const input = await readForm(req);
      const email = typeof input.email === 'string' ? input.email.trim().toLowerCase().slice(0, 254) : '';
      const attempts = attemptsByEmail.get(email) || 0;
      if (attempts >= 8) return json(res, 429, { error: 'Too many attempts. Try again in a minute.' });
      attemptsByEmail.set(email, attempts + 1);
      const registration = path === '/api/studio/register';
      if (registration) {
        if (!registrationOpen) return json(res, 403, { error: 'Creator registration is currently closed.' });
        const code = input.inviteCode ?? '';
        if (typeof code !== 'string' || code.length > 128) {
          return json(res, 400, { error: 'Enter a valid creator invite code or leave it blank.' });
        }
        if (code.trim()) {
          const supplied = Buffer.from(code.trim());
          const expected = Buffer.from(inviteCode || '');
          if (supplied.length !== expected.length || !timingSafeEqual(supplied, expected)) {
            return json(res, 403, { error: 'Enter a valid creator invite code or leave it blank.' });
          }
        }
      }
      const session = registration ? await accounts.register(input) : await accounts.login(input);
      if (!session) return json(res, 401, { error: 'Incorrect email or password.' });
      writeSession(res, session.token, creatorSessionSeconds);
      return json(res, registration ? 201 : 200, { creator: session.creator, channel: session.channel });
    } finally {
      authInProgress--;
    }
  }

  async function handleCreatorSite(req, res, path, searchParams, { isModerator = false } = {}) {
    try {
      const fetchSite = req.headers['sec-fetch-site'];
      const sameOrigin = !fetchSite || fetchSite === 'same-origin';
      if (path.startsWith('/api/admin/moderation/')) {
        if (!moderation) return json(res, 404, { error: 'Page unavailable.' });
        if (!isModerator) return json(res, 401, { error: 'Sign in as administrator.' });
        if (req.method === 'GET' && path === moderationListApi) {
          return json(res, 200, await moderation.list({
            status: searchParams.get('status') ?? 'pending', offset: Number(searchParams.get('offset') ?? 0),
          }));
        }
        const item = moderationItemApi.exec(path);
        if (req.method === 'PATCH' && item) {
          if (!sameOrigin || req.headers['x-vidlooma-action'] !== 'moderate-content') {
            return json(res, 403, { error: 'Invalid moderation request.' });
          }
          const input = await readForm(req);
          const [, kind, id] = item;
          return json(res, 200, kind === 'reports' ? await moderation.resolve(id, input.status)
            : await moderation.setHidden(kind, id, input.hidden));
        }
        return json(res, 404, { error: 'Page unavailable.' });
      }
      const report = reportApi.exec(path);
      if (req.method === 'POST' && report) {
        if (!moderation) return json(res, 404, { error: 'Page unavailable.' });
        if (!sameOrigin || req.headers['x-vidlooma-action'] !== 'report-video') {
          return json(res, 403, { error: 'Invalid report request.' });
        }
        const viewerId = reportViewer(req);
        if (!viewerId) return json(res, 403, { error: 'Reopen the watch link before sending a report.' });
        await moderation.report(report[1], await readForm(req), viewerId);
        return json(res, 202, { accepted: true });
      }
      if (req.method === 'GET') {
        const shared = shareApi.exec(path);
        if (shared) {
          const video = await publicMedia(shared[1]);
          if (video && moderation && sameOrigin && !reportViewer(req)) writeReportViewer(res);
          return video ? json(res, 200, video) : json(res, 404, { error: 'Video unavailable.' });
        }
      }
      if (req.method !== 'GET' &&
          (req.headers['x-vidlooma-action'] !== 'studio' || !sameOrigin)) {
        return json(res, 403, { error: 'Invalid studio request.' });
      }
      if (req.method === 'POST' && ['/api/studio/login', '/api/studio/register'].includes(path)) {
        return await authenticate(req, res, path);
      }
      const viewerBenefits = req.method === 'GET' && path === '/api/studio/viewer-benefits';
      if (viewerBenefits) {
        if (await viewerApi?.hasPremium(req)) return json(res, 200, { premiumActive: true, viewerPremium: true });
        if (!premiumEntitlements) return json(res, 200, { premiumActive: false, sponsor });
      }
      const token = readToken(req);
      if (req.method === 'POST' && path === '/api/studio/logout') {
        if (token) await accounts.revokeSession(token);
        writeSession(res, '', 0);
        return json(res, 200, { signedOut: true });
      }
      const session = token ? await accounts.readSession(token) : null;
      if (viewerBenefits) {
        const premiumActive = await hasPremium(session);
        return json(res, 200, { premiumActive, sponsor: premiumActive ? null : sponsor });
      }
      if (req.method === 'GET' && path === '/api/studio/session') {
        return json(res, 200, { session, registrationOpen, inviteAvailable: Boolean(inviteCode),
          premiumActive: await hasPremium(session) || Boolean(session && await viewerApi?.hasPremium(req)) });
      }
      if (!session) return json(res, 401, { error: 'Sign in to manage your videos.' });
      const creatorId = session.creator.id;
      if (req.method === 'POST' && path === '/api/studio/account/delete') {
        const { password } = await readForm(req);
        await accounts.deleteAccount(token, password);
        writeSession(res, '', 0);
        return json(res, 200, { deleted: true });
      }
      if (path === '/api/studio/folders' && req.method === 'GET') {
        return json(res, 200, { folders: await folders.listFolders(creatorId) });
      }
      if (path === '/api/studio/folders' && req.method === 'POST') {
        return json(res, 201, await folders.addFolder(creatorId, await readForm(req)));
      }
      const folder = folderApi.exec(path);
      if (folder && req.method === 'DELETE') {
        await folders.removeFolder(creatorId, folder[1]);
        return json(res, 200, { deleted: true });
      }
      if (path === '/api/studio/videos' && req.method === 'GET') {
        const offset = Number(searchParams.get('offset') || '0');
        const selection = searchParams.get('folder');
        if (!Number.isSafeInteger(offset) || offset < 0 ||
            (selection && selection !== 'root' && !publicId.test(selection))) {
          return json(res, 400, { error: 'Invalid list selection.' });
        }
        const folderId = selection === 'root' ? null : selection || undefined;
        const rows = await media.listExternalMedia(creatorId, { folderId, offset });
        return json(res, 200, { videos: rows.slice(0, 50), hasMore: rows.length > 50 });
      }
      if (path === '/api/studio/videos' && req.method === 'POST') {
        const input = await readForm(req, qualityEnabled ? 20000 : 8192);
        if (input.playbackPermission !== true) {
          return json(res, 400, { error: 'Confirm permission to share and play this video.' });
        }
        const video = await media.addExternalMedia(session.creator.id, input);
        return json(res, 201, video);
      }
      const item = mediaApi.exec(path);
      if (item && req.method === 'PATCH') {
        const { folderId } = await readForm(req);
        return json(res, 200, await folders.moveVideo(creatorId, item[1], folderId));
      }
      if (item && req.method === 'DELETE') {
        const deleted = await media.deleteExternalMedia(session.creator.id, item[1]);
        return deleted ? json(res, 200, { deleted: true }) : json(res, 404, { error: 'Video unavailable.' });
      }
      return json(res, 404, { error: 'Page unavailable.' });
    } catch (error) {
      if (error instanceof CreatorAuthError) return json(res, error.status, { error: error.message });
      throw error;
    }
  }
  handleCreatorSite.publicMedia = publicMedia;
  return handleCreatorSite;
}
