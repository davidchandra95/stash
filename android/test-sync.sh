#!/bin/sh
# Syncs libraries with made-up notes through a Stash server of its own, which the script of the macOS app starts
# and removes again. It needs Docker, Go and Xcode. With arguments it runs that command there instead.
set -eu
cd "$(dirname "$0")"
[ $# -gt 0 ] || set -- "$PWD/gradlew" --offline -p "$PWD" :storage:test --tests '*SyncTest'
exec ../macos/test-sync.sh "$@"
