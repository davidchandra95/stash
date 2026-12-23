-- When notes were edited, kept on this device for the Activity page. One row per note per 15-minute
-- slot (milliseconds / 900000), so an editing session is a handful of rows. Rows outlive their note on
-- purpose: deleting a note must not break a streak. See note_activity.rs. No user_version change; the
-- table is created and backfilled by `ensure_activity_schema`.
CREATE TABLE IF NOT EXISTS note_activity (
    note_id TEXT NOT NULL,
    slot INTEGER NOT NULL,
    PRIMARY KEY (note_id, slot)
) WITHOUT ROWID;
CREATE INDEX IF NOT EXISTS note_activity_slot ON note_activity(slot);
