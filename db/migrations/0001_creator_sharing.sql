CREATE TABLE creators (
  id TEXT PRIMARY KEY NOT NULL CHECK (length(id) BETWEEN 1 AND 128),
  email TEXT NOT NULL COLLATE NOCASE UNIQUE
    CHECK (length(trim(email)) BETWEEN 3 AND 254 AND email = trim(email)),
  display_name TEXT NOT NULL CHECK (length(trim(display_name)) BETWEEN 1 AND 120),
  managed_quota_bytes INTEGER NOT NULL DEFAULT 0 CHECK (managed_quota_bytes >= 0),
  managed_allocated_bytes INTEGER NOT NULL DEFAULT 0
    CHECK (managed_allocated_bytes BETWEEN 0 AND managed_quota_bytes),
  created_at_ms INTEGER NOT NULL CHECK (created_at_ms > 0)
) STRICT;

CREATE TABLE channels (
  id TEXT PRIMARY KEY NOT NULL CHECK (length(id) BETWEEN 1 AND 128),
  creator_id TEXT NOT NULL REFERENCES creators(id) ON DELETE RESTRICT,
  slug TEXT NOT NULL UNIQUE
    CHECK (length(slug) BETWEEN 1 AND 80 AND slug NOT GLOB '*[^a-z0-9-]*'),
  display_name TEXT NOT NULL CHECK (length(trim(display_name)) BETWEEN 1 AND 120),
  created_at_ms INTEGER NOT NULL CHECK (created_at_ms > 0)
) STRICT;

CREATE INDEX channels_by_creator ON channels (creator_id, id);

CREATE TABLE folders (
  id TEXT PRIMARY KEY NOT NULL CHECK (length(id) BETWEEN 1 AND 128),
  channel_id TEXT NOT NULL REFERENCES channels(id) ON DELETE RESTRICT,
  parent_id TEXT CHECK (parent_id IS NULL OR parent_id <> id),
  name TEXT NOT NULL COLLATE NOCASE CHECK (length(trim(name)) BETWEEN 1 AND 120),
  created_at_ms INTEGER NOT NULL CHECK (created_at_ms > 0),
  UNIQUE (channel_id, id),
  FOREIGN KEY (channel_id, parent_id) REFERENCES folders(channel_id, id) ON DELETE RESTRICT
) STRICT;

CREATE UNIQUE INDEX folder_names_at_root ON folders (channel_id, name) WHERE parent_id IS NULL;
CREATE UNIQUE INDEX folder_names_under_parent ON folders (channel_id, parent_id, name) WHERE parent_id IS NOT NULL;

CREATE TABLE managed_storage_pool (
  id INTEGER PRIMARY KEY CHECK (id = 1),
  quota_bytes INTEGER NOT NULL DEFAULT 0 CHECK (quota_bytes >= 0),
  allocated_bytes INTEGER NOT NULL DEFAULT 0 CHECK (allocated_bytes BETWEEN 0 AND quota_bytes)
) STRICT;

INSERT INTO managed_storage_pool (id) VALUES (1);

CREATE TABLE media_items (
  id TEXT PRIMARY KEY NOT NULL CHECK (length(id) BETWEEN 1 AND 128),
  channel_id TEXT NOT NULL REFERENCES channels(id) ON DELETE RESTRICT,
  folder_id TEXT,
  title TEXT NOT NULL CHECK (length(trim(title)) BETWEEN 1 AND 240),
  mime_type TEXT NOT NULL CHECK (length(mime_type) BETWEEN 1 AND 127),
  source_kind TEXT NOT NULL CHECK (source_kind IN ('external', 'r2')),
  source_locator TEXT NOT NULL CHECK (length(source_locator) BETWEEN 1 AND 2048),
  status TEXT NOT NULL DEFAULT 'ready' CHECK (status IN ('pending', 'ready', 'deleting')),
  managed_bytes INTEGER NOT NULL DEFAULT 0,
  created_at_ms INTEGER NOT NULL CHECK (created_at_ms > 0),
  expires_at_ms INTEGER CHECK (expires_at_ms IS NULL OR expires_at_ms > created_at_ms),
  CHECK (
    (source_kind = 'external' AND managed_bytes = 0 AND substr(source_locator, 1, 8) = 'https://')
    OR (source_kind = 'r2' AND managed_bytes > 0)
  ),
  FOREIGN KEY (channel_id, folder_id) REFERENCES folders(channel_id, id) ON DELETE RESTRICT
) STRICT;

CREATE UNIQUE INDEX media_r2_objects ON media_items (source_locator) WHERE source_kind = 'r2';
CREATE INDEX media_by_folder ON media_items (channel_id, folder_id, created_at_ms DESC);
CREATE INDEX media_by_expiry ON media_items (expires_at_ms) WHERE expires_at_ms IS NOT NULL;

CREATE TABLE eligible_playbacks (
  playback_id TEXT PRIMARY KEY NOT NULL CHECK (length(playback_id) BETWEEN 1 AND 128),
  media_id TEXT NOT NULL REFERENCES media_items(id) ON DELETE CASCADE,
  viewer_key TEXT NOT NULL CHECK (length(viewer_key) = 64 AND viewer_key NOT GLOB '*[^a-f0-9]*'),
  started_at_ms INTEGER NOT NULL CHECK (started_at_ms > 0),
  qualified_at_ms INTEGER NOT NULL CHECK (qualified_at_ms >= started_at_ms),
  watched_ms INTEGER NOT NULL CHECK (watched_ms BETWEEN 1 AND qualified_at_ms - started_at_ms),
  utc_day INTEGER GENERATED ALWAYS AS (CAST(qualified_at_ms / 86400000 AS INTEGER)) STORED,
  UNIQUE (media_id, viewer_key, utc_day)
) STRICT;

CREATE INDEX eligible_playbacks_by_day ON eligible_playbacks (media_id, utc_day);

CREATE TRIGGER channel_owner_is_fixed
BEFORE UPDATE OF creator_id ON channels
WHEN NEW.creator_id <> OLD.creator_id
BEGIN
  SELECT RAISE(ABORT, 'channel owner cannot be changed');
END;

CREATE TRIGGER media_storage_identity_is_fixed
BEFORE UPDATE OF channel_id, source_kind, source_locator ON media_items
WHEN NEW.channel_id <> OLD.channel_id
  OR NEW.source_kind <> OLD.source_kind
  OR (NEW.source_kind = 'r2' AND NEW.source_locator <> OLD.source_locator)
BEGIN
  SELECT RAISE(ABORT, 'media storage identity cannot be changed');
END;

CREATE TRIGGER folders_no_parent_cycle_on_insert
AFTER INSERT ON folders
WHEN NEW.parent_id IS NOT NULL
BEGIN
  SELECT RAISE(ABORT, 'folder cannot contain itself') WHERE EXISTS (
    WITH RECURSIVE ancestors(id) AS (
      SELECT NEW.parent_id
      UNION
      SELECT f.parent_id FROM folders AS f JOIN ancestors AS a ON a.id = f.id
      WHERE f.channel_id = NEW.channel_id AND f.parent_id IS NOT NULL
    )
    SELECT 1 FROM ancestors WHERE id = NEW.id
  );
END;

CREATE TRIGGER folders_no_parent_cycle_on_move
AFTER UPDATE OF parent_id ON folders
WHEN NEW.parent_id IS NOT NULL AND NEW.parent_id IS NOT OLD.parent_id
BEGIN
  SELECT RAISE(ABORT, 'folder cannot contain itself') WHERE EXISTS (
    WITH RECURSIVE ancestors(id) AS (
      SELECT NEW.parent_id
      UNION
      SELECT f.parent_id FROM folders AS f JOIN ancestors AS a ON a.id = f.id
      WHERE f.channel_id = NEW.channel_id AND f.parent_id IS NOT NULL
    )
    SELECT 1 FROM ancestors WHERE id = NEW.id
  );
END;

-- Adjustments go through the same checks whether a request reserves, finalizes, or releases bytes.
CREATE TRIGGER reserve_managed_bytes
AFTER INSERT ON media_items
WHEN NEW.source_kind = 'r2'
BEGIN
  SELECT RAISE(ABORT, 'managed storage pool is missing') WHERE NOT EXISTS (
    SELECT 1 FROM managed_storage_pool WHERE id = 1
  );
  UPDATE managed_storage_pool SET allocated_bytes = allocated_bytes + NEW.managed_bytes WHERE id = 1;
  UPDATE creators SET managed_allocated_bytes = managed_allocated_bytes + NEW.managed_bytes
  WHERE id = (SELECT creator_id FROM channels WHERE id = NEW.channel_id);
END;

CREATE TRIGGER resize_managed_bytes
AFTER UPDATE OF managed_bytes ON media_items
WHEN NEW.source_kind = 'r2' AND NEW.managed_bytes <> OLD.managed_bytes
BEGIN
  SELECT RAISE(ABORT, 'managed storage pool is missing') WHERE NOT EXISTS (
    SELECT 1 FROM managed_storage_pool WHERE id = 1
  );
  UPDATE managed_storage_pool
  SET allocated_bytes = allocated_bytes + NEW.managed_bytes - OLD.managed_bytes WHERE id = 1;
  UPDATE creators
  SET managed_allocated_bytes = managed_allocated_bytes + NEW.managed_bytes - OLD.managed_bytes
  WHERE id = (SELECT creator_id FROM channels WHERE id = NEW.channel_id);
END;

CREATE TRIGGER release_managed_bytes
AFTER DELETE ON media_items
WHEN OLD.source_kind = 'r2'
BEGIN
  UPDATE managed_storage_pool SET allocated_bytes = allocated_bytes - OLD.managed_bytes WHERE id = 1;
  UPDATE creators SET managed_allocated_bytes = managed_allocated_bytes - OLD.managed_bytes
  WHERE id = (SELECT creator_id FROM channels WHERE id = OLD.channel_id);
END;
