//! Local-only dictation. The worker owns microphone streams and Whisper contexts.
use serde::Serialize;
use std::{
    path::PathBuf,
    sync::{
        atomic::{AtomicBool, Ordering},
        Arc, Mutex,
    },
};
use tauri::{Emitter, Manager};

#[cfg(any(target_os = "macos", test))]
use stash_dictation::verify_local_model;
#[cfg(test)]
use stash_dictation::{cancellable, verify_model};
use stash_dictation::{model, Model, MODELS};
#[derive(Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Progress {
    session_id: String,
    phase: String,
    seconds: u32,
    downloaded: u64,
    total: u64,
    transcript: Option<String>,
    error: Option<String>,
}
impl Default for Progress {
    fn default() -> Self {
        Self {
            session_id: String::new(),
            phase: "idle".into(),
            seconds: 0,
            downloaded: 0,
            total: 0,
            transcript: None,
            error: None,
        }
    }
}
/// Loudness only, for the waveform. Audio samples never cross the frontend bridge.
#[derive(Clone, Serialize)]
#[serde(rename_all = "camelCase")]
struct Level {
    session_id: String,
    level: f32,
}
struct Job {
    id: String,
    cancel: Arc<AtomicBool>,
    stop: Arc<AtomicBool>,
}
#[derive(Default)]
pub struct Service {
    job: Mutex<Option<Job>>,
    progress: Mutex<Progress>,
    verified_models:
        Mutex<std::collections::HashMap<PathBuf, (u64, std::time::SystemTime, &'static str)>>,
}
#[derive(Serialize)]
pub struct ModelStatus {
    id: &'static str,
    bytes: u64,
    installed: bool,
}
#[derive(Serialize)]
pub struct Status {
    supported: bool,
    models: Vec<ModelStatus>,
    progress: Progress,
}
fn directory(app: &tauri::AppHandle) -> Result<PathBuf, String> {
    let dir = app.path().app_local_data_dir().map_err(|e| e.to_string())?;
    #[cfg(debug_assertions)]
    let dir = std::env::var_os("UPNOTE2_DATA_DIR")
        .map(PathBuf::from)
        .unwrap_or(dir);
    Ok(dir.join("dictation-models"))
}
fn path(app: &tauri::AppHandle, m: &Model) -> Result<PathBuf, String> {
    Ok(directory(app)?.join(format!("ggml-{}.bin", m.id)))
}
fn installed(app: &tauri::AppHandle, m: &Model) -> bool {
    path(app, m)
        .ok()
        .and_then(|p| p.metadata().ok())
        .is_some_and(|s| s.len() == m.bytes)
}
fn publish(app: &tauri::AppHandle, id: &str, update: impl FnOnce(&mut Progress)) {
    let service = app.state::<Service>();
    let mut p = service.progress.lock().unwrap();
    if p.session_id != id {
        return;
    }
    update(&mut p);
    let _ = app.emit("dictation-progress", p.clone());
}
fn finish(app: &tauri::AppHandle, id: &str, result: Result<Option<String>, String>) {
    // Keep the job reserved until the worker has dropped its audio/model resources.
    let service = app.state::<Service>();
    let mut job = service.job.lock().unwrap();
    let Some(current) = job.as_ref().filter(|job| job.id == id) else {
        return;
    };
    let cancelled = current.cancel.load(Ordering::Relaxed);
    publish(app, id, |p| {
        if cancelled {
            p.phase = "cancelled".into();
            p.transcript = None;
        } else {
            match result {
                Ok(text) => {
                    p.phase = if text.is_some() { "review" } else { "idle" }.into();
                    p.transcript = text;
                }
                Err(e) => {
                    p.phase = "error".into();
                    p.error = Some(e);
                }
            }
        }
    });
    *job = None;
}
fn reserve(
    app: &tauri::AppHandle,
    id: String,
    phase: &str,
) -> Result<(Arc<AtomicBool>, Arc<AtomicBool>), String> {
    if !cfg!(target_os = "macos") {
        return Err("Dictation is available in the macOS app.".into());
    }
    app.state::<Service>().begin(id, phase)
}
impl Service {
    fn begin(&self, id: String, phase: &str) -> Result<(Arc<AtomicBool>, Arc<AtomicBool>), String> {
        if id.is_empty() || id.len() > 80 {
            return Err("Invalid dictation session".into());
        }
        let mut job = self.job.lock().unwrap();
        if job.is_some() {
            return Err("Wait for the current dictation operation to finish.".into());
        }
        let cancel = Arc::new(AtomicBool::new(false));
        let stop = Arc::new(AtomicBool::new(false));
        *self.progress.lock().unwrap() = Progress {
            session_id: id.clone(),
            phase: phase.into(),
            ..Progress::default()
        };
        *job = Some(Job {
            id,
            cancel: cancel.clone(),
            stop: stop.clone(),
        });
        Ok((cancel, stop))
    }
    fn interrupt(&self, id: &str, stop: bool) {
        let job = self.job.lock().unwrap();
        if let Some(j) = job.as_ref().filter(|j| j.id == id) {
            if stop {
                j.stop.store(true, Ordering::Relaxed);
            } else {
                j.cancel.store(true, Ordering::Relaxed);
            }
        }
        if !stop && job.is_none() {
            let mut p = self.progress.lock().unwrap();
            if p.session_id == id {
                *p = Progress::default();
            }
        }
    }
}

#[tauri::command]
pub async fn dictation_status(app: tauri::AppHandle) -> Result<Status, String> {
    tauri::async_runtime::spawn_blocking(move || {
        let progress = app.state::<Service>().progress.lock().unwrap().clone();
        Status {
            supported: cfg!(target_os = "macos"),
            models: MODELS
                .iter()
                .map(|m| ModelStatus {
                    id: m.id,
                    bytes: m.bytes,
                    installed: installed(&app, m),
                })
                .collect(),
            progress,
        }
    })
    .await
    .map_err(|e| e.to_string())
}
#[tauri::command]
pub fn dictation_cancel(service: tauri::State<Service>, session_id: String) {
    service.interrupt(&session_id, false);
}
#[tauri::command]
pub fn dictation_stop(service: tauri::State<Service>, session_id: String) {
    service.interrupt(&session_id, true);
}

#[tauri::command]
pub async fn dictation_delete_model(app: tauri::AppHandle, model_id: String) -> Result<(), String> {
    tauri::async_runtime::spawn_blocking(move || {
        let service = app.state::<Service>();
        let _guard = service.job.lock().unwrap();
        if _guard.is_some() {
            return Err("Wait for dictation to finish before removing a model.".into());
        }
        let p = path(&app, model(&model_id)?)?;
        service.verified_models.lock().unwrap().remove(&p);
        if p.exists() {
            std::fs::remove_file(p).map_err(|e| e.to_string())?;
        }
        Ok(())
    })
    .await
    .map_err(|e| e.to_string())?
}
#[tauri::command]
pub fn dictation_download(
    app: tauri::AppHandle,
    session_id: String,
    model_id: String,
) -> Result<(), String> {
    let m = model(&model_id)?;
    let (cancel, _) = reserve(&app, session_id.clone(), "downloading")?;
    publish(&app, &session_id, |p| p.total = m.bytes);
    std::thread::spawn(move || {
        let result = download(&app, &session_id, m, &cancel).map(|_| None);
        finish(&app, &session_id, result);
    });
    Ok(())
}
fn download(
    app: &tauri::AppHandle,
    id: &str,
    m: &Model,
    cancel: &AtomicBool,
) -> Result<(), String> {
    let target = path(app, m)?;
    tauri::async_runtime::block_on(stash_dictation::download(&target, m, cancel, |total| {
        publish(app, id, |p| p.downloaded = total);
    }))?;
    if let Ok(meta) = std::fs::metadata(&target) {
        if let Ok(modified) = meta.modified() {
            app.state::<Service>()
                .verified_models
                .lock()
                .unwrap()
                .insert(target, (meta.len(), modified, m.hash));
        }
    }
    Ok(())
}

#[tauri::command]
pub async fn dictation_start(
    app: tauri::AppHandle,
    session_id: String,
    model_id: String,
    language: String,
) -> Result<(), String> {
    tauri::async_runtime::spawn_blocking(move || {
        let m = model(&model_id)?;
        if !["auto", "en", "id"].contains(&language.as_str()) {
            return Err("Unsupported dictation language".into());
        }
        if !installed(&app, m) {
            return Err("Download the selected model first.".into());
        }
        let model_path = path(&app, m)?;
        let (cancel, stop) = reserve(&app, session_id.clone(), "preparing")?;
        std::thread::spawn(move || {
            #[cfg(target_os = "macos")]
            let result = {
                let meta = std::fs::metadata(&model_path)
                    .ok()
                    .and_then(|info| info.modified().ok().map(|modified| (info.len(), modified)));
                let cached = meta.is_some_and(|(len, modified)| {
                    len == m.bytes
                        && app
                            .state::<Service>()
                            .verified_models
                            .lock()
                            .unwrap()
                            .get(&model_path)
                            .is_some_and(|&(cached_len, cached_mod, cached_hash)| {
                                cached_len == len && cached_mod == modified && cached_hash == m.hash
                            })
                });
                let verified = if cached {
                    if cancel.load(Ordering::Relaxed) {
                        Err("Cancelled".into())
                    } else {
                        Ok(())
                    }
                } else {
                    verify_local_model(&model_path, m, &cancel).inspect(|_| {
                        if let Some((len, modified)) = meta {
                            app.state::<Service>()
                                .verified_models
                                .lock()
                                .unwrap()
                                .insert(model_path.clone(), (len, modified, m.hash));
                        }
                    })
                };
                verified
                    .and_then(|_| {
                        stash_dictation::native::record_and_transcribe(
                            |event| {
                                use stash_dictation::native::Event;
                                match event {
                                    Event::Recording => {
                                        publish(&app, &session_id, |p| p.phase = "recording".into())
                                    }
                                    Event::Seconds(n) => {
                                        publish(&app, &session_id, |p| p.seconds = n)
                                    }
                                    Event::Transcribing => publish(&app, &session_id, |p| {
                                        p.phase = "transcribing".into()
                                    }),
                                    Event::Level(level) => {
                                        let _ = app.emit(
                                            "dictation-level",
                                            Level {
                                                session_id: session_id.clone(),
                                                level,
                                            },
                                        );
                                    }
                                }
                            },
                            model_path,
                            &language,
                            cancel.clone(),
                            stop,
                        )
                    })
                    .map(Some)
            };
            #[cfg(not(target_os = "macos"))]
            let result = {
                let _ = (model_path, language, stop, cancel);
                Err("Dictation requires macOS".into())
            };
            finish(&app, &session_id, result);
        });
        Ok(())
    })
    .await
    .map_err(|e| e.to_string())?
}
#[cfg(test)]
mod tests {
    use super::*;
    use std::time::Duration;
    #[test]
    fn rejects_corrupt_model_and_cancelled_verification() {
        let file = tempfile::NamedTempFile::new().unwrap();
        std::fs::write(file.path(), b"not a model").unwrap();
        assert!(verify_local_model(file.path(), &MODELS[0], &AtomicBool::new(false)).is_err());
        assert_eq!(
            verify_local_model(file.path(), &MODELS[0], &AtomicBool::new(true)).unwrap_err(),
            "Cancelled"
        );
    }
    #[test]
    fn single_job_and_session_scoped_cancellation() {
        let service = Service::default();
        let (cancel, stop) = service.begin("one".into(), "recording").unwrap();
        assert!(service.begin("two".into(), "recording").is_err());
        service.interrupt("old", false);
        service.interrupt("old", true);
        assert!(!cancel.load(Ordering::Relaxed));
        assert!(!stop.load(Ordering::Relaxed));
        service.interrupt("one", true);
        assert!(stop.load(Ordering::Relaxed));
        assert!(!cancel.load(Ordering::Relaxed));
        service.interrupt("one", false);
        assert!(cancel.load(Ordering::Relaxed));
        // Cancellation does not release ownership until the worker has exited.
        assert!(service.begin("two".into(), "recording").is_err());
        *service.job.lock().unwrap() = None;
        service.progress.lock().unwrap().transcript = Some("private text".into());
        service.interrupt("old", false);
        assert!(service.progress.lock().unwrap().transcript.is_some());
        service.interrupt("one", false);
        assert!(service.progress.lock().unwrap().transcript.is_none());
    }
    #[test]
    fn cancel_stalled_network_future() {
        let cancel = Arc::new(AtomicBool::new(false));
        let c = cancel.clone();
        std::thread::spawn(move || {
            std::thread::sleep(Duration::from_millis(20));
            c.store(true, Ordering::Relaxed);
        });
        let result = tauri::async_runtime::block_on(cancellable(
            std::future::pending::<Result<(), reqwest::Error>>(),
            &cancel,
        ));
        assert_eq!(result.unwrap_err(), "Download cancelled");
    }
    #[test]
    fn model_integrity_and_allowlist() {
        assert!(model("base.en").is_err());
        for m in &MODELS {
            assert!(verify_model(m, m.bytes, m.hash).is_ok());
            assert!(verify_model(m, m.bytes - 1, m.hash).is_err());
            assert!(verify_model(m, m.bytes, "bad").is_err());
        }
    }
}

/// Closing the app must never leave a microphone or download worker running.
#[cfg(desktop)]
pub fn cancel_all(service: &Service) {
    if let Some(job) = service.job.lock().unwrap().as_ref() {
        job.cancel.store(true, Ordering::Relaxed);
    }
}
