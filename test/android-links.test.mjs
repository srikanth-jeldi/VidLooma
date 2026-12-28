import assert from 'node:assert/strict';
import test from 'node:test';
import { androidAppLinks } from '../db/android-links.mjs';

const [a, b, c] = ['1F', '2B', '3C'].map(byte => Array(32).fill(byte).join(':'));

test('an unconfigured server makes no Android association', () => {
  for (const empty of [undefined, '', '  ']) assert.equal(androidAppLinks(empty), null);
});

test('the existing single certificate format grants only URL handling to VidLooma', () => {
  assert.deepEqual(androidAppLinks(a.toLowerCase()), [{
    relation: ['delegate_permission/common.handle_all_urls'],
    target: {
      namespace: 'android_app', package_name: 'com.vidlooma.vidlooma',
      sha256_cert_fingerprints: [a],
    },
  }]);
});

test('multiple signing certificates are normalized and deduplicated in order', () => {
  const links = androidAppLinks([a, b.toLowerCase(), c, a.toLowerCase()].join(', '));
  assert.deepEqual(links[0].target.sha256_cert_fingerprints, [a, b, c]);
});

test('rejects the whole list if any signing certificate is empty or malformed', () => {
  for (const bad of ['', a.slice(1), a + ':AA', a.replace('1F', 'ZX'), a.replaceAll(':', ''), a + ' ' + b]) {
    assert.throws(() => androidAppLinks([a, bad].join(',')), /VIDLOOMA_ANDROID_APP_SIGNING_SHA256/);
  }
});
