SELECT data FROM thumbnails
WHERE clip_id = ?1 AND typeof(data) = 'blob' AND length(data) <= ?2;
