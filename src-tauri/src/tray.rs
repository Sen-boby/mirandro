use crate::apps::AppsState;
use crate::session::{self, AppState, SessionSnapshot, SessionStatus};
use crate::telemetry::TelemetryState;
use std::sync::Mutex;
use std::thread;
use tauri::menu::{Menu, MenuItem, PredefinedMenuItem};
use tauri::tray::TrayIconBuilder;
#[cfg(target_os = "windows")]
use tauri::tray::{MouseButton, MouseButtonState, TrayIconEvent};
use tauri::{AppHandle, Manager, Wry};

pub const TRAY_ID: &str = "mirandro-tray";

const MENU_ID_STATUS: &str = "tray-status";
const MENU_ID_TOGGLE_WINDOW: &str = "tray-toggle-window";
const MENU_ID_TOGGLE_MIRROR: &str = "tray-toggle-mirror";
const MENU_ID_QUIT: &str = "tray-quit";

struct TrayHandles {
    status_item: MenuItem<Wry>,
    toggle_mirror_item: MenuItem<Wry>,
}

#[derive(Default)]
pub struct TrayState {
    handles: Mutex<Option<TrayHandles>>,
}

impl TrayState {
    pub fn new() -> Self {
        Self {
            handles: Mutex::new(None),
        }
    }

    fn set_handles(&self, handles: TrayHandles) {
        let mut guard = self.handles.lock().unwrap_or_else(|e| e.into_inner());
        *guard = Some(handles);
    }
}

pub fn format_status_header(snapshot: &SessionSnapshot) -> String {
    match snapshot.status {
        SessionStatus::Live => {
            if snapshot.is_recording {
                "Status: Live · Recording".to_string()
            } else {
                "Status: Live".to_string()
            }
        }
        SessionStatus::Connecting => "Status: Connecting...".to_string(),
        SessionStatus::Error => "Status: Error".to_string(),
        SessionStatus::Idle => "Status: Idle".to_string(),
    }
}

pub fn format_mirror_action_label(snapshot: &SessionSnapshot) -> &'static str {
    match snapshot.status {
        SessionStatus::Connecting | SessionStatus::Live => "Stop Mirror",
        SessionStatus::Idle | SessionStatus::Error => "Start Mirror",
    }
}

fn toggle_main_window(app: &AppHandle) {
    let Some(window) = app.get_webview_window("main") else {
        return;
    };

    let visible = window.is_visible().unwrap_or(false);
    let minimized = window.is_minimized().unwrap_or(false);

    if visible && !minimized {
        let _ = window.hide();
    } else {
        let _ = window.unminimize();
        let _ = window.show();
        let _ = window.set_focus();
    }
}

fn show_main_window(app: &AppHandle) {
    if let Some(window) = app.get_webview_window("main") {
        let _ = window.unminimize();
        let _ = window.show();
        let _ = window.set_focus();
    }
}

/// Update tray status label, Start/Stop Mirror action text, and tooltip from the latest snapshot.
pub fn sync_tray_state(app: &AppHandle, snapshot: &SessionSnapshot, has_last_config: bool) {
    let status_text = format_status_header(snapshot);
    let mirror_label = format_mirror_action_label(snapshot);
    let is_active = matches!(
        snapshot.status,
        SessionStatus::Connecting | SessionStatus::Live
    );

    if let Some(tray_state) = app.try_state::<TrayState>() {
        let guard = tray_state.handles.lock().unwrap_or_else(|e| e.into_inner());
        if let Some(handles) = guard.as_ref() {
            let _ = handles.status_item.set_text(&status_text);
            let _ = handles.toggle_mirror_item.set_text(mirror_label);
            let _ = handles
                .toggle_mirror_item
                .set_enabled(is_active || has_last_config);
        }
    }

    if let Some(tray) = app.tray_by_id(TRAY_ID) {
        let tooltip = match (&snapshot.target, is_active) {
            (Some(target), true) => format!("Mirandro — {status_text} ({target})"),
            _ => format!("Mirandro — {status_text}"),
        };
        let _ = tray.set_tooltip(Some(&tooltip));
    }
}

fn handle_toggle_mirror(app: &AppHandle) {
    let app_handle = app.clone();
    thread::spawn(move || {
        let state = app_handle.state::<AppState>().inner().clone();
        let snap = state.snapshot();
        let is_active = matches!(snap.status, SessionStatus::Connecting | SessionStatus::Live);

        if is_active {
            session::stop_mirror_blocking(&state, &app_handle);
            return;
        }

        if let Some(last_config) = state.last_config() {
            if session::start_mirror_with_config(&app_handle, &state, last_config).is_err() {
                show_main_window(&app_handle);
            }
        } else {
            show_main_window(&app_handle);
        }
    });
}

fn handle_quit(app: &AppHandle) {
    let app_handle = app.clone();
    thread::spawn(move || {
        if let Some(telemetry) = app_handle.try_state::<TelemetryState>() {
            telemetry.shutdown();
        }
        if let Some(apps_state) = app_handle.try_state::<AppsState>() {
            apps_state.shutdown_blocking();
        }
        if let Some(session_state) = app_handle.try_state::<AppState>() {
            session_state.shutdown_blocking();
        }
        app_handle.exit(0);
    });
}

/// Build and attach the native cross-platform system tray icon and menu.
pub fn setup_tray(app: &AppHandle) -> tauri::Result<()> {
    let status_item = MenuItem::with_id(app, MENU_ID_STATUS, "Status: Idle", false, None::<&str>)?;
    let sep_top = PredefinedMenuItem::separator(app)?;
    let toggle_window_item = MenuItem::with_id(
        app,
        MENU_ID_TOGGLE_WINDOW,
        "Show / Hide Mirandro",
        true,
        None::<&str>,
    )?;
    let toggle_mirror_item =
        MenuItem::with_id(app, MENU_ID_TOGGLE_MIRROR, "Start Mirror", false, None::<&str>)?;
    let sep_bottom = PredefinedMenuItem::separator(app)?;
    let quit_item = MenuItem::with_id(app, MENU_ID_QUIT, "Quit", true, None::<&str>)?;

    let menu = Menu::with_items(
        app,
        &[
            &status_item,
            &sep_top,
            &toggle_window_item,
            &toggle_mirror_item,
            &sep_bottom,
            &quit_item,
        ],
    )?;

    if let Some(tray_state) = app.try_state::<TrayState>() {
        tray_state.set_handles(TrayHandles {
            status_item,
            toggle_mirror_item,
        });
    }

    #[cfg(target_os = "windows")]
    let show_menu_on_left_click = false;
    #[cfg(not(target_os = "windows"))]
    let show_menu_on_left_click = true;

    let mut builder = TrayIconBuilder::with_id(TRAY_ID)
        .menu(&menu)
        .tooltip("Mirandro — Status: Idle")
        .show_menu_on_left_click(show_menu_on_left_click)
        .on_menu_event(|app_handle, event| match event.id().as_ref() {
            MENU_ID_TOGGLE_WINDOW => toggle_main_window(app_handle),
            MENU_ID_TOGGLE_MIRROR => handle_toggle_mirror(app_handle),
            MENU_ID_QUIT => handle_quit(app_handle),
            _ => {}
        });

    #[cfg(target_os = "windows")]
    {
        builder = builder.on_tray_icon_event(|tray, event| {
            if let TrayIconEvent::Click {
                button: MouseButton::Left,
                button_state: MouseButtonState::Up,
                ..
            } = event
            {
                toggle_main_window(tray.app_handle());
            }
        });
    }

    if let Some(icon) = app.default_window_icon() {
        builder = builder.icon(icon.clone());
    }

    builder.build(app)?;
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::{format_mirror_action_label, format_status_header};
    use crate::session::{QualityPreset, SessionSnapshot, SessionStatus};

    #[test]
    fn formats_tray_labels_for_idle_and_live_states() {
        let idle = SessionSnapshot::idle(None);
        assert_eq!(format_status_header(&idle), "Status: Idle");
        assert_eq!(format_mirror_action_label(&idle), "Start Mirror");

        let live = SessionSnapshot {
            status: SessionStatus::Live,
            friendly_error: None,
            target: Some("DEV00123456".to_string()),
            preset: Some(QualityPreset::Balanced),
            pid: Some(4242),
            message: Some("Mirroring active.".to_string()),
            exit_code: None,
            recording_path: None,
            is_recording: false,
        };
        assert_eq!(format_status_header(&live), "Status: Live");
        assert_eq!(format_mirror_action_label(&live), "Stop Mirror");

        let live_recording = SessionSnapshot {
            recording_path: Some("mirandro-20261215-120000.mkv".to_string()),
            is_recording: true,
            ..live
        };
        assert_eq!(
            format_status_header(&live_recording),
            "Status: Live · Recording"
        );
    }
}
