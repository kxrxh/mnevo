-- Stop as soon as the oldest unpinned items free enough bytes.
DELETE FROM clips WHERE pinned = 0 AND id <= (
    SELECT id FROM (
        SELECT id, SUM(content_bytes) OVER (ORDER BY id ROWS UNBOUNDED PRECEDING) AS freed
        FROM clips WHERE pinned = 0
    ) WHERE freed >= ?1 LIMIT 1
);
