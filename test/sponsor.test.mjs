import assert from 'node:assert/strict';
import test from 'node:test';
import { readSponsor } from '../db/sponsor.mjs';

const input = {
  name: ' Example & Co. ',
  headline: '  ఒక కథ 🎬 ',
  body: '  Example text for a local test.  ',
  url: 'https://EXAMPLE.com:443/offers?from=home#details',
};
const parse = campaign => readSponsor({ VIDLOOMA_SPONSOR_JSON: JSON.stringify(campaign) });
const failure = { message: 'Invalid VIDLOOMA_SPONSOR_JSON. Provide name, headline, body and a public HTTPS url.' };

test('no sponsor appears unless a campaign is explicitly supplied', () => {
  assert.equal(readSponsor({}), null);
  assert.equal(readSponsor({ VIDLOOMA_SPONSOR_JSON: '' }), null);
  assert.equal(readSponsor({ VIDLOOMA_SPONSOR_JSON: ' \t\n' }), null);
});

test('normalizes an immutable text-only campaign, preserving multilingual text and safe URL components', () => {
  const sponsor = parse(input);
  assert.deepEqual(sponsor, {
    name: 'Example & Co.',
    headline: 'ఒక కథ 🎬',
    body: 'Example text for a local test.',
    url: 'https://example.com/offers?from=home#details',
  });
  assert.ok(Object.isFrozen(sponsor));
  assert.throws(() => { sponsor.url = 'http://example.org'; }, TypeError);
  assert.equal(parse({ ...input, url: 'https://example.org/a@b' }).url, 'https://example.org/a@b');
});

test('rejects unsupported shapes and sanitizes configuration errors', () => {
  for (const raw of ['{"secret":broken', 'null', 'false', '{}', '[]', 1, 'x'.repeat(16385)]) {
    assert.throws(() => readSponsor({ VIDLOOMA_SPONSOR_JSON: raw }), failure);
  }
  assert.throws(() => parse({ ...input, trackingPixel: 'sensitive' }), failure);
  for (const key of Object.keys(input)) assert.throws(() => parse({ ...input, [key]: undefined }), failure);
});

test('checks Unicode code point limits, visible text, markup and controls', () => {
  for (const [key, max] of Object.entries({ name: 48, headline: 90, body: 180 })) {
    const text = '🎬'.repeat(max);
    assert.equal(parse({ ...input, [key]: text })[key], text);
    for (const bad of [text + 'a', '', '   ', '\u200b', 'A\nB', '\u202efake', '<b>ad</b>', null, 0, ['x']]) {
      assert.throws(() => parse({ ...input, [key]: bad }), failure);
    }
  }
});

test('rejects credentials, local destinations, malformed addresses, unsupported schemes and overlong URLs', () => {
  for (const url of [
    'http://example.com', '//example.com', 'file:///local', 'javascript:alert(1)', 'data:text/html,x',
    'https://user:password@example.com', 'https://user@example.com', 'https://@example.com',
    'https://localhost', 'https://x.localhost', 'https://127.0.0.1', 'https://[::1]', 'https://intranet',
    'https:///example.com', 'https://example.com:99999', 'https://not_a_host.org',
    'https://example.com\\@other.org', 'https://example.com/\nfoo', 'https://example.com/%0Dfoo',
    'https://example.com/' + 'a'.repeat(2048), 'https://example.com/' + '🎥'.repeat(200), null,
  ]) assert.throws(() => parse({ ...input, url }), failure);
});
