import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import test from 'node:test';
import { runInNewContext } from 'node:vm';

const html = await readFile(new URL('../premium.html', import.meta.url), 'utf8');
const script = html.split('<script>')[1].split('</script>')[0];

// Exercise the shipped script and price labels without a Play account or external requests.
async function page(session) {
  const requests = [];
  const elements = new Map();
  const el = id => {
    if (!elements.has(id)) elements.set(id, { reset() {}, textContent: '' });
    return elements.get(id);
  };
  const terms = Array.from(html.matchAll(/<label class="premium-option">([\s\S]*?)<\/label>/g), ([, row]) => ({
    value: row.match(/value="([^"]+)"/)[1],
    checked: row.includes('checked'),
    dataset: { months: row.match(/data-months="(\d+)"/)[1] },
    nextElementSibling: { textContent: row.match(/<span>([^<]+)<\/span>/)[1] },
    closest: () => ({
      querySelector: selector => ({ textContent: row.split('class="' + selector.slice(1) + '">')[1].split('<')[0] }),
    }),
  }));
  runInNewContext(script, {
    AbortSignal, location: {}, window: { addEventListener() {} },
    document: { getElementById: el, forms: [], querySelectorAll: selector => selector.startsWith('input') ? terms : [] },
    fetch: async (url, options) => {
      requests.push([url, options.method]);
      return { ok: true, json: async () => session };
    },
  });
  await new Promise(resolve => setImmediate(resolve));
  assert.equal(el('viewer-message').textContent, '');
  return { el, terms, requests };
}

test('visitors can compare all four full-term prices without checking out', async () => {
  assert.match(html, /autocomplete="new-password" minlength="8"/);
  const { el, terms, requests } = await page({ viewer: null, registrationOpen: true, verificationAvailable: true });
  assert.equal(el('viewer-auth').hidden, false);
  assert.equal(el('viewer-crown').hidden, true);
  assert.equal(el('restore-guide').hidden, false);
  assert.equal(el('refresh-access').hidden, true);
  assert.equal(el('profile-link').textContent, 'Sign in');
  assert.equal(el('account-jump').hidden, false);
  assert.match(el('checkout-state').textContent, /currently unavailable/);
  assert.deepEqual(terms.map(t => t.value), ['monthly', 'three-months', 'six-months', 'annual']);
  const prices = ['₹99 / $1', '₹249 / $2.50', '₹499 / $5', '₹999 / $10'];
  const rates = ['₹99 / $1', '₹83 / $0.83', '₹83.17 / $0.83', '₹83.25 / $0.83'];
  const savings = ['Select a longer plan', 'Save ₹48 / $0.50', 'Save ₹95 / $1', 'Save ₹189 / $2'];
  for (const [i, term] of terms.entries()) {
    const label = term.closest('label');
    assert.equal(label.querySelector('.premium-inr').textContent + ' ' + label.querySelector('.premium-usd').textContent, prices[i]);
    for (const item of terms) item.checked = item === term;
    term.onchange();
    assert.ok(el('monthly-rate').textContent.endsWith(rates[i]));
    assert.ok(el('plan-savings').textContent.startsWith(savings[i]));
    assert.equal(el('viewer-crown').hidden, true);
  }
  assert.deepEqual(requests, [['/api/viewer/session', 'GET']]);
});

test('Premium explains the countdown, each ad break, crown and Android restore', () => {
  assert.match(html, /Skip the 10-second countdown/);
  assert.match(html, /No ads before, during or after shared videos/);
  assert.match(html, /Profile crown/);
  assert.match(html, /Google Play account you used to subscribe/);
  assert.match(html, /same viewer profile/);
  assert.match(html, /href="#viewer-account" class="account-jump"/);
});

test('checking an Android restore refreshes server access and preserves a manual plan comparison', async () => {
  const session = {
    viewer: { displayName: 'Viewer', email: 'viewer@example.org' },
    verificationAvailable: true, premiumActive: false, billingAvailable: false,
  };
  const { el, terms, requests } = await page(session);
  assert.equal(el('refresh-access').hidden, false);
  assert.equal(el('viewer-crown').hidden, true);
  for (const item of terms) item.checked = item.value === 'annual';
  terms.at(-1).onchange();
  Object.assign(session, { premiumActive: true, basePlanId: 'monthly', expiresAtMs: Date.now() + 86400000 });
  await el('refresh-access').onclick();
  assert.equal(el('viewer-crown').hidden, false);
  assert.equal(el('viewer-badge').textContent, 'VidLooma Premium · Monthly');
  assert.equal(el('account-jump').textContent, 'View membership');
  assert.ok(terms.at(-1).checked);
  assert.match(el('plan-savings').textContent, /Save ₹189/);
  session.premiumActive = false;
  await el('refresh-access').onclick();
  assert.equal(el('viewer-crown').hidden, true);
  assert.equal(el('viewer-badge').textContent, 'Free viewer');
  assert.match(el('checkout-state').textContent, /currently unavailable/);
  assert.deepEqual(requests, Array(3).fill(['/api/viewer/session', 'GET']));
});

test('crown, expiry and restore guidance reflect server entitlements independently of new checkout', async () => {
  const viewer = { email: 'viewer@example.org', displayName: 'Viewer' };
  const { el } = await page({
    viewer, premiumActive: true, verificationAvailable: true, billingAvailable: false,
    basePlanId: 'six-months', expiresAtMs: Date.now() + 86_400_000,
  });
  assert.equal(el('viewer-crown').hidden, false);
  assert.equal(el('viewer-badge').textContent, 'VidLooma Premium · 6 months');
  assert.match(el('monthly-rate').textContent, /₹83\.17/);
  assert.match(el('viewer-info').textContent, /Ad-free access through/);
  assert.equal(el('viewer-manage').hidden, false);
  const free = await page({ viewer, verificationAvailable: true, premiumActive: false });
  assert.equal(free.el('viewer-crown').hidden, true);
  assert.match(free.el('viewer-info').textContent, /Restore purchases/);
  const offline = await page({ viewer });
  assert.equal(offline.el('restore-guide').hidden, true);
  assert.equal(offline.el('viewer-manage').hidden, true);
});
