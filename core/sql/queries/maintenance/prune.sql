DELETE FROM clips
WHERE pinned = 0 AND id < (
    SELECT id FROM clips WHERE pinned = 0 ORDER BY id DESC LIMIT 1 OFFSET ?1
);
