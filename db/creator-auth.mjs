import { createHash, randomBytes, randomUUID, scrypt, timingSafeEqual } from 'node:crypto';
import { promisify } from 'node:util';
import { D1QueryError } from './d1.mjs';

export const creatorSessionSeconds = 8 * 60 * 60;
const sessionTokenPattern = /^[a-f0-9]{64}$/;
const channelSlugPattern = /^[a-z0-9]+(?:-[a-z0-9]+)*$/;
const emailPattern = /^[a-z0-9.!#$%&'*+/=?^_`{|}~-]+@[a-z0-9](?:[a-z0-9.-]*[a-z0-9])?\.[a-z0-9]{2,}$/;
const passwordScheme = 'scrypt-v1';
const passwordOptions = { N: 32768, r: 8, p: 3, maxmem: 64 * 1024 * 1024 };
const derive = promisify(scrypt);
let activePasswordChecks = 0;

export class CreatorAuthError extends Error {
  constructor(status, message) {
    super(message);
    this.name = 'CreatorAuthError';
    this.status = status;
  }
}

export function normalizeEmail(input) {
  const email = typeof input === 'string' ? input.trim().toLowerCase() : '';
  return email.length <= 254 && emailPattern.test(email) ? email : null;
}

export function validPasswordSize(password) {
  return typeof password === 'string' && password.length > 0 && Buffer.byteLength(password) <= 256;
}

async function derivePassword(password, salt) {
  if (activePasswordChecks >= 3) throw new CreatorAuthError(429, 'Try signing in again shortly.');
  activePasswordChecks++;
  try {
    return await derive(password, salt, 32, passwordOptions);
  } finally {
    activePasswordChecks--;
  }
}

export async function makePasswordVerifier(password) {
  if (!validPasswordSize(password) || Array.from(password).length < 12) {
    throw new CreatorAuthError(400, 'Use at least 12 characters and at most 256 bytes for your password.');
  }
  const salt = randomBytes(16);
  const hash = await derivePassword(password, salt);
  return passwordScheme + ':' + salt.toString('hex') + ':' + hash.toString('hex');
}

export async function passwordMatches(password, verifier) {
  const [scheme, saltValue, hashValue] = (verifier || '').split(':');
  const valid = scheme === passwordScheme && /^[a-f0-9]{32}$/.test(saltValue) && /^[a-f0-9]{64}$/.test(hashValue);
  const salt = valid ? Buffer.from(saltValue, 'hex') : Buffer.alloc(16);
  const expected = valid ? Buffer.from(hashValue, 'hex') : Buffer.alloc(32);
  const matches = timingSafeEqual(await derivePassword(password, salt), expected);
  return valid && matches;
}

export function sessionDigest(token) {
  return createHash('sha256').update(token).digest('hex');
}

function makeSession(creatorId, now) {
  const token = randomBytes(32).toString('hex');
  const expiresAt = now + creatorSessionSeconds * 1000;
  return {
    token, expiresAt,
    insert: {
      sql: `INSERT INTO creator_sessions (token_digest, creator_id, created_at_ms, expires_at_ms)
        SELECT ?, id, ?, ? FROM creators WHERE id = ? RETURNING creator_id`,
      params: [sessionDigest(token), now, expiresAt, creatorId],
    },
    prune: { sql: 'DELETE FROM creator_sessions WHERE expires_at_ms <= ?', params: [now] },
  };
}

const profileFields = `
  c.id AS creator_id, c.email, c.display_name AS creator_name,
  ch.id AS channel_id, ch.slug, ch.display_name AS channel_name
`;
const firstChannel = `
  LEFT JOIN channels AS ch ON ch.id = (
    SELECT id FROM channels WHERE creator_id = c.id ORDER BY id LIMIT 1
  )
`;

function profile(row) {
  return {
    creator: { id: row.creator_id, email: row.email, displayName: row.creator_name },
    channel: row.channel_id ? { id: row.channel_id, slug: row.slug, displayName: row.channel_name } : null,
  };
}

export function createCreatorAuth(db) {
  return {
    async register({ email: inputEmail, password, displayName: inputName, channelName: inputChannel, channelSlug: inputSlug }) {
      const email = normalizeEmail(inputEmail);
      const displayName = typeof inputName === 'string' ? inputName.trim() : '';
      const channelName = typeof inputChannel === 'string' ? inputChannel.trim() : displayName;
      if (!email || !displayName || displayName.length > 120 || !channelName || channelName.length > 120) {
        throw new CreatorAuthError(400, 'Enter a valid email, creator name, and channel name.');
      }
      const defaultSlug = channelName.toLowerCase().replace(/[^a-z0-9]+/g, '-').slice(0, 67).replace(/^-+|-+$/g, '');
      const requestedSlug = typeof inputSlug === 'string' ? inputSlug.trim().toLowerCase() : '';
      const slug = requestedSlug || (defaultSlug || 'channel') + '-' + randomBytes(5).toString('hex');
      if (slug.length > 80 || !channelSlugPattern.test(slug)) {
        throw new CreatorAuthError(400, 'Use letters, numbers, and single hyphens for the channel link.');
      }

      const verifier = await makePasswordVerifier(password);
      const creatorId = randomUUID();
      const channelId = randomUUID();
      const now = Date.now();
      const session = makeSession(creatorId, now);
      try {
        await db.batch([
          { sql: 'INSERT INTO creators (id, email, display_name, created_at_ms) VALUES (?, ?, ?, ?)', params: [creatorId, email, displayName, now] },
          { sql: 'INSERT INTO creator_credentials (creator_id, password_verifier) VALUES (?, ?)', params: [creatorId, verifier] },
          { sql: 'INSERT INTO channels (id, creator_id, slug, display_name, created_at_ms) VALUES (?, ?, ?, ?, ?)', params: [channelId, creatorId, slug, channelName, now] },
          session.prune,
          session.insert,
        ]);
      } catch (error) {
        if (!(error instanceof D1QueryError) || !error.duplicate) throw error;
        throw new CreatorAuthError(409, 'That email or channel link is already in use.');
      }
      return { token: session.token, expiresAt: session.expiresAt, creator: { id: creatorId, email, displayName },
        channel: { id: channelId, slug, displayName: channelName } };
    },

    async login({ email: inputEmail, password }) {
      const email = normalizeEmail(inputEmail);
      if (!email || !validPasswordSize(password)) return null;
      const [row] = await db.query(`
        SELECT ${profileFields}, p.password_verifier
        FROM creators AS c JOIN creator_credentials AS p ON p.creator_id = c.id
        ${firstChannel}
        WHERE c.email = ?
      `, [email]);
      if (!await passwordMatches(password, row?.password_verifier)) return null;
      const session = makeSession(row.creator_id, Date.now());
      const [, inserted] = await db.batch([session.prune, session.insert]);
      if (!inserted.results.length) return null;
      return { token: session.token, expiresAt: session.expiresAt, ...profile(row) };
    },

    async readSession(token) {
      if (typeof token !== 'string' || !sessionTokenPattern.test(token)) return null;
      const [row] = await db.query(`
        SELECT ${profileFields}
        FROM creator_sessions AS s JOIN creators AS c ON c.id = s.creator_id
        ${firstChannel}
        WHERE s.token_digest = ? AND s.expires_at_ms > ?
      `, [sessionDigest(token), Date.now()]);
      return row ? profile(row) : null;
    },

    async revokeSession(token) {
      if (typeof token !== 'string' || !sessionTokenPattern.test(token)) return;
      await db.query('DELETE FROM creator_sessions WHERE token_digest = ?', [sessionDigest(token)]);
    },

    async deleteAccount(token, password) {
      if (typeof token !== 'string' || !sessionTokenPattern.test(token)) {
        throw new CreatorAuthError(401, 'Sign in to delete your creator account.');
      }
      if (!validPasswordSize(password)) throw new CreatorAuthError(403, 'Enter your current password.');

      const digest = sessionDigest(token);
      const [credential] = await db.query(`
        SELECT p.password_verifier FROM creator_sessions AS s
        JOIN creator_credentials AS p ON p.creator_id = s.creator_id
        WHERE s.token_digest = ? AND s.expires_at_ms > ?
      `, [digest, Date.now()]);
      if (!credential) throw new CreatorAuthError(401, 'Sign in to delete your creator account.');
      if (!await passwordMatches(password, credential.password_verifier)) {
        throw new CreatorAuthError(403, 'The current password is incorrect.');
      }

      const confirmedAccount = `
        FROM creators AS c
        JOIN creator_sessions AS s ON s.creator_id = c.id
        JOIN creator_credentials AS p ON p.creator_id = c.id
        WHERE s.token_digest = ? AND s.expires_at_ms > ? AND p.password_verifier = ?
      `;
      const hasManagedStorage = `
        (c.managed_allocated_bytes > 0 OR EXISTS (
          SELECT 1 FROM media_items AS m JOIN channels AS ch ON ch.id = m.channel_id
          WHERE ch.creator_id = c.id AND m.source_kind = 'r2'
        ))
      `;
      const removableAccount = `SELECT c.id ${confirmedAccount} AND NOT ${hasManagedStorage}`;
      const removableChannels = `SELECT id FROM channels WHERE creator_id IN (${removableAccount})`;
      const params = [digest, Date.now(), credential.password_verifier];
      const [, eligibility, , , , deleted] = await db.batch([
        // The folder tree can contain nested parents in an arbitrary deletion order.
        { sql: 'PRAGMA defer_foreign_keys = ON' },
        { sql: `SELECT ${hasManagedStorage} AS storageBlocked ${confirmedAccount}`, params },
        { sql: `DELETE FROM media_items WHERE channel_id IN (${removableChannels})`, params },
        { sql: `DELETE FROM folders WHERE channel_id IN (${removableChannels})`, params },
        { sql: `DELETE FROM channels WHERE creator_id IN (${removableAccount})`, params },
        { sql: `DELETE FROM creators WHERE id IN (${removableAccount}) RETURNING id`, params },
      ]);
      if (deleted.results.length) return;
      if (eligibility.results[0]?.storageBlocked) {
        throw new CreatorAuthError(409, 'Remove your hosted media before deleting this account.');
      }
      throw new CreatorAuthError(401, 'Sign in to delete your creator account.');
    },
  };
}
