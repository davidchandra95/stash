mod credentials;
mod dictation;
mod export;
mod ramble;
#[cfg(target_os = "macos")]
mod macos_quit;
mod native_menu;
#[cfg(desktop)]
mod provision;
mod reminders;
mod storage;
mod tray;
mod windows;
use std::sync::Arc;
use tauri::Manager;

#[tauri::command]
fn show_startup_window(
    window: tauri::WebviewWindow,
    windows: tauri::State<'_, windows::WindowRegistry>,
) -> Result<(), String> {
    if window.label() == tray::TRAY_POPOVER {
        return Ok(());
    }
    // Later theme changes must not reopen a window the user has hidden.
    if windows.mark_shown(window.label()) {
        window.show().map_err(|error| error.to_string())?;
        window.set_focus().map_err(|error| error.to_string())?;
    }
    Ok(())
}

#[tauri::command]
fn set_window_appearance(
    window: tauri::WebviewWindow,
    dark: bool,
    background: tauri::window::Color,
    vibrancy: Option<bool>,
) -> Result<(), String> {
    window
        .set_theme(Some(if dark {
            tauri::Theme::Dark
        } else {
            tauri::Theme::Light
        }))
        .map_err(|error| error.to_string())?;
    // The page paints every pane except the sidebar, which shows the window material.
    #[cfg(target_os = "macos")]
    if vibrancy.unwrap_or(false) {
        use tauri::window::{Effect, EffectState, EffectsBuilder};
        let effects = if window.label() == tray::TRAY_POPOVER {
            EffectsBuilder::new()
                .effect(Effect::Popover)
                .state(EffectState::Active)
                .radius(12.0)
                .build()
        } else {
            EffectsBuilder::new()
                .effect(Effect::Sidebar)
                .state(EffectState::FollowsWindowActiveState)
                .build()
        };
        window.set_effects(effects).map_err(|error| error.to_string())?;
        return window
            .set_background_color(Some(tauri::window::Color(0, 0, 0, 0)))
            .map_err(|error| error.to_string());
    } else {
        window.set_effects(None).map_err(|error| error.to_string())?;
    }
    #[cfg(not(target_os = "macos"))]
    let _ = vibrancy;
    window
        .set_background_color(Some(background))
        .map_err(|error| error.to_string())
}

/// The macOS accent color as a hex string, so the interface can follow it.
#[tauri::command]
fn system_accent_color() -> Option<String> {
    #[cfg(target_os = "macos")]
    {
        use objc2_app_kit::{NSColor, NSColorSpace};
        let color =
            NSColor::controlAccentColor().colorUsingColorSpace(&NSColorSpace::sRGBColorSpace())?;
        let channel = |value: f64| (value.clamp(0.0, 1.0) * 255.0).round() as u8;
        Some(format!(
            "#{:02x}{:02x}{:02x}",
            channel(color.redComponent()),
            channel(color.greenComponent()),
            channel(color.blueComponent())
        ))
    }
    #[cfg(not(target_os = "macos"))]
    {
        None
    }
}

fn read_installed_fonts() -> Vec<String> {
    #[cfg(target_os = "macos")]
    {
        objc2::rc::autoreleasepool(|_| {
            core_text::font_manager::copy_available_font_family_names()
                .iter()
                .map(|name| name.to_string())
                .collect()
        })
    }
    #[cfg(not(target_os = "macos"))]
    {
        Vec::new()
    }
}

#[tauri::command]
async fn installed_fonts() -> Result<Vec<String>, String> {
    tauri::async_runtime::spawn_blocking(read_installed_fonts)
        .await
        .map_err(|e| e.to_string())
}

#[tauri::command]
async fn append_crash_log(app: tauri::AppHandle, entry: String) -> Result<String, String> {
    tauri::async_runtime::spawn_blocking(move || {
        use std::io::Write;
        let dir = app.path().app_data_dir().map_err(|e| e.to_string())?;
        #[cfg(debug_assertions)]
        let dir = std::env::var_os("UPNOTE2_DATA_DIR")
            .map(std::path::PathBuf::from)
            .unwrap_or(dir);
        let log_dir = dir.join("logs");
        std::fs::create_dir_all(&log_dir).map_err(|e| e.to_string())?;
        let path = log_dir.join("crash.log");
        // Rotate once the log exceeds 1 MB so it never grows unbounded.
        if std::fs::metadata(&path).map(|m| m.len() > 1_048_576).unwrap_or(false) {
            let _ = std::fs::rename(&path, log_dir.join("crash.log.1"));
        }
        eprintln!("[stash-crash]\n{entry}");
        let mut file = std::fs::OpenOptions::new()
            .create(true)
            .append(true)
            .open(&path)
            .map_err(|e| e.to_string())?;
        writeln!(file, "{entry}\n").map_err(|e| e.to_string())?;
        Ok(path.to_string_lossy().into_owned())
    })
    .await
    .map_err(|e| e.to_string())?
}

#[cfg(test)]
mod tests {
    #[test]
    #[cfg(target_os = "macos")]
    fn reads_real_mac_font_families() {
        let names = super::read_installed_fonts();
        assert!(!names.is_empty());
        assert!(names.iter().all(|name| !name.is_empty()));
        println!("Read {} installed font families", names.len());
    }
}

#[cfg_attr(mobile, tauri::mobile_entry_point)]
pub fn run() {
    #[cfg(desktop)]
    if provision::requested() {
        if let Err(error) = provision::run() {
            eprintln!("{error}");
            std::process::exit(1);
        }
        return;
    }
    tauri::Builder::default()
        .plugin(tauri_plugin_dialog::init())
        .plugin(tauri_plugin_stash_platform::init())
        .setup(|app| {
            app.manage(windows::WindowRegistry::default());
            app.manage(dictation::Service::default());
            app.manage(tray::TrayState::default());
            // Mobile keeps its normal startup visibility.
            #[cfg(mobile)]
            if let Some(window) = app.get_webview_window(windows::MAIN) {
                window.show()?;
            }
            #[cfg(desktop)]
            app.handle()
                .plugin(tauri_plugin_single_instance::init(|app, _, _| {
                    if !app.state::<windows::WindowRegistry>().is_shown(windows::MAIN) {
                        return;
                    }
                    if let Some(window) = app.get_webview_window(windows::MAIN) {
                        let _ = window.show();
                        let _ = window.set_focus();
                    }
                }))?;
            let dir = app.path().app_data_dir()?;
            #[cfg(debug_assertions)]
            let dir = std::env::var_os("UPNOTE2_DATA_DIR")
                .map(std::path::PathBuf::from)
                .unwrap_or(dir);
            app.manage(Arc::new(storage::bridge::Service::with_credentials(
                dir,
                credentials::for_app(app.handle()),
            )));
            #[cfg(target_os = "macos")]
            reminders::install(app.handle());
            #[cfg(target_os = "macos")]
            macos_quit::install(app.handle())?;
            #[cfg(desktop)]
            tray::install(app.handle())?;
            Ok(())
        })
        .plugin(tauri_plugin_clipboard_manager::init())
        .invoke_handler(tauri::generate_handler![
            dictation::dictation_status,
            dictation::dictation_download,
            dictation::dictation_delete_model,
            dictation::dictation_start,
            dictation::dictation_stop,
            dictation::dictation_cancel,
            platform_info,
            reminders::reminder_status,
            reminders::reminder_request_permission,
            reminders::reminder_pending,
            reminders::reminder_sync,
            reminders::reminder_cancel,
            reminders::reminder_take_open,
            reminders::reminder_open_settings,
            native_menu::show_outline_menu,
            native_menu::cancel_outline_menu,
            set_mobile_keyboard,
            mobile_background,
            set_mobile_appearance,
            open_external_url,
            import_picked_pdf,
            installed_fonts,
            append_crash_log,
            set_window_appearance,
            system_accent_color,
            show_startup_window,
            storage::bridge::sync_status,
            storage::bridge::configure_sync,
            storage::bridge::sign_in_sync,
            storage::bridge::sync_library,
            storage::bridge::open_library,
            storage::bridge::window_library,
            storage::bridge::load_note,
            storage::bridge::note_backlink_candidates,
            storage::bridge::search_note_ids,
            storage::bridge::note_activity,
            storage::bridge::save_note,
            storage::bridge::save_preferences,
            storage::bridge::delete_notebook,
            storage::bridge::scan_folder,
            storage::bridge::link_folder,
            storage::bridge::prepare_notebook_conversion,
            storage::bridge::read_conversion_image,
            storage::bridge::open_external_file,
            storage::bridge::commit_notebook_conversion,
            storage::bridge::refresh_folder,
            storage::bridge::reselect_folder,
            storage::bridge::create_child_notebook,
            storage::bridge::read_note_asset,
            storage::bridge::write_note_asset,
            storage::bridge::resolve_file_conflict,
            storage::bridge::inspect_file_conflict,
            storage::bridge::clear_file_conflict,
            storage::bridge::preserve_file_conflict,
            storage::bridge::frontend_ready,
            storage::bridge::list_pdfs,
            storage::bridge::list_pdf_companions,
            storage::bridge::ensure_pdf_companion,
            storage::bridge::list_projects,
            storage::bridge::save_projects,
            export::export_files,
            storage::bridge::note_versions,
            storage::bridge::note_version,
            storage::bridge::keep_note_version,
            storage::bridge::list_habits,
            storage::bridge::save_habits,
            storage::bridge::task_mentions,
            storage::bridge::import_pdf,
            storage::bridge::read_pdf_range,
            storage::bridge::save_pdf_reading,
            storage::bridge::finish_quit,
            windows::cancel_quit,
            windows::open_note_window,
            windows::close_note_window,
            windows::set_window_title,
            tray::set_tray_visible,
            tray::hide_tray_popover,
            tray::tray_open_main,
            ramble::deepseek_key_status,
            ramble::save_deepseek_key,
            ramble::delete_deepseek_key,
            ramble::ramble_parse_tasks
        ])
        .build(tauri::generate_context!())
        .expect("Could not start Stash")
        .run(|_app, event| match event {
            #[cfg(desktop)]
            tauri::RunEvent::ExitRequested { api, .. } => {
                dictation::cancel_all(&_app.state::<dictation::Service>());
                if storage::bridge::request_quit(_app) {
                    api.prevent_exit();
                }
            }
            #[cfg(desktop)]
            tauri::RunEvent::WindowEvent {
                label,
                event: tauri::WindowEvent::Focused(false),
                ..
            } if label == tray::TRAY_POPOVER => {
                tray::on_popover_focus_lost(_app);
            }
            #[cfg(desktop)]
            tauri::RunEvent::WindowEvent {
                label,
                event: tauri::WindowEvent::CloseRequested { api, .. },
                ..
            } => {
                let registry = _app.state::<windows::WindowRegistry>();
                let exiting = _app
                    .state::<Arc<storage::bridge::Service>>()
                    .exiting
                    .load(std::sync::atomic::Ordering::SeqCst);
                if label == tray::TRAY_POPOVER {
                    api.prevent_close();
                    tray::hide_popover(_app);
                } else if windows::is_note_window(&label) {
                    // Closing a note window saves it first; closing main hides to tray or quits.
                    if registry.is_ready(&label) && !exiting {
                        api.prevent_close();
                        if let Err(error) = tauri::Emitter::emit_to(
                            _app,
                            label.as_str(),
                            windows::FLUSH_BEFORE_CLOSE,
                            (),
                        ) {
                            eprintln!("Could not ask {label} to save before closing: {error}");
                        }
                    }
                } else if label == windows::MAIN
                    && !exiting
                    && _app.state::<tray::TrayState>().is_enabled()
                {
                    api.prevent_close();
                    if let Some(window) = _app.get_webview_window(windows::MAIN) {
                        let _ = window.hide();
                    }
                } else {
                    dictation::cancel_all(&_app.state::<dictation::Service>());
                    if storage::bridge::request_quit(_app) {
                        api.prevent_close();
                    }
                }
            }
            #[cfg(target_os = "macos")]
            tauri::RunEvent::Reopen {
                has_visible_windows: false,
                ..
            } => {
                tray::show_main_window(_app);
            }
            #[cfg(desktop)]
            tauri::RunEvent::WindowEvent {
                label,
                event: tauri::WindowEvent::Destroyed,
                ..
            } => {
                // A window closing during a quit must not leave the quit waiting for it.
                if _app.state::<windows::WindowRegistry>().forget(&label) {
                    storage::bridge::exit_app(_app);
                }
            }
            _ => {}
        });
}

#[tauri::command]
fn platform_info() -> serde_json::Value {
    serde_json::json!({"platform": std::env::consts::OS, "mobile": cfg!(mobile)})
}
#[tauri::command]
async fn set_mobile_keyboard(app: tauri::AppHandle, visible: bool) -> Result<(), String> {
    #[cfg(target_os = "android")]
    {
        use tauri_plugin_stash_platform::PlatformExt;
        return tauri::async_runtime::spawn_blocking(move || {
            app.stash_platform().keyboard(visible)
        })
        .await
        .map_err(|e| e.to_string())?;
    }
    #[cfg(not(target_os = "android"))]
    {
        let _ = (app, visible);
        Ok(())
    }
}
#[tauri::command]
async fn mobile_background(app: tauri::AppHandle) -> Result<(), String> {
    #[cfg(target_os = "android")]
    {
        use tauri_plugin_stash_platform::PlatformExt;
        return tauri::async_runtime::spawn_blocking(move || app.stash_platform().background())
            .await
            .map_err(|e| e.to_string())?;
    }
    #[cfg(not(target_os = "android"))]
    {
        let _ = app;
        Ok(())
    }
}
#[tauri::command]
async fn open_external_url(app: tauri::AppHandle, url: String) -> Result<(), String> {
    let parsed = reqwest::Url::parse(&url).map_err(|_| "Invalid link".to_string())?;
    if !matches!(parsed.scheme(), "https" | "http" | "mailto") {
        return Err("This link cannot be opened on this device.".into());
    }
    #[cfg(target_os = "android")]
    {
        use tauri_plugin_stash_platform::PlatformExt;
        return tauri::async_runtime::spawn_blocking(move || app.stash_platform().open_url(&url))
            .await
            .map_err(|e| e.to_string())?;
    }
    #[cfg(not(target_os = "android"))]
    {
        let _ = app;
        Err("External mobile links are unavailable on this platform.".into())
    }
}

#[tauri::command]
async fn import_picked_pdf(app: tauri::AppHandle) -> Result<Option<storage::pdf::PdfDocument>, String> {
    #[cfg(target_os = "android")]
    {
        use tauri::Manager;
        use tauri_plugin_stash_platform::PlatformExt;
        let picker = app.clone();
        let picked = tauri::async_runtime::spawn_blocking(move || picker.stash_platform().pick_pdf())
            .await
            .map_err(|e| e.to_string())??;
        let Some(path) = picked else { return Ok(None) };
        let service = app.state::<Arc<storage::bridge::Service>>();
        let imported = storage::bridge::import_pdf(path.clone(), service).await;
        let _ = std::fs::remove_file(&path);
        return imported.map(Some);
    }
    #[cfg(not(target_os = "android"))]
    {
        let _ = app;
        Err("The system file picker is only used on Android.".into())
    }
}

// Called by the Android plugin with JVM-owned references. EnvUnowned catches panics
// and converts errors to Java exceptions instead of unwinding across the JNI boundary.
#[cfg(target_os = "android")]
#[no_mangle]
pub extern "system" fn Java_local_stash_platform_StashPlatformPlugin_initTls<'local>(
    mut env: jni::EnvUnowned<'local>,
    _this: jni::objects::JObject<'local>,
    context: jni::objects::JObject<'local>,
) {
    env.with_env(|env| rustls_platform_verifier::android::init_with_env(env, context))
        .resolve::<jni::errors::ThrowRuntimeExAndDefault>();
}
#[tauri::command]
async fn set_mobile_appearance(
    app: tauri::AppHandle,
    dark: bool,
    background: String,
) -> Result<(), String> {
    #[cfg(target_os = "android")]
    {
        use tauri_plugin_stash_platform::PlatformExt;
        return tauri::async_runtime::spawn_blocking(move || {
            app.stash_platform().appearance(dark, &background)
        })
        .await
        .map_err(|e| e.to_string())?;
    }
    #[cfg(not(target_os = "android"))]
    {
        let _ = (app, dark, background);
        Ok(())
    }
}
