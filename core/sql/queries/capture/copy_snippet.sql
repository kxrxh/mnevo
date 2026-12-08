UPDATE clips
SET (pinned, custom_title) = (SELECT pinned, custom_title FROM clips WHERE digest = ?1)
WHERE id = ?2 AND EXISTS(SELECT 1 FROM clips WHERE digest = ?1);
