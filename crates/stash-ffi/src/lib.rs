//! The shared storage as a C library: one call that takes and returns JSON. The records have the
//! shape of the Tauri commands, so both apps rely on the same tested format. See include/stash.h.
mod credentials;
mod folders;
#[cfg(target_os = "macos")]
mod dictation;
use serde::{de::DeserializeOwned, Deserialize, Serialize};
use serde_json::{json, Value};
use stash_core::{
    credentials::CredentialStore, service::Service, DeleteNotebookRequest, Result, SaveNote, Store,
};
use std::{
    ffi::{c_char, CStr},
    panic::{catch_unwind, AssertUnwindSafe},
    path::Path,
    sync::Arc,
};

#[derive(Deserialize)]
struct Id {
    id: String,
}

#[derive(Deserialize)]
struct VersionId {
    id: i64,
}

#[derive(Deserialize)]
struct SignIn {
    url: String,
    username: String,
    password: String,
}
#[derive(Deserialize)]
struct DeviceToken {
    url: String,
    token: String,
}
#[derive(Deserialize)]
struct Transferred {
    protocol: i64,
}

fn call(service: &Service, name: &str, input: &[u8]) -> Result<Value> {
    fn read<T: DeserializeOwned>(input: &[u8]) -> Result<T> {
        serde_json::from_slice(input).map_err(|e| format!("Invalid request: {e}"))
    }
    fn reply(value: impl Serialize) -> Result<Value> {
        serde_json::to_value(value).map_err(|e| format!("Invalid reply: {e}"))
    }
    match name {
        #[cfg(target_os = "macos")]
        "dictation" => dictation::call(input),
        "library" => reply(service.access(|s| s.library())?),
        "list_pdfs" => service.access(|s| {
            Ok(json!({"documents": s.list_pdfs()?, "companions": s.list_pdf_companions()?}))
        }),
        "import_pdf" => {
            #[derive(Deserialize)]
            struct Import {
                path: String,
            }
            let request: Import = read(input)?;
            reply(service.import_pdf(Path::new(&request.path))?)
        }
        "pdf_path" => {
            let Id { id } = read(input)?;
            reply(service.access(|s| s.managed_pdf_path(&id))?)
        }
        "save_pdf_reading" => {
            #[derive(Deserialize)]
            struct Reading {
                id: String,
                reading: stash_core::pdf::ReadingState,
            }
            let Reading { id, reading } = read(input)?;
            service.access(|s| s.save_pdf_reading(&id, &reading))?;
            Ok(json!(true))
        }
        "ensure_pdf_companion" => {
            let Id { id } = read(input)?;
            reply(service.access(|s| s.ensure_pdf_companion(&id))?)
        }
        "projects" => reply(service.access(|s| s.project_data())?),
        "habits" => reply(service.access(|s| s.habit_data())?),
        "activity" => reply(service.access(|s| s.note_activity())?),
        "checklists" => reply(service.access(|s| s.checklists())?),
        "write_note_asset" => {
            #[derive(Deserialize)]
            struct Asset { id: String, name: String, data: String }
            let asset: Asset = read(input)?;
            reply(service.access(|s| s.write_asset(&asset.id, &asset.name, &asset.data))?)
        }
        "parse_markdown" => {
            #[derive(Deserialize)]
            struct Draft { markdown: String }
            Ok(stash_core::linked_markdown::parse(&read::<Draft>(input)?.markdown)["content"].take())
        }
        "open_folders" => reply(service.access(|s| s.open_linked_library())?),
        "scan_folder" | "link_folder" | "reselect_folder" | "create_child" | "refresh_folder"
        | "convert_folder" | "resolve_file" => folders::command(service, name, read(input)?),
        "note" => folders::note(service, &read::<Id>(input)?.id),
        "save_note" => {
            let mut input: SaveNote = read(input)?;
            service.access(|s| {
                check_markdown(s, &input)?;
                // Without content only the note's details change, so its text stays too.
                if input.content.is_none() {
                    input.text = s.note(&input.id, false)?.text;
                }
                Ok(())
            })?;
            let saved = service.save_note(&input)?;
            // The library reads the tags out of the note.
            let tags = service.access(|s| Ok(s.note(&input.id, false)?.tags))?;
            Ok(json!({ "revision": saved.revision, "updated": saved.updated, "tags": tags,
                "source": saved.note.as_ref().and_then(|n| n.source.as_ref()),
                "title": saved.note.as_ref().map(|n| &n.title) }))
        }
        "save_preferences" => {
            let input = read(input)?;
            reply(service.access(|s| s.save_preferences(&input))?)
        }
        "save_projects" => {
            let input = read(input)?;
            reply(service.access(|s| s.save_project_changes(&input))?)
        }
        "save_habits" => {
            let input = read(input)?;
            reply(service.access(|s| s.save_habit_changes(&input))?)
        }
        "delete_notebook" => {
            let input: DeleteNotebookRequest = read(input)?;
            service.access(|s| s.delete_notebook(&input))?;
            Ok(Value::Bool(true))
        }
        "task_mentions" => {
            let Id { id } = read(input)?;
            reply(service.access(|s| s.task_mentions(&id))?)
        }
        "backlinks" => {
            let Id { id } = read(input)?;
            reply(service.access(|s| s.backlink_candidates(&id))?)
        }
        "note_versions" => {
            let Id { id } = read(input)?;
            reply(service.access(|s| s.note_versions(&id))?)
        }
        "note_version" => {
            let VersionId { id } = read(input)?;
            reply(service.access(|s| s.note_version(id))?)
        }
        "keep_note_version" => {
            let Id { id } = read(input)?;
            service.access(|s| s.keep_note_version(&id))?;
            Ok(Value::Bool(true))
        }
        "search" => {
            let input = read(input)?;
            reply(service.access(|s| s.search_note_ids(&input))?)
        }
        "build_search_index" => {
            service.build_search_index();
            Ok(Value::Bool(true))
        }
        "sync_status" => reply(service.access(|s| s.sync_status())?),
        "sign_in_sync" => {
            let input: SignIn = read(input)?;
            reply(service.sign_in_sync(&input.url, &input.username, &input.password)?)
        }
        "configure_sync" => {
            let input: DeviceToken = read(input)?;
            reply(service.configure_sync(&input.url, &input.token)?)
        }
        "transfer_changes" | "transfer_changes_automatically" => {
            let automatic = name == "transfer_changes_automatically";
            Ok(json!({ "protocol": service.transfer_changes(automatic)? }))
        }
        "apply_changes" => {
            let input: Transferred = read(input)?;
            reply(service.apply_changes(input.protocol)?)
        }
        _ => Err(format!("Unknown storage call: {name}")),
    }
}
const LINKED: &str = "Editing a linked file requires Markdown.";
/// Never send a rich document alone to the file writer.
fn check_markdown(store: &mut Store, input: &SaveNote) -> Result<()> {
    let into_folder = store
        .notebooks()?
        .iter()
        .any(|b| b.root_id.is_some() && input.notebook_ids.contains(&b.id));
    let existing = store.file_source(&input.id, false)?.is_some();
    if (into_folder || existing) && input.markdown.is_none() && (!existing || input.content.is_some()) {
        return Err(LINKED.into());
    }
    Ok(())
}

#[cfg(not(feature = "sync-test"))]
fn backing_store(_folder: &Path) -> Arc<dyn CredentialStore> {
    Arc::new(stash_core::credentials::SystemCredentials)
}
#[cfg(feature = "sync-test")]
fn backing_store(folder: &Path) -> Arc<dyn CredentialStore> {
    struct TokenFile(std::path::PathBuf);
    impl CredentialStore for TokenFile {
        fn save(&self, _device: &str, token: &str) -> Result<()> {
            std::fs::write(&self.0, token).map_err(|e| e.to_string())
        }
        fn load(&self, _device: &str) -> Result<String> {
            std::fs::read_to_string(&self.0).map_err(|e| e.to_string())
        }
        fn load_silently(&self, device: &str) -> Result<String> {
            if self.0.with_extension("needs-approval").exists() {
                return Err("Approval required".into());
            }
            self.load(device)
        }
    }
    Arc::new(TokenFile(folder.join("test-token")))
}

fn credentials(folder: &Path) -> Arc<dyn CredentialStore> {
    Arc::new(credentials::Session::new(backing_store(folder)))
}

/// # Safety
/// `folder` is a C string.
#[no_mangle]
pub unsafe extern "C" fn stash_open(folder: *const c_char) -> *mut Service {
    let Ok(folder) = CStr::from_ptr(folder).to_str() else {
        return std::ptr::null_mut();
    };
    let folder = Path::new(folder);
    Box::into_raw(Box::new(Service::with_credentials(
        folder.into(),
        credentials(folder),
    )))
}
/// # Safety
/// `service` comes from `stash_open`, `name` is a C string and `input` has `input_length` bytes.
#[no_mangle]
pub unsafe extern "C" fn stash_call(
    service: *const Service,
    name: *const c_char,
    input: *const u8,
    input_length: usize,
    output_length: *mut usize,
) -> *mut u8 {
    let result = catch_unwind(AssertUnwindSafe(|| {
        let name = CStr::from_ptr(name).to_str().map_err(|e| e.to_string())?;
        let input = if input.is_null() {
            &[]
        } else {
            std::slice::from_raw_parts(input, input_length)
        };
        call(&*service, name, input)
    }))
    .unwrap_or_else(|_| Err("Storage error: a call stopped unexpectedly.".into()));
    let reply = match result {
        Ok(value) => json!({ "ok": value }),
        Err(error) if error == credentials::UNAVAILABLE => json!({ "error": error, "code": "keychain" }),
        Err(error) if error == stash_core::sync::SIGNED_OUT => json!({ "error": error, "code": "signedOut" }),
        Err(error) => json!({ "error": error }),
    };
    let bytes = reply.to_string().into_bytes().into_boxed_slice();
    *output_length = bytes.len();
    Box::into_raw(bytes).cast()
}
/// # Safety
/// `output` and `length` come from one `stash_call`.
#[no_mangle]
pub unsafe extern "C" fn stash_free(output: *mut u8, length: usize) {
    drop(Box::from_raw(std::ptr::slice_from_raw_parts_mut(output, length)));
}
/// # Safety
/// `service` comes from `stash_open` and no call is running.
#[no_mangle]
pub unsafe extern "C" fn stash_close(service: *mut Service) {
    drop(Box::from_raw(service));
}

#[cfg(test)]
mod tests {
    use super::*;

    fn service() -> (tempfile::TempDir, Service) {
        let dir = tempfile::tempdir().unwrap();
        let service = Service::with_credentials(dir.path().into(), credentials(dir.path()));
        (dir, service)
    }
    fn note(id: &str, revision: i64, operation: &str, books: Value) -> Vec<u8> {
        json!({
            "id": id, "title": "A", "notebookIds": books, "quickAccess": false, "tags": [], "text": "",
            "content": {"type": "doc", "content": [
                {"type": "listItem", "attrs": {"kind": "task", "checked": true}},
                {"type": "listItem", "attrs": {"kind": "task", "checked": false}}]},
            "pinned": false, "trashed": false, "expectedRevision": revision, "operationId": operation
        })
        .to_string()
        .into_bytes()
    }

    #[test]
    fn counts_checklists_and_keeps_conflicting_drafts() {
        let (_dir, service) = service();
        call(&service, "save_note", &note("n", 0, "1", json!([]))).unwrap();
        assert_eq!(
            call(&service, "checklists", &[]).unwrap(),
            json!([{"id": "n", "done": 1, "total": 2}])
        );
        let error = call(&service, "save_note", &note("n", 0, "2", json!([]))).unwrap_err();
        assert!(error.starts_with("REVISION_CONFLICT:"), "{error}");
        let library = call(&service, "library", &[]).unwrap();
        assert_eq!(library["conflicts"].as_array().unwrap().len(), 1);
    }
    #[test]
    fn keeps_versions_and_finds_links() {
        let (_dir, service) = service();
        call(&service, "save_note", &note("n", 0, "1", json!([]))).unwrap();
        let id = br#"{"id":"n"}"#;
        assert_eq!(call(&service, "note_versions", id).unwrap(), json!([]));
        call(&service, "keep_note_version", id).unwrap();
        let versions = call(&service, "note_versions", id).unwrap();
        let version = json!({ "id": versions[0]["id"] }).to_string().into_bytes();
        let version = call(&service, "note_version", &version).unwrap();
        assert_eq!((&version["noteId"], &version["title"]), (&json!("n"), &json!("A")));

        let mut link: Value = serde_json::from_slice(&note("m", 0, "2", json!([]))).unwrap();
        link["content"] = json!({"type": "doc", "content": [{"type": "paragraph", "content": [
            {"type": "noteReference", "attrs": {"noteId": "n", "fallbackTitle": "A"}}]}]});
        call(&service, "save_note", link.to_string().as_bytes()).unwrap();
        assert_eq!(call(&service, "backlinks", id).unwrap(), json!(["m"]));
    }
    #[test]
    fn linked_notes_require_markdown_for_body_changes() {
        let (dir, service) = service();
        let folder = dir.path().join("folder");
        std::fs::create_dir(&folder).unwrap();
        std::fs::write(folder.join("Plan.md"), "Text\n").unwrap();
        let library = service
            .access(|s| s.link_folder(folder.to_str().unwrap(), "Folder", None))
            .unwrap();
        let (id, book) = (&library.notes[0].id, &library.notebooks[0].id);
        let open = json!({ "id": id }).to_string().into_bytes();
        assert_eq!(call(&service, "note", &open).unwrap()["originals"][0], "Text
");
        assert_eq!(call(&service, "save_note", &note(id, 1, "1", json!([]))).unwrap_err(), LINKED);
        assert_eq!(call(&service, "save_note", &note("new", 0, "2", json!([book]))).unwrap_err(), LINKED);
        assert_eq!(std::fs::read_to_string(folder.join("Plan.md")).unwrap(), "Text\n");
        assert_eq!(std::fs::read_dir(&folder).unwrap().count(), 1);
    }
    #[test]
    fn sync_needs_a_connection_and_https() {
        let (_dir, service) = service();
        let status = call(&service, "sync_status", &[]).unwrap();
        assert_eq!(status["configured"], json!(false));
        assert!(call(&service, "transfer_changes", &[]).is_err());
        assert!(call(&service, "apply_changes", br#"{"protocol":3}"#).is_err());
        let input = br#"{"url":"http://example.com","username":"a","password":"b"}"#;
        assert!(call(&service, "sign_in_sync", input).unwrap_err().contains("HTTPS"));
    }
    #[test]
    fn a_panic_becomes_an_error() {
        let (_dir, service) = service();
        let panicked = catch_unwind(AssertUnwindSafe(|| {
            service.access(|_| -> Result<()> { panic!("test") })
        }));
        assert!(panicked.is_err());
        assert!(call(&service, "library", &[]).is_err());
    }
}
