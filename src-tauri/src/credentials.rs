pub use stash_core::credentials::*;
use std::sync::Arc;
#[cfg(target_os = "android")]
struct AndroidCredentials(tauri::AppHandle);
#[cfg(target_os = "android")]
impl CredentialStore for AndroidCredentials {
    fn save(&self, device: &str, token: &str) -> Result<(), String> {
        use tauri_plugin_stash_platform::PlatformExt;
        self.0.stash_platform().save_token(device, token)
    }
    fn load(&self, device: &str) -> Result<String, String> {
        use tauri_plugin_stash_platform::PlatformExt;
        self.0.stash_platform().load_token(device)
    }
}
pub fn for_app(_app: &tauri::AppHandle) -> Arc<dyn CredentialStore> {
    #[cfg(target_os = "android")]
    return Arc::new(AndroidCredentials(_app.clone()));
    #[cfg(not(target_os = "android"))]
    Arc::new(SystemCredentials)
}
