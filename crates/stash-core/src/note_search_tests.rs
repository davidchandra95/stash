use super::note_search::{NoteSearch, SearchField, SearchTerm};
use super::*;
use serde_json::json;

fn save(store: &mut Store, id: &str, title: &str, text: &str, revision: i64) {
    store
        .save_note_record(&SaveNote {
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
        })
        .unwrap();
}
fn term(field: SearchField, text: &str) -> SearchTerm {
    SearchTerm { field, text: text.into() }
}
fn ids(store: &Store, terms: Vec<SearchTerm>) -> Vec<String> {
    let result = store.search_note_ids(&NoteSearch { terms }).unwrap();
    assert!(result.indexed);
    result.ids
}
fn any(store: &Store, text: &str) -> Vec<String> {
    ids(store, vec![term(SearchField::Any, text)])
}

#[test]
fn finds_substrings_without_regard_to_case_newest_first() {
    let dir = tempfile::tempdir().unwrap();
    let mut store = Store::open(dir.path()).unwrap();
    save(&mut store, "a", "Roadmap", "Ship the Search qualifiers", 0);
    save(&mut store, "b", "Other", "researching things", 0);
    save(&mut store, "c", "Nothing", "unrelated", 0);
    store.conn.execute("UPDATE notes SET updated=1 WHERE id='a'", []).unwrap();
    store.conn.execute("UPDATE notes SET updated=2 WHERE id='b'", []).unwrap();
    assert_eq!(any(&store, "SEARCH"), ["b", "a"]);
    assert_eq!(any(&store, "earch"), ["b", "a"]);
    assert_eq!(any(&store, "road"), ["a"]);
    assert!(any(&store, "missing").is_empty());
}

#[test]
fn requires_every_term_and_honors_fields() {
    let dir = tempfile::tempdir().unwrap();
    let mut store = Store::open(dir.path()).unwrap();
    save(&mut store, "a", "Weekly plan", "ship the qualifiers", 0);
    save(&mut store, "b", "Ship list", "weekly notes", 0);
    let both = ids(&store, vec![term(SearchField::Any, "weekly"), term(SearchField::Any, "ship")]);
    assert_eq!(both.len(), 2);
    assert_eq!(ids(&store, vec![term(SearchField::Title, "weekly")]), ["a"]);
    assert_eq!(ids(&store, vec![term(SearchField::Body, "weekly")]), ["b"]);
    assert_eq!(
        ids(&store, vec![term(SearchField::Title, "weekly"), term(SearchField::Body, "qualif")]),
        ["a"]
    );
    assert!(ids(&store, vec![term(SearchField::Title, "qualif")]).is_empty());
}

#[test]
fn matches_phrases_quotes_punctuation_and_non_english_text() {
    let dir = tempfile::tempdir().unwrap();
    let mut store = Store::open(dir.path()).unwrap();
    save(&mut store, "a", "T", "say \"hello world\" at 12:30 to a-b*c", 0);
    save(&mut store, "b", "T", "世界你好，欢迎使用", 0);
    save(&mut store, "c", "T", "Crème brûlée", 0);
    assert_eq!(any(&store, "hello world"), ["a"]);
    assert!(any(&store, "world hello").is_empty());
    assert_eq!(any(&store, "\"hello"), ["a"]);
    assert_eq!(any(&store, "12:30"), ["a"]);
    assert_eq!(any(&store, "a-b*c"), ["a"]);
    assert_eq!(any(&store, "欢迎使用"), ["b"]);
    assert_eq!(any(&store, "CRÈME"), ["c"]);
    assert_eq!(any(&store, "AND OR NOT NEAR(").len(), 0);
}

#[test]
fn finds_notes_that_link_to_a_note_with_the_term_in_its_title() {
    let dir = tempfile::tempdir().unwrap();
    let mut store = Store::open(dir.path()).unwrap();
    save(&mut store, "target", "Old name", "body", 0);
    store
        .save_note_record(&SaveNote {
            id: "source".into(),
            title: "Source".into(),
            notebook_ids: vec![],
            quick_access: false,
            status: None,
            tags: vec![],
            content: Some(json!({"type":"doc","content":[{"type":"paragraph","content":[
                {"type":"noteReference","attrs":{"noteId":"target","fallbackTitle":"Old name"}}]}]})),
            text: "Old name".into(),
            pinned: false,
            trashed: false,
            markdown: None,
            expected_fingerprint: None,
            expected_revision: 0,
            operation_id: uuid::Uuid::new_v4().to_string(),
        })
        .unwrap();
    assert_eq!(any(&store, "old name"), ["source", "target"]);
    // Renaming the target changes the label the linking note shows, but not its saved text.
    save(&mut store, "target", "Fresh title", "body", 1);
    assert_eq!(any(&store, "fresh title"), ["target", "source"]);
    // Title-only and body-only terms behave as written: a body term can match a label, a
    // title term cannot.
    assert_eq!(ids(&store, vec![term(SearchField::Body, "fresh title")]), ["source"]);
    assert_eq!(ids(&store, vec![term(SearchField::Title, "fresh title")]), ["target"]);
    // Every term still has to be satisfied.
    assert!(ids(&store, vec![term(SearchField::Any, "fresh title"), term(SearchField::Any, "nope")]).is_empty());
}

#[test]
fn leaves_short_terms_to_the_caller() {
    let dir = tempfile::tempdir().unwrap();
    let mut store = Store::open(dir.path()).unwrap();
    save(&mut store, "a", "T", "go to it", 0);
    save(&mut store, "b", "T", "going home", 0);
    let none = store
        .search_note_ids(&NoteSearch { terms: vec![term(SearchField::Any, "go")] })
        .unwrap();
    assert!(!none.indexed && none.ids.is_empty());
    assert!(!store.search_note_ids(&NoteSearch { terms: vec![] }).unwrap().indexed);
    // A short term beside a long one still narrows by the long one.
    assert_eq!(
        ids(&store, vec![term(SearchField::Any, "go"), term(SearchField::Any, "going")]),
        ["b"]
    );
}

#[test]
fn follows_saves_trash_and_deletes() {
    let dir = tempfile::tempdir().unwrap();
    let mut store = Store::open(dir.path()).unwrap();
    save(&mut store, "a", "Plan", "alpha text", 0);
    assert_eq!(any(&store, "alpha"), ["a"]);
    save(&mut store, "a", "Plan", "beta text", 1);
    assert!(any(&store, "alpha").is_empty());
    assert_eq!(any(&store, "beta"), ["a"]);
    // Pinning rewrites the same title and text and must keep it findable.
    let mut pinned = SaveNote {
        id: "a".into(),
        title: "Plan".into(),
        notebook_ids: vec![],
        quick_access: false,
        status: None,
        tags: vec![],
        content: None,
        text: "beta text".into(),
        pinned: true,
        trashed: false,
        markdown: None,
        expected_fingerprint: None,
        expected_revision: 2,
        operation_id: uuid::Uuid::new_v4().to_string(),
    };
    store.save_note_record(&pinned).unwrap();
    assert_eq!(any(&store, "beta"), ["a"]);
    pinned.expected_revision = 3;
    pinned.trashed = true;
    pinned.operation_id = uuid::Uuid::new_v4().to_string();
    store.save_note_record(&pinned).unwrap();
    assert!(any(&store, "beta").is_empty(), "trashed notes are not candidates");
    store
        .conn
        .execute_batch("DELETE FROM note_tags WHERE note_id='a'; DELETE FROM note_notebooks WHERE note_id='a'; DELETE FROM note_versions WHERE note_id='a'; DELETE FROM notes WHERE id='a';")
        .unwrap();
    assert!(any(&store, "beta").is_empty());
    let docs: i64 = store
        .conn
        .query_row("SELECT count(*) FROM note_search_docsize", [], |r| r.get(0))
        .unwrap();
    assert_eq!(docs, 0);
}

#[test]
fn upgrading_an_older_library_indexes_its_existing_notes() {
    let dir = tempfile::tempdir().unwrap();
    {
        let mut store = Store::open(dir.path()).unwrap();
        save(&mut store, "a", "Plan", "needle in a haystack", 0);
        store
            .conn
            .execute_batch(
                "DROP TRIGGER note_search_insert; DROP TRIGGER note_search_update;
                 ALTER TABLE tasks DROP COLUMN notebook_id; DROP TRIGGER note_search_delete; DROP TABLE note_search; PRAGMA user_version=22;",
            )
            .unwrap();
        // A note written before the index existed.
        save(&mut store, "b", "Old", "another needle", 0);
    }
    let store = Store::open(dir.path()).unwrap();
    let version: i64 = store.conn.query_row("PRAGMA user_version", [], |r| r.get(0)).unwrap();
    assert_eq!(version, 24);
    let mut found = any(&store, "needle");
    found.sort();
    assert_eq!(found, ["a", "b"]);
}

#[test]
fn reopening_rebuilds_an_index_that_lost_notes() {
    let dir = tempfile::tempdir().unwrap();
    {
        let mut store = Store::open(dir.path()).unwrap();
        save(&mut store, "a", "Plan", "needle", 0);
        store
            .conn
            .execute("INSERT INTO note_search(note_search) VALUES ('delete-all')", [])
            .unwrap();
        assert!(any(&store, "needle").is_empty());
    }
    let store = Store::open(dir.path()).unwrap();
    assert_eq!(any(&store, "needle"), ["a"]);
}

#[test]
fn builds_in_batches_while_notes_keep_changing() {
    let dir = tempfile::tempdir().unwrap();
    let mut store = Store::open(dir.path()).unwrap();
    for n in 0..1200 {
        save(&mut store, &format!("n{n:04}"), "Note", &format!("shared word{n}"), 0);
    }
    store.reset_search_index().unwrap();
    let blocked = store.search_note_ids(&NoteSearch { terms: vec![term(SearchField::Any, "shared")] }).unwrap();
    assert!(!blocked.indexed, "an unfinished index must not answer");
    assert!(!store.build_search_index_batch().unwrap());
    // Changes below and above the point reached so far, and a new note after it.
    save(&mut store, "n0000", "Note", "early edit", 1);
    save(&mut store, "n1199", "Note", "late edit", 1);
    store
        .conn
        .execute_batch("DELETE FROM note_tags WHERE note_id IN ('n0001','n1198'); DELETE FROM note_notebooks WHERE note_id IN ('n0001','n1198'); DELETE FROM note_versions WHERE note_id IN ('n0001','n1198'); DELETE FROM notes WHERE id IN ('n0001','n1198');")
        .unwrap();
    save(&mut store, "extra", "Note", "added edit", 0);
    while !store.build_search_index_batch().unwrap() {}
    assert!(store.search_index_complete().unwrap());
    assert_eq!(any(&store, "early edit"), ["n0000"]);
    assert_eq!(any(&store, "late edit"), ["n1199"]);
    assert_eq!(any(&store, "added edit"), ["extra"]);
    assert!(any(&store, "word1198").is_empty());
    // word1, word10-19, word100-199 and word1000-1199, less the two deleted and the one edited.
    assert_eq!(any(&store, "word1").len(), 311 - 3);
    let (indexed, notes): (i64, i64) = store
        .conn
        .query_row("SELECT (SELECT count(*) FROM note_search_docsize), (SELECT count(*) FROM notes)", [], |r| Ok((r.get(0)?, r.get(1)?)))
        .unwrap();
    assert_eq!(indexed, notes);
    store
        .conn
        .execute("INSERT INTO note_search(note_search, rank) VALUES ('integrity-check', 1)", [])
        .unwrap();
}

#[test]
fn an_index_from_before_batched_builds_starts_over() {
    let dir = tempfile::tempdir().unwrap();
    {
        let mut store = Store::open(dir.path()).unwrap();
        save(&mut store, "a", "Plan", "needle", 0);
        store.conn.execute_batch("DROP TABLE note_search_state").unwrap();
    }
    let store = Store::open(dir.path()).unwrap();
    assert_eq!(any(&store, "needle"), ["a"]);
}

#[test]
fn a_new_library_is_ready_at_once() {
    let dir = tempfile::tempdir().unwrap();
    let store = Store::open(dir.path()).unwrap();
    assert!(store.search_index_complete().unwrap());
}

#[test]
fn a_library_from_a_newer_version_is_refused() {
    let dir = tempfile::tempdir().unwrap();
    drop(Store::open(dir.path()).unwrap());
    let db = Connection::open(dir.path().join("library.sqlite3")).unwrap();
    db.pragma_update(None, "user_version", 25).unwrap();
    drop(db);
    assert!(Store::open(dir.path()).err().unwrap().contains("newer version"));
}

/// Sizes and timings for a large library. Run with:
/// `cargo test -p stash-core --release --lib note_search_tests::large_library -- --ignored --nocapture`
#[test]
#[ignore]
fn large_library_timings() {
    use std::time::Instant;
    let dir = tempfile::tempdir().unwrap();
    let mut store = Store::open(dir.path()).unwrap();
    let mut seed: u64 = 42;
    let mut next = move || {
        seed = seed.wrapping_mul(6364136223846793005).wrapping_add(1442695040888963407);
        (seed >> 33) as usize
    };
    let words: Vec<String> = (0..8000)
        .map(|i| format!("{}{}", ["ba", "ko", "ri", "te", "lu", "mo", "sa", "ne"][i % 8], i))
        .collect();
    let started = Instant::now();
    {
        let tx = store.conn.transaction().unwrap();
        for n in 0..50_000 {
            let text = (0..600).map(|_| words[next() % words.len()].as_str()).collect::<Vec<_>>().join(" ");
            tx.execute(
                "INSERT INTO notes(id,title,quick_access,body,plain_text,has_tasks,pinned,trashed_at,created,updated,revision,last_op,status) VALUES(?1,?2,0,'{}',?3,0,0,NULL,?4,?4,1,'bench',NULL)",
                params![format!("n{n}"), format!("Note {} {}", n, words[next() % words.len()]), text, n as i64],
            )
            .unwrap();
        }
        tx.commit().unwrap();
    }
    println!("insert 50k notes with triggers: {:?}", started.elapsed());
    let started = Instant::now();
    store.reset_search_index().unwrap();
    let (mut batches, mut slowest) = (0, std::time::Duration::ZERO);
    loop {
        let batch = Instant::now();
        let done = store.build_search_index_batch().unwrap();
        batches += 1;
        slowest = slowest.max(batch.elapsed());
        if done {
            break;
        }
    }
    println!("full build: {:?} in {batches} batches, slowest {slowest:?}", started.elapsed());
    let text_bytes: i64 = store.conn.query_row("SELECT sum(length(plain_text)) FROM notes", [], |r| r.get(0)).unwrap();
    let pages: i64 = store.conn.query_row("SELECT page_count*page_size FROM pragma_page_count, pragma_page_size", [], |r| r.get(0)).unwrap();
    let index_bytes: i64 = store.conn.query_row("SELECT sum(pgsize) FROM dbstat WHERE name LIKE 'note_search%'", [], |r| r.get(0)).unwrap_or(-1);
    println!("text {} MB, db {} MB, index {} MB", text_bytes >> 20, pages >> 20, index_bytes >> 20);
    for query in ["ba1234", "ko77", "te5", "lumo", "ba1234 ko77", "note 4999"] {
        let started = Instant::now();
        let found = any(&store, query);
        println!("{query:?}: {} ids in {:?}", found.len(), started.elapsed());
    }
    let started = Instant::now();
    let changed: i64 = 49_999;
    store.conn.execute("UPDATE notes SET plain_text=plain_text||' appended', updated=?1 WHERE id='n49999'", [changed]).unwrap();
    println!("reindex one note: {:?}", started.elapsed());
}
