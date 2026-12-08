SELECT r.id, c.title, r.kind, r.codec, r.raw_size,
       CASE WHEN r.kind = 'public.utf8-plain-text' THEN r.data ELSE X'' END AS data
FROM reps AS r
JOIN clips AS c ON c.id = r.clip_id;
