import { createServer } from 'node:http';
import { createReadStream, createWriteStream } from 'node:fs';
import { mkdir, readFile, rename, rm, stat, writeFile } from 'node:fs/promises';
import { execFile } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import { promisify } from 'node:util';
import { pipeline } from 'node:stream/promises';
import { createHash, createHmac, randomBytes, randomUUID, scrypt, timingSafeEqual } from 'node:crypto';
import { policyPages } from './policy-pages.mjs';
import { createD1Client, D1QueryError } from './db/d1.mjs';
import { createPlayBilling } from './db/play-billing.mjs';
import { createViewerApi } from './db/viewer-api.mjs';
import { readSponsor } from './db/sponsor.mjs';
import { androidAppLinks } from './db/android-links.mjs';

const folder = new URL('./.videos/', import.meta.url);
await mkdir(folder, { recursive: true });
const page = await readFile(new URL('./index.html', import.meta.url));
const watchFlow = await readFile(new URL('./watch-flow.js', import.meta.url), 'utf8');
const premiumPage = await readFile(new URL('./premium.html', import.meta.url));
const moderationPage = await readFile(new URL('./moderation.html', import.meta.url));
const logo = await readFile(new URL('./vidlooma-white.png', import.meta.url));
const visualAssets = new Map(await Promise.all([
  ['/studio.css', './studio.css', 'text/css; charset=utf-8'],
  ['/studio-hero.webp', './studio-hero.webp', 'image/webp'],
  ['/viewer.css', './viewer.css', 'text/css; charset=utf-8'],
  ['/vidlooma-spot.mp4', './vidlooma-spot.mp4', 'video/mp4'],
  ['/premium.css', './premium.css', 'text/css; charset=utf-8'],
  ['/premium-hero.webp', './native-player/assets/premium-hero.webp', 'image/webp'],
  ['/viewer-hero.webp', './native-player/assets/mobile-home-hero.webp', 'image/webp'],
].map(async ([path, file, type]) => [path, { type, data: await readFile(new URL(file, import.meta.url)) }])));
const cloud = process.env.VIDLOOMA_CLOUD === '1';
const uploadKey = process.env.VIDLOOMA_UPLOAD_KEY;
const cloudKey = process.env.VIDLOOMA_PLAYBACK_KEY;
if (cloud && (!uploadKey || uploadKey.length < 32 || !cloudKey || cloudKey.length < 32)) {
  throw new Error('Set distinct upload and playback secrets (at least 32 characters each).');
}
if (cloud && uploadKey === cloudKey) throw new Error('Upload and playback secrets must differ.');
const playbackKey = cloud ? cloudKey : randomBytes(32);
const storage = cloud ? await (await import('./cloud-storage.mjs')).connectStorage(process.env) : null;
const creatorDb = createD1Client(process.env);
const creatorSiteModule = creatorDb ? await import('./creator-site.mjs') : null;
const moderationEnabled = Boolean(creatorSiteModule) && process.env.VIDLOOMA_MODERATION_ENABLED === '1';
const qualityEnabled = Boolean(creatorSiteModule) && process.env.VIDLOOMA_VIDEO_QUALITIES === '1';
const premiumEntitlements = process.env.VIDLOOMA_PREMIUM_ENTITLEMENTS === '1';
const billing = createPlayBilling(creatorDb);
const viewerAccounts = process.env.VIDLOOMA_VIEWER_ACCOUNTS === '1' || Boolean(billing);
if (viewerAccounts && !creatorDb) throw new Error('Configure D1 before enabling viewer accounts.');
const sponsor = readSponsor();
const viewerApi = viewerAccounts ? createViewerApi(creatorDb, {
  secure: cloud, billing, registrationOpen: process.env.VIDLOOMA_VIEWER_REGISTRATION !== '0',
}) : null;
const webPreviews = !cloud || process.env.VIDLOOMA_WEB_PREVIEWS === '1';
const creatorSite = creatorSiteModule?.createCreatorSite(creatorDb, {
  secure: cloud, inviteCode: process.env.VIDLOOMA_CREATOR_INVITE,
  registrationOpen: process.env.VIDLOOMA_CREATOR_REGISTRATION !== '0',
  premiumEntitlements, viewerApi, sponsor,
  moderationEnabled, qualityEnabled, reportKey: cloudKey || playbackKey,
});
const publicPolicies = policyPages({
  privacyEmail: process.env.VIDLOOMA_PRIVACY_EMAIL,
  studioAvailable: Boolean(creatorSite), moderationEnabled, viewerAccounts,
});
const playbackSeconds = 3600;
const directPlayback = Boolean(storage) && process.env.VIDLOOMA_DIRECT_PLAYBACK === '1';
const androidPlayReady = process.env.VIDLOOMA_ANDROID_PLAY_READY === '1';
const androidAssetLinks = androidAppLinks(process.env.VIDLOOMA_ANDROID_APP_SIGNING_SHA256);

function playbackSignature(id, expires) {
  return createHmac('sha256', playbackKey).update(id + ':' + expires).digest('hex');
}

function playbackCookie(id) {
  const expires = Math.floor(Date.now() / 1000) + playbackSeconds;
  return 'vidlooma_playback=' + expires + '.' + playbackSignature(id, expires)
    + '; Max-Age=' + playbackSeconds + '; Path=/media/' + id + '; HttpOnly; SameSite=Strict' + (cloud ? '; Secure' : '');
}

function playbackExpiry(req, id) {
  const cookie = (req.headers.cookie || '').split(';').map(value => value.trim())
    .find(value => value.startsWith('vidlooma_playback='));
  const match = /^vidlooma_playback=(\d{1,12})\.([a-f0-9]{64})$/.exec(cookie || '');
  if (!match) return 0;
  const expires = Number(match[1]);
  if (expires <= Math.floor(Date.now() / 1000)) return 0;
  const valid = timingSafeEqual(Buffer.from(match[2], 'hex'), Buffer.from(playbackSignature(id, expires), 'hex'));
  return valid ? expires : 0;
}

function canPlay(req, id) {
  return playbackExpiry(req, id) > 0;
}

const maxBytes = 100 * 1024 * 1024;
const plan = process.env.VIDLOOMA_CREATOR_PLAN || 'free';
const planRetention = { free: 60, premium90: 90, premium120: 120 };
if (!Object.hasOwn(planRetention, plan)) throw new Error('Invalid VidLooma creator plan.');
const retentionDays = planRetention[plan];
const storageGiB = Number(process.env.VIDLOOMA_STORAGE_GIB || '5');
if (![5, 10, 15, 20].includes(storageGiB)) throw new Error('Invalid VidLooma creator storage quota.');
const cap = storageGiB * 1024 ** 3;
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

const readinessIntervalMs = 30_000;
let readinessCheck;
let readyUntil = 0;
let ready = false;
const lastD1FailureByKind = new Map();

function logD1Failure(area, error) {
  const now = Date.now();
  const key = `${area}:${error.kind}`;
  if ((lastD1FailureByKind.get(key) ?? 0) > now - readinessIntervalMs) return;
  lastD1FailureByKind.set(key, now);
  console.error('VidLooma D1 request failed', { area, kind: error.kind, status: error.status });
}

async function checkReadiness() {
  if (!creatorDb) return !cloud;
  if (Date.now() < readyUntil) return ready;
  if (!readinessCheck) {
    // The query checks that the enabled features have their migrations without reading any account or video data.
    const checks = [
      'EXISTS(SELECT folder_id, playback_permission_at_ms FROM media_items WHERE 0)',
      'EXISTS(SELECT display_name FROM channels WHERE 0)',
      'EXISTS(SELECT creator_id FROM creator_credentials WHERE 0)',
      'EXISTS(SELECT creator_id FROM creator_sessions WHERE 0)',
    ];
    if (moderationEnabled) checks.push(
      'EXISTS(SELECT moderation_hidden_at_ms FROM media_items WHERE 0)',
      'EXISTS(SELECT moderation_hidden_at_ms FROM channels WHERE 0)',
      'EXISTS(SELECT id FROM moderation_reports WHERE 0)',
    );
    if (qualityEnabled) checks.push('EXISTS(SELECT quality_sources FROM media_items WHERE 0)');
    if (premiumEntitlements) checks.push('EXISTS(SELECT access_until_ms, revoked_at_ms FROM viewer_premium_entitlements WHERE 0)');
    if (viewerAccounts) checks.push(
      'EXISTS(SELECT id, email, display_name, password_verifier FROM viewers WHERE 0)',
      'EXISTS(SELECT viewer_id, token_digest, expires_at_ms FROM viewer_sessions WHERE 0)',
    );
    if (billing) checks.push('EXISTS(SELECT token_hash, viewer_id, sealed_token, base_plan_id, play_state, ' +
      'expires_at_ms, verified_at_ms, next_check_ms, linked_hash, revision FROM play_subscriptions WHERE 0)');
    readinessCheck = creatorDb.query('SELECT ' + checks.join(', ')).then(() => true, error => {
      if (!(error instanceof D1QueryError)) throw error;
      logD1Failure('readiness', error);
      return false;
    }).then(result => {
      ready = result;
      readyUntil = Date.now() + readinessIntervalMs;
      return result;
    }).finally(() => { readinessCheck = null; });
  }
  return readinessCheck;
}

const creatorSessions = new Map();
const creatorSessionSeconds = 8 * 60 * 60;
let failedLogins = 0;
let loginWindowEnds = 0;

function creatorToken(req) {
  return /(?:^|;\s*)vidlooma_creator=([a-f0-9]{64})(?:;|$)/.exec(req.headers.cookie || '')?.[1];
}

function creatorCookie(token, maxAge) {
  return 'vidlooma_creator=' + token + '; Path=/; HttpOnly; SameSite=Lax; Max-Age=' + maxAge
    + (cloud ? '; Secure' : '');
}

const googleClientId = process.env.GOOGLE_CLIENT_ID;
const googleClientSecret = process.env.GOOGLE_CLIENT_SECRET;
const creatorEmail = process.env.VIDLOOMA_CREATOR_EMAIL?.trim().toLowerCase();
const googleEnabled = Boolean(googleClientId && googleClientSecret && creatorEmail);
const googleCallback = '/api/creator/google/callback';
const googleStates = new Map();
const googleStateSeconds = 300;
const googleError = '/creator?signin=failed';

function redirect(res, location) {
  res.writeHead(303, { Location: location, 'Cache-Control': 'no-store', 'Referrer-Policy': 'no-referrer' }).end();
}

function googleStateCookie(state, age) {
  return 'vidlooma_google_state=' + state + '; Path=' + googleCallback
    + '; HttpOnly; SameSite=Lax; Max-Age=' + age + (cloud ? '; Secure' : '');
}

function startGoogle(res) {
  const now = Date.now();
  for (const [state, flow] of googleStates) {
    if (flow.expires <= now) googleStates.delete(state);
  }
  if (googleStates.size >= 256) return respond(res, 429, { error: 'Try signing in again shortly.' });
  const state = randomBytes(32).toString('hex');
  const verifier = randomBytes(32).toString('base64url');
  const origin = cloud ? 'https://vidlooma.onrender.com' : 'http://127.0.0.1:' + server.address().port;
  const redirectUri = origin + googleCallback;
  googleStates.set(state, { verifier, redirectUri, expires: now + googleStateSeconds * 1000 });
  const url = new URL('https://accounts.google.com/o/oauth2/v2/auth');
  url.search = new URLSearchParams({
    client_id: googleClientId, redirect_uri: redirectUri, response_type: 'code',
    scope: 'openid email', state, prompt: 'select_account',
    code_challenge: createHash('sha256').update(verifier).digest('base64url'),
    code_challenge_method: 'S256',
  }).toString();
  res.setHeader('Set-Cookie', googleStateCookie(state, googleStateSeconds));
  redirect(res, url.href);
}

async function finishGoogle(req, res, params) {
  const state = params.get('state');
  const code = params.get('code');
  const cookie = /(?:^|;\s*)vidlooma_google_state=([a-f0-9]{64})(?:;|$)/.exec(req.headers.cookie || '')?.[1];
  const flow = googleStates.get(state);
  if (!flow || cookie !== state) return redirect(res, googleError);
  googleStates.delete(state);
  res.setHeader('Set-Cookie', googleStateCookie('', 0));
  if (flow.expires <= Date.now() || !code) return redirect(res, googleError);
  try {
    const token = await fetch('https://oauth2.googleapis.com/token', {
      method: 'POST', redirect: 'error', signal: AbortSignal.timeout(8000),
      body: new URLSearchParams({
        client_id: googleClientId, client_secret: googleClientSecret, code,
        code_verifier: flow.verifier, redirect_uri: flow.redirectUri, grant_type: 'authorization_code',
      }),
    });
    if (!token.ok) return redirect(res, googleError);
    const { access_token: accessToken } = await token.json();
    if (typeof accessToken !== 'string' || !accessToken) return redirect(res, googleError);
    const profile = await fetch('https://openidconnect.googleapis.com/v1/userinfo', {
      redirect: 'error', signal: AbortSignal.timeout(8000),
      headers: { Authorization: 'Bearer ' + accessToken },
    });
    if (!profile.ok) return redirect(res, googleError);
    const account = await profile.json();
    if (account.email_verified !== true || account.email?.toLowerCase() !== creatorEmail) {
      return redirect(res, '/creator?signin=denied');
    }
    res.setHeader('Set-Cookie', [googleStateCookie('', 0), startCreatorSession(req)]);
    redirect(res, '/creator');
  } catch {
    redirect(res, googleError);
  }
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
  res.setHeader('Set-Cookie', startCreatorSession(req));
  respond(res, 200, { signedIn: true });
}

function startCreatorSession(req) {
  const now = Date.now();
  for (const [token, expires] of creatorSessions) {
    if (expires <= now) creatorSessions.delete(token);
  }
  creatorSessions.delete(creatorToken(req));
  if (creatorSessions.size >= 32) creatorSessions.delete(creatorSessions.keys().next().value);
  const token = randomBytes(32).toString('hex');
  creatorSessions.set(token, now + creatorSessionSeconds * 1000);
  return creatorCookie(token, creatorSessionSeconds);
}

let converting = false;
const convert = promisify(execFile);
const derivePassword = promisify(scrypt);
let activeUnlocks = 0;

async function passwordDigest(password, salt) {
  return (await derivePassword(password, salt, 32)).toString('hex');
}

async function unlockVideo(req, res, id) {
  const encoded = req.headers['x-video-password'];
  if (typeof encoded !== 'string' || encoded.length > 768) {
    return respond(res, 400, { error: 'Enter a valid link password.' });
  }
  let password;
  try { password = decodeURIComponent(encoded); } catch {
    return respond(res, 400, { error: 'Enter a valid link password.' });
  }
  if (activeUnlocks >= 4) return respond(res, 429, { error: 'Try again shortly.' });
  activeUnlocks++;
  try {
    const video = await videoInfo(id);
    if (!video) return respond(res, 404, { error: 'Video unavailable.' });
    if (Date.now() >= expirationTime(video)) return respond(res, 410, { error: 'Video expired.' });
    const [salt, expected] = (video.passwordVerifier || '').split(':');
    if (!/^[a-f0-9]{64}$/.test(expected || '') ||
        !timingSafeEqual(Buffer.from(await passwordDigest(password, salt), 'hex'), Buffer.from(expected, 'hex'))) {
      return respond(res, 403, { error: 'Incorrect link password.' });
    }
    res.setHeader('Set-Cookie', playbackCookie(id));
    return respond(res, 200, { unlocked: true });
  } finally {
    activeUnlocks--;
  }
}

async function upload(req, res) {
  const length = Number(req.headers['content-length']);
  if (!Number.isSafeInteger(length) || length < 12 || length > maxBytes) {
    return respond(res, 400, { error: 'Choose a video up to 100 MB.' });
  }
  if (converting) return respond(res, 429, { error: 'A video is processing. Try again shortly.' });
  if (reserved + length > cap) return respond(res, 507, { error: 'Your creator storage is full.' });

  const suppliedName = req.headers['x-video-name'];
  let name = 'Untitled video';
  if (typeof suppliedName === 'string' && suppliedName.length <= 2048) {
    try {
      name = Array.from(decodeURIComponent(suppliedName).trim()).slice(0, 120).join('') || name;
    } catch {
      return respond(res, 400, { error: 'Invalid video name.' });
    }
  }
  let password = '';
  const protectedHeader = req.headers['x-video-password'];
  if (protectedHeader !== undefined) {
    try { password = decodeURIComponent(protectedHeader); } catch {
      return respond(res, 400, { error: 'Invalid link password.' });
    }
    if (password.length < 8 || password.length > 64) {
      return respond(res, 400, { error: 'Use 8 to 64 characters for the link password.' });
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
        // Keep the worker bounded on small instances. Avoid inflating a phone clip to 1080p.
        '-nostdin', '-hide_banner', '-loglevel', 'error', '-xerror', '-threads', '2', '-filter_threads', '1',
        '-protocol_whitelist', 'file', '-format_whitelist',
        'mov,mp4,m4a,3gp,3g2,mj2,matroska,webm,avi,asf,mpegts,mpeg,flv,ogg',
        '-i', fileURLToPath(source),
        '-map', '0:V:0', '-map', '0:a:0?', '-map_metadata', '-1', '-map_chapters', '-1',
        '-vf', "scale='min(iw,1920)':'min(ih,1080)':force_original_aspect_ratio=decrease:force_divisible_by=2",
        '-c:v', 'libx264', '-threads:v', '2', '-preset', 'veryfast', '-pix_fmt', 'yuv420p', '-c:a', 'aac',
        '-movflags', '+faststart', '-fs', String(maxBytes), '-f', 'mp4', fileURLToPath(output),
      ], { timeout: 300000, windowsHide: true });
    } catch (error) {
      if (error.code === 'ENOENT') return respond(res, 503, { error: 'Video conversion requires FFmpeg.' });
      return respond(res, 422, { error: 'This video could not be converted. Check its format and try again.' });
    }
    const { size } = await stat(output);
    if (size >= maxBytes || reserved + size > cap) {
      return respond(res, 507, { error: 'The converted video exceeds the upload or storage limit.' });
    }
    const salt = password ? randomBytes(16).toString('hex') : '';
    const passwordVerifier = password ? salt + ':' + await passwordDigest(password, salt) : undefined;
    if (storage) await storage.put(id, output, size, name, retentionDays, passwordVerifier);
    else {
      const metadata = new URL(id + '.json', folder);
      await writeFile(metadata, JSON.stringify({ name, retentionDays, passwordVerifier }), { flag: 'wx' });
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

const dayMs = 24 * 60 * 60 * 1000;

function expirationTime(video) {
  const days = [60, 90, 120].includes(video.retentionDays) ? video.retentionDays : 60;
  return video.uploadedAt + days * dayMs;
}

async function videoInfo(id) {
  if (storage) return storage.stat(id);
  try {
    const file = await stat(new URL(id + '.mp4', folder));
    const metadata = await readFile(new URL(id + '.json', folder), 'utf8').catch(error => {
      if (error.code !== 'ENOENT') throw error;
      return '{}';
    });
    return { ...JSON.parse(metadata), size: file.size, uploadedAt: file.mtimeMs };
  } catch (error) {
    if (error.code !== 'ENOENT') throw error;
  }
}

async function videoEntries() {
  const entries = storage ? await storage.list() : (await readdir(folder))
    .filter(file => /^[0-9a-f-]{36}\.mp4$/.test(file)).map(file => ({ id: file.slice(0, -4) }));
  return storage ? entries : (await Promise.all(entries.map(async ({ id }) => {
    const info = await videoInfo(id);
    return info && { id, ...info };
  }))).filter(Boolean);
}

const viewUpdates = new Map();
const deletingVideos = new Set();

async function getViews(id) {
  if (storage) return storage.views(id);
  try {
    return Number(await readFile(new URL(id + '.views', folder), 'utf8'));
  } catch (error) {
    if (error.code !== 'ENOENT') throw error;
    return 0;
  }
}

async function countView(id) {
  if (deletingVideos.has(id)) return 'missing';
  const previous = viewUpdates.get(id) || Promise.resolve();
  const update = previous.catch(() => {}).then(async () => {
    // Register the whole read/write operation before deletion can start.
    const info = await videoInfo(id);
    if (!info) return 'missing';
    if (Date.now() >= expirationTime(info)) return 'expired';
    if (storage) return storage.countView(id);
    const views = (await getViews(id)) + 1;
    const staging = new URL(id + '.views.part', folder);
    await writeFile(staging, String(views));
    await rename(staging, new URL(id + '.views', folder));
    return views;
  });
  viewUpdates.set(id, update);
  try {
    return await update;
  } finally {
    if (viewUpdates.get(id) === update) viewUpdates.delete(id);
  }
}

async function listVideos(offset) {
  const indexed = await videoEntries();
  indexed.sort((a, b) => b.uploadedAt - a.uploadedAt || a.id.localeCompare(b.id));
  const videos = (await Promise.all(indexed.slice(offset, offset + 20).map(async entry => {
    const details = storage ? await videoInfo(entry.id) : entry;
    if (!details) return null;
    const { name, size, uploadedAt, passwordVerifier } = details;
    return { id: entry.id, name, size, uploadedAt, passwordProtected: Boolean(passwordVerifier),
      expiresAt: expirationTime(details), views: await getViews(entry.id) };
  }))).filter(Boolean);
  return { videos, total: indexed.length, used: reserved, cap, plan, retentionDays };
}

async function serveMedia(req, res, id, accessExpiresAt) {
  const file = new URL(id + '.mp4', folder);
  const info = await videoInfo(id);
  if (!info) return respond(res, 404, { error: 'Video unavailable.' });
  if (Date.now() >= expirationTime(info)) return respond(res, 410, { error: 'Video expired.' });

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
  if (directPlayback && req.method === 'GET') {
    const mediaExpiresAt = Math.floor(expirationTime(info) / 1000);
    const expiresIn = Math.min(accessExpiresAt, mediaExpiresAt) - Math.ceil(Date.now() / 1000);
    if (expiresIn < 1) return respond(res, 403, { error: 'Reopen the watch link to continue playing.' });
    const location = await storage.playbackUrl(id, expiresIn);
    return res.writeHead(307, { Location: location, 'Cache-Control': 'private, no-store' }).end();
  }
  headers['Content-Length'] = end - start + 1;
  const stream = req.method === 'HEAD' ? null : storage ? await storage.read(id, start, end) : createReadStream(file, { start, end });
  res.writeHead(range ? 206 : 200, headers);
  if (req.method === 'HEAD') return res.end();
  await pipeline(stream, res);
}

const idPattern = '[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}';

async function deleteVideo(id, cutoff = Infinity) {
  if (deletingVideos.has(id)) return 'busy';
  deletingVideos.add(id);
  try {
    const video = await videoInfo(id);
    if (!video) return 'missing';
    if (expirationTime(video) > cutoff) return 'retained';
    // A late view write must not recreate the counter after we remove it.
    await viewUpdates.get(id)?.catch(() => {});
    if (storage) {
      await storage.remove(id);
    } else {
      await rm(new URL(id + '.mp4', folder));
      for (const suffix of ['.json', '.views', '.views.part']) {
        await rm(new URL(id + suffix, folder), { force: true }).catch(error => {
          console.error('Unable to remove deleted video metadata:', suffix, error.code);
        });
      }
    }
    reserved -= video.size;
    return 'deleted';
  } finally {
    deletingVideos.delete(id);
  }
}

async function cleanExpiredVideos() {
  try {
    const cutoff = Date.now();
    for (const video of await videoEntries()) {
      if (video.uploadedAt + 60 * dayMs > cutoff) continue;
      try {
        await deleteVideo(video.id, cutoff);
      } catch {
        console.error('Could not remove expired video:', video.id);
      }
    }
  } catch {
    console.error('Could not list expired videos.');
  } finally {
    setTimeout(cleanExpiredVideos, 60 * 60 * 1000).unref();
  }
}
const adminVideoRoute = new RegExp('^/api/admin/videos/(' + idPattern + ')$');
const viewRoute = new RegExp('^/media/(' + idPattern + ')/views$');
const unlockRoute = new RegExp('^/media/(' + idPattern + ')/unlock$');
const detailsRoute = new RegExp('^/media/(' + idPattern + ')/info$');
const mediaRoute = new RegExp('^/media/(' + idPattern + ')$');
const watchRoute = new RegExp('^/v/(' + idPattern + ')$');
const server = createServer(async (req, res) => {
  let path;
  try {
    const url = new URL(req.url, 'http://localhost');
    path = url.pathname;
    const { searchParams } = url;
    res.setHeader('X-Content-Type-Options', 'nosniff');
    if ((req.method === 'GET' || req.method === 'HEAD') && path === '/app-ads.txt') {
      res.writeHead(200, { 'Content-Type': 'text/plain; charset=utf-8', 'Cache-Control': 'public, max-age=3600' });
      return res.end('google.com, pub-9061518700917881, DIRECT, f08c47fec0942fa0\n');
    }
    if (req.method === 'GET' && path === '/readyz') {
      const available = await checkReadiness();
      if (!available) res.setHeader('Retry-After', String(readinessIntervalMs / 1000));
      return respond(res, available ? 200 : 503, { ready: available });
    }
    if (req.method === 'GET' && publicPolicies.has(path)) {
      return res.writeHead(200, {
        'Content-Type': 'text/html; charset=utf-8',
        'Cache-Control': 'no-store',
        'Referrer-Policy': 'no-referrer',
        'Content-Security-Policy': "default-src 'none'; img-src 'self'; style-src 'unsafe-inline'; frame-ancestors 'none'; base-uri 'none'; form-action 'none'",
      }).end(publicPolicies.get(path));
    }
    if (req.method === 'GET' && path === '/vidlooma-white.png') {
      return res.writeHead(200, { 'Content-Type': 'image/png' }).end(logo);
    }
    if (req.method === 'GET' && path === '/.well-known/assetlinks.json' && androidAssetLinks) {
      res.writeHead(200, { 'Content-Type': 'application/json', 'Cache-Control': 'public, max-age=300' });
      return res.end(JSON.stringify(androidAssetLinks));
    }
    const visual = visualAssets.get(path);
    if (visual?.type === 'video/mp4' && ['GET', 'HEAD'].includes(req.method)) {
      const data = visual.data;
      const range = req.headers.range?.match(/^bytes=(\d+)-(\d*)$/);
      const start = range ? Number(range[1]) : 0;
      const end = range?.[2] ? Math.min(Number(range[2]), data.length - 1) : data.length - 1;
      if (start > end) return res.writeHead(416, { 'Content-Range': 'bytes */' + data.length }).end();
      return res.writeHead(range ? 206 : 200, {
        'Content-Type': visual.type, 'Cache-Control': 'public, max-age=86400',
        'Content-Length': end - start + 1, 'Accept-Ranges': 'bytes',
        ...(range && { 'Content-Range': 'bytes ' + start + '-' + end + '/' + data.length }),
      }).end(req.method === 'HEAD' ? undefined : data.subarray(start, end + 1));
    }
    if (req.method === 'GET' && visual) {
      return res.writeHead(200, { 'Content-Type': visual.type, 'Cache-Control': 'public, max-age=3600' }).end(visual.data);
    }
    if (path.startsWith('/api/viewer/')) {
      if (!viewerApi) return respond(res, 503, { error: 'Viewer accounts are currently unavailable.' });
      return await viewerApi.route(req, res, path);
    }
    if (req.method === 'GET' && path === '/premium') {
      const showPlans = webPreviews && searchParams.get('preview') === '1';
      const html = premiumPage.toString();
      return res.writeHead(200, {
        'Content-Type': 'text/html; charset=utf-8',
        'Cache-Control': 'no-store',
        'Referrer-Policy': 'no-referrer',
        'Content-Security-Policy': "default-src 'self'; script-src 'unsafe-inline'; frame-ancestors 'none'; base-uri 'none'; form-action 'none'",
      }).end(showPlans ? html.replace('id="premium-preview" hidden', 'id="premium-preview"')
        .replace('id="premium-status"', 'id="premium-status" hidden') : viewerAccounts
        ? html.replace('id="premium-status"', 'id="premium-status" hidden')
          .replace('id="viewer-account" hidden', 'id="viewer-account"')
          .replace('id="premium-preview" hidden', 'id="premium-preview"') : html);
    }
    if (creatorSite && (path.startsWith('/api/studio/') || path.startsWith('/api/share/'))) {
      res.setHeader('Referrer-Policy', 'no-referrer');
      return await creatorSite(req, res, path, searchParams);
    }
    const token = creatorToken(req);
    const signedIn = (creatorSessions.get(token) || 0) > Date.now();
    if (moderationEnabled && path.startsWith('/api/admin/moderation/')) {
      if (!signedIn) return respond(res, 401, { error: 'Sign in as administrator.' });
      res.setHeader('Referrer-Policy', 'no-referrer');
      return await creatorSite(req, res, path, searchParams, { isModerator: true });
    }
    if (moderationEnabled && req.method === 'GET' && path === '/moderation') {
      if (!signedIn) return redirect(res, '/creator');
      return res.writeHead(200, {
        'Content-Type': 'text/html; charset=utf-8',
        'Cache-Control': 'no-store',
        'Referrer-Policy': 'no-referrer',
        'Content-Security-Policy': "default-src 'none'; connect-src 'self'; style-src 'unsafe-inline'; script-src 'unsafe-inline'; frame-ancestors 'none'; base-uri 'none'; form-action 'none'",
      }).end(moderationPage);
    }
    if (req.method === 'GET' && path === '/api/admin/videos') {
      if (!signedIn) return respond(res, 401, { error: 'Sign in as administrator.' });
      const offset = Number(new URL(req.url, 'http://localhost').searchParams.get('offset') || 0);
      if (!Number.isSafeInteger(offset) || offset < 0) return respond(res, 400, { error: 'Invalid page.' });
      return respond(res, 200, await listVideos(offset));
    }
    const adminVideo = adminVideoRoute.exec(path);
    if (req.method === 'DELETE' && adminVideo) {
      if (!signedIn) return respond(res, 401, { error: 'Sign in as administrator.' });
      if (req.headers['x-vidlooma-action'] !== 'delete-video') {
        return respond(res, 403, { error: 'Invalid request.' });
      }
      const id = adminVideo[1];
      const result = await deleteVideo(id);
      if (result === 'busy') return respond(res, 409, { error: 'Deletion is already in progress.' });
      if (result === 'missing') return respond(res, 404, { error: 'Video unavailable.' });
      return respond(res, 200, { deleted: true });
    }
    if (googleEnabled && req.method === 'GET' && path === '/api/creator/google') return startGoogle(res);
    if (googleEnabled && req.method === 'GET' && path === googleCallback) return await finishGoogle(req, res, searchParams);
    if (!googleEnabled && req.method === 'POST' && path === '/api/creator/login') return loginCreator(req, res);
    if (req.method === 'POST' && path === '/api/creator/logout') {
      if (req.headers['x-vidlooma-action'] !== 'logout') return respond(res, 403, { error: 'Invalid request.' });
      creatorSessions.delete(token);
      res.setHeader('Set-Cookie', creatorCookie('', 0));
      return respond(res, 200, { signedIn: false });
    }
    if (req.method === 'POST' && path === '/api/videos') {
      if ((uploadKey || googleEnabled) && !signedIn) return respond(res, 401, { error: 'Sign in to upload a video.' });
      return await upload(req, res);
    }
    const unlock = unlockRoute.exec(path);
    if (req.method === 'POST' && unlock) return await unlockVideo(req, res, unlock[1]);
    const view = viewRoute.exec(path);
    if (req.method === 'POST' && view) {
      const id = view[1];
      if (req.headers['x-vidlooma-action'] !== 'playback-start' || !canPlay(req, id)) {
        return respond(res, 403, { error: 'Open the watch link to play this video.' });
      }
      const views = await countView(id);
      if (views === 'missing') return respond(res, 404, { error: 'Video unavailable.' });
      if (views === 'expired') return respond(res, 410, { error: 'Video expired.' });
      return respond(res, 200, { views });
    }
    const media = mediaRoute.exec(path);
    res.setHeader('Cross-Origin-Resource-Policy', 'same-origin');
    res.setHeader('Referrer-Policy', 'no-referrer');
    res.setHeader('Content-Security-Policy', "frame-ancestors 'none'; base-uri 'none'; form-action 'self'");
    if (media && ['GET', 'HEAD'].includes(req.method)) {
      const accessExpiresAt = playbackExpiry(req, media[1]);
      if (!accessExpiresAt) return respond(res, 403, { error: 'Open the watch link to play this video.' });
      return await serveMedia(req, res, media[1], accessExpiresAt);
    }
    const detailsMatch = detailsRoute.exec(path);
    if (req.method === 'GET' && (detailsMatch || path.startsWith('/api/watch/'))) {
      const match = detailsMatch || watchRoute.exec(path.replace('/api/watch/', '/v/'));
      if (!match) return respond(res, 404, { error: 'Video unavailable.' });
      const details = await videoInfo(match[1]);
      if (!details) return respond(res, 404, { error: 'Video unavailable.' });
      if (Date.now() >= expirationTime(details)) return respond(res, 410, { error: 'Video expired.' });
      if (details.passwordVerifier && !canPlay(req, match[1])) {
        return respond(res, 403, { passwordRequired: true });
      }
      return respond(res, 200, { title: details.name || 'Shared video', size: details.size, uploadedAt: details.uploadedAt, views: await getViews(match[1]) });
    }
    const watch = watchRoute.exec(path);
    const sharedWatch = creatorSiteModule?.sharedWatchRoute.test(path);
    const studio = creatorSite && (path === '/studio' || path === '/studio/register');
    if (req.method === 'GET' && (path === '/' || path === '/creator' || watch || sharedWatch || studio)) {
      if (watch) {
        const info = await videoInfo(watch[1]);
        if (info && Date.now() >= expirationTime(info)) {
          return res.writeHead(410, { 'Content-Type': 'text/plain; charset=utf-8', 'Cache-Control': 'no-store' }).end('Video expired.');
        }
        if (info && !info.passwordVerifier) res.setHeader('Set-Cookie', playbackCookie(watch[1]));
      }
      let html = page.toString();
      if (studio) {
        const title = path === '/studio/register' ? 'Create a creator account' : 'Creator Studio';
        html = html.replace('<title>VidLooma</title>', '<title>' + title + ' · VidLooma</title>')
          .replace('<!-- studio-style -->', '<link rel="stylesheet" href="/studio.css">')
          .replace('data-studio-src=', 'src=')
          .replace('class="creator-entry" href="/creator">Creator sign-in', 'class="creator-entry" href="/">Viewer home');
        if (qualityEnabled) html = html.replace('id="studio-quality-sources" hidden', 'id="studio-quality-sources"');
        if (viewerAccounts) html = html.replaceAll('class="studio-viewer-plans" hidden', 'class="studio-viewer-plans"');
      } else if (creatorSite) {
        html = html.replace('class="creator-entry" href="/creator"', 'class="creator-entry" href="/studio"');
      }
      if (path === '/' || watch || sharedWatch) {
        const art = path === '/' ? 'data-viewer-home-src=' : 'data-viewer-watch-src=';
        html = html.replace('<!-- viewer-style -->', '<link rel="stylesheet" href="/viewer.css?v=9">')
          .replace(art, 'src=');
        if (watch || sharedWatch) {
          res.setHeader('Content-Security-Policy', "frame-src 'none'; frame-ancestors 'none'; base-uri 'none'; form-action 'self'");
          html = html.replace('/* watch-flow */', () => watchFlow);
        }
      }
      // Preview surfaces are opt-in so users never mistake a demo plan or timer for a live offer.
      const userAgent = req.headers['user-agent'] || '';
      if (webPreviews && (searchParams.get('preview-ads') === '1' ||
          (userAgent.includes(' VidLoomaAndroid/1') && userAgent.includes(' VidLoomaAdPreview/1')))) {
        html = html.replace('<html lang="en">', '<html lang="en" data-preview-ads>')
          .replace('id="home-premium" href="/premium" hidden', 'id="home-premium" href="/premium?preview=1"')
          .replace('id="watch-premium" href="/premium" hidden', 'id="watch-premium" href="/premium?preview=1"');
      } else if (viewerAccounts && (path === '/' || watch || sharedWatch)) {
        html = html.replaceAll('href="/premium" hidden', 'href="/premium"')
          .replaceAll('<strong>Go Premium</strong><small>Explore ad-free viewing</small>',
            '<strong>VidLooma Premium</strong><small>Compare plans or sign in</small>');
      }
      if (androidPlayReady && (watch || sharedWatch)) {
        html = html.replace('id="watch-android"', 'id="watch-android" data-play-ready');
      }
      if (moderationEnabled) {
        if (sharedWatch) html = html.replace('id="watch-safety"', 'id="watch-safety" data-enabled');
        if (path === '/creator' && signedIn) html = html.replace('<!-- moderation-link -->', '<a class="action" href="/moderation">Open moderation queue</a>');
      }
      res.writeHead(200, { 'Content-Type': 'text/html; charset=utf-8', 'Cache-Control': 'no-store' }).end((uploadKey || googleEnabled) && path === '/creator'
        ? html.replace(
          signedIn ? 'id="creator-logout" hidden' : googleEnabled ? 'id="creator-google" hidden' : 'id="creator-login" hidden',
          signedIn ? 'id="creator-logout"' : googleEnabled ? 'id="creator-google"' : 'id="creator-login"').replace('id="admin-videos" hidden', signedIn ? 'id="admin-videos"' : 'id="admin-videos" hidden').replace('id="form"', signedIn ? 'id="form"' : 'id="form" hidden')
        : html);
      return;
    }
    respond(res, 404, { error: 'Page unavailable.' });
  } catch (error) {
    if (error instanceof D1QueryError) {
      const area = path?.startsWith('/api/share/') ? 'share' : path?.startsWith('/api/admin/') ? 'moderation'
        : path?.startsWith('/api/viewer/') ? 'viewer' : 'studio';
      logD1Failure(area, error);
      if (!res.headersSent && !res.destroyed) {
        res.setHeader('Retry-After', '30');
        return respond(res, 503, { error: 'VidLooma is temporarily unavailable. Please try again.' });
      }
    }
    if (!res.headersSent && !res.destroyed) respond(res, 500, { error: 'Unable to complete the request.' });
    else if (!res.destroyed) res.destroy(error);
  }
});
const port = Number(process.env.PORT || process.env.VIDLOOMA_PORT || 4173);
if (process.env.VIDLOOMA_AUTO_CLEANUP === '1') void cleanExpiredVideos();
async function refreshPlaySubscriptions() {
  try {
    const { failed } = await billing.reconcile();
    if (failed) console.warn('VidLooma Play subscriptions awaiting retry', { failed });
  } catch (error) {
    if (error instanceof D1QueryError) logD1Failure('play', error);
    else console.error('VidLooma Play subscription refresh unavailable.');
  } finally {
    setTimeout(refreshPlaySubscriptions, 60_000).unref();
  }
}
if (billing) void refreshPlaySubscriptions();
server.listen(port, cloud ? (process.env.VIDLOOMA_BIND_HOST || '0.0.0.0') : '127.0.0.1', () => console.log('VidLooma ready at http://127.0.0.1:' + server.address().port));
