SELECT COUNT(*),
       COALESCE(SUM(raw_bytes), 0),
       COALESCE(SUM(stored_bytes), 0)
FROM clips;
