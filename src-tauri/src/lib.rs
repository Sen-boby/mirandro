mod dependencies;

#[cfg_attr(mobile, tauri::mobile_entry_point)]
pub fn run() {
    tauri::Builder::default()
        .invoke_handler(tauri::generate_handler![dependencies::check_dependencies])
        .run(tauri::generate_context!())
        .expect("error while running Mirandro");
}
