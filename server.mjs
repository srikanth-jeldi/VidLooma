import { createServer } from 'node:http';
import { createReadStream, createWriteStream } from 'node:fs';
import { mkdir, readFile, rename, rm, stat } from 'node:fs/promises';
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

let converting = false;
const convert = promisify(execFile);

async function upload(req, res) {
  if (cloud) {
    const supplied = req.headers['x-upload-key'];
    const digest = value => createHmac('sha256', playbackKey).update(value).digest();
    if (typeof supplied !== 'string' || !timingSafeEqual(digest(supplied), digest(uploadKey))) {
      return respond(res, 403, { error: 'Enter the demo upload key.' });
    }
  }
  const length = Number(req.headers['content-length']);
  if (!Number.isSafeInteger(length) || length < 12 || length > maxBytes) {
    return respond(res, 400, { error: 'Choose a video up to 100 MB.' });
  }
  if (converting) return respond(res, 429, { error: 'A video is processing. Try again shortly.' });
  if (reserved + length > cap) return respond(res, 507, { error: 'The local demo storage is full.' });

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
    if (storage) await storage.put(id, output, size);
    else await rename(output, new URL(id + '.mp4', folder));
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

async function serveMedia(req, res, id) {
  const file = new URL(id + '.mp4', folder);
  const info = storage ? await storage.stat(id) : await stat(file).catch(error => {
    if (error.code !== 'ENOENT') throw error;
  });
  if (!info) return respond(res, 404, { error: 'Video unavailable.' });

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
    if (req.method === 'POST' && path === '/api/videos') return await upload(req, res);
    const media = mediaRoute.exec(path);
    res.setHeader('Cross-Origin-Resource-Policy', 'same-origin');
    res.setHeader('Referrer-Policy', 'no-referrer');
    res.setHeader('Content-Security-Policy', "frame-ancestors 'none'; base-uri 'none'; form-action 'self'");
    if (media && ['GET', 'HEAD'].includes(req.method)) {
      if (!canPlay(req, media[1])) return respond(res, 403, { error: 'Open the watch link to play this video.' });
      return await serveMedia(req, res, media[1]);
    }
    const watch = watchRoute.exec(path);
    if (req.method === 'GET' && (path === '/' || watch)) {
      if (watch) res.setHeader('Set-Cookie', playbackCookie(watch[1]));
      res.writeHead(200, { 'Content-Type': 'text/html; charset=utf-8', 'Cache-Control': 'no-store' }).end(cloud ? page.toString().replace('id="upload-key-row" hidden','id="upload-key-row"') : page);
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
