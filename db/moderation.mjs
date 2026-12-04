import { createHmac, randomBytes, randomUUID } from 'node:crypto';
import { CreatorAuthError } from './creator-auth.mjs';

const reportReasons = new Set([
  'sexual-content', 'child-safety', 'violence', 'harassment', 'copyright', 'spam', 'other',
]);
const publicVideo = `m.source_kind = 'external' AND m.status = 'ready'
  AND m.moderation_hidden_at_ms IS NULL AND channel.moderation_hidden_at_ms IS NULL
  AND (m.expires_at_ms IS NULL OR m.expires_at_ms > ?)`;

export function createModeration(db, { reportKey = randomBytes(32) } = {}) {
  return {
    async publicMedia(mediaId) {
      const [video] = await db.query(`
        SELECT m.id, m.title, m.source_locator AS sourceUrl, m.created_at_ms AS createdAt,
          m.mime_type AS mimeType, channel.display_name AS channelName, channel.id AS channelId
        FROM media_items AS m JOIN channels AS channel ON channel.id = m.channel_id
        WHERE m.id = ? AND ${publicVideo}
      `, [mediaId, Date.now()]);
      return video || null;
    },

    async report(mediaId, { target = 'video', reason, details = '' }, viewerId) {
      if (!['video', 'channel'].includes(target) || !reportReasons.has(reason) ||
          typeof details !== 'string' || details.length > 500) {
        throw new CreatorAuthError(400, 'Choose a report reason and limit details to 500 characters.');
      }
      const now = Date.now();
      // Keep the signed browser identifier out of the report database.
      const reporterKey = createHmac('sha256', reportKey)
        .update('vidlooma:moderation:').update(viewerId).digest('hex');
      const [inserted] = await db.query(`
        INSERT INTO moderation_reports (id, target, channel_id, media_id, witness_media_id,
          reason, details, reporter_key, created_at_ms)
        SELECT ?, ?, channel.id, CASE WHEN ? = 'video' THEN m.id END,
          CASE WHEN ? = 'channel' THEN m.id END, ?, ?, ?, ?
        FROM media_items AS m JOIN channels AS channel ON channel.id = m.channel_id
        WHERE m.id = ? AND ${publicVideo}
          AND (SELECT count(*) FROM moderation_reports WHERE reporter_key = ? AND created_at_ms >= ?) < 40
          AND (SELECT count(*) FROM moderation_reports WHERE created_at_ms >= ?) < 100
        ON CONFLICT(target, target_id, reporter_key, utc_day) DO NOTHING
        RETURNING id
      `, [randomUUID(), target, target, target, reason, details.trim(), reporterKey, now, mediaId, now,
        reporterKey, now - 3_600_000, now - 60_000]);
      if (inserted) return;

      const [available] = await db.query(`
        SELECT EXISTS (
          SELECT 1 FROM moderation_reports
          WHERE target = ? AND target_id = CASE WHEN ? = 'video' THEN m.id ELSE channel.id END
            AND reporter_key = ? AND utc_day = ?
        ) AS duplicate
        FROM media_items AS m JOIN channels AS channel ON channel.id = m.channel_id
        WHERE m.id = ? AND ${publicVideo}
      `, [target, target, reporterKey, Math.floor(now / 86_400_000), mediaId, now]);
      if (!available) throw new CreatorAuthError(404, 'Video unavailable.');
      if (!available.duplicate) throw new CreatorAuthError(429, 'Too many reports. Try again later.');
    },

    async list({ status, offset }) {
      if (!['pending', 'resolved'].includes(status) || !Number.isSafeInteger(offset) || offset < 0) {
        throw new CreatorAuthError(400, 'Invalid report page.');
      }
      const matchingStatus = status === 'pending' ? 'r.resolved_at_ms IS NULL' : 'r.resolved_at_ms IS NOT NULL';
      const rows = await db.query(`
        SELECT r.id, r.target, r.target_id AS targetId, r.media_id AS mediaId,
          r.witness_media_id AS witnessMediaId, r.channel_id AS channelId, r.reason, r.details,
          r.created_at_ms AS createdAt, r.resolved_at_ms AS resolvedAt, m.title AS videoTitle,
          channel.display_name AS channelName, m.moderation_hidden_at_ms IS NOT NULL AS videoHidden,
          channel.moderation_hidden_at_ms IS NOT NULL AS channelHidden
        FROM moderation_reports AS r JOIN channels AS channel ON channel.id = r.channel_id
        LEFT JOIN media_items AS m ON m.id = coalesce(r.media_id, r.witness_media_id)
        WHERE ${matchingStatus} ORDER BY r.created_at_ms DESC, r.id DESC LIMIT 51 OFFSET ?
      `, [offset]);
      return {
        reports: rows.slice(0, 50).map(row => ({
          ...row, videoHidden: Boolean(row.videoHidden), channelHidden: Boolean(row.channelHidden),
        })),
        hasMore: rows.length > 50,
      };
    },

    async setHidden(kind, id, hidden) {
      if (typeof hidden !== 'boolean') throw new CreatorAuthError(400, 'Choose a valid visibility.');
      const target = kind === 'videos' ? 'media_items' : 'channels';
      const sourceFilter = kind === 'videos' ? " AND source_kind = 'external'" : '';
      const [updated] = await db.query(`
        UPDATE ${target}
        SET moderation_hidden_at_ms = CASE WHEN ? THEN coalesce(moderation_hidden_at_ms, ?) ELSE NULL END
        WHERE id = ?${sourceFilter}
        RETURNING id, moderation_hidden_at_ms AS hiddenAt
      `, [Number(hidden), Date.now(), id]);
      if (!updated) throw new CreatorAuthError(404, 'Content unavailable.');
      return { id: updated.id, hidden: updated.hiddenAt !== null };
    },

    async resolve(id, status) {
      if (status !== 'resolved') throw new CreatorAuthError(400, 'Choose a valid report status.');
      const [updated] = await db.query(`
        UPDATE moderation_reports SET resolved_at_ms = coalesce(resolved_at_ms, max(created_at_ms, CAST(? AS INTEGER)))
        WHERE id = ? RETURNING id, resolved_at_ms AS resolvedAt
      `, [Date.now(), id]);
      if (!updated) throw new CreatorAuthError(404, 'Report unavailable.');
      return { ...updated, status: 'resolved' };
    },
  };
}
