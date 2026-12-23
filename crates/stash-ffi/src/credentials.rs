//! One device token per open native library. The session ends with stash_close.
//! Only the backing store can persist a token. Never cache a login password.
use stash_core::credentials::CredentialStore;
use std::sync::{Arc, Mutex};
use zeroize::Zeroizing;

pub const UNAVAILABLE: &str = "Stash couldn’t access the sync token in Keychain. Click Sync now to allow access, or sign in again.";

pub struct Session {
    store: Arc<dyn CredentialStore>,
    token: Mutex<Option<(String, Zeroizing<String>)>>,
}

impl Session {
    pub fn new(store: Arc<dyn CredentialStore>) -> Self {
        Self {
            store,
            token: Mutex::new(None),
        }
    }

    fn read(&self, device: &str, interactive: bool) -> Result<String, String> {
        let mut cached = self.token.lock().map_err(|_| UNAVAILABLE)?;
        if let Some((id, token)) = cached.as_ref() {
            if id == device {
                return Ok(token.to_string());
            }
        }
        *cached = None;
        let value = if interactive {
            self.store.load(device)
        } else {
            self.store.load_silently(device)
        }
        .map_err(|_| UNAVAILABLE)?;
        if value.is_empty() {
            return Err(UNAVAILABLE.into());
        }
        *cached = Some((device.into(), Zeroizing::new(value.clone())));
        Ok(value)
    }
}

impl CredentialStore for Session {
    fn save(&self, device: &str, token: &str) -> Result<(), String> {
        let mut cached = self.token.lock().map_err(|_| UNAVAILABLE)?;
        *cached = None;
        self.store.save(device, token)?;
        *cached = Some((device.into(), Zeroizing::new(token.into())));
        Ok(())
    }

    fn load(&self, device: &str) -> Result<String, String> {
        self.read(device, true)
    }

    fn load_silently(&self, device: &str) -> Result<String, String> {
        self.read(device, false)
    }

    fn forget_cached_token(&self) {
        if let Ok(mut cached) = self.token.lock() {
            *cached = None;
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::sync::atomic::{AtomicUsize, Ordering};

    #[derive(Default)]
    struct ApprovalRequired(AtomicUsize);

    impl CredentialStore for ApprovalRequired {
        fn load(&self, device: &str) -> Result<String, String> {
            self.0.fetch_add(1, Ordering::SeqCst);
            Ok(format!("fixture-{device}"))
        }
        fn save(&self, _: &str, token: &str) -> Result<(), String> {
            if token == "rejected" {
                return Err("write failed".into());
            }
            Ok(())
        }
    }

    #[test]
    fn automatic_reads_never_prompt_and_only_reuse_the_same_device() {
        let source = Arc::new(ApprovalRequired::default());
        let session = Session::new(source.clone());
        assert!(session.load_silently("a").is_err());
        assert_eq!(source.0.load(Ordering::SeqCst), 0);
        for _ in 0..100 {
            assert_eq!(session.load("a").unwrap(), "fixture-a");
            assert_eq!(session.load_silently("a").unwrap(), "fixture-a");
        }
        assert_eq!(source.0.load(Ordering::SeqCst), 1);
        assert!(session.load_silently("b").is_err());
        assert_eq!(session.load("b").unwrap(), "fixture-b");
        assert!(Session::new(source.clone()).load_silently("b").is_err());
        assert_eq!(source.0.load(Ordering::SeqCst), 2);
    }

    #[test]
    fn replacement_failure_and_revocation_discard_the_cached_value() {
        let session = Session::new(Arc::new(ApprovalRequired::default()));
        session.save("a", "first").unwrap();
        session.save("a", "replacement").unwrap();
        assert_eq!(session.load_silently("a").unwrap(), "replacement");
        assert!(session.save("a", "rejected").is_err());
        assert!(session.load_silently("a").is_err());
        session.save("a", "last").unwrap();
        session.forget_cached_token();
        assert!(session.load_silently("a").is_err());
    }
}
