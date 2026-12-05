import { randomUUID } from 'node:crypto';
import { isIP } from 'node:net';
import { CreatorAuthError } from './creator-auth.mjs';

const localSuffixes = /(?:^|\.)(?:localhost|local|internal|test|invalid|example|onion|home|lan)$/;
const mediaTypes = new Map([
  ['mp4', 'video/mp4'],
  ['m4v', 'video/mp4'],
  ['webm', 'video/webm'],
  ['m3u8', 'application/vnd.apple.mpegurl'],
]);

function readSource(input) {
  if (typeof input !== 'string' || input.length > 2048) {
    throw new CreatorAuthError(400, 'Enter a direct HTTPS video URL.');
  }
  let source;
  try {
    source = new URL(input);
  } catch {
    throw new CreatorAuthError(400, 'Enter a direct HTTPS video URL.');
  }
  const hostname = source.hostname.replace(/^\[|\]$/g, '').replace(/\.$/, '');
  if (source.protocol !== 'https:' || source.username || source.password || !hostname.includes('.') ||
      isIP(hostname) || localSuffixes.test(hostname) || source.port) {
    throw new CreatorAuthError(400, 'Use a direct HTTPS video from a public hosting domain.');
  }
  const extension = /\.([a-z0-9]+)$/i.exec(source.pathname)?.[1].toLowerCase();
  const mimeType = mediaTypes.get(extension);
  if (!mimeType) {
    throw new CreatorAuthError(400, 'Use a direct MP4, WebM, or HLS video URL.');
  }
  source.hash = '';
  if (source.href.length > 2048) throw new CreatorAuthError(400, 'Enter a shorter video URL.');
  return { sourceUrl: source.href, mimeType };
}

const fields = `m.id, m.title, m.source_locator AS sourceUrl, m.created_at_ms AS createdAt, m.mime_type AS mimeType`;
export const publicExternalVideo = `m.source_kind = 'external' AND m.status = 'ready'
  AND (m.expires_at_ms IS NULL OR m.expires_at_ms > ?)`;
export const visibleExternalVideo = `${publicExternalVideo}
  AND m.moderation_hidden_at_ms IS NULL AND channel.moderation_hidden_at_ms IS NULL`;
const qualityHeights = new Set(['240', '360', '720', '1080', '2160', '4320']);

function readQualities(input) {
  if (input === undefined) return [];
  if (!input || typeof input !== 'object' || Array.isArray(input)) {
    throw new CreatorAuthError(400, 'Choose valid video qualities.');
  }
  return Object.entries(input).map(([height, url]) => {
    if (!qualityHeights.has(height)) throw new CreatorAuthError(400, 'Choose a supported video quality.');
    const source = readSource(url);
    if (!['video/mp4', 'video/webm'].includes(source.mimeType)) {
      throw new CreatorAuthError(400, 'Quality links must point to an MP4 or WebM file.');
    }
    return { height: Number(height), ...source };
  });
}

export function createExternalMedia(db, { qualityEnabled = false, moderationEnabled = false } = {}) {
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

    async addExternalMedia(creatorId, {
      title: inputTitle, sourceUrl: inputSource, playbackPermission, qualitySources: inputQualities,
    }) {
      const title = typeof inputTitle === 'string' ? inputTitle.trim() : '';
      if (!title || title.length > 240) throw new CreatorAuthError(400, 'Enter a title up to 240 characters.');
      if (playbackPermission !== true) {
        throw new CreatorAuthError(400, 'Confirm you have permission to share and play this video.');
      }
      const { sourceUrl, mimeType } = readSource(inputSource);
      if (!qualityEnabled && inputQualities !== undefined) {
        throw new CreatorAuthError(400, 'Additional video qualities are currently unavailable.');
      }
      const qualitySources = readQualities(inputQualities);
      const id = randomUUID();
      const createdAt = Date.now();
      const qualityColumn = qualityEnabled ? ', quality_sources' : '';
      const qualityValue = qualityEnabled ? ', ?' : '';
      const qualityParams = qualityEnabled ? [qualitySources.length ? JSON.stringify(qualitySources) : null] : [];
      const [media] = await db.query(`
        INSERT INTO media_items (id, channel_id, title, source_kind, source_locator, mime_type, created_at_ms, playback_permission_at_ms${qualityColumn})
        SELECT ?, id, ?, 'external', ?, ?, ?, ?${qualityValue} FROM channels WHERE creator_id = ? ORDER BY id LIMIT 1
        RETURNING id
      `, [id, title, sourceUrl, mimeType, createdAt, createdAt, ...qualityParams, creatorId]);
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
      const channelField = moderationEnabled ? ', channel.id AS channelId' : '';
      const qualityField = qualityEnabled ? ', m.quality_sources AS storedQualities' : '';
      const [media] = await db.query(`
        SELECT ${fields}, channel.display_name AS channelName${channelField}${qualityField}
        FROM media_items AS m
        JOIN channels AS channel ON channel.id = m.channel_id
        WHERE m.id = ? AND ${moderationEnabled ? visibleExternalVideo : publicExternalVideo}
      `, [mediaId, Date.now()]);
      if (!media) return null;
      const { storedQualities, ...details } = media;
      return storedQualities ? { ...details, qualitySources: JSON.parse(storedQualities) } : details;
    },
  };
}
