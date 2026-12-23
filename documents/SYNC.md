# Optional self-hosted sync

Stash is local-first. A new library stores notes in SQLite and does not contact a sync server. Sync stays inactive until a user connects it under Settings → Sync with an HTTPS server URL and either a username and password or a device token. Saving the connection verifies the server identity but does not synchronize notes. Sync starts when the user presses Sync or when a user-enabled automatic sync is due.

The desktop app connects only to the HTTPS API. It never connects directly to PostgreSQL. The supplied server is a starting point for running one private library. Operators may replace the deployment layout, reverse proxy, and infrastructure as long as the API protocol remains compatible.

## What syncs

Ordinary notes, embedded data-URL images, notebooks and their hierarchy, body-derived tag indexes, notebook memberships, pin and Quick Access state, Trash state, projects, tasks, habits and habit check-ins sync. Folder-linked notes, local assets and paths, appearance, shortcuts, workspace tabs, and editor undo history stay on each device.

Excalidraw drawings in ordinary notes sync as part of the note JSON, including editable scene data, embedded images, and cached previews. Existing whole-note conflict copies retain each drawing version. Android displays previews; desktop can reopen and edit scenes. Older clients cannot open notes containing the new drawing node, so update editing clients first. The existing 64 MiB server request limit still applies to complete note operations, including embedded files and previews; an oversized upload fails visibly and leaves local data available.

Each device has its own revocable bearer token, issued when it signs in with the password or created on the server. The password is never stored on a device, and the server keeps only a salted PBKDF2-SHA256 hash of it. The server stores only the token's SHA-256 hash. macOS stores the token in Keychain, and Android stores it with Android Keystore. The server URL and remote library identity are stored in the local SQLite library. HTTPS certificate verification is required and redirects are not followed. This provides transport encryption, not end-to-end encrypted server storage.

After a connection is configured, one Sync action saves pending local edits, uploads queued operations, downloads remote changes, and applies them locally. Editing pauses during that operation. Failures leave local notes available and preserve the durable queue for a later retry.

## Native macOS sync

Automatic sync waits for 30 seconds of inactivity after the selected interval (normally five minutes). It only reads Keychain if macOS can return the token without asking for approval. If access needs approval, the timer pauses and Sync settings show a warning. Click **Sync now** to allow access, or sign in again if the server rejected the token. The timer resumes only if automatic sync is still enabled. A temporary connection failure keeps the normal retry schedule.

Stash keeps the device token in memory for the open library. Closing the library, replacing the token, or receiving a signed-out response clears the cached value. The password is never cached.

For local builds, `macos/build-app.sh` uses `STASH_CODESIGN_IDENTITY`, then an optional identity in the ignored file `macos/build/signing-identity`, then a single valid Apple development identity. Use a certificate fingerprint or a unique identity name, or `-` for ad hoc signing. If there is no unique development identity the build uses ad hoc signing. An explicitly selected certificate must work or the build fails. Reusing a signing identity can avoid new Keychain approval requests after rebuilding.

## Server requirements

The reference deployment requires:

- A Linux host with Docker Engine and Docker Compose.
- An existing external Docker network connected to an HTTPS reverse proxy.
- A DNS name and valid HTTPS certificate for the API.
- A private environment file with a strong PostgreSQL password and deployment-specific values.
- Off-host backup storage if recovery from total server loss is required.

The database uses an internal Docker network and publishes no host port. Only the API joins the external proxy network. Configure the reverse proxy to send the chosen HTTPS origin, such as `https://stash.example.com`, to `stash-sync:8080` on that network.

## Configure and start the server

Build the Go binary and image from the `server` directory. Replace `<image-tag>` with an operator-selected immutable version:

```sh
cd server
CGO_ENABLED=0 GOOS=linux GOARCH=amd64 go build -trimpath -o stash ./cmd/stash
docker build -t stash-sync:<image-tag> .
```

Copy `deploy/.env.example` to a private file outside the repository, then replace every placeholder. The systemd unit expects `/etc/stash/stash.env`:

```sh
sudo install -d -m 700 /etc/stash
sudo install -m 600 deploy/.env.example /etc/stash/stash.env
sudoedit /etc/stash/stash.env
```

Configuration values are required:

- `POSTGRES_PASSWORD`: a new strong database password.
- `STASH_VERSION`: the image tag built above.
- `STASH_PROXY_NETWORK`: the existing external Docker network used by the reverse proxy.
- `STASH_INSTALL_DIR`: the absolute directory containing `compose.yaml` and `backup.sh`.

Start the services with the private environment file. Replace `<deploy-directory>` with the same path used for `STASH_INSTALL_DIR`:

```sh
docker compose --env-file /etc/stash/stash.env -f <deploy-directory>/compose.yaml up -d
```

Keep the previous API image available before an upgrade and take a database backup first. Roll back the API image only when it is compatible with the current schema. Never downgrade PostgreSQL in place.

## Connect devices

Set one username and password for the library. The password needs at least 10 characters and is read from standard input, so it stays out of the command line and shell history. In Bash:

```sh
read -rsp 'New Stash password: ' STASH_PASSWORD && echo && printf '%s' "$STASH_PASSWORD" | \
  docker compose --env-file /etc/stash/stash.env -f <deploy-directory>/compose.yaml \
  exec -T api /stash set-password USERNAME; unset STASH_PASSWORD
```

Then enter the HTTPS origin, username and password in each app's Sync settings. Signing in gives that device its own token; signing in again on the same device replaces it. Run the command again to change the username or password. Connected devices stay connected, so revoke any that should lose access; a revoked device can return only with the current password.

Password attempts are limited for the whole server: 10 wrong guesses, then one more each minute. While the limit is reached nobody can sign in, but connected devices keep syncing.

A device token still works instead of a password, for example for scripted provisioning:

```sh
docker compose --env-file /etc/stash/stash.env -f <deploy-directory>/compose.yaml \
  exec -T api /stash create-device DEVICE_NAME
```

The command prints the device ID and token once. Enter the HTTPS origin and token in the app's Sync settings. Do not put the token in logs, screenshots, source control, or command-line arguments.

Revoke a device when it should no longer have access:

```sh
docker compose --env-file /etc/stash/stash.env -f <deploy-directory>/compose.yaml \
  exec -T api /stash revoke-device DEVICE_ID
```

For trusted scripted macOS provisioning, close Stash and pass JSON containing `url` and `token` on standard input to the packaged executable with `--configure-sync`. It verifies the endpoint identity and stores the token in Keychain without starting a sync. Open the app and press Sync afterward.

## Backups and recovery

`backup.sh` resolves its deployment directory from the script location, creates a custom-format PostgreSQL dump, verifies that the dump can be listed, and retains seven days of completed local backups. A failed dump is not promoted to a completed backup.

Install `stash-backup.service` and `stash-backup.timer` under `/etc/systemd/system`, then enable the timer:

```sh
sudo install -m 644 deploy/stash-backup.service deploy/stash-backup.timer /etc/systemd/system/
sudo systemctl daemon-reload
sudo systemctl enable --now stash-backup.timer
```

Check backup runs with `systemctl status stash-backup.service` and `journalctl -u stash-backup.service`. Local dumps do not protect against total server loss. Copy backups to separate storage and verify restores in a separate database using `pg_restore --exit-on-error`. Never test a restore over the live library.

Sync checks the remote library identity before uploading. A different library or incompatible protocol fails closed. Switching a device to another library requires a separate local profile. Before restoring an older server backup, preserve unsynced client data and reconcile it instead of resetting client cursors or overwriting the live database without review.

## Protocol

Each accepted upload becomes the base for later edits on that device as soon as the server confirms it. Writing during a sync, or after one that broke off, therefore doesn't conflict with the device's own upload.

The Go server provides `GET /healthz`, `POST /v1/login`, authenticated `GET /v1/info`, `POST /v1/push`, and `GET /v1/pull?after=N&target=M`.

Push accepts one note or notebook operation with a stable operation ID, base revision, deletion state, and record data. Reusing an operation ID with different content fails. Entity changes, operation receipts, change-log entries, and the library cursor commit in one PostgreSQL transaction.

Concurrent note changes keep the accepted server record and create one visible conflict copy of the incoming record. Concurrent notebook metadata changes retain the server version and produce a warning. Pull pages and checkpoints are durable, and downloaded records apply atomically only after the bounded cycle is complete.

Projects and tasks are whole records, and deleting one sets `deletedAt` rather than sending a tombstone, so undo syncs too. Edits made offline wait in the same durable queue as notes. When two devices change the same record:

- Different content keeps the accepted record and adds a visible conflict copy of the incoming one, named "(conflict copy)", with a warning in Sync settings. A project's copy has no tasks; they stay with the original.
- A deletion from a device that had not seen a newer edit does not apply. The edited record stays and the device gets a warning.
- Changes that differ only in order or timestamps, or that delete the same record twice, keep the accepted record with no copy or warning.
- A live task saved into a project that was deleted moves to the Inbox.
- Chosen reminders sync with their task, and the server validates them. Each device schedules its own notifications and keeps its own snoozes. A conflict copy has reminders off. A client from before reminders ignores them and drops them if it edits that task.
- Tags sync with their task, and the server validates them. An untagged task omits the field. A client from before tags ignores them and drops them if it edits that task.
- Subtasks sync with their task as one ordered list, and the server validates them. A task without subtasks omits the field. Two devices editing the same task's subtasks conflict like any other task change. A client from before subtasks ignores them and drops them if it edits that task.
- A repeat rule syncs with its task, and the server validates it. A conflict copy of a repeating task doesn't repeat, so a conflict can't start a second routine. If two devices complete the same occurrence, the routine moves forward once and each device's finished occurrence is kept. A client from before repeats ignores the rule and drops it if it edits that task.

A project's link to a folder-linked or device-only notebook stays on that device.

Protocol version 3 adds habits and their check-ins. A check-in is one record per habit and day; when two devices change the same day, the server merges them instead of keeping a copy: the day is done if either device marked it, and different notes are both kept. A changed habit conflicts like a project, and its copy has no check-ins. As with protocol 2, update clients before the server: an updated client keeps habits queued with a warning while the server is older, and an older client refuses a version 3 server with a protocol error and keeps its local data.

Protocol version 2 adds projects and tasks. Update clients before the server: an updated client still syncs notes with a version 1 server, keeps its projects and tasks queued, and warns about it. An older client refuses a version 2 server with a protocol error and keeps its local data.

## Verification

- Run `npm test` for frontend sync and recovery behavior.
- Run `cargo test --manifest-path src-tauri/Cargo.toml --workspace` for SQLite migration, queue, conflict, and interrupted-cycle behavior.
- In `server/`, run `TEST_DATABASE_URL=... go test -race ./...` against a dedicated disposable PostgreSQL database. These tests reset its public schema.
- Run `go vet ./...` in `server/`.
- Run `docker compose --env-file /etc/stash/stash.env -f <deploy-directory>/compose.yaml config` before starting or updating services.
- Confirm public `GET /healthz` returns 200 and unauthenticated `GET /v1/info` returns 401.
- Create two test devices against an isolated test library and verify upload, download, conflict handling, revocation, restart recovery, and a repeated no-op sync.
- Build the packaged app and confirm the connection survives an app restart without making Sync automatic.

For the native macOS app, run `macos/test-sync.sh`. It starts a PostgreSQL container, the Go server and an HTTPS proxy on this Mac, syncs two libraries with made-up notes, and removes everything again. It needs Docker with the `postgres:17-alpine` image. Its storage is a debug build that trusts only the test certificate and never uses the Keychain.

The ignored Rust integration test `two_sqlite_clients_through_real_http_service` exercises two SQLite stores through a real Go service. `a_password_signs_in_through_real_http_service` covers password sign-in and takes `STASH_SYNC_TEST_LOGIN_FILE`, with the username on line 1 and the password on line 2. For the others, supply `STASH_SYNC_TEST_DEVICE_FILE`. Optionally set `STASH_SYNC_TEST_URL`, and run it only against an isolated test service. Never point it at a personal library.
