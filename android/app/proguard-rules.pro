# Called by name from Rust.
-keep class * implements local.stash.storage.TokenStore { *; }
-keep, includedescriptorclasses class org.rustls.platformverifier.** { *; }
