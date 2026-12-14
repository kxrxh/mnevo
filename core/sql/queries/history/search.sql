-- Merge name matches into the descending document stream for one prefix.
-- A clip can appear multiple times, always in adjacent rows.
SELECT search.rowid AS seq, d.clip_id
FROM search CROSS JOIN search_docs d CROSS JOIN clips c
WHERE search MATCH ?1 AND search.rowid BETWEEN ?2 AND ?3
  AND d.id = search.rowid AND c.id = d.clip_id AND c.pinned = ?4
UNION ALL
SELECT (SELECT max(id) FROM search_docs WHERE clip_id = c.id) AS seq, c.id
FROM snippet_names CROSS JOIN clips c
WHERE snippet_names MATCH ?1 AND snippet_names.rowid < ?5
  AND c.id = snippet_names.rowid AND c.pinned = ?4
ORDER BY seq DESC;
