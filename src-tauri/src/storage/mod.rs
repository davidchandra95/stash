//! The storage lives in `crates/stash-core`, which the native Mac app shares. Only the Tauri
//! commands around it are here.
pub mod bridge;
pub use stash_core::*;
