UPDATE clips
SET custom_title = ?2, pinned = CASE WHEN ?2 IS NULL THEN pinned ELSE 1 END
WHERE id = ?1;
