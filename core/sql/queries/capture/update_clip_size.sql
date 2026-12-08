UPDATE clips
SET raw_bytes = raw_bytes + ?1,
    stored_bytes = stored_bytes + ?2
WHERE id = ?3;
