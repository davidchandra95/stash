#!/bin/zsh
# Runs the sync tests, or the command given, against a Stash server of its own with made-up notes.
# Everything is local and goes away again: a Postgres container, the Go server and an HTTPS proxy.
# The storage is a separate debug build. It trusts only the test certificate and keeps device
# tokens in the library folder, so the Keychain and real servers are never involved.
set -eu
cd "$(dirname "$0")"
work=$PWD/build/sync-test
mkdir -p $work
run=$(mktemp -d $work/run.XXXXXX)
container=stash-native-sync-test-$$
pids=()
cleanup() {
  for pid in $pids; do kill $pid 2>/dev/null || true; done
  docker rm -fv $container >/dev/null 2>&1 || true
  rm -rf $run
}
trap cleanup EXIT
trap 'exit 1' INT TERM

# The certificate is compiled in, so it is kept for the next run. Its keys can't sign others.
if ! openssl x509 -checkend 86400 -noout -in $work/server.pem >/dev/null 2>&1; then
  openssl req -x509 -newkey rsa:2048 -nodes -days 30 -subj "/CN=Stash sync test CA" -keyout $run/ca.key -out $work/ca.pem 2>/dev/null
  openssl req -newkey rsa:2048 -nodes -subj "/CN=localhost" -keyout $work/server.key -out $run/server.csr 2>/dev/null
  printf 'subjectAltName=DNS:localhost\nbasicConstraints=critical,CA:FALSE\nextendedKeyUsage=serverAuth\n' > $run/ext
  openssl x509 -req -days 30 -in $run/server.csr -CA $work/ca.pem -CAkey $run/ca.key -CAcreateserial -CAserial $run/serial \
    -extfile $run/ext -out $work/server.pem 2>/dev/null
fi

export MACOSX_DEPLOYMENT_TARGET=27.0 STASH_SYNC_TEST_CA_FILE=$work/ca.pem
target=aarch64-apple-darwin
cargo build --quiet --locked --manifest-path ../src-tauri/Cargo.toml -p stash-ffi --features sync-test --target $target
library=../src-tauri/target/$target/debug/libstash_ffi.a
if [[ ! -e $work/StashCore.xcframework || $library -nt $work/StashCore.xcframework || ../crates/stash-ffi/include/stash.h -nt $work/StashCore.xcframework || ../crates/stash-ffi/include/module.modulemap -nt $work/StashCore.xcframework ]]; then
  rm -rf $work/StashCore.xcframework
  xcodebuild -create-xcframework -library $library -headers ../crates/stash-ffi/include -output $work/StashCore.xcframework >/dev/null
fi
(cd ../server && go build -o $work/stash-server ./cmd/stash)

port() { python3 -c 'import socket; s = socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1])' }
database=$(port) http=$(port) https=$(port)
password=$(openssl rand -hex 16)
printf 'POSTGRES_PASSWORD=%s\nPOSTGRES_DB=stash\n' $password > $run/postgres.env
docker run --pull never -d --name $container --env-file $run/postgres.env -p 127.0.0.1:$database:5432 --tmpfs /var/lib/postgresql/data postgres:17-alpine >/dev/null
export DATABASE_URL="postgres://postgres:$password@127.0.0.1:$database/stash" LISTEN_ADDR=127.0.0.1:$http
for _ in {1..60}; do docker exec $container pg_isready -q -h 127.0.0.1 -U postgres && break; sleep 0.5; done
printf 'tester\n%s\n' $(openssl rand -hex 12) > $run/login
$work/stash-server create-device tests > $run/device
tail -1 $run/login | $work/stash-server set-password tester >/dev/null
$work/stash-server > $run/server.log 2>&1 &
pids+=($!)
unset DATABASE_URL
python3 sync-test-proxy.py $https $http $work/server.pem $work/server.key $run &
pids+=($!)
for _ in {1..60}; do curl -sf --cacert $work/ca.pem https://localhost:$https/healthz >/dev/null && break; sleep 0.2; done

export STASH_SYNC_TEST=1 STASH_SYNC_TEST_URL=https://localhost:$https STASH_SYNC_TEST_DIR=$run
# For the ignored tests in stash-core, which don't use HTTPS.
export STASH_SYNC_TEST_HTTP=http://127.0.0.1:$http
if (( $# )); then "$@"; else swift test --scratch-path $work/swift --filter "SyncTests|signsInWithTheForm"; fi
