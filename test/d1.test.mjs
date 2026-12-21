import assert from 'node:assert/strict';
import test from 'node:test';
import { createD1Client, D1QueryError } from '../db/d1.mjs';

const env = {
  D1_ACCOUNT_ID: 'a'.repeat(32),
  D1_DATABASE_ID: '11111111-1111-4111-8111-111111111111',
  D1_API_TOKEN: 'test-token',
};

test('runs a successful query and preserves bound parameters', async () => {
  const client = createD1Client(env, { fetchImpl: async (_url, options) => {
    assert.deepEqual(JSON.parse(options.body), { sql: 'SELECT ?', params: ['7'] });
    return Response.json({ success: true, result: [{ success: true, results: [{ value: 7 }] }] });
  } });
  assert.deepEqual(await client.query('SELECT ?', [7]), [{ value: 7 }]);
});

const failures = [
  { status: 403, kind: 'authorization', detail: 'Authorization failed for test-token' },
  { status: 429, kind: 'rate-limit', detail: 'Too many requests' },
  { status: 502, kind: 'upstream', detail: 'Upstream failure' },
  { status: 400, kind: 'schema', detail: 'no such column: moderation_hidden_at_ms' },
  { status: 400, kind: 'query', duplicate: true, detail: 'UNIQUE constraint failed: creators.email' },
];

for (const { status, kind, detail, duplicate = false } of failures) {
  test(`classifies ${kind} D1 errors without leaking provider details`, async () => {
    const client = createD1Client(env, { fetchImpl: async () =>
      Response.json({ success: false, errors: [{ message: detail }] }, { status }) });
    await assert.rejects(client.query('SELECT 1'), error => {
      assert.ok(error instanceof D1QueryError);
      assert.equal(error.status, status);
      assert.equal(error.kind, kind);
      assert.equal(error.duplicate, duplicate);
      assert.equal(error.message, 'Database request failed.');
      return true;
    });
  });
}

test('normalizes a failed connection and an invalid gateway response', async () => {
  const offline = createD1Client(env, { fetchImpl: async () => { throw new Error('Connection failure'); } });
  const malformed = createD1Client(env, { fetchImpl: async () => new Response('<html>Unexpected</html>') });
  await assert.rejects(offline.query('SELECT 1'), { name: 'D1QueryError', kind: 'network' });
  await assert.rejects(malformed.query('SELECT 1'), { name: 'D1QueryError', kind: 'response' });
});
