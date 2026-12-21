-- A subscription can outlive a device. Retain the encrypted token only while
-- Play can renew it or an acknowledgement is due. Deleting a viewer cascades.
CREATE TABLE play_subscriptions (
  token_hash TEXT PRIMARY KEY NOT NULL CHECK (length(token_hash) = 64),
  viewer_id TEXT NOT NULL REFERENCES viewers(id) ON DELETE CASCADE,
  sealed_token TEXT,
  base_plan_id TEXT NOT NULL CHECK (base_plan_id IN ('monthly','three-months','six-months','annual')),
  play_state TEXT NOT NULL,
  expires_at_ms INTEGER,
  verified_at_ms INTEGER NOT NULL,
  next_check_ms INTEGER,
  linked_hash TEXT CHECK (linked_hash <> token_hash),
  revision TEXT NOT NULL,
  CHECK ((next_check_ms IS NULL) = (sealed_token IS NULL))
) STRICT;
CREATE INDEX play_by_viewer ON play_subscriptions(viewer_id, expires_at_ms DESC);
CREATE INDEX play_reconcile ON play_subscriptions(next_check_ms) WHERE next_check_ms IS NOT NULL;
CREATE INDEX play_replacements ON play_subscriptions(linked_hash) WHERE linked_hash IS NOT NULL;
