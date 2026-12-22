import assert from 'node:assert/strict';
import test from 'node:test';
import { DeleteObjectCommand, ListObjectsV2Command, S3Client } from '@aws-sdk/client-s3';
import { connectStorage } from '../cloud-storage.mjs';

const id = '12345678-1234-4123-8123-123456789012';
const media = 'demo/' + id + '.mp4';
const views = 'demo/' + id + '.views';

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
