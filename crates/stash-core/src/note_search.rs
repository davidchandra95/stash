//! Candidate lookup for note search, backed by the trigram index in `note_search`. The index only
//! narrows: it matches saved text, so the caller still checks each candidate against the note it
//! has open (unsaved edits, linked files) and applies exclusions and metadata filters.
use super::*;

/// The trigram tokenizer cannot match anything shorter than this many characters.
const MIN_TERM_CHARS: usize = 3;
/// A build batch ends at this many notes or this much text, whichever comes first (tens of milliseconds).
const BATCH_NOTES: i64 = 500;
const BATCH_CHARS: i64 = 500_000;

#[derive(Clone, Copy, Debug, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub enum SearchField {
    Any,
    Title,
    Body,
}
#[derive(Clone, Debug, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct SearchTerm {
    pub field: SearchField,
    pub text: String,
}
#[derive(Clone, Debug, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct NoteSearch {
    /// Words and phrases a note must contain. Send only the ones that are not excluded.
    pub terms: Vec<SearchTerm>,
}
#[derive(Clone, Debug, Serialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct NoteSearchResult {
    /// False when no term was long enough to use the index; `ids` is then empty and every note
    /// is a candidate.
    pub indexed: bool,
    /// Live notes that contain every indexable term, newest first.
    pub ids: Vec<String>,
}

fn phrase(text: &str) -> String {
    format!("\"{}\"", text.replace('"', "\"\""))
}
/// A note holds a term when the term is in its saved text or title, or it links to a note whose
/// title has the term, because a reference is searched by the title of the note it points at and
/// that title can change without the linking note being saved.
const IN_INDEX: &str = "SELECT rowid FROM note_search WHERE note_search MATCH ?";
const IN_LINKED_TITLE: &str = "SELECT nl.note_id FROM note_links nl WHERE nl.target_id IN \
     (SELECT t.id FROM notes t WHERE t.rowid IN (SELECT rowid FROM note_search WHERE note_search MATCH ?))";
/// The SQL condition and its parameters for every term that is long enough, or None if there
/// are none. Shorter terms are left to the caller, so the result is always a superset.
fn term_conditions(terms: &[SearchTerm]) -> Option<(String, Vec<String>)> {
    let mut conditions = Vec::new();
    let mut params = Vec::new();
    for term in terms.iter().filter(|term| term.text.chars().count() >= MIN_TERM_CHARS) {
        let quoted = phrase(&term.text);
        let title = format!("title : {quoted}");
        match term.field {
            SearchField::Title => {
                conditions.push(format!("n.rowid IN ({IN_INDEX})"));
                params.push(title);
            }
            SearchField::Any | SearchField::Body => {
                conditions.push(format!(
                    "(n.rowid IN ({IN_INDEX}) OR n.id IN ({IN_LINKED_TITLE}))"
                ));
                params.push(if term.field == SearchField::Any {
                    quoted
                } else {
                    format!("plain_text : {quoted}")
                });
                params.push(title);
            }
        }
    }
    (!conditions.is_empty()).then(|| (conditions.join(" AND "), params))
}

impl Store {
    pub fn search_note_ids(&self, search: &NoteSearch) -> Result<NoteSearchResult> {
        let Some((condition, params)) = term_conditions(&search.terms) else {
            return Ok(NoteSearchResult { indexed: false, ids: vec![] });
        };
        if !self.search_index_complete()? {
            return Ok(NoteSearchResult { indexed: false, ids: vec![] });
        }
        match self.query_search_index(&condition, &params) {
            Ok(ids) => Ok(NoteSearchResult { indexed: true, ids }),
            Err(error) => {
                // A damaged index is cleared and built again in the background; until then
                // the caller reads every note. Any other failure is reported.
                if self.search_index_intact() {
                    return Err(error);
                }
                self.reset_search_index()?;
                Ok(NoteSearchResult { indexed: false, ids: vec![] })
            }
        }
    }
    fn query_search_index(&self, condition: &str, params: &[String]) -> Result<Vec<String>> {
        let mut stmt = self
            .conn
            .prepare(&format!(
                "SELECT n.id FROM notes n WHERE n.trashed_at IS NULL AND {condition}
                 ORDER BY n.updated DESC, n.id"
            ))
            .map_err(db_err)?;
        let ids = stmt
            .query_map(rusqlite::params_from_iter(params), |row| row.get(0))
            .map_err(db_err)?
            .collect::<std::result::Result<Vec<String>, _>>()
            .map_err(db_err)?;
        Ok(ids)
    }
    /// Whether the index agrees with `notes`.
    fn search_index_intact(&self) -> bool {
        self.conn
            .execute(
                "INSERT INTO note_search(note_search, rank) VALUES ('integrity-check', 1)",
                [],
            )
            .is_ok()
    }
    /// A library opened by an earlier build of the index has no `built_to`; start it over.
    pub(super) fn ensure_search_schema(&self) -> Result<()> {
        let present: bool = self
            .conn
            .query_row(
                "SELECT EXISTS(SELECT 1 FROM sqlite_master WHERE name = 'note_search_state')",
                [],
                |row| row.get(0),
            )
            .map_err(db_err)?;
        if present {
            return Ok(());
        }
        self.conn
            .execute_batch(include_str!("note_search_schema.sql"))
            .map_err(db_err)
    }
    fn built_to(&self) -> Result<i64> {
        self.conn
            .query_row("SELECT built_to FROM note_search_state", [], |row| row.get(0))
            .map_err(db_err)
    }
    /// Whether every note is indexed, so the index can answer for the whole library.
    pub fn search_index_complete(&self) -> Result<bool> {
        Ok(self.built_to()? == i64::MAX)
    }
    /// Indexes the next notes after `built_to`, stopping at a budget of text so that one batch
    /// stays short. Returns true once every note is indexed.
    pub fn build_search_index_batch(&self) -> Result<bool> {
        let tx = self.conn.unchecked_transaction().map_err(db_err)?;
        let built_to = self.built_to()?;
        if built_to == i64::MAX {
            return Ok(true);
        }
        let mut last = built_to;
        let mut spent = 0i64;
        let mut taken = 0i64;
        {
            let mut stmt = tx
                .prepare_cached(
                    "SELECT rowid, length(title) + length(plain_text) FROM notes
                     WHERE rowid > ?1 ORDER BY rowid LIMIT ?2",
                )
                .map_err(db_err)?;
            let mut rows = stmt.query(params![built_to, BATCH_NOTES]).map_err(db_err)?;
            while let Some(row) = rows.next().map_err(db_err)? {
                let size: i64 = row.get(1).map_err(db_err)?;
                if taken > 0 && spent + size > BATCH_CHARS {
                    break;
                }
                last = row.get(0).map_err(db_err)?;
                spent += size;
                taken += 1;
            }
        }
        let finished = taken < BATCH_NOTES && !self.batch_stopped_early(&tx, last)?;
        if taken > 0 {
            tx.execute(
                "INSERT INTO note_search(rowid, title, plain_text)
                 SELECT rowid, title, plain_text FROM notes WHERE rowid > ?1 AND rowid <= ?2",
                params![built_to, last],
            )
            .map_err(db_err)?;
        }
        let next = if finished { i64::MAX } else { last };
        tx.execute("UPDATE note_search_state SET built_to = ?1", [next]).map_err(db_err)?;
        tx.commit().map_err(db_err)?;
        Ok(finished)
    }
    /// Whether notes remain after `last`, which happens when the text budget ended the batch.
    fn batch_stopped_early(&self, tx: &Connection, last: i64) -> Result<bool> {
        tx.query_row("SELECT EXISTS(SELECT 1 FROM notes WHERE rowid > ?1)", [last], |row| row.get(0))
            .map_err(db_err)
    }
    /// Checks that the notes already indexed are all in the index. If not, such as after the
    /// index was cleared, it is emptied and built again from the start.
    pub(super) fn repair_search_index(&self) -> Result<()> {
        let built_to = self.built_to()?;
        if built_to == 0 {
            return Ok(());
        }
        let (indexed, notes): (i64, i64) = self
            .conn
            .query_row(
                "SELECT (SELECT count(*) FROM note_search_docsize),
                        (SELECT count(*) FROM notes WHERE rowid <= ?1)",
                [built_to],
                |row| Ok((row.get(0)?, row.get(1)?)),
            )
            .map_err(db_err)?;
        if indexed == notes {
            Ok(())
        } else {
            self.reset_search_index()
        }
    }
    /// Empties the index and starts it over; `build_search_index_batch` refills it.
    pub(super) fn reset_search_index(&self) -> Result<()> {
        let tx = self.conn.unchecked_transaction().map_err(db_err)?;
        tx.execute("INSERT INTO note_search(note_search) VALUES ('delete-all')", [])
            .map_err(db_err)?;
        tx.execute("UPDATE note_search_state SET built_to = 0", []).map_err(db_err)?;
        tx.commit().map_err(db_err)
    }
}
