ALTER TABLE media_items ADD COLUMN moderation_hidden_at_ms INTEGER
  CHECK (moderation_hidden_at_ms IS NULL OR moderation_hidden_at_ms > 0);

ALTER TABLE channels ADD COLUMN moderation_hidden_at_ms INTEGER
  CHECK (moderation_hidden_at_ms IS NULL OR moderation_hidden_at_ms > 0);

CREATE TABLE moderation_reports (
  id TEXT PRIMARY KEY NOT NULL,
  target TEXT NOT NULL CHECK (target IN ('video', 'channel')),
  channel_id TEXT NOT NULL REFERENCES channels(id) ON DELETE CASCADE,
  media_id TEXT REFERENCES media_items(id) ON DELETE CASCADE,
  witness_media_id TEXT REFERENCES media_items(id) ON DELETE SET NULL,
  target_id TEXT GENERATED ALWAYS AS (coalesce(media_id, channel_id)) STORED,
  reason TEXT NOT NULL CHECK (reason IN (
    'sexual-content', 'child-safety', 'violence', 'harassment', 'copyright', 'spam', 'other'
  )),
  details TEXT NOT NULL DEFAULT '' CHECK (length(details) <= 500),
  reporter_key TEXT NOT NULL CHECK (length(reporter_key) = 64 AND reporter_key NOT GLOB '*[^a-f0-9]*'),
  created_at_ms INTEGER NOT NULL CHECK (created_at_ms > 0),
  utc_day INTEGER GENERATED ALWAYS AS (CAST(created_at_ms / 86400000 AS INTEGER)) STORED,
  resolved_at_ms INTEGER CHECK (resolved_at_ms IS NULL OR resolved_at_ms >= created_at_ms),
  CHECK ((target = 'video' AND media_id IS NOT NULL AND witness_media_id IS NULL)
    OR (target = 'channel' AND media_id IS NULL)),
  UNIQUE (target, target_id, reporter_key, utc_day)
) STRICT;

CREATE INDEX moderation_reports_by_status ON moderation_reports (resolved_at_ms, created_at_ms DESC, id DESC);
CREATE INDEX moderation_reports_by_reporter ON moderation_reports (reporter_key, created_at_ms);
CREATE INDEX moderation_reports_by_time ON moderation_reports (created_at_ms);
CREATE INDEX moderation_reports_by_channel ON moderation_reports (channel_id);
CREATE INDEX moderation_reports_by_video ON moderation_reports (media_id);
CREATE INDEX moderation_reports_by_witness ON moderation_reports (witness_media_id);
