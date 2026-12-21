import { isIP } from 'node:net';

const limits = { name: 48, headline: 90, body: 180 };
const unsafeText = /[<>\p{Cc}\p{Cs}\p{Bidi_Control}\u2028\u2029]/u;

function invalid() {
  // Never include the JSON, a URL, or a parser exception in startup logs.
  throw new Error('Invalid VIDLOOMA_SPONSOR_JSON. Provide name, headline, body and a public HTTPS url.');
}

function landingPage(value) {
  if (typeof value !== 'string' || value.length > 2048 || !/^https:\/\/[^/?#@]+(?:[/?#]|$)/i.test(value) ||
      /[\s\\]|%0[ad]/i.test(value) || unsafeText.test(value)) invalid();
  let url;
  try {
    url = new URL(value);
  } catch {
    invalid();
  }
  const host = url.hostname;
  if (url.protocol !== 'https:' || url.username || url.password || url.href.length > 2048 ||
      host.length > 253 || !host.includes('.') || isIP(host) ||
      /\.(localhost|local|internal|home\.arpa)$/i.test(host) ||
      !host.split('.').every(label => /^[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?$/i.test(label))) invalid();
  return url.href;
}

// The caller handles eligibility. This parser never fetches or tracks the link.
export function readSponsor(env = process.env) {
  const raw = env.VIDLOOMA_SPONSOR_JSON;
  if (raw == null || (typeof raw === 'string' && !raw.trim())) return null;
  if (typeof raw !== 'string' || raw.length > 16384) invalid();
  let campaign;
  try {
    campaign = JSON.parse(raw);
  } catch {
    invalid();
  }
  if (!campaign || typeof campaign !== 'object' || Array.isArray(campaign) ||
      Object.keys(campaign).length !== 4 || !Object.hasOwn(campaign, 'url')) invalid();
  const sponsor = {};
  for (const [field, max] of Object.entries(limits)) {
    const value = campaign[field];
    if (!Object.hasOwn(campaign, field) || typeof value !== 'string' || unsafeText.test(value)) invalid();
    const text = value.trim();
    if (!/[^\p{Cf}\s]/u.test(text) || Array.from(text).length > max) invalid();
    sponsor[field] = text;
  }
  return Object.freeze({ ...sponsor, url: landingPage(campaign.url) });
}
