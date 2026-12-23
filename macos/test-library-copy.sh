#!/bin/sh
# Test private snapshots, never open a production folder in the test app.
set -eu
cd "$(dirname "$0")"
exec python3 check-library-copy.py "$@"
