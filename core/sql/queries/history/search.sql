SELECT id, title, kind, raw_bytes, stored_bytes,
       EXISTS(SELECT 1 FROM thumbnails WHERE clip_id = clips.id) AS has_thumbnail
FROM clips
WHERE id < ?1
  AND id IN (
      SELECT clip_id FROM reps
      WHERE id IN (SELECT rowid FROM search WHERE search MATCH ?2)
  )
ORDER BY id DESC
LIMIT ?3;
