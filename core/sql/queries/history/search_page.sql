SELECT id, COALESCE(custom_title, title) AS title, kind, raw_bytes, stored_bytes,
       pinned, custom_title,
       EXISTS(SELECT 1 FROM thumbnails WHERE clip_id = clips.id) AS has_thumbnail
FROM clips
WHERE id IN (SELECT value FROM json_each(?1))
ORDER BY pinned DESC, id DESC;
