CREATE TABLE creator_credentials (
  creator_id TEXT PRIMARY KEY NOT NULL REFERENCES creators(id) ON DELETE CASCADE,
  password_verifier TEXT NOT NULL CHECK (length(password_verifier) BETWEEN 80 AND 256)
) STRICT;

CREATE TABLE creator_sessions (
  token_digest TEXT PRIMARY KEY NOT NULL
    CHECK (length(token_digest) = 64 AND token_digest NOT GLOB '*[^a-f0-9]*'),
  creator_id TEXT NOT NULL REFERENCES creators(id) ON DELETE CASCADE,
  created_at_ms INTEGER NOT NULL CHECK (created_at_ms > 0),
  expires_at_ms INTEGER NOT NULL CHECK (expires_at_ms > created_at_ms)
) STRICT;

CREATE INDEX creator_sessions_by_creator ON creator_sessions (creator_id);
CREATE INDEX creator_sessions_by_expiry ON creator_sessions (expires_at_ms);

ALTER TABLE media_items ADD COLUMN playback_permission_at_ms INTEGER
  CHECK (playback_permission_at_ms IS NULL OR
    (source_kind = 'external' AND playback_permission_at_ms >= created_at_ms));
