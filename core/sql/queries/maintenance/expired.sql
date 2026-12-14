DELETE FROM clips INDEXED BY clips_expiry WHERE pinned = 0 AND captured_at <= unixepoch() - ?1 * 86400;
