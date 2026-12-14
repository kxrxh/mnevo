-- Existing FTS rows use representation IDs. Reuse the postings without decoding payloads.
DROP TRIGGER IF EXISTS delete_search;
INSERT INTO search_docs(id, clip_id) SELECT id, clip_id FROM reps;
