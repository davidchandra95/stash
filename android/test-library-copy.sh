#!/bin/sh
# Checks the Android storage against a private copy of this Mac's library. Prints only counts.
# Reads the library without changing it, also while Stash is open. The copy is deleted at the end.
set -eu
cd "$(dirname "$0")"
library="$HOME/Library/Application Support/local.upnote2.prototype/library.sqlite3"
copy=$(mktemp -d "${TMPDIR:-/tmp}/stash-copy.XXXXXX")
trap 'rm -rf "$copy"' EXIT
/usr/bin/sqlite3 "file:$library?mode=ro" "VACUUM INTO '$copy/library.sqlite3'"
# A copy must never sync: it would sign in as the same device. It must not reach linked folders either.
/usr/bin/sqlite3 -bail "$copy/library.sqlite3" "
BEGIN;
DELETE FROM sync_state;
INSERT INTO sync_state(id,device) VALUES(1,lower(hex(randomblob(16))));
DELETE FROM sync_dirty; DELETE FROM sync_versions; DELETE FROM sync_outbox; DELETE FROM sync_inbox;
UPDATE linked_roots SET path='/nonexistent/'||rowid;
COMMIT;"
STASH_LIBRARY_COPY="$copy" ./gradlew :storage:test --tests '*keepsARealLibrary' --offline --rerun --info --no-build-cache |
  grep -E "Copy:|FAILED|AssertionError|BUILD"
