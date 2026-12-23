//! The native app polls progress. A single local worker owns audio and model data.
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use stash_dictation::{model, native, verify_local_model, MODELS};
use std::{
    path::PathBuf,
    sync::{
        atomic::{AtomicBool, Ordering},
        Arc, Mutex,
    },
};

#[derive(Deserialize)]
struct Request {
    action: String,
    session: String,
    model: String,
    language: String,
}

#[derive(Default, Serialize)]
struct Progress {
    phase: &'static str,
    seconds: u32,
    level: f32,
    downloaded: u64,
    transcript: Option<String>,
    error: Option<String>,
}

struct Job {
    id: String,
    cancel: Arc<AtomicBool>,
    stop: Arc<AtomicBool>,
    progress: Mutex<Progress>,
}
static JOB: Mutex<Option<Arc<Job>>> = Mutex::new(None);

fn directory() -> Result<PathBuf, String> {
    let home = std::env::var_os("HOME").ok_or("Missing application support directory")?;
    Ok(PathBuf::from(home)
        .join("Library/Application Support/local.upnote2.native/dictation-models"))
}

pub fn call(input: &[u8]) -> Result<Value, String> {
    let request: Request = serde_json::from_slice(input).map_err(|e| e.to_string())?;
    let folder = directory()?;
    let mut slot = JOB.lock().unwrap();
    let session = &request.session;
    if session.is_empty() || session.len() > 128 {
        return Err("Invalid dictation session".into());
    }
    match request.action.as_str() {
        "models" => {
            let models: Vec<_> = MODELS.iter().map(|m| {
                let path = folder.join(format!("ggml-{}.bin", m.id));
                json!({"id": m.id, "bytes": m.bytes, "installed": path.metadata().is_ok_and(|meta| meta.len() == m.bytes)})
            }).collect();
            Ok(json!(models))
        }
        "progress" | "stop" | "cancel" => {
            let job = slot
                .as_ref()
                .filter(|job| &job.id == session)
                .ok_or("Session ended")?;
            if request.action == "stop" {
                job.stop.store(true, Ordering::Relaxed);
            }
            if request.action == "cancel" {
                job.cancel.store(true, Ordering::Relaxed);
            }
            let mut status = job.progress.lock().unwrap();
            let finished = matches!(
                status.phase,
                "review" | "failed" | "cancelled" | "installed"
            );
            if request.action == "cancel" {
                status.transcript = None;
            }
            let reply = json!(*status);
            drop(status);
            if finished {
                *slot = None;
            }
            Ok(reply)
        }
        "download" | "record" | "remove" => {
            if let Some(job) = slot.as_ref() {
                if !matches!(
                    job.progress.lock().unwrap().phase,
                    "cancelled" | "failed" | "installed"
                ) {
                    return Err("Finish the current dictation first.".into());
                }
            }
            let m = model(&request.model)?;
            let path = folder.join(format!("ggml-{}.bin", m.id));
            if request.action == "remove" {
                std::fs::remove_file(path).map_err(|e| e.to_string())?;
                return Ok(json!(true));
            }
            if !["auto", "en", "id"].contains(&request.language.as_str()) {
                return Err("Unsupported dictation language".into());
            }
            let download = request.action == "download";
            let job = Arc::new(Job {
                id: session.clone(),
                stop: Arc::default(),
                cancel: Arc::default(),
                progress: Mutex::new(Progress {
                    phase: if download { "downloading" } else { "preparing" },
                    ..Progress::default()
                }),
            });
            let worker = job.clone();
            std::thread::Builder::new()
                .name("stash-dictation".into())
                .spawn(move || {
                    let job = worker;
                    let result = std::panic::catch_unwind(|| -> Result<Option<String>, String> {
                        if download {
                            let runtime = tokio::runtime::Builder::new_current_thread()
                                .enable_all()
                                .build()
                                .map_err(|e| e.to_string())?;
                            runtime.block_on(stash_dictation::download(
                                &path,
                                m,
                                &job.cancel,
                                |bytes| {
                                    job.progress.lock().unwrap().downloaded = bytes;
                                },
                            ))?;
                            Ok(None)
                        } else {
                            verify_local_model(&path, m, &job.cancel)?;
                            native::record_and_transcribe(
                                |event| {
                                    use native::Event;
                                    let mut status = job.progress.lock().unwrap();
                                    match event {
                                        Event::Recording => status.phase = "recording",
                                        Event::Seconds(s) => status.seconds = s,
                                        Event::Level(level) => {
                                            status.level =
                                                if level.is_finite() { level } else { 0.0 }
                                        }
                                        Event::Transcribing => status.phase = "transcribing",
                                    }
                                },
                                path,
                                &request.language,
                                job.cancel.clone(),
                                job.stop.clone(),
                            )
                            .map(Some)
                        }
                    })
                    .unwrap_or_else(|_| Err("Dictation failed. Try again.".into()));
                    let mut status = job.progress.lock().unwrap();
                    if job.cancel.load(Ordering::Relaxed) {
                        status.phase = "cancelled";
                    } else {
                        match result {
                            Ok(Some(text)) => {
                                status.transcript = Some(text);
                                status.phase = "review";
                            }
                            Ok(None) => status.phase = "installed",
                            Err(error) => {
                                status.error = Some(error);
                                status.phase = "failed";
                            }
                        }
                    }
                })
                .map_err(|e| e.to_string())?;
            *slot = Some(job);
            Ok(json!(true))
        }
        _ => Err("Unknown dictation command".into()),
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn rejects_unknown_models_and_languages_before_recording() {
        for (name, lang) in [("unlisted", "en"), ("small", "bad")] {
            let input =
                json!({"action": "record", "session": "test", "model": name, "language": lang});
            assert!(call(input.to_string().as_bytes()).is_err());
        }
        assert!(JOB.lock().unwrap().is_none());
    }
}
