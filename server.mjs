import { createServer } from 'node:http';
import { createReadStream, createWriteStream } from 'node:fs';
import { mkdir, readFile, rename, rm, stat, writeFile } from 'node:fs/promises';
import { execFile } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import { promisify } from 'node:util';
import { pipeline } from 'node:stream/promises';
import { createHmac, randomBytes, randomUUID, timingSafeEqual } from 'node:crypto';

const folder = new URL('./.videos/', import.meta.url);
await mkdir(folder, { recursive: true });
const page = await readFile(new URL('./index.html', import.meta.url));
const logo = await readFile(new URL('./vidlooma-white.png', import.meta.url));
const cloud = process.env.VIDLOOMA_CLOUD === '1';
const uploadKey = process.env.VIDLOOMA_UPLOAD_KEY;
const cloudKey = process.env.VIDLOOMA_PLAYBACK_KEY;
if (cloud && (!uploadKey || uploadKey.length < 32 || !cloudKey || cloudKey.length < 32)) {
  throw new Error('Set distinct upload and playback secrets (at least 32 characters each).');
}
if (cloud && uploadKey === cloudKey) throw new Error('Upload and playback secrets must differ.');
const playbackKey = cloud ? cloudKey : randomBytes(32);
const storage = cloud ? await (await import('./cloud-storage.mjs')).connectStorage(process.env) : null;
const playbackSeconds = 3600;

function playbackSignature(id, expires) {
  return createHmac('sha256', playbackKey).update(id + ':' + expires).digest('hex');
}

function playbackCookie(id) {
  const expires = Math.floor(Date.now() / 1000) + playbackSeconds;
  return 'vidlooma_playback=' + expires + '.' + playbackSignature(id, expires)
    + '; Max-Age=' + playbackSeconds + '; Path=/media/' + id + '; HttpOnly; SameSite=Strict' + (cloud ? '; Secure' : '');
}

function canPlay(req, id) {
  const cookie = (req.headers.cookie || '').split(';').map(value => value.trim())
    .find(value => value.startsWith('vidlooma_playback='));
  const match = /^vidlooma_playback=(\d{1,12})\.([a-f0-9]{64})$/.exec(cookie || '');
  if (!match) return false;
  const expires = Number(match[1]);
  if (expires <= Math.floor(Date.now() / 1000)) return false;
  return timingSafeEqual(Buffer.from(match[2], 'hex'), Buffer.from(playbackSignature(id, expires), 'hex'));
}

const maxBytes = 100 * 1024 * 1024;
const cap = 1024 * 1024 * 1024;
let reserved = storage?.used ?? 0;
const { readdir } = await import('node:fs/promises');
for (const file of await readdir(folder)) {
  if (!storage && file.endsWith('.mp4')) reserved += (await stat(new URL(file, folder))).size;
  if (file.endsWith('.part')) await rm(new URL(file, folder));
}

function respond(res, status, body) {
  res.writeHead(status, { 'Content-Type': 'application/json', 'Cache-Control': 'no-store' });
  res.end(JSON.stringify(body));
}

const creatorSessions = new Map();
const creatorSessionSeconds = 8 * 60 * 60;
let failedLogins = 0;
let loginWindowEnds = 0;

function creatorToken(req) {
  return /(?:^|;\s*)vidlooma_creator=([a-f0-9]{64})(?:;|$)/.exec(req.headers.cookie || '')?.[1];
}

function creatorCookie(token, maxAge) {
  return 'vidlooma_creator=' + token + '; Path=/; HttpOnly; SameSite=Strict; Max-Age=' + maxAge
    + (cloud ? '; Secure' : '');
}

function loginCreator(req, res) {
  const now = Date.now();
  if (now >= loginWindowEnds) {
    failedLogins = 0;
    loginWindowEnds = now + 60_000;
  }
  if (failedLogins >= 10) return respond(res, 429, { error: 'Too many attempts. Try again in a minute.' });
  const password = req.headers['x-creator-password'];
  const digest = value => createHmac('sha256', playbackKey).update(value).digest();
  if (!uploadKey || typeof password !== 'string' || !timingSafeEqual(digest(password), digest(uploadKey))) {
    failedLogins++;
    return respond(res, 401, { error: 'Incorrect creator password.' });
  }
  for (const [token, expires] of creatorSessions) {
    if (expires <= now) creatorSessions.delete(token);
  }
  creatorSessions.delete(creatorToken(req));
  if (creatorSessions.size >= 32) creatorSessions.delete(creatorSessions.keys().next().value);
  const token = randomBytes(32).toString('hex');
  creatorSessions.set(token, now + creatorSessionSeconds * 1000);
  res.setHeader('Set-Cookie', creatorCookie(token, creatorSessionSeconds));
  respond(res, 200, { signedIn: true });
}

let converting = false;
const convert = promisify(execFile);

async function upload(req, res) {
  const length = Number(req.headers['content-length']);
  if (!Number.isSafeInteger(length) || length < 12 || length > maxBytes) {
    return respond(res, 400, { error: 'Choose a video up to 100 MB.' });
  }
  if (converting) return respond(res, 429, { error: 'A video is processing. Try again shortly.' });
  if (reserved + length > cap) return respond(res, 507, { error: 'The local demo storage is full.' });

  const suppliedName = req.headers['x-video-name'];
  let name = 'Untitled video';
  if (typeof suppliedName === 'string' && suppliedName.length <= 2048) {
    try {
      name = Array.from(decodeURIComponent(suppliedName).trim()).slice(0, 120).join('') || name;
    } catch {
      return respond(res, 400, { error: 'Invalid video name.' });
    }
  }
  converting = true;
  const id = randomUUID();
  const source = new URL(id + '.source.part', folder);
  const output = new URL(id + '.encoded.part', folder);
  try {
    await pipeline(req, createWriteStream(source, { flags: 'wx' }));
    try {
      await convert('ffmpeg', [
        '-nostdin', '-hide_banner', '-loglevel', 'error', '-xerror',
        '-protocol_whitelist', 'file', '-format_whitelist',
        'mov,mp4,m4a,3gp,3g2,mj2,matroska,webm,avi,asf,mpegts,mpeg,flv,ogg',
        '-i', fileURLToPath(source),
        '-map', '0:V:0', '-map', '0:a:0?', '-map_metadata', '-1', '-map_chapters', '-1',
        '-vf', 'scale=1920:1080:force_original_aspect_ratio=decrease:force_divisible_by=2',
        '-c:v', 'libx264', '-preset', 'veryfast', '-pix_fmt', 'yuv420p', '-c:a', 'aac',
        '-movflags', '+faststart', '-fs', String(maxBytes), '-f', 'mp4', fileURLToPath(output),
      ], { timeout: 300000, windowsHide: true });
    } catch (error) {
      if (error.code === 'ENOENT') return respond(res, 503, { error: 'Video conversion requires FFmpeg.' });
      return respond(res, 422, { error: 'This video could not be converted. Check its format and try again.' });
    }
    const { size } = await stat(output);
    if (size >= maxBytes || reserved + size > cap) {
      return respond(res, 507, { error: 'The converted video exceeds the demo storage limit.' });
    }
    if (storage) await storage.put(id, output, size, name);
    else {
      const metadata = new URL(id + '.json', folder);
      await writeFile(metadata, JSON.stringify({ name }), { flag: 'wx' });
      try {
        await rename(output, new URL(id + '.mp4', folder));
      } catch (error) {
        await rm(metadata, { force: true });
        throw error;
      }
    }
    reserved += size;
    respond(res, 201, { path: '/v/' + id });
  } finally {
    try {
      await Promise.all([rm(source, { force: true }), rm(output, { force: true })]);
    } finally {
      converting = false;
    }
  }
}

const retentionMs = 60 * 24 * 60 * 60 * 1000;

async function videoInfo(id) {
  if (storage) return storage.stat(id);
  try {
    const file = await stat(new URL(id + '.mp4', folder));
    const metadata = await readFile(new URL(id + '.json', folder), 'utf8').catch(error => {
      if (error.code !== 'ENOENT') throw error;
      return '{}';
    });
    return { size: file.size, uploadedAt: file.mtimeMs, name: JSON.parse(metadata).name };
  } catch (error) {
    if (error.code !== 'ENOENT') throw error;
  }
}

async function listVideos(offset) {
  const entries = storage ? await storage.list() : (await readdir(folder))
    .filter(file => /^[0-9a-f-]{36}\.mp4$/.test(file)).map(file => ({ id: file.slice(0, -4) }));
  const indexed = storage ? entries : (await Promise.all(entries.map(async ({ id }) => {
    const info = await videoInfo(id);
    return info && { id, ...info };
  }))).filter(Boolean);
  indexed.sort((a, b) => b.uploadedAt - a.uploadedAt || a.id.localeCompare(b.id));
  const videos = (await Promise.all(indexed.slice(offset, offset + 20).map(async entry => {
    const details = storage ? await videoInfo(entry.id) : entry;
    return details && { id: entry.id, ...details, expiresAt: details.uploadedAt + retentionMs };
  }))).filter(Boolean);
  return { videos, total: indexed.length, used: reserved, cap };
}

async function serveMedia(req, res, id) {
  const file = new URL(id + '.mp4', folder);
  const info = await videoInfo(id);
  if (!info) return respond(res, 404, { error: 'Video unavailable.' });
  if (Date.now() >= info.uploadedAt + retentionMs) return respond(res, 410, { error: 'Video expired.' });

  const size = info.size;
  let start = 0;
  let end = size - 1;
  const range = req.headers.range;
  const headers = { 'Content-Type': 'video/mp4', 'Accept-Ranges': 'bytes', 'Cache-Control': 'no-store' };
  if (range) {
    const match = /^bytes=(\d*)-(\d*)$/.exec(range);
    if (match?.[1]) {
      start = Number(match[1]);
      if (match[2]) end = Math.min(end, Number(match[2]));
    } else if (match?.[2]) {
      start = Math.max(0, size - Number(match[2]));
    } else {
      start = size;
    }
    if (start > end) {
      res.writeHead(416, { 'Content-Range': 'bytes */' + size }).end();
      return;
    }
    headers['Content-Range'] = 'bytes ' + start + '-' + end + '/' + size;
  }
  headers['Content-Length'] = end - start + 1;
  const stream = req.method === 'HEAD' ? null : storage ? await storage.read(id, start, end) : createReadStream(file, { start, end });
  res.writeHead(range ? 206 : 200, headers);
  if (req.method === 'HEAD') return res.end();
  await pipeline(stream, res);
}

const idPattern = '[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}';
const mediaRoute = new RegExp('^/media/(' + idPattern + ')$');
const watchRoute = new RegExp('^/v/(' + idPattern + ')$');
const server = createServer(async (req, res) => {
  try {
    const path = new URL(req.url, 'http://localhost').pathname;
    res.setHeader('X-Content-Type-Options', 'nosniff');
    if (req.method === 'GET' && path === '/vidlooma-white.png') {
      return res.writeHead(200, { 'Content-Type': 'image/png' }).end(logo);
    }
    const token = creatorToken(req);
    const signedIn = (creatorSessions.get(token) || 0) > Date.now();
    if (req.method === 'GET' && path === '/api/admin/videos') {
      if (!signedIn) return respond(res, 401, { error: 'Sign in as administrator.' });
      const offset = Number(new URL(req.url, 'http://localhost').searchParams.get('offset') || 0);
      if (!Number.isSafeInteger(offset) || offset < 0) return respond(res, 400, { error: 'Invalid page.' });
      return respond(res, 200, await listVideos(offset));
    }
    if (req.method === 'POST' && path === '/api/creator/login') return loginCreator(req, res);
    if (req.method === 'POST' && path === '/api/creator/logout') {
      if (req.headers['x-vidlooma-action'] !== 'logout') return respond(res, 403, { error: 'Invalid request.' });
      creatorSessions.delete(token);
      res.setHeader('Set-Cookie', creatorCookie('', 0));
      return respond(res, 200, { signedIn: false });
    }
    if (req.method === 'POST' && path === '/api/videos') {
      if (uploadKey && !signedIn) return respond(res, 401, { error: 'Sign in to upload a video.' });
      return await upload(req, res);
    }
    const media = mediaRoute.exec(path);
    res.setHeader('Cross-Origin-Resource-Policy', 'same-origin');
    res.setHeader('Referrer-Policy', 'no-referrer');
    res.setHeader('Content-Security-Policy', "frame-ancestors 'none'; base-uri 'none'; form-action 'self'");
    if (media && ['GET', 'HEAD'].includes(req.method)) {
      if (!canPlay(req, media[1])) return respond(res, 403, { error: 'Open the watch link to play this video.' });
      return await serveMedia(req, res, media[1]);
    }
    if (req.method === 'GET' && path.startsWith('/api/watch/')) {
      const match = watchRoute.exec(path.replace('/api/watch/', '/v/'));
      if (!match) return respond(res, 404, { error: 'Video unavailable.' });
      const details = await videoInfo(match[1]);
      if (!details) return respond(res, 404, { error: 'Video unavailable.' });
      if (Date.now() >= details.uploadedAt + retentionMs) return respond(res, 410, { error: 'Video expired.' });
      return respond(res, 200, { title: details.name || 'Shared video', size: details.size, uploadedAt: details.uploadedAt });
    }
    const watch = watchRoute.exec(path);
    if (req.method === 'GET' && (path === '/' || path === '/creator' || watch)) {
      if (watch) {
        const info = await videoInfo(watch[1]);
        if (info && Date.now() >= info.uploadedAt + retentionMs) {
          return res.writeHead(410, { 'Content-Type': 'text/plain; charset=utf-8', 'Cache-Control': 'no-store' }).end('Video expired.');
        }
      }
      if (watch) res.setHeader('Set-Cookie', playbackCookie(watch[1]));
      res.writeHead(200, { 'Content-Type': 'text/html; charset=utf-8', 'Cache-Control': 'no-store' }).end(uploadKey && !watch
        ? page.toString().replace(signedIn ? 'id="creator-logout" hidden' : 'id="creator-login" hidden',
          signedIn ? 'id="creator-logout"' : 'id="creator-login"').replace('id="admin-videos" hidden', signedIn ? 'id="admin-videos"' : 'id="admin-videos" hidden').replace('id="form"', signedIn ? 'id="form"' : 'id="form" hidden')
        : page);
      return;
    }
    respond(res, 404, { error: 'Page unavailable.' });
  } catch (error) {
    if (!res.headersSent && !res.destroyed) respond(res, 500, { error: 'Unable to complete the request.' });
    else if (!res.destroyed) res.destroy(error);
  }
});
const port = Number(process.env.PORT || process.env.VIDLOOMA_PORT || 4173);
server.listen(port, cloud ? (process.env.VIDLOOMA_BIND_HOST || '0.0.0.0') : '127.0.0.1', () => console.log('VidLooma ready at http://127.0.0.1:' + server.address().port));
