//! macOS / desktop menu bar icon and interactive popover window.
//!
//! Left-clicking the menu bar icon toggles a compact floating popover (`tray-popover`)
//! showing Today's tasks, habits, and quick notes. Right-clicking opens a compact native
//! menu with Show Stash, Settings, Hide Menu Bar Icon, and Quit.
use serde::{Deserialize, Serialize};
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::time::{SystemTime, UNIX_EPOCH};
use tauri::{Emitter, Manager};

pub const TRAY_ID: &str = "stash-tray";
pub const TRAY_POPOVER: &str = "tray-popover";
pub const TRAY_NAVIGATE: &str = "tray-navigate";
pub const TRAY_HIDE_PREF: &str = "tray-hide-preference";

pub const POPOVER_WIDTH: f64 = 340.0;
pub const POPOVER_HEIGHT: f64 = 480.0;
const POPOVER_GAP: f64 = 6.0;
const SCREEN_MARGIN: f64 = 8.0;
const BLUR_TOGGLE_DEBOUNCE_MS: u64 = 220;

const MENU_SHOW: &str = "tray:show";
const MENU_SETTINGS: &str = "tray:settings";
const MENU_HIDE: &str = "tray:hide";
const MENU_QUIT: &str = "tray:quit";

#[derive(Clone, Debug, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct TrayNavigateTarget {
    pub kind: String,
    #[serde(default)]
    pub id: Option<String>,
}

pub struct TrayState {
    enabled: AtomicBool,
    last_hidden_ms: AtomicU64,
}

impl Default for TrayState {
    fn default() -> Self {
        Self {
            enabled: AtomicBool::new(true),
            last_hidden_ms: AtomicU64::new(0),
        }
    }
}

impl TrayState {
    pub fn is_enabled(&self) -> bool {
        self.enabled.load(Ordering::SeqCst)
    }

    pub fn set_enabled(&self, enabled: bool) {
        self.enabled.store(enabled, Ordering::SeqCst);
    }

    pub fn mark_hidden(&self, now_ms: u64) {
        self.last_hidden_ms.store(now_ms, Ordering::SeqCst);
    }

    pub fn hidden_recently(&self, now_ms: u64) -> bool {
        let last = self.last_hidden_ms.load(Ordering::SeqCst);
        last > 0 && now_ms.saturating_sub(last) < BLUR_TOGGLE_DEBOUNCE_MS
    }
}

fn now_ms() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_millis() as u64)
        .unwrap_or(0)
}

/// Computes the popover top-left logical position centered below the tray icon rect,
/// clamped inside the active screen's horizontal bounds.
pub fn popover_position(
    icon_x: f64,
    icon_y: f64,
    icon_w: f64,
    icon_h: f64,
    screen_x: f64,
    screen_w: f64,
) -> (f64, f64) {
    let centered_x = icon_x + (icon_w - POPOVER_WIDTH) / 2.0;
    let min_x = screen_x + SCREEN_MARGIN;
    let max_x = (screen_x + screen_w - POPOVER_WIDTH - SCREEN_MARGIN).max(min_x);
    let x = centered_x.clamp(min_x, max_x);
    let y = icon_y + icon_h + POPOVER_GAP;
    (x.round(), y.round())
}

/// Signed distance to an axis-aligned rounded rectangle centered at `(cx, cy)`.
fn rounded_rect_sdf(px: f64, py: f64, cx: f64, cy: f64, hw: f64, hh: f64, r: f64) -> f64 {
    let qx = (px - cx).abs() - (hw - r);
    let qy = (py - cy).abs() - (hh - r);
    let outside = (qx.max(0.0).powi(2) + qy.max(0.0).powi(2)).sqrt();
    let inside = qx.max(qy).min(0.0);
    outside + inside - r
}

/// Generates a crisp 36×36 (@2x, 18pt) monochrome template icon representing Stash's
/// stacked note card for the macOS menu bar.
pub fn build_tray_icon_rgba() -> (Vec<u8>, u32, u32) {
    let size = 36u32;
    let mut rgba = vec![0u8; (size * size * 4) as usize];
    for y in 0..size {
        for x in 0..size {
            let px = x as f64 + 0.5;
            let py = y as f64 + 0.5;

            // Main rounded note card outline
            let outer = rounded_rect_sdf(px, py, 18.0, 17.0, 11.5, 11.5, 4.2);
            let card_stroke = (outer.abs() - 1.35).min(10.0);

            // Stacked bottom edge (subtle second sheet peeking below)
            let stack_bar = rounded_rect_sdf(px, py, 18.0, 31.0, 8.2, 1.25, 1.25);

            // Two horizontal content lines inside the card
            let line1 = rounded_rect_sdf(px, py, 18.0, 13.5, 6.2, 1.15, 1.15);
            let line2 = rounded_rect_sdf(px, py, 16.0, 19.5, 4.2, 1.15, 1.15);

            let d = card_stroke.min(stack_bar).min(line1).min(line2);
            let alpha = ((0.5 - d).clamp(0.0, 1.0) * 255.0).round() as u8;
            let idx = ((y * size + x) * 4) as usize;
            // Black template pixels; macOS tints them automatically for light/dark menu bars.
            rgba[idx] = 0;
            rgba[idx + 1] = 0;
            rgba[idx + 2] = 0;
            rgba[idx + 3] = alpha;
        }
    }
    (rgba, size, size)
}

#[cfg(desktop)]
pub fn show_main_window(app: &tauri::AppHandle) {
    if let Some(window) = app.get_webview_window(crate::windows::MAIN) {
        let _ = window.unminimize();
        let _ = window.show();
        let _ = window.set_focus();
    }
}

#[cfg(desktop)]
pub fn hide_popover(app: &tauri::AppHandle) {
    if let Some(window) = app.get_webview_window(TRAY_POPOVER) {
        let _ = window.hide();
    }
    app.state::<TrayState>().mark_hidden(now_ms());
}

#[cfg(desktop)]
pub fn on_popover_focus_lost(app: &tauri::AppHandle) {
    if let Some(window) = app.get_webview_window(TRAY_POPOVER) {
        if window.is_visible().unwrap_or(false) {
            let _ = window.hide();
            app.state::<TrayState>().mark_hidden(now_ms());
        }
    }
}

#[cfg(desktop)]
fn ensure_popover_window(app: &tauri::AppHandle) -> tauri::Result<tauri::WebviewWindow> {
    if let Some(existing) = app.get_webview_window(TRAY_POPOVER) {
        return Ok(existing);
    }
    let builder = tauri::WebviewWindowBuilder::new(
        app,
        TRAY_POPOVER,
        tauri::WebviewUrl::App("index.html?tray=1".into()),
    )
    .title("Stash")
    .inner_size(POPOVER_WIDTH, POPOVER_HEIGHT)
    .resizable(false)
    .decorations(false)
    .always_on_top(true)
    .skip_taskbar(true)
    .visible(false)
    .transparent(true)
    .shadow(true)
    .disable_drag_drop_handler();
    let window = builder.build()?;
    #[cfg(target_os = "macos")]
    {
        use tauri::window::{Effect, EffectState, EffectsBuilder};
        let _ = window.set_effects(
            EffectsBuilder::new()
                .effect(Effect::Popover)
                .state(EffectState::Active)
                .radius(12.0)
                .build(),
        );
    }
    Ok(window)
}

#[cfg(desktop)]
fn rect_to_logical(rect: &tauri::Rect, scale: f64) -> (f64, f64, f64, f64) {
    let (x, y) = match rect.position {
        tauri::Position::Physical(p) => (p.x as f64 / scale, p.y as f64 / scale),
        tauri::Position::Logical(l) => (l.x, l.y),
    };
    let (w, h) = match rect.size {
        tauri::Size::Physical(s) => (s.width as f64 / scale, s.height as f64 / scale),
        tauri::Size::Logical(l) => (l.width, l.height),
    };
    (x, y, w, h)
}

#[cfg(desktop)]
fn toggle_popover(app: &tauri::AppHandle, rect: tauri::Rect) {
    let state = app.state::<TrayState>();
    let now = now_ms();
    if let Some(existing) = app.get_webview_window(TRAY_POPOVER) {
        if existing.is_visible().unwrap_or(false) {
            let _ = existing.hide();
            state.mark_hidden(now);
            return;
        }
    }
    if state.hidden_recently(now) {
        return;
    }
    let window = match ensure_popover_window(app) {
        Ok(window) => window,
        Err(error) => {
            eprintln!("Could not open Stash menu bar popover: {error}");
            return;
        }
    };
    let scale = window.scale_factor().unwrap_or(2.0);
    let (ix, iy, iw, ih) = rect_to_logical(&rect, scale);
    let (screen_x, screen_w) = window
        .current_monitor()
        .ok()
        .flatten()
        .or_else(|| app.primary_monitor().ok().flatten())
        .map(|monitor| {
            let ms = monitor.scale_factor();
            (
                monitor.position().x as f64 / ms,
                monitor.size().width as f64 / ms,
            )
        })
        .unwrap_or((0.0, 1440.0));
    let (x, y) = popover_position(ix, iy, iw, ih, screen_x, screen_w);
    let _ = window.set_position(tauri::LogicalPosition::new(x, y));
    let _ = window.show();
    let _ = window.set_focus();
}

#[cfg(desktop)]
pub fn install(app: &tauri::AppHandle) -> tauri::Result<()> {
    use tauri::image::Image;
    use tauri::menu::{Menu, MenuItem, PredefinedMenuItem};
    use tauri::tray::{MouseButton, MouseButtonState, TrayIconBuilder, TrayIconEvent};

    let show_item = MenuItem::with_id(app, MENU_SHOW, "Show Stash", true, None::<&str>)?;
    let settings_item = MenuItem::with_id(app, MENU_SETTINGS, "Settings…", true, None::<&str>)?;
    let sep1 = PredefinedMenuItem::separator(app)?;
    let hide_item = MenuItem::with_id(app, MENU_HIDE, "Hide Menu Bar Icon", true, None::<&str>)?;
    let sep2 = PredefinedMenuItem::separator(app)?;
    let quit_item = MenuItem::with_id(app, MENU_QUIT, "Quit Stash", true, None::<&str>)?;
    let menu = Menu::with_items(
        app,
        &[&show_item, &settings_item, &sep1, &hide_item, &sep2, &quit_item],
    )?;

    let (rgba, width, height) = build_tray_icon_rgba();
    let icon = Image::new_owned(rgba, width, height);

    TrayIconBuilder::with_id(TRAY_ID)
        .icon(icon)
        .icon_as_template(true)
        .tooltip("Stash")
        .menu(&menu)
        .show_menu_on_left_click(false)
        .on_menu_event(|app, event| match event.id().as_ref() {
            MENU_SHOW => {
                hide_popover(app);
                show_main_window(app);
            }
            MENU_SETTINGS => {
                hide_popover(app);
                show_main_window(app);
                let _ = app.emit_to(
                    crate::windows::MAIN,
                    TRAY_NAVIGATE,
                    TrayNavigateTarget {
                        kind: "settings".into(),
                        id: None,
                    },
                );
            }
            MENU_HIDE => {
                hide_popover(app);
                app.state::<TrayState>().set_enabled(false);
                if let Some(tray) = app.tray_by_id(TRAY_ID) {
                    let _ = tray.set_visible(false);
                }
                let _ = app.emit_to(crate::windows::MAIN, TRAY_HIDE_PREF, ());
            }
            MENU_QUIT => {
                hide_popover(app);
                crate::dictation::cancel_all(&app.state::<crate::dictation::Service>());
                if !crate::storage::bridge::request_quit(app) {
                    app.exit(0);
                }
            }
            _ => {}
        })
        .on_tray_icon_event(|tray, event| {
            if let TrayIconEvent::Click {
                button: MouseButton::Left,
                button_state: MouseButtonState::Up,
                rect,
                ..
            } = event
            {
                toggle_popover(tray.app_handle(), rect);
            }
        })
        .build(app)?;

    Ok(())
}

#[tauri::command]
pub fn set_tray_visible(app: tauri::AppHandle, visible: bool) -> Result<(), String> {
    #[cfg(desktop)]
    {
        app.state::<TrayState>().set_enabled(visible);
        if !visible {
            hide_popover(&app);
        }
        if let Some(tray) = app.tray_by_id(TRAY_ID) {
            tray.set_visible(visible).map_err(|error| error.to_string())?;
        }
    }
    #[cfg(not(desktop))]
    let _ = (app, visible);
    Ok(())
}

#[tauri::command]
pub fn hide_tray_popover(app: tauri::AppHandle) -> Result<(), String> {
    #[cfg(desktop)]
    hide_popover(&app);
    #[cfg(not(desktop))]
    let _ = app;
    Ok(())
}

#[tauri::command]
pub fn tray_open_main(app: tauri::AppHandle, target: TrayNavigateTarget) -> Result<(), String> {
    #[cfg(desktop)]
    {
        hide_popover(&app);
        show_main_window(&app);
        app.emit_to(crate::windows::MAIN, TRAY_NAVIGATE, target)
            .map_err(|error| error.to_string())?;
    }
    #[cfg(not(desktop))]
    let _ = (app, target);
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn tray_icon_has_expected_dimensions_and_alpha() {
        let (rgba, w, h) = build_tray_icon_rgba();
        assert_eq!((w, h), (36, 36));
        assert_eq!(rgba.len(), (w * h * 4) as usize);
        let opaque = rgba.chunks_exact(4).filter(|p| p[3] > 200).count();
        let transparent = rgba.chunks_exact(4).filter(|p| p[3] == 0).count();
        assert!(opaque > 50, "expected visible icon strokes, got {opaque}");
        assert!(transparent > 200, "expected transparent margin, got {transparent}");
    }

    #[test]
    fn popover_centers_and_clamps_to_screen() {
        assert_eq!(popover_position(800.0, 0.0, 24.0, 24.0, 0.0, 1440.0), (642.0, 30.0));
        // Clamps to right edge with margin.
        assert_eq!(popover_position(1410.0, 0.0, 24.0, 24.0, 0.0, 1440.0), (1092.0, 30.0));
        // Clamps to left edge with margin.
        assert_eq!(popover_position(10.0, 0.0, 24.0, 24.0, 0.0, 1440.0), (8.0, 30.0));
    }

    #[test]
    fn tray_state_debounces_blur_toggle() {
        let state = TrayState::default();
        assert!(state.is_enabled());
        assert!(!state.hidden_recently(1_000));
        state.mark_hidden(1_000);
        assert!(state.hidden_recently(1_100));
        assert!(!state.hidden_recently(1_300));
        state.set_enabled(false);
        assert!(!state.is_enabled());
    }
}
