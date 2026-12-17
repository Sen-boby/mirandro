mod adb;
mod apps;
mod dependencies;
mod diagnostics;
pub mod engine;
mod files;
mod process;
mod session;
mod telemetry;
mod tray;

use tauri::{Manager, State};

#[tauri::command]
async fn build_error_report(
    engine: State<'_, engine::EngineState>,
    state: State<'_, session::AppState>,
    options: session::MirrorConfig,
) -> Result<String, String> {
    let engine = engine.inner().clone();
    let diagnostics = state.diagnostics().clone();
    tauri::async_runtime::spawn_blocking(move || {
        diagnostics::build_error_report(
            &diagnostics,
            engine.active_status(),
            &adb::scan_devices(&engine),
            &options,
        )
    })
    .await
    .map_err(|_| "Could not build the error report.".to_string())
}

#[cfg_attr(mobile, tauri::mobile_entry_point)]
pub fn run() {
    let app = tauri::Builder::default()
        .manage(engine::EngineState::new())
        .manage(session::AppState::new())
        .manage(apps::AppsState::new())
        .manage(telemetry::TelemetryState::new())
        .manage(tray::TrayState::new())
        .setup(|app| {
            let resource_dir = app.path().resource_dir().ok();
            let saved_preference = app
                .path()
                .app_config_dir()
                .ok()
                .map(|dir| engine::load_engine_preference(&dir))
                .unwrap_or_default();
            let engine_state = app.state::<engine::EngineState>();
            engine_state.set_resource_dir(resource_dir);
            engine_state.set_preference(saved_preference);
            tray::setup_tray(app.handle())?;
            Ok(())
        })
        .invoke_handler(tauri::generate_handler![
            dependencies::check_dependencies,
            engine::get_engine_status,
            engine::set_engine_preference,
            engine::recheck_engine_status,
            adb::list_devices,
            adb::reset_adb_connection,
            build_error_report,
            adb::probe_tcp,
            adb::enable_tcpip,
            adb::connect_wifi,
            adb::detect_device_wifi_ip,
            adb::get_device_brightness,
            adb::set_device_brightness,
            adb::set_device_brightness_auto,
            session::get_default_recordings_dir,
            session::get_session_status,
            session::start_mirror,
            session::stop_mirror,
            telemetry::get_telemetry,
            telemetry::set_telemetry_target,
            apps::list_installed_apps,
            apps::launch_app_virtual_display,
            files::pick_save_folder,
            files::pick_transfer_files,
            files::install_apk,
            files::push_file,
            files::take_screenshot,
            files::get_default_screenshots_dir,
            files::reveal_in_file_manager,
        ])
        .build(tauri::generate_context!())
        .expect("error while building Mirandro");

    app.run(|app_handle, event| {
        if let tauri::RunEvent::Exit = event {
            let telemetry_state = app_handle.state::<telemetry::TelemetryState>();
            telemetry_state.shutdown();

            let apps_state = app_handle.state::<apps::AppsState>();
            apps_state.shutdown_blocking();

            let session_state = app_handle.state::<session::AppState>();
            session_state.shutdown_blocking();
        }
    });
}
