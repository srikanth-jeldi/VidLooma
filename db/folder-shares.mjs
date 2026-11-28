import { randomBytes } from 'node:crypto';
import { CreatorAuthError } from './creator-auth.mjs';

const idPattern = /^[a-f0-9]{8}(?:-[a-f0-9]{4}){3}-[a-f0-9]{12}$/i;
const shareTokenPattern = /^[A-Za-z0-9_-]{43}$/;
const pageSize = 100;

function creatorFolderId(value) {
  if (typeof value !== 'string' || !idPattern.test(value)) {
    throw new CreatorAuthError(400, 'Select a valid folder.');
  }
  return value.toLowerCase();
}

const findOwnedShare = [
  'SELECT s.token, s.created_at_ms AS createdAt',
  'FROM folder_shares AS s JOIN folders AS f ON f.id = s.folder_id',
  'JOIN channels AS c ON c.id = f.channel_id',
  'WHERE s.folder_id = ? AND c.creator_id = ?',
].join(' ');

export function createFolderShares(db) {
  return {
    async getFolderShare(creatorId, inputFolderId) {
      const folderId = creatorFolderId(inputFolderId);
      const [share] = await db.query(findOwnedShare, [folderId, creatorId]);
      return share || null;
    },

    async enableFolderShare(creatorId, inputFolderId) {
      const folderId = creatorFolderId(inputFolderId);
      const [created] = await db.query(
        'INSERT INTO folder_shares (folder_id, token, created_at_ms) ' +
        'SELECT f.id, ?, ? FROM folders AS f JOIN channels AS c ON c.id = f.channel_id ' +
        'WHERE f.id = ? AND c.creator_id = ? ' +
        'ON CONFLICT (folder_id) DO NOTHING RETURNING token, created_at_ms AS createdAt',
        [randomBytes(32).toString('base64url'), Date.now(), folderId, creatorId],
      );
      if (created) return created;

      const [existing] = await db.query(findOwnedShare, [folderId, creatorId]);
      if (existing) return existing;
      throw new CreatorAuthError(404, 'Folder is unavailable.');
    },

    async disableFolderShare(creatorId, inputFolderId) {
      const folderId = creatorFolderId(inputFolderId);
      const [deleted] = await db.query(
        'DELETE FROM folder_shares WHERE folder_id IN (' +
        'SELECT f.id FROM folders AS f JOIN channels AS c ON c.id = f.channel_id ' +
        'WHERE f.id = ? AND c.creator_id = ?) RETURNING folder_id',
        [folderId, creatorId],
      );
      return Boolean(deleted);
    },

    async publicFolderShare(token, folderId = null, { folderOffset = 0, videoOffset = 0 } = {}) {
      if (typeof token !== 'string' || !shareTokenPattern.test(token)) return null;
      if (folderId !== null && (typeof folderId !== 'string' || !idPattern.test(folderId))) return null;
      for (const offset of [folderOffset, videoOffset]) {
        if (!Number.isSafeInteger(offset) || offset < 0) throw new CreatorAuthError(400, 'Invalid folder page.');
      }

      const rows = await db.query(
        [
          'WITH RECURSIVE shared_root AS (',
          '  SELECT f.id, f.channel_id FROM folder_shares AS s JOIN folders AS f ON f.id = s.folder_id WHERE s.token = ?',
          '), selected AS (',
          "  SELECT f.id, f.name, f.parent_id, f.channel_id, r.id AS root_id",
          '  FROM folders AS f JOIN shared_root AS r ON r.channel_id = f.channel_id',
          "  WHERE f.id = COALESCE(NULLIF(?, ''), r.id)",
          '), ancestors(id, parent_id, channel_id) AS (',
          '  SELECT id, parent_id, channel_id FROM selected',
          '  UNION',
          '  SELECT f.id, f.parent_id, f.channel_id FROM folders AS f',
          '  JOIN ancestors AS a ON a.parent_id = f.id AND a.channel_id = f.channel_id',
          '), visible AS (',
          '  SELECT * FROM selected AS s WHERE EXISTS (SELECT 1 FROM ancestors AS a WHERE a.id = s.root_id)',
          '), child_folders AS (',
          '  SELECT f.id, f.name FROM folders AS f JOIN visible AS v ON f.channel_id = v.channel_id AND f.parent_id = v.id',
          '  ORDER BY f.name COLLATE NOCASE, f.id LIMIT ? OFFSET ?',
          '), child_videos AS (',
          '  SELECT m.id, m.title, m.mime_type, m.created_at_ms FROM media_items AS m',
          '  JOIN visible AS v ON m.channel_id = v.channel_id AND m.folder_id = v.id',
          "  WHERE m.source_kind = 'external' AND m.status = 'ready' AND m.playback_permission_at_ms IS NOT NULL",
          '    AND (m.expires_at_ms IS NULL OR m.expires_at_ms > ?)',
          '  ORDER BY m.created_at_ms DESC, m.id LIMIT ? OFFSET ?',
          '), listing AS (',
          "  SELECT 'selected' AS rowType, id, name, root_id AS rootFolderId,",
          '    CASE WHEN id = root_id THEN NULL ELSE parent_id END AS parentId, NULL AS mimeType, NULL AS createdAt FROM visible',
          "  UNION ALL SELECT 'folder', id, name, NULL, NULL, NULL, NULL FROM child_folders",
          "  UNION ALL SELECT 'video', id, title, NULL, NULL, mime_type, created_at_ms FROM child_videos",
          ')',
          "SELECT * FROM listing ORDER BY rowType, CASE WHEN rowType = 'folder' THEN name END COLLATE NOCASE, createdAt DESC, id",
        ].join('\n'),
        [token, folderId?.toLowerCase() || '', pageSize + 1, folderOffset, Date.now(), pageSize + 1, videoOffset],
      );

      const selected = rows.find(row => row.rowType === 'selected');
      if (!selected) return null;
      const folders = rows.filter(row => row.rowType === 'folder').map(({ id, name }) => ({ id, name }));
      const videos = rows.filter(row => row.rowType === 'video')
        .map(({ id, name: title, mimeType, createdAt }) => ({ id, title, mimeType, createdAt }));

      return {
        folder: { id: selected.id, name: selected.name, parentId: selected.parentId },
        rootFolderId: selected.rootFolderId,
        folders: folders.slice(0, pageSize),
        videos: videos.slice(0, pageSize),
        nextFolderOffset: folders.length > pageSize ? folderOffset + pageSize : null,
        nextVideoOffset: videos.length > pageSize ? videoOffset + pageSize : null,
      };
    },
  };
}
