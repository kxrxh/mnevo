-- Documents for a clip are contiguous and follow clip ID order.
SELECT
    (SELECT min(id) FROM search_docs WHERE clip_id =
        (SELECT min(id) FROM clips WHERE pinned = ?1 AND id < ?2)),
    (SELECT max(id) FROM search_docs WHERE clip_id =
        (SELECT max(id) FROM clips WHERE pinned = ?1 AND id < ?2));
