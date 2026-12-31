import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import test from 'node:test';
import { runInNewContext, Script } from 'node:vm';

// Run the actual first-party visibility and entitlement logic with no ad requests.
const html = await readFile(new URL('../index.html', import.meta.url), 'utf8');
const source = html.split('<script>')[1].split('</script>')[0];
new Script(source);
const gate = source.slice(0, source.indexOf("find('paste-link').addEventListener"));

function page({ path = '/s/test', preview = false, android = true, adsOff = false } = {}) {
  const dataset = {};
  const listeners = {};
  const elements = new Map();
  const document = {
    hidden: false,
    documentElement: { dataset, hasAttribute: () => preview },
    body: { classList: { toggle() {} } },
    addEventListener(name, fn) { listeners[name] = fn; },
    dispatchEvent() {},
    createElement() { return { setAttribute() {}, append() {} }; },
    getElementById(id) {
      if (!elements.has(id)) elements.set(id, { remove() {}, after() {}, getAttribute() {} });
      return elements.get(id);
    },
  };
  const pending = [];
  const api = runInNewContext(gate + '\n({ setWatchDetailsReady, readViewerBenefits, breaks: () => watchAdPolicy.enabled, get ready() { return viewerBenefits; } })', {
    document, AbortSignal, Event, location: { pathname: path },
    navigator: { userAgent: android ? 'VidLoomaAndroid/1' + (adsOff ? ' VidLoomaAdsOff/1' : '') : 'Browser' },
    window: { addEventListener(name, fn) { listeners[name] = fn; } },
    fetch: () => new Promise(resolve => pending.push(resolve)),
  });
  return {
    ...api, dataset,
    respond(body, status = 200) { pending.shift()({ ok: status === 200, status, json: async () => body }); },
    visible(value) {
      document.hidden = !value;
      listeners.visibilitychange();
      return api.ready;
    },
  };
}

test('watch banner requires both unlocked metadata and a current free response', async () => {
  const p = page();
  p.respond({ premiumActive: false });
  await p.ready;
  assert.equal(p.dataset.vidloomaWatchAds, undefined);
  p.setWatchDetailsReady(true);
  assert.equal(p.dataset.vidloomaWatchAds, 'free');
  assert.equal(p.breaks(), true);
  p.visible(false);
  assert.equal(p.dataset.vidloomaWatchAds, undefined);
  const next = p.visible(true);
  p.respond({ premiumActive: true, viewerPremium: true });
  await next;
  assert.equal(p.dataset.vidloomaWatchAds, undefined);
  assert.equal(p.breaks(), false);
});

test('pending purchase on Android suppresses all ads even when the website responds free', async () => {
  const p = page({ adsOff: true });
  p.setWatchDetailsReady(true);
  p.respond({ premiumActive: false });
  await p.ready;
  assert.equal(p.dataset.vidloomaWatchAds, undefined);
  assert.equal(p.breaks(), false);
});

test('a stale free response cannot supersede Premium or reopen a playing video', async () => {
  const p = page({ path: '/v/test' });
  p.setWatchDetailsReady(true);
  const latest = p.readViewerBenefits();
  p.respond({ premiumActive: false });
  await p.ready;
  assert.equal(p.dataset.vidloomaWatchAds, undefined);
  p.respond({ premiumActive: true });
  await latest;
  assert.equal(p.dataset.vidloomaWatchAds, undefined);
  p.setWatchDetailsReady(false);
  const afterPlay = p.readViewerBenefits();
  p.respond({ premiumActive: false });
  await afterPlay;
  assert.equal(p.dataset.vidloomaWatchAds, undefined);
});

test('no Android banner for failures, Premium, web, preview, sponsored or non-watch pages', async () => {
  const free = { premiumActive: false };
  for (const [options, body, status] of [
    [{}, free, 404], [{}, free, 503], [{}, {}], [{}, null],
    [{}, { premiumActive: true }], [{}, { ...free, viewerPremium: true }],
    [{}, { ...free, sponsor: { name: 'Example' } }],
    [{ preview: true }, free], [{ android: false }, free], [{ path: '/' }, free],
  ]) {
    const p = page(options);
    p.setWatchDetailsReady(true);
    p.respond(body, status);
    await p.ready;
    assert.equal(p.dataset.vidloomaWatchAds, undefined);
  }
});
