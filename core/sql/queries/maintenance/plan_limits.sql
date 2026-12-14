-- Expired and individually oversized items are discarded before applying both budgets.
WITH eligible AS (
    SELECT row_number() OVER (ORDER BY id DESC) AS position,
           SUM(content_bytes) OVER (ORDER BY id DESC ROWS UNBOUNDED PRECEDING) AS used
    FROM clips WHERE pinned = 0
        AND (?3 = 0 OR captured_at > unixepoch() - ?3 * 86400)
        AND (?2 = 0 OR content_bytes <= ?2)
)
SELECT (SELECT COUNT(*) FROM clips WHERE pinned = 0) - COUNT(*) FROM eligible
WHERE (?1 = 0 OR position <= ?1) AND (?2 = 0 OR used <= ?2);
