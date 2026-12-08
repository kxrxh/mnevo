SELECT id, title, kind, raw_bytes, stored_bytes,
       EXISTS(SELECT 1 FROM thumbnails WHERE clip_id = clips.id) AS has_thumbnail
FROM clips
WHERE id < ?1
ORDER BY id DESC
LIMIT ?2;
