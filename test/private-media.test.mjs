import assert from 'node:assert/strict';
import { execFile, spawn } from 'node:child_process';
import { randomBytes, randomUUID } from 'node:crypto';
import { once } from 'node:events';
import { copyFile, mkdir, mkdtemp, readFile, readdir, rm, utimes, writeFile } from 'node:fs/promises';
import { dirname, join } from 'node:path';
import test from 'node:test';
import { fileURLToPath } from 'node:url';
import { promisify } from 'node:util';

const root = fileURLToPath(new URL('../', import.meta.url));
const run = promisify(execFile);
const day = 86_400_000;

test('private upload converts and streams only after unlock, then respects expiry and deletion', { timeout: 90_000 }, async t => {
  // Keep module resolution under the project but never open its real .videos directory.
  const dir = await mkdtemp(join(root, 'test', '.private-media-'));
  assert.equal(dirname(dir), join(root, 'test'));
  let child;
  t.after(async () => {
    if (child && child.exitCode === null && child.signalCode === null) {
      const closed = once(child, 'close');
      child.kill();
      await closed;
    }
    await rm(dir, { recursive: true, force: true, maxRetries: 4 });
  });
  // Allowlist the child environment. Never inherit cloud storage, DB, auth or Play settings.
  const env = { PATH: process.env.PATH, SystemRoot: process.env.SystemRoot, TEMP: dir, TMP: dir, TMPDIR: dir };
  const options = { cwd: dir, env, windowsHide: true };
  const ffmpeg = (...args) => run('ffmpeg', ['-nostdin', '-hide_banner', ...args], { ...options, timeout: 20_000 });
  try {
    await ffmpeg('-version');
  } catch (error) {
    if (error.code === 'ENOENT') return t.skip('Install FFmpeg to run the private conversion test.');
    throw error;
  }
  for (const file of [
    'server.mjs', 'policy-pages.mjs', 'index.html', 'premium.html', 'moderation.html',
    'studio.css', 'viewer.css', 'watch-flow.js', 'vidlooma-spot.mp4', 'premium.css', 'vidlooma-white.png', 'studio-hero.webp',
    'native-player/assets/premium-hero.webp', 'native-player/assets/mobile-home-hero.webp',
    'db/d1.mjs', 'db/creator-auth.mjs', 'db/play-billing.mjs', 'db/viewer-api.mjs', 'db/viewer-auth.mjs', 'db/sponsor.mjs',
    'db/android-links.mjs',
  ]) {
    await mkdir(dirname(join(dir, file)), { recursive: true });
    await copyFile(join(root, file), join(dir, file));
  }
  await ffmpeg('-f', 'lavfi', '-i', 'testsrc2=size=160x90:rate=8:duration=1',
    '-f', 'lavfi', '-i', 'sine=frequency=400:duration=1', '-c:v', 'mpeg4', '-c:a', 'pcm_s16le', 'source.avi');
  const source = await readFile(join(dir, 'source.avi'));
  // Exercise the automatic cleanup at startup as well as manual deletion below.
  const videos = join(dir, '.videos');
  await mkdir(videos);
  const stale = join(videos, randomUUID());
  const expired = new Date(Date.now() - 61 * day);
  await writeFile(stale + '.mp4', source);
  await writeFile(stale + '.json', '{}');
  await writeFile(stale + '.views', '12');
  await utimes(stale + '.mp4', expired, expired);
  const key = randomBytes(32).toString('hex');
  const certificates = ['AA', 'BB', 'CC'].map(byte => Array(32).fill(byte).join(':'));
  child = spawn(process.execPath, ['server.mjs'], {
    ...options, env: {
      ...env, PORT: '0', VIDLOOMA_CLOUD: '0', VIDLOOMA_UPLOAD_KEY: key, VIDLOOMA_AUTO_CLEANUP: '1',
      VIDLOOMA_ANDROID_APP_SIGNING_SHA256: certificates.join(','),
    },
    stdio: ['ignore', 'pipe', 'inherit'],
  });
  const [startup] = await once(child.stdout, 'data', { signal: AbortSignal.timeout(15_000) });
  const origin = /http:\/\/127\.0\.0\.1:\d+/.exec(startup.toString())?.[0];
  assert.ok(origin);
  async function http(path, status, { method = 'GET', headers, body } = {}) {
    const result = await fetch(origin + path, {
      method, headers, body, redirect: 'error', signal: AbortSignal.timeout(30_000),
    });
    assert.equal(result.status, status, method + ' ' + path + ' returned ' + result.status);
    return result;
  }
  const post = (path, status, headers, body) => http(path, status, { method: 'POST', headers, body });
  const links = await http('/.well-known/assetlinks.json', 200);
  assert.match(links.headers.get('content-type'), /^application\/json/);
  assert.deepEqual((await links.json())[0].target.sha256_cert_fingerprints, certificates);
  const ads = await http('/app-ads.txt', 200);
  assert.match(ads.headers.get('content-type'), /^text\/plain/);
  assert.equal((await ads.text()).trim(), 'google.com, pub-9061518700917881, DIRECT, f08c47fec0942fa0');
  assert.match(await (await http('/privacy', 200)).text(), /Google AdMob banner/);
  await post('/api/videos', 401, {}, source);
  const login = await post('/api/creator/login', 200, { 'X-Creator-Password': key });
  const admin = { Cookie: login.headers.get('set-cookie').split(';')[0] };
  const adminPage = await (await http('/creator', 200, { headers: admin })).text();
  assert.match(adminPage, /<button id="creator-logout" type="button">Sign out/);
  assert.match(await (await http('/creator', 200)).text(), /id="creator-logout" hidden/);
  const name = 'Synthetic video · పరీక్ష.avi';
  const password = { 'X-Video-Password': encodeURIComponent('Private clip 🔐') };
  const upload = await post('/api/videos', 201, {
    ...admin, ...password, 'X-Video-Name': encodeURIComponent(name), 'Content-Type': 'video/x-msvideo',
  }, source);
  const { path } = await upload.json();
  assert.match(path, /^\/v\/[0-9a-f-]{36}$/);
  const id = path.slice(3);
  const media = '/media/' + id;
  const info = media + '/info';
  const unlock = media + '/unlock';
  const watch = await http(path, 200);
  assert.equal(watch.headers.get('set-cookie'), null);
  const html = await watch.text();
  assert.match(html, /id="watch-password"/);
  assert.match(html, /<video id="video"/);
  assert.match(html, /function createWatchTimeline/);
  assert.match(watch.headers.get('content-security-policy'), /frame-src 'none'/);
  const spot = await http('/vidlooma-spot.mp4', 206, { headers: { Range: 'bytes=0-15' } });
  assert.equal(spot.headers.get('content-type'), 'video/mp4');
  assert.match(spot.headers.get('content-range'), /^bytes 0-15\/\d+$/);
  assert.equal(Buffer.from(await spot.arrayBuffer()).subarray(4, 8).toString(), 'ftyp');
  assert.deepEqual(await (await http(info, 403)).json(), { passwordRequired: true });
  await http(media, 403);
  await post(unlock, 403, { 'X-Video-Password': 'wrong-password' });
  const unlocked = await post(unlock, 200, password);
  const playback = unlocked.headers.get('set-cookie');
  assert.ok(playback.includes('Path=' + media + '; HttpOnly; SameSite=Strict'));
  const viewer = { Cookie: playback.split(';')[0] };
  const details = await (await http(info, 200, { headers: viewer })).json();
  assert.equal(details.title, name);
  assert.equal(details.views, 0);
  assert.ok(!('passwordVerifier' in details));

  const head = await http(media, 200, { method: 'HEAD', headers: viewer });
  assert.equal(head.headers.get('content-type'), 'video/mp4');
  assert.equal(head.headers.get('accept-ranges'), 'bytes');
  assert.equal(Number(head.headers.get('content-length')), details.size);
  const bytes = Buffer.from(await (await http(media, 200, { headers: viewer })).arrayBuffer());
  assert.equal(bytes.length, details.size);
  assert.equal(bytes.toString('ascii', 4, 8), 'ftyp');
  await writeFile(join(dir, 'received.mp4'), bytes);
  const decoded = await ffmpeg('-xerror', '-i', 'received.mp4', '-map', '0:v:0', '-map', '0:a:0', '-f', 'null', '-');
  assert.match(decoded.stderr, /Video: h264/);
  assert.match(decoded.stderr, /Video: h264[^\n]*160x90\b/);
  assert.match(decoded.stderr, /Audio: aac/);
  for (const [range, start, end] of [
    ['bytes=128-511', 128, 511], ['bytes=-128', bytes.length - 128, bytes.length - 1],
  ]) {
    const part = await http(media, 206, { headers: { ...viewer, Range: range } });
    assert.equal(part.headers.get('content-range'), 'bytes ' + start + '-' + end + '/' + bytes.length);
    assert.deepEqual(Buffer.from(await part.arrayBuffer()), bytes.subarray(start, end + 1));
  }
  const pastEnd = await http(media, 416, { headers: { ...viewer, Range: 'bytes=' + bytes.length + '-' } });
  assert.equal(pastEnd.headers.get('content-range'), 'bytes */' + bytes.length);
  const start = { ...viewer, 'X-VidLooma-Action': 'playback-start' };
  assert.deepEqual(await (await post(media + '/views', 200, start)).json(), { views: 1 });
  const inventory = async () => (await http('/api/admin/videos', 200, { headers: admin })).json();
  const [video] = (await inventory()).videos;
  assert.equal(video.id, id);
  assert.equal(video.views, 1);
  assert.equal(video.passwordProtected, true);
  assert.equal(video.expiresAt, video.uploadedAt + 60 * day);

  // An ordinary watch link grants a cookie for that video alone. Delete it while still active.
  const plain = await (await post('/api/videos', 201, admin, source)).json();
  assert.match(plain.path, /^\/v\/[0-9a-f-]{36}$/);
  const plainId = plain.path.slice(3);
  const plainMedia = '/media/' + plainId;
  const grant = await http(plain.path, 200);
  const plainViewer = { Cookie: grant.headers.get('set-cookie').split(';')[0] };
  await http(plainMedia, 200, { method: 'HEAD', headers: plainViewer });
  await http(media, 403, { headers: plainViewer });
  await http(plainMedia, 403, { headers: viewer });
  const plainStart = { ...plainViewer, 'X-VidLooma-Action': 'playback-start' };
  await post(plainMedia + '/views', 200, plainStart);
  assert.equal(await readFile(join(videos, plainId + '.views'), 'utf8'), '1');
  const action = { 'X-VidLooma-Action': 'delete-video' };
  await http('/api/admin/videos/' + plainId, 200, { method: 'DELETE', headers: { ...admin, ...action } });
  await http(plainMedia, 404, { headers: plainViewer });
  await post(plainMedia + '/views', 404, plainStart);
  assert.ok(!(await readdir(videos)).includes(plainId + '.views'));
  assert.equal(await readFile(join(videos, id + '.views'), 'utf8'), '1');
  assert.equal((await inventory()).used, bytes.length);

  // Advance only this fixture's age. The previously authorized viewer must lose access immediately.
  await utimes(join(videos, id + '.mp4'), expired, expired);
  await http(path, 410);
  await http(info, 410, { headers: viewer });
  await http(media, 410, { headers: { ...viewer, Range: 'bytes=0-' } });
  await post(unlock, 410, password);
  await post(media + '/views', 410, start);

  const deletion = '/api/admin/videos/' + id;
  await http(deletion, 401, { method: 'DELETE', headers: { ...viewer, ...action } });
  await http(deletion, 200, { method: 'DELETE', headers: { ...admin, ...action } });
  await http(media, 404, { headers: viewer });
  await http(info, 404, { headers: viewer });
  await post(unlock, 404, password);
  const final = await inventory();
  assert.equal(final.total, 0);
  assert.equal(final.used, 0);
  const logout = await post('/api/creator/logout', 200, { ...admin, 'X-Vidlooma-Action': 'logout' });
  assert.match(logout.headers.get('set-cookie'), /Max-Age=0/i);
  assert.deepEqual(await readdir(videos), []);
});
