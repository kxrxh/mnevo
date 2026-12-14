SELECT r.id, r.clip_id, r.item, c.title
FROM reps r JOIN clips c ON c.id = r.clip_id
WHERE r.kind = 'public.file-url';
