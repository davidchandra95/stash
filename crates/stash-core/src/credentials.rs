pub trait CredentialStore: Send + Sync {
    fn save(&self, device: &str, token: &str) -> Result<(), String>;
    fn load(&self, device: &str) -> Result<String, String>;
    /// Automatic jobs must never fall back to an interactive credential request.
    fn load_silently(&self, _device: &str) -> Result<String, String> {
        Err("Silent credential access is unavailable.".into())
    }
    fn forget_cached_token(&self) {}
}
#[cfg(target_os = "macos")]
const SERVICE: &str = "local.upnote2.prototype.sync";

pub struct SystemCredentials;
impl CredentialStore for SystemCredentials {
    fn save(&self, device: &str, token: &str) -> Result<(), String> {
        #[cfg(target_os = "macos")]
        return security_framework::passwords::set_generic_password(
            SERVICE,
            device,
            token.as_bytes(),
        )
        .map_err(|_| "Could not save the device token in Keychain.".into());
        #[cfg(not(target_os = "macos"))]
        {
            let _ = (device, token);
            Err("Secure credentials are unavailable on this platform.".into())
        }
    }
    fn load(&self, device: &str) -> Result<String, String> {
        #[cfg(target_os = "macos")]
        return security_framework::passwords::get_generic_password(SERVICE, device)
            .map_err(|_| {
                "Could not read the device token from Keychain. Open Sync settings to reconnect."
                    .to_string()
            })
            .and_then(|v| String::from_utf8(v).map_err(|_| "Invalid saved credentials.".into()));
        #[cfg(not(target_os = "macos"))]
        {
            let _ = device;
            Err("Secure credentials are unavailable on this platform.".into())
        }
    }

    #[cfg(target_os = "macos")]
    fn load_silently(&self, device: &str) -> Result<String, String> {
        use security_framework::{
            item::{ItemClass, ItemSearchOptions, SearchResult},
            os::macos::keychain::SecKeychain,
        };
        const ERROR: &str = "Keychain access required.";
        // Older file-based Keychains can display an ACL prompt independently of
        // SecItem authentication. Only suppress interaction during this lookup.
        // Native credential operations are serialized on the sync queue.
        let _guard = if SecKeychain::user_interaction_allowed().map_err(|_| ERROR)? {
            Some(SecKeychain::disable_user_interaction().map_err(|_| ERROR)?)
        } else {
            None
        };
        let mut matches = ItemSearchOptions::new()
            .class(ItemClass::generic_password())
            .service(SERVICE)
            .account(device)
            .load_data(true)
            .skip_authenticated_items(true)
            .search()
            .map_err(|_| ERROR)?;
        match matches.pop() {
            Some(SearchResult::Data(data)) => String::from_utf8(data).map_err(|_| ERROR.into()),
            _ => Err(ERROR.into()),
        }
    }
}
