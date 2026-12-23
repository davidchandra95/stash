//! One open library that any number of threads can use. It knows nothing about the app around
//! it: every call blocks, so the app picks the thread, and tells its own windows what changed.
use super::*;
use std::sync::{
    atomic::{AtomicBool, Ordering},
    Arc, Mutex,
};

pub struct Service {
    credentials: Arc<dyn credentials::CredentialStore>,
    pub dir: PathBuf,
    pub store: Mutex<Option<Store>>,
    syncing: AtomicBool,
    indexing: AtomicBool,
    pub ready: AtomicBool,
    pub exiting: AtomicBool,
}
/// Marks a job as running until it ends, however it ends.
struct Running<'a>(&'a AtomicBool);
impl<'a> Running<'a> {
    /// None when the job is running already.
    fn start(flag: &'a AtomicBool) -> Option<Self> {
        (!flag.swap(true, Ordering::SeqCst)).then_some(Self(flag))
    }
}
impl Drop for Running<'_> {
    fn drop(&mut self) {
        self.0.store(false, Ordering::SeqCst);
    }
}
#[derive(Serialize)]
pub struct SaveResponse {
    pub revision: i64,
    pub updated: i64,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub note: Option<Note>,
}
impl Service {
    pub fn with_credentials(
        dir: PathBuf,
        credentials: Arc<dyn credentials::CredentialStore>,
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
    /// Runs one action on the library, which is opened first if it isn't yet.
    pub fn access<T>(&self, action: impl FnOnce(&mut Store) -> Result<T>) -> Result<T> {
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
    /// Finishes the note search index in short batches, so saves and reads are never held up
    /// for long. Does nothing when a build is running or the index is complete.
    pub fn build_search_index(&self) {
        let Some(_running) = Running::start(&self.indexing) else {
            return;
        };
        while !self.exiting.load(Ordering::SeqCst) {
            match self.access(|store| store.build_search_index_batch()) {
                Ok(true) => break,
                // Let other calls take the store between batches.
                Ok(false) => std::thread::sleep(std::time::Duration::from_millis(10)),
                Err(error) => {
                    eprintln!("Building the note search index stopped: {error}");
                    break;
                }
            }
        }
    }

    /// Saves a note, and keeps the draft in the library when it conflicts with a newer change.
    pub fn save_note(&self, input: &SaveNote) -> Result<SaveResponse> {
        self.access(|s| match s.save_note(input) {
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
                    s.keep_conflict(input, &error)?;
                }
                Err(error)
            }
        })
    }
    /// A note window edits one native note. It must exist and live in the library database.
    pub fn check_note_window(&self, id: &str) -> Result<()> {
        self.access(|s| {
            let note = s.note(id, false)?;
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
                    [id],
                    |row| row.get(0),
                )
                .map_err(db_err)?;
            if conflicted {
                return Err("Resolve this note's conflicting changes before opening it in a window.".into());
            }
            Ok(())
        })
    }
    pub fn refresh_folder(&self, id: &str) -> Result<Library> {
        let root_path = self.access(|s| Ok(s.root_path(id)))?;
        let scan = root_path.and_then(|p| linked::scan_files(&p));
        self.access(|s| {
            s.apply_root_scan(id, scan)?;
            s.library()
        })
    }
    pub fn read_note_asset(&self, id: &str, href: &str) -> Result<String> {
        let (root, relative_path) = self.access(|s| s.resolve_asset_base(id))?;
        linked::read_asset_from_disk(&root, &relative_path, href)
    }
    /// Drops what an interrupted save of this note left behind. None when the note is gone.
    pub fn resolve_file_conflict(&self, id: &str) -> Result<Option<Note>> {
        self.access(|s| {
            s.abandon_operations(id)?;
            if s.note(id, false).is_err() {
                return Ok(None);
            }
            s.load_note(id).map(Some)
        })
    }
    pub fn clear_file_conflict(&self, id: &str) -> Result<()> {
        self.access(|s| {
            s.conn
                .execute("DELETE FROM file_conflicts WHERE note_id=?", [id])
                .map_err(db_err)?;
            Ok(())
        })
    }
    pub fn preserve_file_conflict(&self, input: &SaveNote, error: &str) -> Result<()> {
        self.access(|s| s.keep_conflict(input, error))
    }

    // Keychain calls and HTTP run outside the Store mutex, so local reads and saves, and
    // save-before-quit, never stall behind a slow sync request.

    pub fn configure_sync(&self, url: &str, token: &str) -> Result<sync::Status> {
        let url = sync::validate_sync_config(url, token)?;
        let http = sync::http_client()?;
        let info = sync::fetch_server_info(&http, &url, token.trim())?;
        let device = self.access(|s| s.check_sync_pairing(&info.library_id))?;
        self.credentials.save(&device, token.trim())?;
        self.access(|s| s.save_sync_endpoint(&url, &info.library_id))
    }
    pub fn sign_in_sync(&self, url: &str, username: &str, password: &str) -> Result<sync::Status> {
        let url = sync::validate_sync_url(url)?;
        let http = sync::http_client()?;
        let device = self.access(|s| s.sync_device())?;
        let token = sync::sign_in(&http, &url, username, password, &device)?;
        let info = sync::fetch_server_info(&http, &url, &token)?;
        self.access(|s| s.check_sync_pairing(&info.library_id))?;
        self.credentials.save(&device, &token)?;
        self.access(|s| s.save_sync_endpoint(&url, &info.library_id))
    }
    pub fn sync_library(&self, progress: impl Fn(&str)) -> Result<sync::Outcome> {
        let _running = self.start_sync()?;
        let protocol = self.exchange_changes(&progress, false)?;
        progress("Saving synced notes…");
        self.access(|s| {
            s.finish_sync()?;
            s.record_protocol_warnings(protocol)?;
            Ok(sync::Outcome {
                library: s.library()?,
                status: s.sync_status()?,
            })
        })
    }
    /// The slow half of a sync: uploads, and downloads without changing any record yet. Saves can
    /// go on meanwhile. What they change stays local and is sent by the next sync.
    /// Returns the server's protocol, for `apply_changes`.
    pub fn transfer_changes(&self, automatic: bool) -> Result<i64> {
        let _running = self.start_sync()?;
        let result = self.exchange_changes(&|_| {}, automatic);
        if result.as_ref().is_err_and(|e| e == sync::SIGNED_OUT) {
            self.credentials.forget_cached_token();
        }
        result
    }
    /// The quick half: takes what was downloaded into the library, all at once.
    pub fn apply_changes(&self, protocol: i64) -> Result<sync::Status> {
        let _running = self.start_sync()?;
        self.access(|s| {
            s.finish_sync()?;
            s.record_protocol_warnings(protocol)?;
            s.sync_status()
        })
    }
    fn start_sync(&self) -> Result<Running<'_>> {
        Running::start(&self.syncing).ok_or_else(|| "Sync is already in progress.".to_string())
    }
    fn exchange_changes(&self, progress: &dyn Fn(&str), automatic: bool) -> Result<i64> {
        let (url, device, identity) = self.access(|s| s.sync_connection())?;
        let token = if automatic {
            self.credentials.load_silently(&device)?
        } else {
            self.credentials.load(&device)?
        };
        let http = sync::http_client()?;
        let info = sync::fetch_server_info(&http, &url, &token)?;
        if info.library_id != identity {
            return Err(
                "Sync server identity or protocol changed. Local notes were not uploaded.".into(),
            );
        }
        let protocol = info.protocol;
        self.access(|s| s.prepare_cycle(protocol))?;
        while let Some((seq, op)) = self.access(|s| s.next_outbox_operation())? {
            progress("Uploading changes…");
            let receipt = sync::push_operation(&http, &url, &token, &op)?;
            self.access(|s| s.record_push_receipt(seq, &op, receipt))?;
        }
        loop {
            let (after, target) = self.access(|s| s.pull_cursor())?;
            if target == Some(after) {
                break;
            }
            progress("Downloading changes…");
            let page = sync::pull_page(&http, &url, &token, after, target)?;
            self.access(|s| s.stage_page(page))?;
        }
        Ok(protocol)
    }

    pub fn import_pdf(&self, path: &Path) -> Result<pdf::PdfDocument> {
        let dir = self.access(|s| Ok(s.pdf_dir()))?;
        let staged = pdf::stage_pdf_import(path, &dir)?;
        self.access(move |s| s.commit_pdf_import(staged))
    }
    pub fn read_pdf_range(&self, id: &str, begin: u64, end: u64) -> Result<Vec<u8>> {
        let (path, size) = self.access(|s| s.resolve_pdf_range(id, begin, end))?;
        pdf::read_range_from_file(&path, size, begin, end)
    }
}
impl Store {
    fn keep_conflict(&self, input: &SaveNote, error: &str) -> Result<()> {
        self.conn
            .execute(
                "INSERT INTO file_conflicts VALUES(?,?,?) ON CONFLICT(note_id) DO UPDATE SET draft=excluded.draft,error=excluded.error",
                params![input.id, serde_json::to_string(input).map_err(db_err)?, error],
            )
            .map_err(db_err)?;
        Ok(())
    }
}
