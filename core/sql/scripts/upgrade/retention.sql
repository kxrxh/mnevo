-- Pre-upgrade entries have no timestamp. Give them a full retention period.
ALTER TABLE clips ADD COLUMN captured_at INTEGER NOT NULL DEFAULT 0;
ALTER TABLE clips ADD COLUMN content_bytes INTEGER NOT NULL DEFAULT 0;
CREATE VIEW clip_sizes AS
SELECT c.id, c.stored_bytes + COALESCE(length(t.data), 0) + COALESCE(length(p.data), 0) AS bytes
FROM clips c
LEFT JOIN thumbnails t ON t.clip_id = c.id
LEFT JOIN previews p ON p.clip_id = c.id;

UPDATE clips SET captured_at = unixepoch(),
    content_bytes = (SELECT bytes FROM clip_sizes WHERE id = clips.id);
CREATE INDEX clips_expiry ON clips(captured_at) WHERE pinned = 0;
CREATE INDEX clips_size ON clips(content_bytes) WHERE pinned = 0;

-- Maintain the unpinned total transactionally to avoid summing history on every copy.
CREATE TABLE history_usage (
    id INTEGER PRIMARY KEY CHECK(id = 1),
    bytes INTEGER NOT NULL CHECK(bytes >= 0)
);
INSERT INTO history_usage SELECT 1, COALESCE(SUM(content_bytes), 0) FROM clips WHERE pinned = 0;

-- The digest is assigned after all representations and display assets are saved.
CREATE TRIGGER measure_capture AFTER UPDATE OF digest ON clips
WHEN OLD.digest IS NULL AND NEW.digest IS NOT NULL BEGIN
    UPDATE clips SET captured_at = unixepoch(),
        content_bytes = (SELECT bytes FROM clip_sizes WHERE id = NEW.id)
    WHERE id = NEW.id;
END;
CREATE TRIGGER update_usage AFTER UPDATE OF pinned, content_bytes ON clips BEGIN
    UPDATE history_usage SET bytes = bytes
        - OLD.content_bytes * (1 - OLD.pinned) + NEW.content_bytes * (1 - NEW.pinned);
END;
CREATE TRIGGER subtract_usage AFTER DELETE ON clips WHEN OLD.pinned = 0 BEGIN
    UPDATE history_usage SET bytes = bytes - OLD.content_bytes;
END;
