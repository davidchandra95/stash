#!/bin/sh
# Builds the shared Rust storage into macos/build/StashCore.xcframework, which the Swift package
# links. Run it before the first build and after changing anything in crates/.
set -eu
cd "$(dirname "$0")"
export MACOSX_DEPLOYMENT_TARGET=27.0
# With stripping on, macOS 27 refused to load a build helper ("mis-aligned LINKEDIT string pool").
export CARGO_PROFILE_RELEASE_STRIP=none
target=aarch64-apple-darwin
cargo build --release --locked --manifest-path ../src-tauri/Cargo.toml -p stash-ffi --target $target
library=../src-tauri/target/$target/release/libstash_ffi.a
framework=build/StashCore.xcframework
if [ "$library" -nt "$framework" ] || [ ../crates/stash-ffi/include/stash.h -nt "$framework" ] || [ ../crates/stash-ffi/include/module.modulemap -nt "$framework" ]; then
  rm -rf "$framework"
  xcodebuild -create-xcframework -library "$library" -headers ../crates/stash-ffi/include -output "$framework"
fi
