ALTER TABLE media_items ADD COLUMN quality_sources TEXT CHECK (
  quality_sources IS NULL OR (
    source_kind = 'external' AND length(quality_sources) <= 16000
    AND json_valid(quality_sources) AND json_type(quality_sources) = 'array'
  )
);
