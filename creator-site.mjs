import { timingSafeEqual } from 'node:crypto';
import { createCreatorAuth, CreatorAuthError, creatorSessionSeconds } from './db/creator-auth.mjs';
import { createExternalMedia } from './db/external-media.mjs';
import { createCreatorFolders } from './db/creator-folders.mjs';
import { createFolderShares } from './db/folder-shares.mjs';

const sessionCookie = 'vidlooma_studio';
const idPattern = '[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}';
export const sharedWatchRoute = new RegExp('^/s/(' + idPattern + ')$');
const shareTokenPattern = '[A-Za-z0-9_-]{43}';
export const sharedFolderRoute = new RegExp('^/f/(' + shareTokenPattern + ')$');
const publicFolderApi = new RegExp('^/api/share/folders/(' + shareTokenPattern + ')$');
const ownerFolderShareApi = new RegExp('^/api/studio/folders/(' + idPattern + ')/share$');
const mediaApi = new RegExp('^/api/studio/videos/(' + idPattern + ')$');
const folderApi = new RegExp('^/api/studio/folders/(' + idPattern + ')$');
const publicId = new RegExp('^' + idPattern + '$');
const shareApi = new RegExp('^/api/share/(' + idPattern + ')$');

function json(res, status, data) {
  res.writeHead(status, { 'Content-Type': 'application/json', 'Cache-Control': 'no-store' });
  return res.end(JSON.stringify(data));
}

async function readForm(req) {
  if (req.headers['content-type'] !== 'application/json') {
    throw new CreatorAuthError(415, 'Send JSON form data.');
  }
  const size = Number(req.headers['content-length']);
  if (!Number.isInteger(size) || size < 2 || size > 8192) {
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

export function createCreatorSite(db, { secure, inviteCode }) {
  const accounts = createCreatorAuth(db);
  const media = createExternalMedia(db);
  const folders = createCreatorFolders(db);
  const folderShares = createFolderShares(db);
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
        if (!inviteCode) return json(res, 403, { error: 'Creator registration is currently closed.' });
        const supplied = Buffer.from(typeof input.inviteCode === 'string' ? input.inviteCode : '');
        const expected = Buffer.from(inviteCode);
        if (supplied.length !== expected.length || !timingSafeEqual(supplied, expected)) {
          return json(res, 403, { error: 'Enter a valid creator invite code.' });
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

  return async function handleCreatorSite(req, res, path, searchParams) {
    try {
      if (req.method === 'GET') {
        const sharedFolder = publicFolderApi.exec(path);
        if (sharedFolder) {
          const folderId = searchParams.get('folder');
          if (folderId && !publicId.test(folderId)) return json(res, 404, { error: 'Folder unavailable.' });
          const folderOffset = Number(searchParams.get('fo') || 0);
          const videoOffset = Number(searchParams.get('vo') || 0);
          const result = await folderShares.publicFolderShare(sharedFolder[1], folderId || null, { folderOffset, videoOffset });
          return result ? json(res, 200, result) : json(res, 404, { error: 'Folder unavailable.' });
        }
        const shared = shareApi.exec(path);
        if (shared) {
          const video = await media.publicExternalMedia(shared[1]);
          return video ? json(res, 200, video) : json(res, 404, { error: 'Video unavailable.' });
        }
      }
      const fetchSite = req.headers['sec-fetch-site'];
      if (req.method !== 'GET' &&
          (req.headers['x-vidlooma-action'] !== 'studio' || (fetchSite && fetchSite !== 'same-origin'))) {
        return json(res, 403, { error: 'Invalid studio request.' });
      }
      if (req.method === 'POST' && ['/api/studio/login', '/api/studio/register'].includes(path)) {
        return await authenticate(req, res, path);
      }
      const token = readToken(req);
      if (req.method === 'POST' && path === '/api/studio/logout') {
        if (token) await accounts.revokeSession(token);
        writeSession(res, '', 0);
        return json(res, 200, { signedOut: true });
      }
      const session = token ? await accounts.readSession(token) : null;
      if (req.method === 'GET' && path === '/api/studio/session') {
        return json(res, 200, { session, registrationOpen: Boolean(inviteCode) });
      }
      if (!session) return json(res, 401, { error: 'Sign in to manage your videos.' });
      const creatorId = session.creator.id;
      if (path === '/api/studio/folders' && req.method === 'GET') {
        return json(res, 200, { folders: await folders.listFolders(creatorId) });
      }
      if (path === '/api/studio/folders' && req.method === 'POST') {
        return json(res, 201, await folders.addFolder(creatorId, await readForm(req)));
      }
      const shareFolder = ownerFolderShareApi.exec(path);
      if (shareFolder && req.method === 'POST') {
        return json(res, 200, await folderShares.enableFolderShare(creatorId, shareFolder[1]));
      }
      if (shareFolder && req.method === 'DELETE') {
        const disabled = await folderShares.disableFolderShare(creatorId, shareFolder[1]);
        return disabled ? json(res, 200, { disabled: true }) : json(res, 404, { error: 'Folder link unavailable.' });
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
        const input = await readForm(req);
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
  };
}
