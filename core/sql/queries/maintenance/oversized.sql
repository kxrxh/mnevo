DELETE FROM clips INDEXED BY clips_size WHERE pinned = 0 AND content_bytes > ?1;
