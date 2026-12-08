INSERT INTO snippet_names(rowid, name)
SELECT id, custom_title FROM clips WHERE id = ?1 AND custom_title IS NOT NULL;
