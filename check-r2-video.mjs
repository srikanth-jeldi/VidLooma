// Default runs a loopback server with the configured private R2 bucket.
// --local uses a disposable local store. --hosted checks the deployed Render
// service with VIDLOOMA_UPLOAD_KEY only, never sending R2 keys to the service.
import assert from 'node:assert/strict';
import { execFileSync, spawn } from 'node:child_process';
import { randomBytes } from 'node:crypto';
import { once } from 'node:events';
import { copyFile, mkdir, mkdtemp, rm } from 'node:fs/promises';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const mode = process.argv[2] ?? '--r2';
if (process.argv.length > 3 || !['--local', '--r2', '--hosted'].includes(mode)) {
  throw new Error('Usage: node check-r2-video.mjs [--local|--r2|--hosted]');
}
const key = () => randomBytes(32).toString('hex');
const uploadKey = mode === '--hosted' ? process.env.VIDLOOMA_UPLOAD_KEY : key();
if (!uploadKey || uploadKey.length < 32) throw new Error('The hosted test requires VIDLOOMA_UPLOAD_KEY.');
const r2 = {};
if (mode === '--r2') {
  for (const name of ['R2_ACCOUNT_ID', 'R2_BUCKET', 'R2_ACCESS_KEY_ID', 'R2_SECRET_ACCESS_KEY']) {
    if (!process.env[name]) throw new Error('Missing ' + name + '. Use --local for a fully offline check.');
    r2[name] = process.env[name];
  }
  r2.VIDLOOMA_DIRECT_PLAYBACK = process.env.VIDLOOMA_DIRECT_PLAYBACK === '1' ? '1' : '0';
}
const root = fileURLToPath(new URL('./', import.meta.url));
const env = { PATH: process.env.PATH, SystemRoot: process.env.SystemRoot };
const ffmpeg = (args, input) => execFileSync('ffmpeg', ['-hide_banner', '-loglevel', 'error', ...args], {
  env, input, timeout: 30_000, windowsHide: true,
});
const clip = ffmpeg([
  '-f', 'lavfi', '-i', 'testsrc2=size=160x90:rate=8:duration=1',
  '-f', 'lavfi', '-i', 'sine=frequency=400:duration=1',
  '-c:v', 'mpeg4', '-c:a', 'pcm_s16le', '-f', 'avi', 'pipe:1',
]);
let child;
let dir;
async function start() {
  if (mode === '--hosted') return 'https://vidlooma.onrender.com';
  // Never launch against the working .videos directory. The server clears
  // partial uploads on startup. Do not inherit auto-cleanup, D1 or Play jobs.
  dir = await mkdtemp(join(root, '.r2-check-'));
  for (const file of [
    'server.mjs', 'cloud-storage.mjs', 'policy-pages.mjs', 'index.html', 'premium.html', 'moderation.html',
    'studio.css', 'viewer.css', 'premium.css', 'vidlooma-white.png', 'studio-hero.webp',
    'native-player/assets/premium-hero.webp', 'native-player/assets/mobile-home-hero.webp',
    'db/d1.mjs', 'db/creator-auth.mjs', 'db/play-billing.mjs', 'db/viewer-api.mjs', 'db/viewer-auth.mjs', 'db/sponsor.mjs',
    'db/android-links.mjs',
  ]) {
    await mkdir(dirname(join(dir, file)), { recursive: true });
    await copyFile(join(root, file), join(dir, file));
  }
  child = spawn(process.execPath, ['server.mjs'], {
    cwd: dir, windowsHide: true, stdio: ['ignore', 'pipe', 'ignore'],
    env: { ...env, ...r2, PORT: '0', VIDLOOMA_BIND_HOST: '127.0.0.1', VIDLOOMA_CLOUD: mode === '--r2' ? '1' : '0',
      VIDLOOMA_UPLOAD_KEY: uploadKey, VIDLOOMA_PLAYBACK_KEY: key() },
  });
  const startup = await Promise.race([
    once(child.stdout, 'data', { signal: AbortSignal.timeout(45_000) }).then(([data]) => data.toString()),
    once(child, 'exit').then(([code]) => { throw new Error('Test server exited (' + code + '). Check R2 settings.'); }),
  ]);
  const origin = /http:\/\/127\.0\.0\.1:\d+/.exec(startup)?.[0];
  assert.ok(origin, 'Missing test server address');
  return origin;
}

async function check(origin) {
  async function request(path, expected, method = 'GET', headers = {}, body) {
    const response = await fetch(origin + path, {
      method, headers, body, redirect: 'manual', signal: AbortSignal.timeout(60_000),
    });
    if (expected) assert.equal(response.status, expected, method + ' ' + path + ' returned HTTP ' + response.status);
    return response;
  }
  function cookie(response, name) {
    const header = response.headers.get('set-cookie');
    assert.ok(header?.startsWith(name + '=') && header.includes('; HttpOnly'));
    if (mode !== '--local') assert.ok(header.includes('; Secure'), 'Expected cloud mode');
    return { Cookie: header.split(';')[0] };
  }
  const admin = cookie(await request('/api/creator/login', 200, 'POST', {
    'X-Creator-Password': uploadKey,
  }), 'vidlooma_creator');
  let id;
  let direct;
  let size;
  try {
    const password = { 'X-Video-Password': key() };
    const upload = await request('/api/videos', 201, 'POST', {
      ...admin, ...password, 'X-Video-Name': 'VidLooma-private-playback-check.avi', 'Content-Type': 'video/x-msvideo',
    }, clip);
    const { path } = await upload.json();
    assert.match(path, /^\/v\/[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$/);
    id = path.slice(3);
    const media = '/media/' + id;
    const watch = await request(path, 200);
    await watch.body?.cancel();
    assert.ok(!watch.headers.has('set-cookie'), 'Password-protected page granted access before unlock');
    await request(media, 403);
    const viewer = cookie(await request(media + '/unlock', 200, 'POST', password), 'vidlooma_playback');
    const head = await request(media, 200, 'HEAD', viewer);
    size = Number(head.headers.get('content-length'));
    assert.ok(size > 512 && size < 5_000_000);
    assert.equal(head.headers.get('content-type'), 'video/mp4');
    async function get(range) {
      const headers = range ? { Range: range } : {};
      let response = await request(media, null, 'GET', { ...viewer, ...headers });
      const redirected = response.status === 307;
      if (direct !== undefined) assert.equal(redirected, direct);
      direct = redirected;
      if (mode !== '--hosted') assert.equal(direct, r2.VIDLOOMA_DIRECT_PLAYBACK === '1');
      if (direct) {
        const value = response.headers.get('location');
        assert.ok(value && URL.canParse(value), 'Missing or invalid R2 location');
        const location = new URL(value);
        assert.ok(location.protocol === 'https:' && !location.username && !location.password && !location.port);
        assert.ok(location.hostname.endsWith('.r2.cloudflarestorage.com'));
        assert.ok(location.pathname.endsWith('/demo/' + id + '.mp4'));
        assert.ok(location.searchParams.get('X-Amz-Algorithm') === 'AWS4-HMAC-SHA256');
        // A presigned request never needs the VidLooma viewer or creator cookies.
        response = await fetch(location, { headers, redirect: 'error', signal: AbortSignal.timeout(30_000) })
          .catch(() => { throw new Error('Unable to retrieve signed R2 media.'); });
      }
      assert.equal(response.status, range ? 206 : 200);
      if (range) assert.equal(response.headers.get('content-range'), 'bytes 128-511/' + size);
      return Buffer.from(await response.arrayBuffer());
    }
    const full = await get();
    assert.equal(full.length, size);
    assert.equal(full.toString('ascii', 4, 8), 'ftyp');
    assert.ok((await get('bytes=128-511')).equals(full.subarray(128, 512)));
    ffmpeg(['-xerror', '-protocol_whitelist', 'pipe', '-f', 'mov', '-i', 'pipe:0',
      '-map', '0:v:0', '-map', '0:a:0', '-f', 'null', '-'], full);
  } finally {
    try {
      if (id) {
        try {
          await request('/api/admin/videos/' + id, 200, 'DELETE', { ...admin, 'X-VidLooma-Action': 'delete-video' });
          await request('/media/' + id + '/info', 404);
        } catch (error) {
          console.error('Could not confirm cleanup of test video ' + id);
          throw error;
        }
      }
    } finally {
      await request('/api/creator/logout', 200, 'POST', { ...admin, 'X-VidLooma-Action': 'logout' });
    }
  }
  const backend = mode === '--local' ? 'local only' : direct ? 'direct R2' : 'R2 proxy';
  console.log('PASS (' + mode + ', ' + backend + '): private upload, conversion, unlock, ' + size +
    ' bytes decoded with video and audio, byte-range seek and deletion.');
}

try {
  await check(await start());
} finally {
  if (child && child.exitCode === null && child.signalCode === null) {
    const closed = once(child, 'close');
    child.kill();
    await closed;
  }
  if (dir) {
    assert.equal(dirname(dir), join(root, '.'));
    await rm(dir, { recursive: true, force: true, maxRetries: 4 });
  }
}
