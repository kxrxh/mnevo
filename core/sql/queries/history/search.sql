-- Limit lightweight page keys before loading titles and probing thumbnails.
SELECT id, COALESCE(custom_title, title) AS title, kind, raw_bytes, stored_bytes,
       pinned, custom_title,
       EXISTS(SELECT 1 FROM thumbnails WHERE clip_id = clips.id) AS has_thumbnail
FROM clips
WHERE id IN (
    SELECT id
    FROM clips
    WHERE (pinned, id) < (?1, ?2)
      AND id IN (
          SELECT clip_id FROM reps
          WHERE id IN (SELECT rowid FROM search WHERE search MATCH ?3)
          UNION ALL
          SELECT rowid FROM snippet_names WHERE snippet_names MATCH ?3
      )
    ORDER BY pinned DESC, id DESC
    LIMIT ?4
)
ORDER BY pinned DESC, id DESC;
