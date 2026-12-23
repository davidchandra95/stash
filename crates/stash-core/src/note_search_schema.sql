-- Schema v23: a trigram full-text index over note titles and text. Trigrams keep the substring
-- matching that note search has always had and work for languages without spaces. The index reads
-- its text from `notes`, so it adds only the index itself; it is derived data and can be rebuilt.
--
-- The index is filled in batches after the library opens, so a large library never waits for it.
-- `built_to` is the highest `notes` rowid already indexed (the maximum integer once all are).
-- The triggers keep only rows at or below it up to date; the builder reads the rest as it
-- reaches them, so every row is indexed exactly once whatever is saved in the meantime.
-- Every statement is repeatable, because opening an older library re-runs the steps after it.
DROP TRIGGER IF EXISTS note_search_insert;
DROP TRIGGER IF EXISTS note_search_delete;
DROP TRIGGER IF EXISTS note_search_update;
DROP TABLE IF EXISTS note_search;
DROP TABLE IF EXISTS note_search_state;
CREATE VIRTUAL TABLE note_search USING fts5(
    title, plain_text, content='notes', content_rowid='rowid', tokenize='trigram'
);
CREATE TABLE note_search_state(
    id INTEGER PRIMARY KEY CHECK (id = 1),
    built_to INTEGER NOT NULL
);
INSERT INTO note_search_state(id, built_to) VALUES (1, 0);
CREATE TRIGGER note_search_insert AFTER INSERT ON notes
WHEN new.rowid <= (SELECT built_to FROM note_search_state) BEGIN
    INSERT INTO note_search(rowid, title, plain_text) VALUES (new.rowid, new.title, new.plain_text);
END;
CREATE TRIGGER note_search_delete AFTER DELETE ON notes
WHEN old.rowid <= (SELECT built_to FROM note_search_state) BEGIN
    INSERT INTO note_search(note_search, rowid, title, plain_text)
    VALUES ('delete', old.rowid, old.title, old.plain_text);
END;
-- Saving a note rewrites both columns even for a pin or a move, so skip unchanged text.
CREATE TRIGGER note_search_update AFTER UPDATE OF title, plain_text ON notes
WHEN old.rowid <= (SELECT built_to FROM note_search_state)
    AND (old.title IS NOT new.title OR old.plain_text IS NOT new.plain_text) BEGIN
    INSERT INTO note_search(note_search, rowid, title, plain_text)
    VALUES ('delete', old.rowid, old.title, old.plain_text);
    INSERT INTO note_search(rowid, title, plain_text) VALUES (new.rowid, new.title, new.plain_text);
END;
PRAGMA user_version=23;
