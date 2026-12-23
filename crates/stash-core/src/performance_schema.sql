-- Schema v21: move large blobs to end of rows to prevent overflow-page traversal during
-- metadata scans, compact file_operations, and add missing secondary and reference indexes.

CREATE TABLE notes_v21 (
    id TEXT PRIMARY KEY,
    title TEXT NOT NULL,
    quick_access INTEGER NOT NULL DEFAULT 0,
    document_version INTEGER NOT NULL DEFAULT 1,
    has_tasks INTEGER NOT NULL DEFAULT 0,
    pinned INTEGER NOT NULL DEFAULT 0,
    trashed_at INTEGER,
    created INTEGER NOT NULL,
    updated INTEGER NOT NULL,
    revision INTEGER NOT NULL,
    last_op TEXT NOT NULL,
    plain_text TEXT NOT NULL,
    body TEXT NOT NULL
);
INSERT INTO notes_v21(
    rowid, id, title, quick_access, document_version, has_tasks, pinned,
    trashed_at, created, updated, revision, last_op, plain_text, body
)
SELECT
    rowid, id, title, quick_access, document_version, has_tasks, pinned,
    trashed_at, created, updated, revision, last_op, plain_text, body
FROM notes;
DROP TABLE notes;
ALTER TABLE notes_v21 RENAME TO notes;
CREATE INDEX notes_updated ON notes(updated DESC);
CREATE TRIGGER sync_notes_insert AFTER INSERT ON notes
WHEN (SELECT applying FROM sync_state WHERE id=1)=0
BEGIN INSERT INTO sync_dirty SELECT 'note',NEW.id WHERE NOT EXISTS(SELECT 1 FROM sync_dirty WHERE kind='note' AND id=NEW.id); END;
CREATE TRIGGER sync_notes_update AFTER UPDATE ON notes
WHEN (SELECT applying FROM sync_state WHERE id=1)=0
BEGIN INSERT INTO sync_dirty SELECT 'note',NEW.id WHERE NOT EXISTS(SELECT 1 FROM sync_dirty WHERE kind='note' AND id=NEW.id); END;
CREATE TRIGGER sync_notes_delete AFTER DELETE ON notes
WHEN (SELECT applying FROM sync_state WHERE id=1)=0
BEGIN INSERT INTO sync_dirty SELECT 'note',OLD.id WHERE NOT EXISTS(SELECT 1 FROM sync_dirty WHERE kind='note' AND id=OLD.id); END;

CREATE TABLE linked_notes_v21 (
    note_id TEXT PRIMARY KEY REFERENCES notes(id),
    root_id TEXT NOT NULL REFERENCES linked_roots(id),
    relative_path TEXT NOT NULL,
    fingerprint TEXT NOT NULL,
    identity TEXT NOT NULL,
    unavailable TEXT,
    trash_path TEXT,
    markdown TEXT NOT NULL
);
INSERT INTO linked_notes_v21(
    note_id, root_id, relative_path, fingerprint, identity, unavailable, trash_path, markdown
)
SELECT
    note_id, root_id, relative_path, fingerprint, identity, unavailable, trash_path, markdown
FROM linked_notes;
DROP TABLE linked_notes;
ALTER TABLE linked_notes_v21 RENAME TO linked_notes;
CREATE UNIQUE INDEX linked_live_path ON linked_notes(root_id, relative_path) WHERE trash_path IS NULL;
CREATE INDEX linked_notes_root ON linked_notes(root_id);
CREATE TRIGGER sync_linked_notes_insert AFTER INSERT ON linked_notes
WHEN (SELECT applying FROM sync_state WHERE id=1)=0
BEGIN INSERT INTO sync_dirty SELECT 'note',NEW.note_id WHERE NOT EXISTS(SELECT 1 FROM sync_dirty WHERE kind='note' AND id=NEW.note_id); END;
CREATE TRIGGER sync_linked_notes_update AFTER UPDATE ON linked_notes
WHEN (SELECT applying FROM sync_state WHERE id=1)=0
BEGIN INSERT INTO sync_dirty SELECT 'note',NEW.note_id WHERE NOT EXISTS(SELECT 1 FROM sync_dirty WHERE kind='note' AND id=NEW.note_id); END;
CREATE TRIGGER sync_linked_notes_delete AFTER DELETE ON linked_notes
WHEN (SELECT applying FROM sync_state WHERE id=1)=0
BEGIN INSERT INTO sync_dirty SELECT 'note',OLD.note_id WHERE NOT EXISTS(SELECT 1 FROM sync_dirty WHERE kind='note' AND id=OLD.note_id); END;

CREATE TABLE note_versions_v21 (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    note_id TEXT NOT NULL REFERENCES notes(id) ON DELETE CASCADE,
    title TEXT NOT NULL,
    saved INTEGER NOT NULL,
    captured INTEGER NOT NULL,
    plain_text TEXT NOT NULL,
    body TEXT NOT NULL
);
INSERT INTO note_versions_v21(id, note_id, title, saved, captured, plain_text, body)
SELECT id, note_id, title, saved, captured, plain_text, body FROM note_versions;
DROP TABLE note_versions;
ALTER TABLE note_versions_v21 RENAME TO note_versions;
CREATE INDEX note_versions_note ON note_versions(note_id, id);

DELETE FROM file_operations
WHERE state='committed' AND json_extract(payload, '$.note.id') IS NULL;
UPDATE file_operations
SET payload = json_object('note', json_object('id', json_extract(payload, '$.note.id')))
WHERE state='committed' AND length(payload) > 128;
CREATE INDEX IF NOT EXISTS file_operations_state_note
ON file_operations(state, json_extract(payload, '$.note.id'));

CREATE INDEX IF NOT EXISTS habit_checkins_date_habit ON habit_checkins(date, habit_id);
CREATE INDEX IF NOT EXISTS projects_sort ON projects(sort);
CREATE INDEX IF NOT EXISTS tasks_sort ON tasks(sort);
CREATE INDEX IF NOT EXISTS pdf_documents_imported ON pdf_documents(imported DESC, id);
CREATE INDEX IF NOT EXISTS notebooks_parent ON notebooks(parent_id);

CREATE TABLE IF NOT EXISTS note_links (
    note_id TEXT NOT NULL REFERENCES notes(id) ON DELETE CASCADE,
    target_id TEXT NOT NULL,
    PRIMARY KEY(note_id, target_id)
);
CREATE INDEX IF NOT EXISTS note_links_target ON note_links(target_id);

CREATE TABLE IF NOT EXISTS note_task_mentions (
    note_id TEXT NOT NULL REFERENCES notes(id) ON DELETE CASCADE,
    task_id TEXT NOT NULL,
    PRIMARY KEY(note_id, task_id)
);
CREATE INDEX IF NOT EXISTS note_task_mentions_task ON note_task_mentions(task_id);
