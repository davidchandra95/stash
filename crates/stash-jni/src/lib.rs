//! The JSON call of stash-ffi for Kotlin, see `Native` in android/storage. It also builds for the
//! computer, so that the Kotlin tests run against the real storage without a phone.
use jni::{
    errors::{Error, ThrowRuntimeExAndDefault},
    jni_sig, jni_str,
    objects::{Global, JByteArray, JObject, JString},
    sys::jlong,
    Env, EnvUnowned, JavaVM,
};
use serde_json::{json, Value};
use stash_core::{credentials::CredentialStore, service::Service, Result};
use std::{ffi::CString, sync::Arc};

/// The app's `TokenStore`, which keeps tokens encrypted with a key that never leaves the phone.
struct AppTokens {
    vm: JavaVM,
    store: Global<JObject<'static>>,
}
impl AppTokens {
    fn new(env: &mut Env, store: JObject) -> jni::errors::Result<Self> {
        Ok(Self {
            vm: env.get_java_vm()?,
            store: env.new_global_ref(store)?,
        })
    }
}
impl CredentialStore for AppTokens {
    fn save(&self, device: &str, token: &str) -> Result<()> {
        self.vm
            .attach_current_thread(|env| {
                let (device, token) = (env.new_string(device)?, env.new_string(token)?);
                let saved = env.call_method(
                    &self.store,
                    jni_str!("save"),
                    jni_sig!("(Ljava/lang/String;Ljava/lang/String;)V"),
                    &[(&device).into(), (&token).into()],
                );
                // A pending exception would stop the call that asked for this.
                env.exception_clear();
                saved.map(|_| ())
            })
            .map_err(|_: Error| "Could not securely save the device token. Try connecting again.".into())
    }
    fn load(&self, device: &str) -> Result<String> {
        self.vm
            .attach_current_thread(|env| {
                let device = env.new_string(device)?;
                let token = env.call_method(
                    &self.store,
                    jni_str!("load"),
                    jni_sig!("(Ljava/lang/String;)Ljava/lang/String;"),
                    &[(&device).into()],
                );
                env.exception_clear();
                let token = token?.l()?;
                env.cast_local::<JString>(token)?.try_to_string(env)
            })
            .map_err(|_: Error| {
                "Could not read the saved device token. Open Sync settings to reconnect.".into()
            })
    }
}

#[no_mangle]
pub extern "system" fn Java_local_stash_storage_Native_open<'local>(
    mut env: EnvUnowned<'local>,
    _this: JObject<'local>,
    folder: JString<'local>,
    tokens: JObject<'local>,
) -> jlong {
    env.with_env(|env| -> jni::errors::Result<jlong> {
        let folder = folder.try_to_string(env)?;
        let tokens = AppTokens::new(env, tokens)?;
        let service = Service::with_credentials(folder.into(), Arc::new(tokens));
        Ok(Box::into_raw(Box::new(service)) as jlong)
    })
    .resolve::<ThrowRuntimeExAndDefault>()
}

/// `service` comes from `open` and isn't closed, which `LibraryFile` takes care of.
#[no_mangle]
pub extern "system" fn Java_local_stash_storage_Native_call<'local>(
    mut env: EnvUnowned<'local>,
    _this: JObject<'local>,
    service: jlong,
    name: JString<'local>,
    input: JByteArray<'local>,
) -> JByteArray<'local> {
    env.with_env(|env| -> jni::errors::Result<JByteArray<'local>> {
        let service = service as *const Service;
        let name = name.try_to_string(env)?;
        let input = env.convert_byte_array(&input)?;
        if name == "clear_conflict" {
            let reply = match clear_conflict(unsafe { &*service }, &input) {
                Ok(()) => json!({ "ok": true }),
                Err(error) => json!({ "error": error }),
            };
            return env.byte_array_from_slice(reply.to_string().as_bytes());
        }
        let name = CString::new(name).unwrap_or_default();
        let mut length = 0;
        unsafe {
            let reply =
                stash_ffi::stash_call(service, name.as_ptr(), input.as_ptr(), input.len(), &mut length);
            let copy = env.byte_array_from_slice(std::slice::from_raw_parts(reply, length));
            stash_ffi::stash_free(reply, length);
            copy
        }
    })
    .resolve::<ThrowRuntimeExAndDefault>()
}
/// Forgets the draft that was kept because its note had been changed elsewhere.
fn clear_conflict(service: &Service, input: &[u8]) -> Result<()> {
    let input: Value = serde_json::from_slice(input).map_err(|e| format!("Invalid request: {e}"))?;
    let id = input["id"].as_str().ok_or("Invalid request: no id")?;
    service.clear_file_conflict(id)
}

#[no_mangle]
pub extern "system" fn Java_local_stash_storage_Native_close<'local>(
    _env: EnvUnowned<'local>,
    _this: JObject<'local>,
    service: jlong,
) {
    drop(unsafe { Box::from_raw(service as *mut Service) });
}

/// Certificates are checked by Android, which needs the app's context once before the first connection.
#[cfg(target_os = "android")]
#[no_mangle]
pub extern "system" fn Java_local_stash_storage_Native_initTls<'local>(
    mut env: EnvUnowned<'local>,
    _this: JObject<'local>,
    context: JObject<'local>,
) {
    env.with_env(|env| rustls_platform_verifier::android::init_with_env(env, context))
        .resolve::<ThrowRuntimeExAndDefault>();
}

/// For the Kotlin tests: saves a token the way syncing does, and returns what loading it gives, or the error.
#[cfg(debug_assertions)]
#[no_mangle]
pub extern "system" fn Java_local_stash_storage_TokenCheck_saveAndLoad<'local>(
    mut env: EnvUnowned<'local>,
    _this: JObject<'local>,
    tokens: JObject<'local>,
    token: JString<'local>,
) -> JString<'local> {
    env.with_env(|env| -> jni::errors::Result<JString<'local>> {
        let (tokens, token) = (AppTokens::new(env, tokens)?, token.try_to_string(env)?);
        let result = tokens.save("device", &token).and_then(|_| tokens.load("device"));
        env.new_string(result.unwrap_or_else(|error| error))
    })
    .resolve::<ThrowRuntimeExAndDefault>()
}
