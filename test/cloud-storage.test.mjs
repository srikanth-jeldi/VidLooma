import assert from 'node:assert/strict';
import test from 'node:test';
import { createHash } from 'node:crypto';
import { readFile } from 'node:fs/promises';
import { Readable } from 'node:stream';
import { buffer } from 'node:stream/consumers';
import { DeleteObjectCommand, ListObjectsV2Command, S3Client } from '@aws-sdk/client-s3';
import { connectStorage } from '../cloud-storage.mjs';

const id = '12345678-1234-4123-8123-123456789012';
const media = 'demo/' + id + '.mp4';
const views = 'demo/' + id + '.views';

test('R2 sees a fixed length stream, an integrity header and no AWS checksum trailer', async t => {
  // Serialize with the installed SDK. Only the transport is replaced for the PUT.
  const send = S3Client.prototype.send;
  const requests = [];
  t.mock.method(S3Client.prototype, 'send', function (command) {
    if (command instanceof ListObjectsV2Command) return Promise.resolve({ Contents: [] });
    this.config.requestHandler.handle = async request => {
      requests.push({ headers: request.headers, bytes: await buffer(request.body) });
      return { response: { statusCode: 200, headers: {}, body: Readable.from([]) } };
    };
    return send.call(this, command);
  });
  const storage = await connectStorage({
    R2_ACCOUNT_ID: '0'.repeat(32), R2_BUCKET: 'test-bucket', R2_ACCESS_KEY_ID: 'test', R2_SECRET_ACCESS_KEY: 'test',
  });
  const fixture = new URL('../vidlooma-white.png', import.meta.url);
  const bytes = await readFile(fixture);
  await storage.put(id, fixture, bytes.length, 'test clip.mp4', 60, 'fixture');
  assert.equal(requests.length, 1);
  const [{ headers, bytes: sent }] = requests;
  assert.equal(headers['content-encoding'], undefined);
  assert.equal(headers['x-amz-trailer'], undefined);
  assert.equal(Number(headers['content-length']), bytes.length);
  assert.equal(headers['content-md5'], createHash('md5').update(bytes).digest('base64'));
  assert.equal(headers['cache-control'], 'private, no-store');
  assert.equal(headers['x-amz-meta-passwordverifier'], 'fixture');
  assert.equal(headers['x-amz-meta-name'], 'test%20clip.mp4');
  assert.ok(sent.equals(bytes));
});

async function setup(t, failKey) {
  const deleted = [];
  // Intercept the SDK before request serialization or transport. No bucket is contacted.
  t.mock.method(S3Client.prototype, 'send', async command => {
    assert.equal(command.input.Bucket, 'test-bucket');
    if (command instanceof ListObjectsV2Command) return { Contents: [] };
    assert.ok(command instanceof DeleteObjectCommand);
    const key = command.input.Key;
    deleted.push(key);
    if (key === failKey) throw Object.assign(new Error('fixture failure'), { $metadata: { httpStatusCode: 503 } });
    return {};
  });
  const storage = await connectStorage({
    R2_ACCOUNT_ID: '0'.repeat(32), R2_BUCKET: 'test-bucket', R2_ACCESS_KEY_ID: 'test', R2_SECRET_ACCESS_KEY: 'test',
  });
  return { storage, deleted };
}

test('R2 deletion removes the video and its corresponding playback count', async t => {
  const { storage, deleted } = await setup(t);
  await storage.remove(id);
  assert.deepEqual(deleted, [media, views]);
});

test('a failed R2 video delete preserves the playback count and signals failure', async t => {
  const { storage, deleted } = await setup(t, media);
  await assert.rejects(storage.remove(id), /fixture failure/);
  assert.deepEqual(deleted, [media]);
});

test('a counter cleanup error does not undo quota release after successful R2 media deletion', async t => {
  const log = t.mock.method(console, 'error', () => {});
  const { storage, deleted } = await setup(t, views);
  await storage.remove(id);
  assert.deepEqual(deleted, [media, views]);
  assert.deepEqual(log.mock.calls.map(call => call.arguments), [['Unable to remove deleted video views:', 503]]);
});
