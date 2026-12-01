//! Extra desktop windows that each edit one note beside the main window.
//!
//! Every webview has its own frontend `Library` with its own per-note revisions, while
//! this process owns the one SQLite store. So every successful save is announced to all
//! windows (`library-changed`), and the store's revision check rejects a stale save. The
//! frontend then adopts the newer note or raises a conflict instead of overwriting.
//! Quit waits for every window that registered itself to flush before the app exits.
use serde::Serialize;
use serde_json::Value;
use std::collections::HashSet;
use std::sync::Mutex;
#[cfg(desktop)]
use tauri::Manager;
use tauri::{Emitter, Runtime};

pub const MAIN: &str = "main";
const NOTE_PREFIX: &str = "note-";
pub const LIBRARY_CHANGED: &str = "library-changed";
pub const SAVE_BEFORE_QUIT: &str = "save-before-quit";
pub const QUIT_CANCELLED: &str = "quit-cancelled";
pub const FLUSH_BEFORE_CLOSE: &str = "flush-before-close";

/// What changed in the shared library, and which window changed it.
/// The origin window already knows, so it ignores its own announcements.
#[derive(Clone, Debug, PartialEq, Serialize)]
#[serde(tag = "kind", rename_all = "camelCase")]
pub enum LibraryChange {
    Note {
        id: String,
        revision: i64,
        origin: String,
    },
    Preferences {
        revision: i64,
        appearance: Value,
        notebooks: Value,
        origin: String,
    },
    /// Sync, conversion or notebook deletion: any note may have changed.
    Library { origin: String },
}

pub fn announce<R: Runtime>(app: &impl Emitter<R>, change: &LibraryChange) {
    if let Err(error) = app.emit(LIBRARY_CHANGED, change) {
        eprintln!("Could not tell other windows about a library change: {error}");
    }
}

/// `note-<id>`. Labels only allow a few characters, so anything else is refused.
pub fn note_window_label(id: &str) -> Result<String, String> {
    let valid = !id.is_empty()
        && id.len() <= 64
        && id
            .bytes()
            .all(|b| b.is_ascii_alphanumeric() || b == b'-' || b == b'_');
    if valid {
        Ok(format!("{NOTE_PREFIX}{id}"))
    } else {
        Err("This note cannot be opened in its own window.".into())
    }
}

pub fn is_note_window(label: &str) -> bool {
    label.strip_prefix(NOTE_PREFIX).is_some_and(|id| !id.is_empty())
}

/// Offsets a new window from the one that opened it, so stacked windows stay visible.
pub fn cascade(origin: (f64, f64), existing: usize) -> (f64, f64) {
    let step = 28.0 * ((existing % 6) as f64 + 1.0);
    (origin.0 + step, origin.1 + step)
}

/// Windows that must finish saving before the app exits.
#[derive(Debug, Default)]
pub struct QuitCoordinator {
    active: bool,
    waiting: HashSet<String>,
}
impl QuitCoordinator {
    /// Starts a quit. A quit already in progress keeps the windows still saving.
    pub fn begin(&mut self, labels: impl IntoIterator<Item = String>) -> Vec<String> {
        if !self.active {
            self.active = true;
            self.waiting = labels.into_iter().collect();
        }
        let mut waiting: Vec<String> = self.waiting.iter().cloned().collect();
        waiting.sort();
        waiting
    }
    pub fn is_active(&self) -> bool {
        self.active
    }
    /// A window saved everything. True once every window has.
    pub fn finished(&mut self, label: &str) -> bool {
        if !self.active {
            return false;
        }
        self.waiting.remove(label);
        self.waiting.is_empty()
    }
    /// A window could not save, so nothing may exit. False when no quit was running.
    pub fn cancel(&mut self) -> bool {
        let was_active = self.active;
        self.active = false;
        self.waiting.clear();
        was_active
    }
}

#[derive(Default)]
pub struct WindowRegistry {
    ready: Mutex<HashSet<String>>,
    shown: Mutex<HashSet<String>>,
    quit: Mutex<QuitCoordinator>,
}
impl WindowRegistry {
    /// A window whose frontend listens for quit and close requests.
    pub fn register(&self, label: &str) {
        self.ready.lock().unwrap().insert(label.to_string());
    }
    pub fn is_ready(&self, label: &str) -> bool {
        self.ready.lock().unwrap().contains(label)
    }
    pub fn ready_labels(&self) -> Vec<String> {
        let mut labels: Vec<_> = self.ready.lock().unwrap().iter().cloned().collect();
        labels.sort();
        labels
    }
    /// True the first time a window is revealed. Later theme changes must not reopen
    /// a window the user has hidden.
    pub fn mark_shown(&self, label: &str) -> bool {
        self.shown.lock().unwrap().insert(label.to_string())
    }
    pub fn is_shown(&self, label: &str) -> bool {
        self.shown.lock().unwrap().contains(label)
    }
    /// A window is gone. True when it was the last one a running quit was waiting for.
    pub fn forget(&self, label: &str) -> bool {
        self.ready.lock().unwrap().remove(label);
        self.shown.lock().unwrap().remove(label);
        self.quit.lock().unwrap().finished(label)
    }
    pub fn begin_quit(&self) -> Vec<String> {
        let labels = self.ready_labels();
        self.quit.lock().unwrap().begin(labels)
    }
    pub fn quit_active(&self) -> bool {
        self.quit.lock().unwrap().is_active()
    }
    pub fn finish_quit(&self, label: &str) -> bool {
        self.quit.lock().unwrap().finished(label)
    }
    pub fn cancel_quit(&self) -> bool {
        self.quit.lock().unwrap().cancel()
    }
}

/// Asks the windows still saving to save, and then to report back with `finish_quit`.
pub fn ask_to_save<R: Runtime>(app: &impl Emitter<R>, labels: &[String]) {
    for label in labels {
        if let Err(error) = app.emit_to(label.as_str(), SAVE_BEFORE_QUIT, ()) {
            eprintln!("Could not ask window {label} to save before quitting: {error}");
        }
    }
}

#[tauri::command]
pub fn cancel_quit(app: tauri::AppHandle, window: tauri::WebviewWindow, registry: tauri::State<'_, WindowRegistry>) {
    if registry.cancel_quit() {
        // Windows that already saved are waiting with editing locked.
        if let Err(error) = app.emit(QUIT_CANCELLED, ()) {
            eprintln!("Could not tell windows the quit was cancelled: {error}");
        }
        let _ = window.show();
        let _ = window.set_focus();
    }
}

/// Names the window after its note, so the Window menu and Mission Control tell them apart.
#[tauri::command]
pub fn set_window_title(window: tauri::WebviewWindow, title: String) -> Result<(), String> {
    window
        .set_title(&title.chars().take(120).collect::<String>())
        .map_err(|error| error.to_string())
}

#[tauri::command]
pub fn close_note_window(window: tauri::WebviewWindow) -> Result<(), String> {
    if !is_note_window(window.label()) {
        return Err("Only note windows can be closed this way.".into());
    }
    window.destroy().map_err(|error| error.to_string())
}

#[tauri::command]
pub async fn open_note_window(
    app: tauri::AppHandle,
    window: tauri::WebviewWindow,
    id: String,
    service: tauri::State<'_, std::sync::Arc<crate::storage::bridge::Service>>,
) -> Result<(), String> {
    #[cfg(not(desktop))]
    {
        let _ = (app, window, id, service);
        Err("Separate note windows are only available on desktop.".into())
    }
    #[cfg(desktop)]
    {
        let label = note_window_label(&id)?;
        let existing_id = id.clone();
        crate::storage::bridge::check_note_window(service.inner().clone(), existing_id).await?;
        if let Some(existing) = app.get_webview_window(&label) {
            let _ = existing.unminimize();
            existing.show().map_err(|error| error.to_string())?;
            return existing.set_focus().map_err(|error| error.to_string());
        }
        let open = app
            .webview_windows()
            .keys()
            .filter(|label| is_note_window(label))
            .count();
        let mut builder = tauri::WebviewWindowBuilder::new(
            &app,
            &label,
            // The page reads this and renders only the note editor.
            tauri::WebviewUrl::App(format!("index.html?note={id}").into()),
        )
        .title("Stash")
        .inner_size(780.0, 720.0)
        .min_inner_size(480.0, 360.0)
        // Shown by `show_startup_window` once the page has painted its theme.
        .visible(false)
        .transparent(true)
        .disable_drag_drop_handler();
        #[cfg(target_os = "macos")]
        {
            builder = builder
                .title_bar_style(tauri::TitleBarStyle::Overlay)
                .hidden_title(true)
                .traffic_light_position(tauri::LogicalPosition::new(14.0, 18.0));
        }
        if let (Ok(position), Ok(scale)) = (window.outer_position(), window.scale_factor()) {
            let (x, y) = cascade((position.x as f64 / scale, position.y as f64 / scale), open);
            builder = builder.position(x, y);
        }
        builder.build().map_err(|error| error.to_string())?;
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::sync::{Arc, Mutex};
    use tauri::Listener;

    #[test]
    fn labels_only_accept_safe_note_ids() {
        assert_eq!(
            note_window_label("0b3c-9F_a").as_deref(),
            Ok("note-0b3c-9F_a")
        );
        for bad in ["", "a b", "a/b", "../x", "é", &"x".repeat(65)] {
            assert!(note_window_label(bad).is_err(), "{bad:?}");
        }
    }

    #[test]
    fn only_note_labels_are_note_windows() {
        assert!(is_note_window("note-abc"));
        assert!(!is_note_window("note-"));
        assert!(!is_note_window("main"));
        assert!(!is_note_window("notebook-1"));
    }

    #[test]
    fn new_windows_cascade_and_wrap() {
        assert_eq!(cascade((100.0, 50.0), 0), (128.0, 78.0));
        assert_eq!(cascade((100.0, 50.0), 2), (184.0, 134.0));
        assert_eq!(cascade((100.0, 50.0), 6), cascade((100.0, 50.0), 0));
    }

    #[test]
    fn changes_serialize_with_a_kind_tag() {
        let note = serde_json::to_value(LibraryChange::Note {
            id: "n1".into(),
            revision: 4,
            origin: "main".into(),
        })
        .unwrap();
        assert_eq!(
            note,
            serde_json::json!({"kind":"note","id":"n1","revision":4,"origin":"main"})
        );
        let library = serde_json::to_value(LibraryChange::Library { origin: "main".into() }).unwrap();
        assert_eq!(library, serde_json::json!({"kind":"library","origin":"main"}));
    }

    #[test]
    fn announcements_reach_every_window_listener() {
        let app = tauri::test::mock_app();
        let seen = Arc::new(Mutex::new(Vec::<String>::new()));
        let sink = seen.clone();
        app.listen(LIBRARY_CHANGED, move |event| {
            sink.lock().unwrap().push(event.payload().to_string());
        });
        announce(
            app.handle(),
            &LibraryChange::Note { id: "n1".into(), revision: 2, origin: "note-n1".into() },
        );
        let seen = seen.lock().unwrap();
        assert_eq!(seen.len(), 1);
        let payload: Value = serde_json::from_str(&seen[0]).unwrap();
        assert_eq!(payload["origin"], "note-n1");
        assert_eq!(payload["revision"], 2);
    }

    #[test]
    fn quit_waits_for_every_window() {
        let mut quit = QuitCoordinator::default();
        let asked = quit.begin(["main".to_string(), "note-a".to_string()]);
        assert_eq!(asked, ["main", "note-a"]);
        assert!(!quit.finished("main"));
        assert!(quit.finished("note-a"));
    }

    #[test]
    fn a_second_quit_request_keeps_windows_still_saving() {
        let mut quit = QuitCoordinator::default();
        quit.begin(["main".to_string(), "note-a".to_string()]);
        quit.finished("main");
        // Cmd+Q again, and a window opened meanwhile must not make main wait again.
        let asked = quit.begin(["main".to_string(), "note-a".to_string(), "note-b".to_string()]);
        assert_eq!(asked, ["note-a"]);
        assert!(quit.finished("note-a"));
    }

    #[test]
    fn a_failed_window_cancels_the_quit_for_everyone() {
        let mut quit = QuitCoordinator::default();
        quit.begin(["main".to_string(), "note-a".to_string()]);
        quit.finished("main");
        assert!(quit.cancel());
        assert!(!quit.is_active());
        // A late success from the other window cannot exit the app.
        assert!(!quit.finished("note-a"));
        assert!(!quit.cancel());
        // The next quit asks everyone again.
        assert_eq!(quit.begin(["main".to_string()]), ["main"]);
    }

    #[test]
    fn finishing_without_a_quit_never_exits() {
        assert!(!QuitCoordinator::default().finished("main"));
    }

    #[test]
    fn closing_the_last_awaited_window_completes_the_quit() {
        let registry = WindowRegistry::default();
        registry.register("main");
        registry.register("note-a");
        assert_eq!(registry.begin_quit(), ["main", "note-a"]);
        assert!(!registry.finish_quit("main"));
        assert!(registry.forget("note-a"));
        assert_eq!(registry.ready_labels(), ["main"]);
    }

    #[test]
    fn a_window_is_revealed_once() {
        let registry = WindowRegistry::default();
        assert!(registry.mark_shown("main"));
        assert!(!registry.mark_shown("main"));
        assert!(registry.mark_shown("note-a"));
        registry.forget("note-a");
        assert!(registry.mark_shown("note-a"));
    }
}
