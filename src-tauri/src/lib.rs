mod adb;
mod dependencies;
mod process;
mod session;

use tauri::Manager;

#[cfg_attr(mobile, tauri::mobile_entry_point)]
pub fn run() {
    let app = tauri::Builder::default()
        .manage(session::AppState::new())
        .invoke_handler(tauri::generate_handler![
            dependencies::check_dependencies,
            adb::list_devices,
            adb::probe_tcp,
            adb::enable_tcpip,
            adb::connect_wifi,
            session::get_session_status,
            session::start_mirror,
            session::stop_mirror,
        ])
        .build(tauri::generate_context!())
        .expect("error while building Mirandro");

    app.run(|app_handle, event| {
        if let tauri::RunEvent::Exit = event {
            let state = app_handle.state::<session::AppState>();
            state.shutdown_blocking();
        }
    });
}
