CREATE TABLE folder_shares (
  folder_id TEXT PRIMARY KEY NOT NULL REFERENCES folders(id) ON DELETE CASCADE,
  token TEXT NOT NULL UNIQUE
    CHECK (length(token) = 43 AND token NOT GLOB '*[^a-zA-Z0-9_-]*'),
  created_at_ms INTEGER NOT NULL CHECK (created_at_ms > 0)
) STRICT;
