PRAGMA foreign_keys=ON;
PRAGMA secure_delete=ON;
PRAGMA journal_mode=DELETE;
-- EXTRA also syncs journal deletion for durable rollback-journal commits.
PRAGMA synchronous=EXTRA;
PRAGMA cache_size=-2048;
PRAGMA mmap_size=0;
PRAGMA temp_store=FILE;

-- One summary and content digest per captured clipboard change.
CREATE TABLE IF NOT EXISTS clips (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    title TEXT NOT NULL,
    kind TEXT NOT NULL,
    pinned INTEGER NOT NULL DEFAULT 0 CHECK(pinned IN (0, 1)),
    custom_title TEXT,
    digest BLOB UNIQUE,
    raw_bytes INTEGER NOT NULL DEFAULT 0,
    stored_bytes INTEGER NOT NULL DEFAULT 0
);

CREATE INDEX IF NOT EXISTS clips_pin_order ON clips(pinned DESC, id DESC);

-- Original pasteboard formats: codec 0 is raw, codec 1 is lossless Zstd.
CREATE TABLE IF NOT EXISTS reps (
    id INTEGER PRIMARY KEY,
    clip_id INTEGER NOT NULL REFERENCES clips(id) ON DELETE CASCADE,
    item INTEGER NOT NULL,
    kind TEXT NOT NULL,
    codec INTEGER NOT NULL,
    raw_size INTEGER NOT NULL,
    data BLOB NOT NULL,
    UNIQUE(clip_id,item,kind)
);

-- Display assets can be read without loading the original payloads.
CREATE TABLE IF NOT EXISTS thumbnails (
    clip_id INTEGER PRIMARY KEY REFERENCES clips(id) ON DELETE CASCADE,
    data BLOB NOT NULL
);

CREATE TABLE IF NOT EXISTS previews (
    clip_id INTEGER PRIMARY KEY REFERENCES clips(id) ON DELETE CASCADE,
    kind TEXT NOT NULL,
    detail TEXT NOT NULL,
    data BLOB NOT NULL,
    codec INTEGER NOT NULL DEFAULT 0
);

-- Store only search tokens here; original searchable text remains in reps.
CREATE VIRTUAL TABLE IF NOT EXISTS search
    USING fts5(title,body,content='',contentless_delete=1,detail=none);

-- A large text representation can span multiple bounded FTS inserts.
CREATE TABLE IF NOT EXISTS search_docs (
    id INTEGER PRIMARY KEY,
    clip_id INTEGER NOT NULL REFERENCES clips(id) ON DELETE CASCADE
);
CREATE INDEX IF NOT EXISTS search_docs_clip ON search_docs(clip_id);
CREATE TRIGGER IF NOT EXISTS delete_search_doc BEFORE DELETE ON search_docs BEGIN
    DELETE FROM search WHERE rowid=old.id;
END;

-- Names have their own small index so renaming never reloads clipboard payloads.
CREATE VIRTUAL TABLE IF NOT EXISTS snippet_names
    USING fts5(name, content='', contentless_delete=1, detail=none);

CREATE TRIGGER IF NOT EXISTS delete_snippet_name BEFORE DELETE ON clips BEGIN
    DELETE FROM snippet_names WHERE rowid = old.id;
END;
