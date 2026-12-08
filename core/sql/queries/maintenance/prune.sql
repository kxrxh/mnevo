DELETE FROM clips
WHERE id < (
    SELECT id
    FROM clips
    ORDER BY id DESC
    LIMIT 1 OFFSET ?1
);
