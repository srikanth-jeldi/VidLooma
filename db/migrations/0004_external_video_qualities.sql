CREATE TABLE external_video_qualities (
  media_id TEXT NOT NULL REFERENCES media_items(id) ON DELETE CASCADE,
  resolution INTEGER NOT NULL CHECK (resolution IN (240, 360, 720)),
  source_url TEXT NOT NULL CHECK (length(source_url) BETWEEN 1 AND 2048 AND substr(source_url, 1, 8) = 'https://'),
  PRIMARY KEY (media_id, resolution)
) STRICT;
