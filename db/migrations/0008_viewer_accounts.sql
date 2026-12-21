-- A viewer can subscribe without receiving Creator Studio upload privileges.
CREATE TABLE viewers (
  id TEXT PRIMARY KEY NOT NULL,
  email TEXT NOT NULL UNIQUE COLLATE NOCASE,
  display_name TEXT NOT NULL,
  password_verifier TEXT NOT NULL,
  created_at_ms INTEGER NOT NULL
) STRICT;

CREATE TABLE viewer_sessions (
  token_digest TEXT PRIMARY KEY NOT NULL,
  viewer_id TEXT NOT NULL REFERENCES viewers(id) ON DELETE CASCADE,
  created_at_ms INTEGER NOT NULL,
  expires_at_ms INTEGER NOT NULL CHECK (expires_at_ms > created_at_ms)
) STRICT;
CREATE INDEX viewer_sessions_by_viewer ON viewer_sessions(viewer_id, created_at_ms DESC);
CREATE INDEX viewer_sessions_by_expiry ON viewer_sessions(expires_at_ms);
