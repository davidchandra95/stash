-- Schema v22: an optional per-note status (active, onHold, completed, dropped); NULL means none.
ALTER TABLE notes ADD COLUMN status TEXT;
CREATE INDEX IF NOT EXISTS notes_status ON notes(status) WHERE status IS NOT NULL;
PRAGMA user_version=22;
