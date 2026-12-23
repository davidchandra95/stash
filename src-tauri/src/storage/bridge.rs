use super::*;
use crate::windows::{self, LibraryChange};
pub use stash_core::service::{SaveResponse, Service};
#[cfg(desktop)]
use std::sync::atomic::Ordering;
use std::{path::Path, sync::Arc};
use tauri::{Emitter, Manager};

/// Builds the rest of the note search index without holding up the caller.
fn start_search_indexing(service: &Arc<Service>) {
    let service = service.clone();
    tauri::async_runtime::spawn_blocking(move || service.build_search_index());
}
/// Runs a call that blocks away from the interface.
async fn blocking<T: Send + 'static>(
    service: &tauri::State<'_, Arc<Service>>,
    action: impl FnOnce(&Service) -> Result<T> + Send + 'static,
) -> Result<T> {
    let service = service.inner().clone();
    tauri::async_runtime::spawn_blocking(move || action(&service))
        .await
        .map_err(db_err)?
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
    start_search_indexing(service.inner());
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
        start_search_indexing(service.inner());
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
    let saved = blocking(&service, move |s| s.save_note(&input)).await?;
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
pub async fn check_note_window(
    service: &tauri::State<'_, Arc<Service>>,
    id: String,
) -> Result<()> {
    blocking(service, move |s| s.check_note_window(&id)).await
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
    blocking(&service, move |s| s.refresh_folder(&id)).await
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
    blocking(&service, move |s| s.read_note_asset(&id, &href)).await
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
    blocking(&service, move |s| s.resolve_file_conflict(&id)).await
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

#[tauri::command]
pub async fn clear_file_conflict(
    id: String,
    service: tauri::State<'_, Arc<Service>>,
) -> Result<()> {
    blocking(&service, move |s| s.clear_file_conflict(&id)).await
}

#[tauri::command]
pub async fn preserve_file_conflict(
    input: SaveNote,
    error: String,
    service: tauri::State<'_, Arc<Service>>,
) -> Result<()> {
    blocking(&service, move |s| s.preserve_file_conflict(&input, &error)).await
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
    blocking(&service, move |s| s.configure_sync(&url, &token)).await
}
#[tauri::command]
pub async fn sign_in_sync(
    url: String,
    username: String,
    password: String,
    service: tauri::State<'_, Arc<Service>>,
) -> Result<sync::Status> {
    blocking(&service, move |s| s.sign_in_sync(&url, &username, &password)).await
}
#[tauri::command]
pub async fn sync_library(
    app: tauri::AppHandle,
    window: tauri::WebviewWindow,
    service: tauri::State<'_, Arc<Service>>,
) -> Result<sync::Outcome> {
    let progress = app.clone();
    let outcome = blocking(&service, move |s| {
        s.sync_library(|message| {
            let _ = progress.emit("sync-progress", message);
        })
    })
    .await?;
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
    blocking(&service, move |s| s.import_pdf(Path::new(&path))).await
}
#[tauri::command]
pub async fn read_pdf_range(
    id: String,
    begin: u64,
    end: u64,
    service: tauri::State<'_, Arc<Service>>,
) -> Result<tauri::ipc::Response> {
    blocking(&service, move |s| s.read_pdf_range(&id, begin, end))
        .await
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
