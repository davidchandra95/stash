use super::*;
use serde_json::json;

const SLOT: i64 = 15 * 60 * 1000;
const HOUR: i64 = 60 * 60 * 1000;
/// 2024-03-15 07:15 UTC. No real time zone has local midnight at 07:15 or 07:30 UTC, so slots
/// at this time and the next one fall on the same local day wherever the tests run.
const T: i64 = 1_710_486_900_000;

fn input(id: &str, title: &str, text: &str, revision: i64) -> SaveNote {
    SaveNote {
        id: id.into(),
        title: title.into(),
        notebook_ids: vec![],
        quick_access: false,
        status: None,
        tags: vec![],
        content: Some(json!({"type":"doc","content":[{"type":"paragraph","content":[{"type":"text","text":text}]}]})),
        text: text.into(),
        pinned: false,
        trashed: false,
        markdown: None,
        expected_fingerprint: None,
        expected_revision: revision,
        operation_id: uuid::Uuid::new_v4().to_string(),
    }
}
fn slots(store: &Store) -> i64 {
    store.conn.query_row("SELECT COUNT(*) FROM note_activity", [], |r| r.get(0)).unwrap()
}

#[test]
fn only_changes_to_the_title_or_body_are_activity() {
    let dir = tempfile::tempdir().unwrap();
    let mut store = Store::open(dir.path()).unwrap();
    store.save_note_record(&input("n", "Title", "first", 0)).unwrap();
    assert_eq!(slots(&store), 1, "creating a note is activity");

    // Same slot: one row however often it is saved.
    store.save_note_record(&input("n", "Title", "second", 1)).unwrap();
    assert_eq!(slots(&store), 1);

    // Make the next edit land in a later slot.
    store.conn.execute("UPDATE note_activity SET slot=slot-5", []).unwrap();
    store.save_note_record(&input("n", "Title", "second", 2)).unwrap();
    assert_eq!(slots(&store), 1, "saving the same title and body again is not an edit");

    let mut pinned = input("n", "Title", "second", 3);
    pinned.pinned = true;
    store.save_note_record(&pinned).unwrap();
    let mut metadata = input("n", "Title", "second", 4);
    metadata.content = None;
    metadata.trashed = true;
    store.save_note_record(&metadata).unwrap();
    assert_eq!(slots(&store), 1, "pinning and trashing are not edits");

    let mut retitled = input("n", "Renamed", "second", 5);
    retitled.content = None;
    store.save_note_record(&retitled).unwrap();
    assert_eq!(slots(&store), 2, "a new title is an edit even when the body is not sent");

    store.conn.execute("UPDATE note_activity SET slot=slot-5", []).unwrap();
    store.save_note_record(&input("n", "Renamed", "third", 6)).unwrap();
    assert_eq!(slots(&store), 3);
}

#[test]
fn days_count_distinct_notes_and_outlive_deleted_notes() {
    let dir = tempfile::tempdir().unwrap();
    let store = Store::open(dir.path()).unwrap();
    for (note, at) in [
        ("a", T),
        ("a", T + SLOT),
        ("b", T),
        ("a", T + 48 * HOUR),
    ] {
        note_activity::record(&store.conn, note, at).unwrap();
    }
    let days = store.note_activity().unwrap();
    assert_eq!(days.iter().map(|d| d.notes).collect::<Vec<_>>(), [2, 1]);
    assert!(days[0].date < days[1].date);
    assert_eq!(days[0].date.len(), 10);

    // The notes never existed in `notes`: activity does not depend on them.
    assert_eq!(store.conn.query_row("SELECT COUNT(*) FROM notes", [], |r| r.get::<_, i64>(0)).unwrap(), 0);
}

#[test]
fn an_existing_library_is_backfilled_once() {
    let dir = tempfile::tempdir().unwrap();
    let mut store = Store::open(dir.path()).unwrap();
    store.save_note_record(&input("n", "Title", "first", 0)).unwrap();
    store
        .conn
        .execute("UPDATE notes SET created=?1,updated=?2 WHERE id='n'", [T, T + 3 * 24 * HOUR])
        .unwrap();
    store
        .conn
        .execute(
            "INSERT INTO note_versions(note_id,title,body,plain_text,saved,captured) VALUES('n','T','{}','',?1,?1)",
            [T + 24 * HOUR],
        )
        .unwrap();
    store.conn.execute_batch("DROP TABLE note_activity;").unwrap();
    drop(store);

    let store = Store::open(dir.path()).unwrap();
    assert_eq!(store.note_activity().unwrap().len(), 3, "created, a kept version and the last update");

    // A second open leaves what was recorded since alone.
    note_activity::record(&store.conn, "n", T + 10 * 24 * HOUR).unwrap();
    drop(store);
    let store = Store::open(dir.path()).unwrap();
    assert_eq!(store.note_activity().unwrap().len(), 4);
}
