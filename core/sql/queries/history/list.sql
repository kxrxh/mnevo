SELECT id, COALESCE(custom_title, title) AS title, kind, raw_bytes, stored_bytes,
       pinned, custom_title,
       EXISTS(SELECT 1 FROM thumbnails WHERE clip_id = clips.id) AS has_thumbnail
FROM clips
WHERE (pinned, id) < (?1, ?2)
ORDER BY pinned DESC, id DESC
LIMIT ?3;
