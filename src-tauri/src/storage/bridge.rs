use super::*;
use std::sync::{
    atomic::{AtomicBool, Ordering},
    Arc, Mutex,
};
use crate::windows::{self, LibraryChange};
use tauri::{Emitter, Manager};

pub struct Service {
    credentials: Arc<dyn crate::credentials::CredentialStore>,
    pub dir: PathBuf,
    pub store: Mutex<Option<Store>>,
    syncing: AtomicBool,
    indexing: AtomicBool,
    pub ready: AtomicBool,
    pub exiting: AtomicBool,
}
struct SyncGuard(Arc<Service>);
impl Drop for SyncGuard {
    fn drop(&mut self) {
        self.0.syncing.store(false, Ordering::SeqCst);
    }
}
impl Service {
    pub fn with_credentials(
        dir: PathBuf,
        credentials: Arc<dyn crate::credentials::CredentialStore>,
    ) -> Self {
        Self {
            credentials,
            dir,
            store: Mutex::new(None),
            syncing: AtomicBool::new(false),
            indexing: AtomicBool::new(false),
            ready: AtomicBool::new(false),
            exiting: AtomicBool::new(false),
        }
    }
    /// Finishes the note search index in short batches, so saves and reads are never held up
    /// for long. Does nothing when a build is running or the index is complete.
    pub fn start_search_indexing(self: &Arc<Self>) {
        if self.indexing.swap(true, Ordering::SeqCst) {
            return;
        }
        let service = self.clone();
        tauri::async_runtime::spawn_blocking(move || {
            while !service.exiting.load(Ordering::SeqCst) {
                match service.access(|store| store.build_search_index_batch()) {
                    Ok(true) => break,
                    // Let other commands take the store between batches.
                    Ok(false) => std::thread::sleep(std::time::Duration::from_millis(10)),
                    Err(error) => {
                        eprintln!("Building the note search index stopped: {error}");
                        break;
                    }
                }
            }
            service.indexing.store(false, Ordering::SeqCst);
        });
    }
    fn access<T>(&self, action: impl FnOnce(&mut Store) -> Result<T>) -> Result<T> {
        let mut guard = self.store.lock().map_err(|_| {
            "The storage worker stopped unexpectedly. Keep your pending edits open.".to_string()
        })?;
        if guard.is_none() {
            let mut store = Store::open(&self.dir)?;
            store.credentials = self.credentials.clone();
            *guard = Some(store);
        }
        action(guard.as_mut().unwrap())
    }
}
async fn work<T: Send + 'static>(
    service: Arc<Service>,
    action: impl FnOnce(&mut Store) -> Result<T> + Send + 'static,
) -> Result<T> {
    tauri::async_runtime::spawn_blocking(move || service.access(action))
        .await
        .map_err(db_err)?
}
#[tauri::command]
pub async fn open_library(service: tauri::State<'_, Arc<Service>>) -> Result<Library> {
    let library = work(service.inner().clone(), |s| s.open_linked_library()).await?;
    service.inner().start_search_indexing();
    Ok(library)
}
/// What a note window shows of the library. Recovering interrupted file operations and
/// refreshing linked folders belong to the main window's startup, not to every window.
#[tauri::command]
pub async fn window_library(service: tauri::State<'_, Arc<Service>>) -> Result<Library> {
    work(service.inner().clone(), |s| s.library()).await
}
#[tauri::command]
pub async fn load_note(id: String, service: tauri::State<'_, Arc<Service>>) -> Result<Note> {
    work(service.inner().clone(), move |s| s.load_note(&id)).await
}
#[tauri::command]
pub async fn note_backlink_candidates(
    id: String,
    service: tauri::State<'_, Arc<Service>>,
) -> Result<Vec<String>> {
    work(service.inner().clone(), move |s| s.backlink_candidates(&id)).await
}
#[tauri::command]
pub async fn search_note_ids(
    input: note_search::NoteSearch,
    service: tauri::State<'_, Arc<Service>>,
) -> Result<note_search::NoteSearchResult> {
    let result = work(service.inner().clone(), move |s| s.search_note_ids(&input)).await?;
    if !result.indexed {
        // An index that was reset after damage has to be built again.
        service.inner().start_search_indexing();
    }
    Ok(result)
}
#[tauri::command]
pub async fn note_activity(
    service: tauri::State<'_, Arc<Service>>,
) -> Result<Vec<note_activity::ActivityDay>> {
    work(service.inner().clone(), |s| s.note_activity()).await
}
#[tauri::command]
pub async fn save_note(
    app: tauri::AppHandle,
    window: tauri::WebviewWindow,
    input: SaveNote,
    service: tauri::State<'_, Arc<Service>>,
) -> Result<SaveResponse> {
    let id = input.id.clone();
    let saved = work(service.inner().clone(), move |s| {
        match s.save_note(&input) {
            Ok(saved) => {
                // Native notes do not need their multi-MB body echoed back across IPC;
                // linked notes only need their updated title and FileSource metadata/markdown.
                let note = if let Some(source) = s.file_source(&input.id, true)? {
                    let mut note = s.note(&input.id, false)?;
                    note.source = Some(source);
                    Some(note)
                } else {
                    None
                };
                Ok(SaveResponse {
                    revision: saved.revision,
                    updated: saved.updated,
                    note,
                })
            }
            Err(error) => {
                if error.starts_with("FILE_CONFLICT:")
                    || error.starts_with("NAME_COLLISION:")
                    || error.starts_with("REVISION_CONFLICT:")
                {
                    s.conn
                        .execute(
                            "INSERT INTO file_conflicts VALUES(?,?,?) ON CONFLICT(note_id) DO UPDATE SET draft=excluded.draft,error=excluded.error",
                            params![input.id, serde_json::to_string(&input).map_err(db_err)?, error],
                        )
                        .map_err(db_err)?;
                }
                Err(error)
            }
        }
    })
    .await?;
    // Other windows hold their own copy of this note and its revision.
    windows::announce(
        &app,
        &LibraryChange::Note {
            id,
            revision: saved.revision,
            origin: window.label().to_string(),
        },
    );
    Ok(saved)
}
#[tauri::command]
pub async fn save_preferences(
    app: tauri::AppHandle,
    window: tauri::WebviewWindow,
    input: SavePreferences,
    service: tauri::State<'_, Arc<Service>>,
) -> Result<Saved> {
    let appearance = input.appearance.clone();
    let notebooks = serde_json::to_value(&input.notebooks).map_err(db_err)?;
    let saved = work(service.inner().clone(), move |s| s.save_preferences(&input)).await?;
    windows::announce(
        &app,
        &LibraryChange::Preferences {
            revision: saved.revision,
            appearance,
            notebooks,
            origin: window.label().to_string(),
        },
    );
    Ok(saved)
}
#[tauri::command]
pub async fn delete_notebook(
    app: tauri::AppHandle,
    window: tauri::WebviewWindow,
    input: DeleteNotebookRequest,
    service: tauri::State<'_, Arc<Service>>,
) -> Result<Library> {
    let library = work(service.inner().clone(), move |s| s.delete_notebook(&input)).await?;
    announce_library(&app, &window);
    Ok(library)
}
/// Sync, conversion and notebook deletion can change any note's saved revision.
fn announce_library(app: &tauri::AppHandle, window: &tauri::WebviewWindow) {
    windows::announce(app, &LibraryChange::Library { origin: window.label().to_string() });
}
/// A note window edits one native note. It must exist and live in the library database.
pub async fn check_note_window(service: Arc<Service>, id: String) -> Result<()> {
    work(service, move |s| {
        let note = s.note(&id, false)?;
        if note.source.is_some() {
            return Err("Notes in linked folders cannot open in their own window yet.".into());
        }
        if note.trashed {
            return Err("Restore this note from Trash before opening it in a window.".into());
        }
        let conflicted: bool = s
            .conn
            .query_row(
                "SELECT EXISTS(SELECT 1 FROM file_conflicts WHERE note_id=?)",
                [&id],
                |row| row.get(0),
            )
            .map_err(db_err)?;
        if conflicted {
            return Err("Resolve this note's conflicting changes before opening it in a window.".into());
        }
        Ok(())
    })
    .await
}
#[tauri::command]
pub fn frontend_ready(
    _window: tauri::WebviewWindow,
    _service: tauri::State<'_, Arc<Service>>,
    _registry: tauri::State<'_, windows::WindowRegistry>,
) {
    #[cfg(desktop)]
    {
        if _window.label() == windows::MAIN {
            _service.ready.store(true, Ordering::SeqCst);
        }
        _registry.register(_window.label());
    }
}
/// A window has saved everything. The app exits once every window has.
#[tauri::command]
pub fn finish_quit(
    _app: tauri::AppHandle,
    _window: tauri::WebviewWindow,
    _service: tauri::State<'_, Arc<Service>>,
    _registry: tauri::State<'_, windows::WindowRegistry>,
) {
    #[cfg(desktop)]
    {
        if !_registry.quit_active() {
            // The quit started in this window (for example "Retry and quit").
            let others: Vec<_> = _registry
                .begin_quit()
                .into_iter()
                .filter(|label| label != _window.label())
                .collect();
            windows::ask_to_save(&_app, &others);
        }
        if _registry.finish_quit(_window.label()) {
            exit_app(&_app);
        }
    }
}
#[cfg(desktop)]
pub fn exit_app(app: &tauri::AppHandle) {
    app.state::<Arc<Service>>().exiting.store(true, Ordering::SeqCst);
    app.exit(0);
}
#[cfg(desktop)]
pub fn request_quit(app: &tauri::AppHandle) -> bool {
    let service = app.state::<Arc<Service>>();
    if service.exiting.load(Ordering::SeqCst) || !service.ready.load(Ordering::SeqCst) {
        return false;
    }
    if let Some(window) = app.get_webview_window(windows::MAIN) {
        let _ = window.show();
        let _ = window.set_focus();
    }
    let waiting = app.state::<windows::WindowRegistry>().begin_quit();
    windows::ask_to_save(app, &waiting);
    true
}

#[tauri::command]
pub async fn scan_folder(path: String) -> Result<linked::Scan> {
    tauri::async_runtime::spawn_blocking(move || linked::scan(&path))
        .await
        .map_err(db_err)?
}
#[tauri::command]
pub async fn link_folder(
    path: String,
    name: String,
    parent: Option<String>,
    service: tauri::State<'_, Arc<Service>>,
) -> Result<Library> {
    work(service.inner().clone(), move |s| {
        s.link_folder(&path, &name, parent)
    })
    .await
}
#[tauri::command]
pub async fn refresh_folder(
    id: String,
    service: tauri::State<'_, Arc<Service>>,
) -> Result<Library> {
    let service = service.inner().clone();
    tauri::async_runtime::spawn_blocking(move || {
        let root_path = service.access(|s| Ok(s.root_path(&id)))?;
        let scan = root_path.and_then(|p| linked::scan_files(&p));
        service.access(|s| {
            s.apply_root_scan(&id, scan)?;
            s.library()
        })
    })
    .await
    .map_err(db_err)?
}
#[tauri::command]
pub async fn reselect_folder(
    id: String,
    path: String,
    service: tauri::State<'_, Arc<Service>>,
) -> Result<Library> {
    work(service.inner().clone(), move |s| {
        s.reselect_root(&id, &path)
    })
    .await
}
#[tauri::command]
pub async fn create_child_notebook(
    parent: String,
    name: String,
    service: tauri::State<'_, Arc<Service>>,
) -> Result<Library> {
    work(service.inner().clone(), move |s| {
        s.create_child(&parent, &name)
    })
    .await
}
#[tauri::command]
pub async fn read_note_asset(
    id: String,
    href: String,
    service: tauri::State<'_, Arc<Service>>,
) -> Result<String> {
    let service = service.inner().clone();
    tauri::async_runtime::spawn_blocking(move || {
        let (root, relative_path) = service.access(|s| s.resolve_asset_base(&id))?;
        linked::read_asset_from_disk(&root, &relative_path, &href)
    })
    .await
    .map_err(db_err)?
}
#[tauri::command]
pub async fn write_note_asset(
    id: String,
    name: String,
    data: String,
    service: tauri::State<'_, Arc<Service>>,
) -> Result<String> {
    work(service.inner().clone(), move |s| {
        s.write_asset(&id, &name, &data)
    })
    .await
}
#[tauri::command]
pub async fn resolve_file_conflict(
    id: String,
    service: tauri::State<'_, Arc<Service>>,
) -> Result<Option<Note>> {
    work(service.inner().clone(), move |s| {
        s.abandon_operations(&id)?;
        if s.note(&id, false).is_err() {
            return Ok(None);
        }
        s.load_note(&id).map(Some)
    })
    .await
}
#[tauri::command]
pub async fn inspect_file_conflict(
    id: String,
    service: tauri::State<'_, Arc<Service>>,
) -> Result<Option<Note>> {
    work(service.inner().clone(), move |s| {
        if s.note(&id, false).is_err() {
            return Ok(None);
        }
        s.load_note(&id).map(Some)
    })
    .await
}

#[derive(Serialize)]
pub struct SaveResponse {
    pub revision: i64,
    pub updated: i64,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub note: Option<Note>,
}
#[tauri::command]
pub async fn clear_file_conflict(
    id: String,
    service: tauri::State<'_, Arc<Service>>,
) -> Result<()> {
    work(service.inner().clone(), move |s| {
        s.conn
            .execute("DELETE FROM file_conflicts WHERE note_id=?", [id])
            .map_err(db_err)?;
        Ok(())
    })
    .await
}

#[tauri::command]
pub async fn preserve_file_conflict(
    input: SaveNote,
    error: String,
    service: tauri::State<'_, Arc<Service>>,
) -> Result<()> {
    work(service.inner().clone(), move |s| {
        s.conn.execute("INSERT INTO file_conflicts VALUES(?,?,?) ON CONFLICT(note_id) DO UPDATE SET draft=excluded.draft,error=excluded.error", params![input.id,serde_json::to_string(&input).map_err(db_err)?,error]).map_err(db_err)?;
        Ok(())
    }).await
}

#[tauri::command]
pub async fn sync_status(service: tauri::State<'_, Arc<Service>>) -> Result<sync::Status> {
    work(service.inner().clone(), |s| s.sync_status()).await
}
#[tauri::command]
pub async fn configure_sync(
    url: String,
    token: String,
    service: tauri::State<'_, Arc<Service>>,
) -> Result<sync::Status> {
    let service = service.inner().clone();
    tauri::async_runtime::spawn_blocking(move || {
        let url = sync::validate_sync_config(&url, &token)?;
        let http = sync::http_client()?;
        // Network validation and Keychain IPC run outside the Store mutex.
        let info = sync::fetch_server_info(&http, &url, token.trim())?;
        let device = service.access(|s| s.check_sync_pairing(&info.library_id))?;
        service.credentials.save(&device, token.trim())?;
        service.access(|s| s.save_sync_endpoint(&url, &info.library_id))
    })
    .await
    .map_err(db_err)?
}
#[tauri::command]
pub async fn sign_in_sync(
    url: String,
    username: String,
    password: String,
    service: tauri::State<'_, Arc<Service>>,
) -> Result<sync::Status> {
    let service = service.inner().clone();
    tauri::async_runtime::spawn_blocking(move || {
        let url = sync::validate_sync_url(&url)?;
        let http = sync::http_client()?;
        let device = service.access(|s| s.sync_device())?;
        let token = sync::sign_in(&http, &url, &username, &password, &device)?;
        let info = sync::fetch_server_info(&http, &url, &token)?;
        service.access(|s| s.check_sync_pairing(&info.library_id))?;
        service.credentials.save(&device, &token)?;
        service.access(|s| s.save_sync_endpoint(&url, &info.library_id))
    })
    .await
    .map_err(db_err)?
}
#[tauri::command]
pub async fn sync_library(
    app: tauri::AppHandle,
    window: tauri::WebviewWindow,
    service: tauri::State<'_, Arc<Service>>,
) -> Result<sync::Outcome> {
    let service = service.inner().clone();
    let progress = app.clone();
    let outcome = tauri::async_runtime::spawn_blocking(move || {
        let app = progress;
        if service
            .syncing
            .compare_exchange(false, true, Ordering::SeqCst, Ordering::SeqCst)
            .is_err()
        {
            return Err("Sync is already in progress.".into());
        }
        let _guard = SyncGuard(service.clone());
        let (url, device, identity) = service.access(|s| s.sync_connection())?;
        // Keychain IPC and blocking HTTP run outside the Store mutex so local reads/saves
        // and save-before-quit never stall behind a slow sync request.
        let token = service.credentials.load(&device)?;
        let http = sync::http_client()?;
        let info = sync::fetch_server_info(&http, &url, &token)?;
        if info.library_id != identity {
            return Err(
                "Sync server identity or protocol changed. Local notes were not uploaded.".into(),
            );
        }
        let protocol = info.protocol;
        service.access(|s| s.prepare_cycle(protocol))?;
        while let Some((seq, op)) = service.access(|s| s.next_outbox_operation())? {
            let _ = app.emit("sync-progress", "Uploading changes…");
            let receipt = sync::push_operation(&http, &url, &token, &op)?;
            service.access(|s| s.record_push_receipt(seq, &op, receipt))?;
        }
        loop {
            let (after, target) = service.access(|s| s.pull_cursor())?;
            if target == Some(after) {
                break;
            }
            let _ = app.emit("sync-progress", "Downloading changes…");
            let page = sync::pull_page(&http, &url, &token, after, target)?;
            service.access(|s| s.stage_page(page))?;
        }
        let _ = app.emit("sync-progress", "Saving synced notes…");
        service.access(|s| {
            s.finish_sync()?;
            s.record_protocol_warnings(protocol)?;
            Ok(sync::Outcome {
                library: s.library()?,
                status: s.sync_status()?,
            })
        })
    })
    .await
    .map_err(db_err)??;
    announce_library(&app, &window);
    Ok(outcome)
}

#[tauri::command]
pub async fn prepare_notebook_conversion(
    id: String,
    service: tauri::State<'_, Arc<Service>>,
) -> Result<conversion::Preparation> {
    work(service.inner().clone(), move |s| s.prepare_conversion(&id)).await
}
#[tauri::command]
pub async fn read_conversion_image(
    token: String,
    id: String,
    href: String,
    service: tauri::State<'_, Arc<Service>>,
) -> Result<String> {
    work(service.inner().clone(), move |s| {
        s.conversion_image(&token, &id, &href)
    })
    .await
}
#[tauri::command]
pub async fn commit_notebook_conversion(
    app: tauri::AppHandle,
    window: tauri::WebviewWindow,
    token: String,
    documents: Vec<conversion::Document>,
    service: tauri::State<'_, Arc<Service>>,
) -> Result<Library> {
    let library = work(service.inner().clone(), move |s| {
        s.commit_conversion(&token, documents)
    })
    .await?;
    announce_library(&app, &window);
    Ok(library)
}

#[tauri::command]
pub async fn open_external_file(href: String) -> Result<()> {
    let url = reqwest::Url::parse(&href).map_err(db_err)?;
    if url.scheme() != "file" {
        return Err("Only local file links are supported here.".into());
    }
    let path = url.to_file_path().map_err(|_| "Invalid local file link")?;
    if !path.is_file() {
        return Err("The linked file is missing or unavailable.".into());
    }
    #[cfg(target_os = "macos")]
    let program = "open";
    #[cfg(target_os = "windows")]
    let program = "explorer";
    #[cfg(not(any(target_os = "macos", target_os = "windows")))]
    let program = "xdg-open";
    tauri::async_runtime::spawn_blocking(move || {
        let status = std::process::Command::new(program)
            .arg(path)
            .status()
            .map_err(db_err)?;
        if status.success() {
            Ok(())
        } else {
            Err("Could not open the linked file.".into())
        }
    })
    .await
    .map_err(db_err)?
}

#[tauri::command]
pub async fn list_pdfs(service: tauri::State<'_, Arc<Service>>) -> Result<Vec<pdf::PdfDocument>> {
    work(service.inner().clone(), |s| s.list_pdfs()).await
}
#[tauri::command]
pub async fn import_pdf(
    path: String,
    service: tauri::State<'_, Arc<Service>>,
) -> Result<pdf::PdfDocument> {
    let service = service.inner().clone();
    tauri::async_runtime::spawn_blocking(move || {
        let dir = service.access(|s| Ok(s.pdf_dir()))?;
        let staged = pdf::stage_pdf_import(Path::new(&path), &dir)?;
        service.access(move |s| s.commit_pdf_import(staged))
    })
    .await
    .map_err(db_err)?
}
#[tauri::command]
pub async fn read_pdf_range(
    id: String,
    begin: u64,
    end: u64,
    service: tauri::State<'_, Arc<Service>>,
) -> Result<tauri::ipc::Response> {
    let service = service.inner().clone();
    tauri::async_runtime::spawn_blocking(move || {
        let (path, size) = service.access(|s| s.resolve_pdf_range(&id, begin, end))?;
        pdf::read_range_from_file(&path, size, begin, end)
    })
    .await
    .map_err(db_err)?
    .map(tauri::ipc::Response::new)
}
#[tauri::command]
pub async fn save_pdf_reading(id: String, reading: pdf::ReadingState, service: tauri::State<'_, Arc<Service>>) -> Result<()> {
    work(service.inner().clone(), move |s| s.save_pdf_reading(&id, &reading)).await
}

#[tauri::command]
pub async fn list_pdf_companions(service: tauri::State<'_, Arc<Service>>) -> Result<std::collections::BTreeMap<String, String>> {
    work(service.inner().clone(), |s| s.list_pdf_companions()).await
}
#[tauri::command]
pub async fn ensure_pdf_companion(document_id: String, service: tauri::State<'_, Arc<Service>>) -> Result<Note> {
    work(service.inner().clone(), move |s| s.ensure_pdf_companion(&document_id)).await
}
#[tauri::command]
pub async fn list_projects(service: tauri::State<'_, Arc<Service>>) -> Result<projects::ProjectData> {
    work(service.inner().clone(), |s| s.project_data()).await
}
#[tauri::command]
pub async fn save_projects(
    app: tauri::AppHandle,
    window: tauri::WebviewWindow,
    changes: projects::ProjectChanges,
    service: tauri::State<'_, Arc<Service>>,
) -> Result<projects::ProjectData> {
    let saved = work(service.inner().clone(), move |s| s.save_project_changes(&changes)).await?;
    let _ = tauri::Emitter::emit(&app, "projects-changed", window.label());
    Ok(saved)
}
#[tauri::command]
pub async fn note_versions(
    note_id: String,
    service: tauri::State<'_, Arc<Service>>,
) -> Result<Vec<versions::NoteVersionSummary>> {
    work(service.inner().clone(), move |s| s.note_versions(&note_id)).await
}
#[tauri::command]
pub async fn note_version(id: i64, service: tauri::State<'_, Arc<Service>>) -> Result<versions::NoteVersion> {
    work(service.inner().clone(), move |s| s.note_version(id)).await
}
#[tauri::command]
pub async fn keep_note_version(note_id: String, service: tauri::State<'_, Arc<Service>>) -> Result<()> {
    work(service.inner().clone(), move |s| s.keep_note_version(&note_id)).await
}
#[tauri::command]
pub async fn list_habits(service: tauri::State<'_, Arc<Service>>) -> Result<habits::HabitData> {
    work(service.inner().clone(), |s| s.habit_data()).await
}
#[tauri::command]
pub async fn save_habits(
    app: tauri::AppHandle,
    window: tauri::WebviewWindow,
    changes: habits::HabitChanges,
    service: tauri::State<'_, Arc<Service>>,
) -> Result<habits::HabitData> {
    let saved = work(service.inner().clone(), move |s| s.save_habit_changes(&changes)).await?;
    let _ = tauri::Emitter::emit(&app, "habits-changed", window.label());
    Ok(saved)
}
#[tauri::command]
pub async fn task_mentions(
    task_id: String,
    service: tauri::State<'_, Arc<Service>>,
) -> Result<Vec<String>> {
    work(service.inner().clone(), move |s| s.task_mentions(&task_id)).await
}
