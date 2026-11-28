import { randomUUID } from 'node:crypto';
import { isIP } from 'node:net';
import { CreatorAuthError } from './creator-auth.mjs';

const localSuffixes = /(?:^|\.)(?:localhost|local|internal|test|invalid|example|onion|home|lan)$/;
const mediaTypes = new Map([
  ['mp4', 'video/mp4'],
  ['m4v', 'video/mp4'],
  ['webm', 'video/webm'],
  ['m3u8', 'application/vnd.apple.mpegurl'],
  ['pdf', 'application/pdf'],
  ['png', 'image/png'],
  ['jpg', 'image/jpeg'],
  ['jpeg', 'image/jpeg'],
  ['webp', 'image/webp'],
  ['zip', 'application/zip'],
]);

function readSource(input) {
  if (typeof input !== 'string' || input.length > 2048) {
    throw new CreatorAuthError(400, 'Enter a direct HTTPS file URL.');
  }
  let source;
  try {
    source = new URL(input);
  } catch {
    throw new CreatorAuthError(400, 'Enter a direct HTTPS file URL.');
  }
  const hostname = source.hostname.replace(/^\[|\]$/g, '').replace(/\.$/, '');
  if (source.protocol !== 'https:' || source.username || source.password || !hostname.includes('.') ||
      isIP(hostname) || localSuffixes.test(hostname) || source.port) {
    throw new CreatorAuthError(400, 'Use a direct HTTPS file from a public hosting domain.');
  }
  const extension = /\.([a-z0-9]+)$/i.exec(source.pathname)?.[1].toLowerCase();
  const mimeType = mediaTypes.get(extension);
  if (!mimeType) {
    throw new CreatorAuthError(400, 'Use an MP4, WebM, HLS, PDF, PNG, JPEG, WebP, or ZIP URL.');
  }
  source.hash = '';
  if (source.href.length > 2048) throw new CreatorAuthError(400, 'Enter a shorter video URL.');
  return { sourceUrl: source.href, mimeType };
}

const fields = `m.id, m.title, m.source_locator AS sourceUrl, m.created_at_ms AS createdAt, m.mime_type AS mimeType`;

export function createExternalMedia(db) {
  return {
    async listExternalMedia(creatorId, { folderId, offset = 0 } = {}) {
      const folderFilter = folderId === null ? ' AND m.folder_id IS NULL'
        : folderId === undefined ? '' : ' AND m.folder_id = ?';
      const params = typeof folderId === 'string' ? [creatorId, folderId, offset] : [creatorId, offset];
      return await db.query(`
        SELECT ${fields}, m.folder_id AS folderId
        FROM media_items AS m JOIN channels AS c ON c.id = m.channel_id
        WHERE c.creator_id = ? AND m.source_kind = 'external' AND m.status = 'ready'${folderFilter}
        ORDER BY m.created_at_ms DESC, m.id DESC LIMIT 51 OFFSET ?
      `, params);
    },

    async addExternalMedia(creatorId, { title: inputTitle, sourceUrl: inputSource, playbackPermission, quality240, quality360, quality720 }) {
      const title = typeof inputTitle === 'string' ? inputTitle.trim() : '';
      if (!title || title.length > 240) throw new CreatorAuthError(400, 'Enter a title up to 240 characters.');
      if (playbackPermission !== true) {
        throw new CreatorAuthError(400, 'Confirm you have permission to share this file.');
      }
      const { sourceUrl, mimeType } = readSource(inputSource);
      const id = randomUUID();
      const createdAt = Date.now();
      const qualities = [[240, quality240], [360, quality360], [720, quality720]]
        .filter(([, url]) => url !== undefined && url !== '')
        .map(([resolution, url]) => {
          const variant = readSource(url);
          if (!mimeType.startsWith('video/') || !variant.mimeType.startsWith('video/')) {
            throw new CreatorAuthError(400, 'Quality options require direct MP4 or WebM video URLs.');
          }
          return { resolution, sourceUrl: variant.sourceUrl };
        });

      const insert = {
        sql: `INSERT INTO media_items (id, channel_id, title, source_kind, source_locator, mime_type, created_at_ms, playback_permission_at_ms)
          SELECT ?, id, ?, 'external', ?, ?, ?, ? FROM channels WHERE creator_id = ? ORDER BY id LIMIT 1 RETURNING id`,
        params: [id, title, sourceUrl, mimeType, createdAt, createdAt, creatorId],
      };
      let media;
      if (qualities.length) {
        const [created] = await db.batch([
          insert,
          ...qualities.map(variant => ({
            sql: `INSERT INTO external_video_qualities (media_id, resolution, source_url)
              SELECT id, ?, ? FROM media_items WHERE id = ?`,
            params: [variant.resolution, variant.sourceUrl, id],
          })),
        ]);
        [media] = created.results || [];
      } else {
        [media] = await db.query(insert.sql, insert.params);
      }
      if (!media) throw new CreatorAuthError(404, 'Creator channel is unavailable.');
      return { id, title, sourceUrl, mimeType, createdAt };
    },

    async deleteExternalMedia(creatorId, mediaId) {
      const rows = await db.query(`
        DELETE FROM media_items
        WHERE id = ? AND source_kind = 'external'
          AND channel_id IN (SELECT id FROM channels WHERE creator_id = ?)
        RETURNING id
      `, [mediaId, creatorId]);
      return rows.length > 0;
    },

    async publicExternalMedia(mediaId) {
      const [media] = await db.query(`
        SELECT ${fields}, (
          SELECT json_group_array(json_object('resolution', q.resolution, 'sourceUrl', q.source_url))
          FROM (
            SELECT resolution, source_url FROM external_video_qualities
            WHERE media_id = m.id ORDER BY resolution
          ) AS q
        ) AS qualityJson
        FROM media_items AS m
        WHERE m.id = ? AND m.source_kind = 'external' AND m.status = 'ready'
          AND (m.expires_at_ms IS NULL OR m.expires_at_ms > ?)
      `, [mediaId, Date.now()]);
      if (!media) return null;
      const { qualityJson, ...details } = media;
      return { ...details, qualities: JSON.parse(qualityJson) };
    },
  };
}
