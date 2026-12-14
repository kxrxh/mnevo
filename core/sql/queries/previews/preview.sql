SELECT data, codec FROM previews
WHERE clip_id = ?1 AND typeof(data) = 'blob' AND (
    (kind = 'image' AND codec = 0 AND length(data) <= ?2) OR
    (kind = 'text' AND codec = 0 AND length(data) <= ?3) OR
    (kind = 'text' AND codec = 1 AND length(data) <= ?4)
);
