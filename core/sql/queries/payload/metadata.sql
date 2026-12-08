SELECT id, codec, raw_size,
       CASE WHEN typeof(data) = 'blob' THEN length(data) ELSE -1 END AS stored_size
FROM reps
WHERE clip_id = ?1 AND item = ?2 AND kind = ?3;
