//! Note activity for the Activity page: which notes were edited on which days. An edit is a saved
//! change to a note's title or body, so pinning, moving or trashing a note is not activity. Edits are
//! kept per note per 15-minute slot and grouped into days by SQLite in the device's local time, the same
//! zone the page uses for today. History starts from what the library already knew (note creation and
//! update times, and kept versions). Like version history it is per device: an edit made elsewhere
//! is not replayed here when it syncs.
use super::*;

/// Fifteen minutes covers every real UTC offset, so a slot never straddles local midnight.
const SLOT_MS: i64 = 15 * 60 * 1000;

#[derive(Clone, Debug, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct ActivityDay {
    /// Local calendar date, YYYY-MM-DD.
    pub date: String,
    /// Distinct notes edited that day.
    pub notes: i64,
}

/// Remembers that a note was edited at `at` (milliseconds).
pub(super) fn record(conn: &Connection, note_id: &str, at: i64) -> Result<()> {
    conn.prepare_cached("INSERT OR IGNORE INTO note_activity(note_id,slot) VALUES(?,?)")
        .map_err(db_err)?
        .execute(params![note_id, at / SLOT_MS])
        .map_err(db_err)?;
    Ok(())
}

/// Whether saving `title` and `body` (when sent) would change the stored note.
pub(super) fn is_edit(conn: &Connection, note_id: &str, title: &str, body: Option<&str>) -> Result<bool> {
    let same: Option<bool> = conn
        .prepare_cached("SELECT title=?1 AND (?2 IS NULL OR body=?2) FROM notes WHERE id=?3")
        .map_err(db_err)?
        .query_row(params![title, body, note_id], |r| r.get(0))
        .optional()
        .map_err(db_err)?;
    Ok(same != Some(true))
}

impl Store {
    /// Creates the table in a library that doesn't have it yet and fills it from what the library
    /// already holds, so the page starts with a history instead of one day.
    pub(super) fn ensure_activity_schema(&mut self) -> Result<()> {
        let present: bool = self
            .conn
            .query_row(
                "SELECT EXISTS(SELECT 1 FROM sqlite_master WHERE name = 'note_activity')",
                [],
                |r| r.get(0),
            )
            .map_err(db_err)?;
        if present {
            return Ok(());
        }
        let tx = self.conn.transaction().map_err(db_err)?;
        tx.execute_batch(include_str!("note_activity_schema.sql")).map_err(db_err)?;
        tx.execute(
            "INSERT OR IGNORE INTO note_activity(note_id,slot)
             SELECT id,created/?1 FROM notes
             UNION SELECT id,updated/?1 FROM notes
             UNION SELECT note_id,saved/?1 FROM note_versions",
            [SLOT_MS],
        )
        .map_err(db_err)?;
        tx.commit().map_err(db_err)
    }

    /// Days with edits, oldest first, in local time.
    pub fn note_activity(&self) -> Result<Vec<ActivityDay>> {
        let mut stmt = self
            .conn
            .prepare(
                "SELECT date(slot*(?1/1000),'unixepoch','localtime') AS day,COUNT(DISTINCT note_id)
                 FROM note_activity GROUP BY day ORDER BY day",
            )
            .map_err(db_err)?;
        let days = stmt
            .query_map([SLOT_MS], |r| Ok(ActivityDay { date: r.get(0)?, notes: r.get(1)? }))
            .map_err(db_err)?
            .collect::<std::result::Result<Vec<_>, _>>()
            .map_err(db_err)?;
        Ok(days)
    }
}
