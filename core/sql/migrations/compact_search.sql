DROP TRIGGER IF EXISTS delete_search;
DROP TABLE search;

CREATE VIRTUAL TABLE search
    USING fts5(title, body, content='', contentless_delete=1, detail=none);

CREATE TRIGGER delete_search BEFORE DELETE ON reps BEGIN
    DELETE FROM search WHERE rowid = old.id;
END;
