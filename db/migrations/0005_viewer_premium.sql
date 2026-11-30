CREATE TABLE viewer_premium_entitlements (
  creator_id TEXT PRIMARY KEY NOT NULL REFERENCES creators(id) ON DELETE CASCADE,
  access_until_ms INTEGER NOT NULL CHECK (access_until_ms > 0),
  revoked_at_ms INTEGER CHECK (revoked_at_ms IS NULL OR revoked_at_ms > 0)
) STRICT;
