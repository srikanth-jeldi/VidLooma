import assert from 'node:assert/strict';
import { spawn, execFileSync } from 'node:child_process';
import { randomBytes } from 'node:crypto';
import { once } from 'node:events';

const { connectStorage } = await import('./cloud-storage.mjs');
const storage = await connectStorage(process.env);
const key = () => randomBytes(32).toString('hex');
const uploadKey = key();
const directPlayback = process.env.VIDLOOMA_DIRECT_PLAYBACK === '1';
const clip = execFileSync('ffmpeg', [
  '-hide_banner', '-loglevel', 'error', '-f', 'lavfi', '-i', 'color=s=160x90:r=24',
  '-t', '0.3', '-c:v', 'libvpx-vp9', '-f', 'webm', 'pipe:1',
], { timeout: 15000 });
const child = spawn(process.execPath, ['server.mjs'], {
  env: { ...process.env, PORT: '0', VIDLOOMA_BIND_HOST: '127.0.0.1', VIDLOOMA_CLOUD: '1',
    VIDLOOMA_UPLOAD_KEY: uploadKey, VIDLOOMA_PLAYBACK_KEY: key() },
  stdio: ['ignore', 'pipe', 'inherit'],
});
let id;
try {
  const base = await Promise.race([
    once(child.stdout, 'data').then(([data]) => data.toString().trim().split(' ').at(-1)),
    once(child, 'exit').then(([code]) => { throw new Error('Demo server exited: ' + code); }),
  ]);
  const login = await fetch(base + '/api/creator/login', { method: 'POST', headers: { 'X-Creator-Password': uploadKey } });
  assert.equal(login.status, 200);
  const creatorCookie = login.headers.get('set-cookie').split(';')[0];
  const upload = await fetch(base + '/api/videos', {
    method: 'POST', headers: { Cookie: creatorCookie }, body: clip, signal: AbortSignal.timeout(30000),
  });
  assert.equal(upload.status, 201);
  const { path } = await upload.json();
  id = path.split('/').at(-1);
  const watch = await fetch(base + path);
  const cookie = watch.headers.get('set-cookie').split(';')[0];
  const media = base + '/media/' + id;
  assert.equal((await fetch(media)).status, 403);
  const range = 'bytes=0-31';
  const mediaResponse = await fetch(media, { redirect: 'manual', headers: { Cookie: cookie, Range: range } });
  let result = mediaResponse;
  if (directPlayback) {
    assert.equal(mediaResponse.status, 307);
    const location = new URL(mediaResponse.headers.get('location'));
    assert.ok(location.hostname.endsWith('.r2.cloudflarestorage.com'));
    assert.equal(location.searchParams.get('X-Amz-Algorithm'), 'AWS4-HMAC-SHA256');
    result = await fetch(location, { headers: { Range: range } });
  }
  assert.equal(result.status, 206);
  assert.equal(Buffer.from(await result.arrayBuffer()).toString('ascii', 4, 8), 'ftyp');
  console.log('PASS: FFmpeg conversion, R2 upload, share page and protected video range (' +
    (directPlayback ? 'direct R2' : 'proxy') + ').');
} finally {
  child.kill();
  if (id) await storage.remove(id);
}
