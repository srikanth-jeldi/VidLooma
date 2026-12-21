import { randomBytes, randomUUID } from 'node:crypto';
import {
  CreatorAuthError as AuthError, makePasswordVerifier, normalizeEmail,
  passwordMatches, sessionDigest, validPasswordSize,
} from './creator-auth.mjs';
import { D1QueryError } from './d1.mjs';

export const viewerSessionSeconds = 30 * 24 * 60 * 60;
const validToken = token => typeof token === 'string' && /^[0-9a-f]{64}$/.test(token);
const profile = row => ({ id: row.id, email: row.email, displayName: row.display_name });
const sessionQuery = `FROM viewers v JOIN viewer_sessions s ON s.viewer_id = v.id
  WHERE s.token_digest = ? AND s.expires_at_ms > ?`;

export function createViewerAuth(db, now = Date.now) {
  async function issueSession(viewer, registration = []) {
    const token = randomBytes(32).toString('hex');
    const created = now();
    const result = await db.batch([
      ...registration,
      { sql: 'DELETE FROM viewer_sessions WHERE expires_at_ms <= ?', params: [created] },
      { sql: `DELETE FROM viewer_sessions WHERE token_digest IN (
          SELECT token_digest FROM viewer_sessions WHERE viewer_id = ?
          ORDER BY created_at_ms DESC, token_digest LIMIT -1 OFFSET 9)`, params: [viewer.id] },
      { sql: `INSERT INTO viewer_sessions (token_digest, viewer_id, created_at_ms, expires_at_ms)
          SELECT ?, id, ?, ? FROM viewers WHERE id = ? RETURNING viewer_id`,
        params: [sessionDigest(token), created, created + viewerSessionSeconds * 1000, viewer.id] },
    ]);
    if (!result.at(-1).results?.length) throw new AuthError(401, 'Sign in again to continue.');
    return { viewer, token };
  }

  return {
    async register({ email: input, displayName: name, password }) {
      const email = normalizeEmail(input);
      const displayName = typeof name === 'string' ? name.trim() : '';
      if (!email || !displayName || displayName.length > 80 || /[\x00-\x1f\x7f]/.test(displayName)) {
        throw new AuthError(400, 'Enter a valid email and a name up to 80 characters.');
      }
      const verifier = await makePasswordVerifier(password);
      const id = randomUUID();
      try {
        return await issueSession({ id, email, displayName }, [{
          sql: 'INSERT INTO viewers (id, email, display_name, password_verifier, created_at_ms) VALUES (?, ?, ?, ?, ?)',
          params: [id, email, displayName, verifier, now()],
        }]);
      } catch (error) {
        if (error instanceof D1QueryError && error.duplicate) {
          throw new AuthError(409, 'This email is already in use. Sign in to continue.');
        }
        throw error;
      }
    },

    async login({ email: input, password }) {
      const email = normalizeEmail(input);
      if (email && validPasswordSize(password)) {
        const [row] = await db.query('SELECT id, email, display_name, password_verifier FROM viewers WHERE email = ?', [email]);
        if (await passwordMatches(password, row?.password_verifier)) return issueSession(profile(row));
      }
      throw new AuthError(401, 'Incorrect email or password.');
    },

    async read(token) {
      if (!validToken(token)) return null;
      const [row] = await db.query('SELECT v.id, v.email, v.display_name ' + sessionQuery, [sessionDigest(token), now()]);
      return row ? profile(row) : null;
    },

    async revoke(token) {
      if (validToken(token)) await db.query('DELETE FROM viewer_sessions WHERE token_digest = ?', [sessionDigest(token)]);
    },

    async remove(token, password) {
      if (!validToken(token)) throw new AuthError(401, 'Sign in to delete your viewer account.');
      if (!validPasswordSize(password)) throw new AuthError(403, 'Enter your current password.');
      const digest = sessionDigest(token);
      const [row] = await db.query('SELECT v.password_verifier ' + sessionQuery, [digest, now()]);
      if (!row) throw new AuthError(401, 'Sign in to delete your viewer account.');
      if (!await passwordMatches(password, row.password_verifier)) throw new AuthError(403, 'Incorrect password.');
      // Recheck the session and credential at deletion, including any intervening logout.
      const deleted = await db.query(`DELETE FROM viewers WHERE id IN (SELECT v.id ${sessionQuery}
        AND v.password_verifier = ?) RETURNING id`, [digest, now(), row.password_verifier]);
      if (!deleted.length) throw new AuthError(401, 'Sign in to delete your viewer account.');
    },
  };
}
