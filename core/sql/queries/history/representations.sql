SELECT item, kind
FROM reps
WHERE clip_id = ?1
ORDER BY item, kind;
