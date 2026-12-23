//! Manual synchronization. SQLite owns the queue, cycle checkpoint and pull staging.
use super::*;
use serde_json::json;
use std::io::Read;

#[derive(Clone, Debug, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Entity {
    pub kind: String,
    pub id: String,
    pub revision: i64,
    pub deleted: bool,
    pub data: Value,
}
#[derive(Clone, Debug, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Operation {
    pub operation_id: String,
    pub kind: String,
    pub id: String,
    pub base_revision: i64,
    pub deleted: bool,
    pub data: Value,
}
#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
pub(crate) struct Receipt {
    operation_id: String,
    conflict: bool,
    message: Option<String>,
    current: Option<Entity>,
}
pub(crate) struct ServerInfo {
    pub library_id: String,
    pub protocol: i64,
}
#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Page {
    pub library_id: String,
    pub changes: Vec<Entity>,
    pub cursor: i64,
    pub target: i64,
}
#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Status {
    pub url: String,
    pub configured: bool,
    pub last_success: Option<i64>,
    pub pending: i64,
    pub warnings: Vec<String>,
}
#[derive(Serialize)]
pub struct Outcome {
    pub library: Library,
    pub status: Status,
}

/// Servers at protocol 1 store notes and notebooks only, so projects and tasks wait for an update.
/// Habits and check-ins likewise wait for protocol 3. These kinds delete softly, never by tombstone.
const PROJECT_KINDS: [&str; 4] = ["project", "task", "habit", "habitCheckin"];
fn is_project_kind(kind: &str) -> bool {
    PROJECT_KINDS.contains(&kind)
}
fn is_habit_kind(kind: &str) -> bool {
    matches!(kind, "habit" | "habitCheckin")
}
/// The newest protocol whose records a server stores.
const PROTOCOL: i64 = 3;
fn supported_protocol(info: &Value) -> Option<i64> {
    info["protocolVersion"].as_i64().filter(|version| (1..=PROTOCOL).contains(version))
}
/// Whether a server at `protocol` stores records of `kind`.
fn kind_supported(kind: &str, protocol: i64) -> bool {
    if is_habit_kind(kind) {
        protocol >= 3
    } else if is_project_kind(kind) {
        protocol >= 2
    } else {
        true
    }
}
fn add_warning(conn: &Connection, warning: String) -> Result<()> {
    let raw: String = conn
        .query_row("SELECT warnings FROM sync_state", [], |r| r.get(0))
        .map_err(db_err)?;
    let mut warnings: Vec<String> = serde_json::from_str(&raw).map_err(db_err)?;
    warnings.push(warning);
    conn.execute(
        "UPDATE sync_state SET warnings=?",
        [serde_json::to_string(&warnings).map_err(db_err)?],
    )
    .map_err(db_err)?;
    Ok(())
}
pub(crate) fn http_client() -> Result<reqwest::blocking::Client> {
    #[cfg(all(feature = "sync-test-ca", not(debug_assertions)))]
    compile_error!("sync-test-ca is restricted to isolated debug builds");
    let builder = reqwest::blocking::Client::builder();
    // Android's verifier uses AndroidCAStore, not app network-security-config.
    // This opt-in test build validates TLS against just the isolated fixture CA.
    #[cfg(feature = "sync-test-ca")]
    let builder = builder.tls_certs_only([reqwest::Certificate::from_pem(include_bytes!(env!("STASH_SYNC_TEST_CA_FILE")))
        .map_err(|_| "Invalid integration-test CA".to_string())?]);
    builder
        .connect_timeout(std::time::Duration::from_secs(10))
        .timeout(std::time::Duration::from_secs(90))
        .redirect(reqwest::redirect::Policy::none())
        .build()
        .map_err(|_| "Could not initialize the sync connection.".into())
}
pub(crate) fn validate_sync_url(url: &str) -> Result<String> {
    let parsed = reqwest::Url::parse(url.trim())
        .map_err(|_| "Enter a valid HTTPS server URL.".to_string())?;
    if parsed.scheme() != "https"
        || parsed.host_str().is_none()
        || parsed.path() != "/"
        || parsed.query().is_some()
        || parsed.fragment().is_some()
        || !parsed.username().is_empty()
        || parsed.password().is_some()
    {
        return Err("Use an HTTPS origin, for example https://stash.example.com.".into());
    }
    Ok(parsed.as_str().trim_end_matches('/').to_owned())
}
pub(crate) fn validate_sync_config(url: &str, token: &str) -> Result<String> {
    let url = validate_sync_url(url)?;
    if token.trim().len() != 64 {
        return Err("Enter the complete device token.".into());
    }
    Ok(url)
}
/// Exchanges the password for this device's token. Only the token is ever saved.
pub(crate) fn sign_in(
    http: &reqwest::blocking::Client,
    url: &str,
    username: &str,
    password: &str,
    device: &str,
) -> Result<String> {
    let name = match std::env::consts::OS {
        "macos" => "Mac",
        "android" => "Android",
        other => other,
    };
    let request = http.post(format!("{url}/v1/login")).json(&json!({
        "username": username,
        "password": password,
        "deviceId": device,
        "deviceName": name,
    }));
    let res = request
        .send()
        .map_err(|_| "Could not reach the sync server. Check the URL and try again.".to_string())?;
    let status = res.status();
    if !status.is_success() {
        return Err(sign_in_error(status.as_u16()));
    }
    let body: Value = res
        .json()
        .map_err(|_| "The server returned an unsupported sign-in response.".to_string())?;
    body["token"]
        .as_str()
        .filter(|token| token.len() == 64)
        .map(str::to_owned)
        .ok_or_else(|| "The server returned an unsupported sign-in response.".into())
}
fn sign_in_error(status: u16) -> String {
    match status {
        401 => "Wrong username or password.".into(),
        403 => "This server has no username and password yet. Set them on the server first.".into(),
        404 | 405 => {
            "This server doesn't support passwords yet. Update it, or use a device token.".into()
        }
        429 => "Too many sign-in attempts. Wait a minute, then try again.".into(),
        _ => format!("Could not sign in: the sync server returned {status}. Try again later."),
    }
}
pub(crate) fn fetch_server_info(
    http: &reqwest::blocking::Client,
    url: &str,
    token: &str,
) -> Result<ServerInfo> {
    let info: Value = response(http.get(format!("{url}/v1/info")).bearer_auth(token))?;
    let library_id = info["libraryId"]
        .as_str()
        .filter(|id| !id.is_empty())
        .ok_or("Invalid server identity.")?
        .to_owned();
    let protocol = supported_protocol(&info)
        .ok_or("This server requires a newer Stash version.")?;
    Ok(ServerInfo {
        library_id,
        protocol,
    })
}
pub(crate) fn push_operation(
    http: &reqwest::blocking::Client,
    url: &str,
    token: &str,
    op: &Operation,
) -> Result<Receipt> {
    response(
        http.post(format!("{url}/v1/push"))
            .bearer_auth(token)
            .json(op),
    )
}
pub(crate) fn pull_page(
    http: &reqwest::blocking::Client,
    url: &str,
    token: &str,
    after: i64,
    target: Option<i64>,
) -> Result<Page> {
    let mut request = http
        .get(format!("{url}/v1/pull"))
        .bearer_auth(token)
        .query(&[("after", after.to_string())]);
    if let Some(target) = target {
        request = request.query(&[("target", target.to_string())])
    }
    response(request)
}
fn response<T: serde::de::DeserializeOwned>(
    request: reqwest::blocking::RequestBuilder,
) -> Result<T> {
    let res = request.send().map_err(|_| {
        "Could not reach the sync server. Your local notes are safe; press Sync to retry."
            .to_string()
    })?;
    let status = res.status();
    if !status.is_success() {
        return Err(match status.as_u16() {
            401 => {
                "This device is signed out of sync. Open Sync settings to sign in again."
                    .into()
            }
            400 | 409 | 422 => {
                let mut message = String::new();
                res.take(1024)
                    .read_to_string(&mut message)
                    .map_err(db_err)?;
                format!("Server rejected sync: {message}")
            }
            _ => format!("Sync server returned {status}. Your local notes are safe; retry later."),
        });
    }
    let mut bytes = Vec::new();
    res.take(70 * 1024 * 1024 + 1)
        .read_to_end(&mut bytes)
        .map_err(db_err)?;
    if bytes.len() > 70 * 1024 * 1024 {
        return Err("Sync response exceeds the supported size.".into());
    };
    serde_json::from_slice(&bytes)
        .map_err(|_| "The server returned an unsupported sync response.".into())
}
impl Store {
    pub fn sync_status(&self) -> Result<Status> {
        let (url, last_success, warnings): (String, Option<i64>, String) = self
            .conn
            .query_row(
                "SELECT url,last_success,warnings FROM sync_state WHERE id=1",
                [],
                |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?)),
            )
            .map_err(db_err)?;
        let pending = self
            .conn
            .query_row(
                "SELECT (SELECT count(*) FROM sync_dirty d WHERE (d.kind='note' AND (d.id NOT IN(SELECT note_id FROM linked_notes) OR EXISTS(SELECT 1 FROM sync_versions v WHERE v.kind=d.kind AND v.id=d.id))) OR (d.kind='notebook' AND d.id NOT IN(SELECT id FROM sync_local_notebooks) AND (d.id NOT IN(SELECT id FROM notebooks WHERE root_id IS NOT NULL) OR EXISTS(SELECT 1 FROM sync_versions v WHERE v.kind=d.kind AND v.id=d.id))) OR d.kind IN('project','task','habit','habitCheckin'))+(SELECT count(*) FROM sync_outbox)",
                [],
                |r| r.get(0),
            )
            .map_err(db_err)?;
        Ok(Status {
            configured: !url.is_empty(),
            url,
            last_success,
            pending,
            warnings: serde_json::from_str(&warnings).map_err(db_err)?,
        })
    }
    pub(crate) fn sync_connection(&self) -> Result<(String, String, String)> {
        let (url, device, library_id): (String, String, String) = self
            .conn
            .query_row(
                "SELECT url,device,library_id FROM sync_state WHERE id=1",
                [],
                |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?)),
            )
            .map_err(db_err)?;
        if url.is_empty() {
            return Err("Configure the sync connection first.".into());
        }
        Ok((url, device, library_id))
    }
    pub(crate) fn sync_device(&self) -> Result<String> {
        self.conn
            .query_row("SELECT device FROM sync_state WHERE id=1", [], |r| r.get(0))
            .map_err(db_err)
    }
    pub(crate) fn check_sync_pairing(&self, identity: &str) -> Result<String> {
        let (old, device): (String, String) = self
            .conn
            .query_row(
                "SELECT library_id,device FROM sync_state WHERE id=1",
                [],
                |r| Ok((r.get(0)?, r.get(1)?)),
            )
            .map_err(db_err)?;
        if !old.is_empty() && old != identity {
            return Err("This device is paired with a different library. Switching libraries requires a separate local profile.".into());
        }
        Ok(device)
    }
    pub(crate) fn save_sync_endpoint(&self, url: &str, identity: &str) -> Result<Status> {
        self.conn
            .execute(
                "UPDATE sync_state SET url=?,library_id=? WHERE id=1",
                params![url, identity],
            )
            .map_err(db_err)?;
        self.sync_status()
    }
    pub fn configure_sync(&mut self, url: String, token: String) -> Result<Status> {
        let url = validate_sync_config(&url, &token)?;
        let http = http_client()?;
        let info = fetch_server_info(&http, &url, token.trim())?;
        let device = self.check_sync_pairing(&info.library_id)?;
        self.credentials.save(&device, token.trim())?;
        self.save_sync_endpoint(&url, &info.library_id)
    }
    #[allow(dead_code)]
    pub fn run_sync(&mut self, progress: impl Fn(&str)) -> Result<Outcome> {
        let (url, device, _) = self.sync_connection()?;
        let token = self.credentials.load(&device)?;
        self.sync_with(&url, &token, progress)
    }
    pub(crate) fn next_outbox_operation(&self) -> Result<Option<(i64, Operation)>> {
        let next: Option<(i64, String)> = self
            .conn
            .query_row(
                "SELECT sequence,operation FROM sync_outbox ORDER BY sequence LIMIT 1",
                [],
                |r| Ok((r.get(0)?, r.get(1)?)),
            )
            .optional()
            .map_err(db_err)?;
        match next {
            Some((seq, raw)) => Ok(Some((seq, serde_json::from_str(&raw).map_err(db_err)?))),
            None => Ok(None),
        }
    }
    pub(crate) fn record_push_receipt(
        &mut self,
        seq: i64,
        op: &Operation,
        receipt: Receipt,
    ) -> Result<()> {
        if receipt.operation_id != op.operation_id {
            return Err("Server acknowledged a different operation.".into());
        }
        let tx = self.conn.transaction().map_err(db_err)?;
        if receipt.conflict {
            add_warning(
                &tx,
                format!(
                    "{}: {}",
                    op.data[if matches!(op.kind.as_str(), "note" | "task") {
                        "title"
                    } else {
                        "name"
                    }]
                    .as_str()
                    .unwrap_or(&op.id),
                    receipt
                        .message
                        .unwrap_or_else(|| "A conflicting change was preserved.".into())
                ),
            )?;
        }
        if let Some(e) = receipt.current {
            // What was accepted is now what this device builds on. Otherwise an edit made before the
            // download finishes would conflict with this device's own upload.
            if !receipt.conflict {
                tx.execute(
                    "INSERT INTO sync_versions VALUES(?,?,?) ON CONFLICT(kind,id) DO UPDATE SET revision=excluded.revision",
                    params![e.kind, e.id, e.revision],
                )
                .map_err(db_err)?;
            }
            tx.execute(
                "INSERT INTO sync_inbox VALUES(?,?,?) ON CONFLICT(kind,id) DO UPDATE SET record=excluded.record",
                params![e.kind, e.id, serde_json::to_string(&e).map_err(db_err)?],
            )
            .map_err(db_err)?;
        }
        tx.execute("DELETE FROM sync_outbox WHERE sequence=?", [seq])
            .map_err(db_err)?;
        tx.commit().map_err(db_err)
    }
    pub(crate) fn pull_cursor(&self) -> Result<(i64, Option<i64>)> {
        self.conn
            .query_row("SELECT page_cursor,target FROM sync_state", [], |r| {
                Ok((r.get(0)?, r.get(1)?))
            })
            .map_err(db_err)
    }
    pub(crate) fn record_protocol_warnings(&self, protocol: i64) -> Result<()> {
        let held = |kinds: &str| -> Result<bool> {
            self.conn
                .query_row(
                    &format!("SELECT EXISTS(SELECT 1 FROM sync_dirty WHERE kind IN({kinds}))"),
                    [],
                    |r| r.get(0),
                )
                .map_err(db_err)
        };
        if protocol < 2 && held("'project','task'")? {
            add_warning(
                &self.conn,
                "Projects and tasks stay on this device until the sync server is updated.".into(),
            )?;
        }
        if protocol < 3 && held("'habit','habitCheckin'")? {
            add_warning(
                &self.conn,
                "Habits stay on this device until the sync server is updated.".into(),
            )?;
        }
        Ok(())
    }
    #[cfg_attr(not(test), allow(dead_code))]
    pub fn sync_with(
        &mut self,
        url: &str,
        token: &str,
        progress: impl Fn(&str),
    ) -> Result<Outcome> {
        let http = http_client()?;
        // Verify identity before sending any local content to a configured server.
        let info: Value = response(http.get(format!("{url}/v1/info")).bearer_auth(token))?;
        let identity: String = self
            .conn
            .query_row("SELECT library_id FROM sync_state", [], |r| r.get(0))
            .map_err(db_err)?;
        let protocol = supported_protocol(&info);
        if info["libraryId"].as_str() != Some(identity.as_str()) || protocol.is_none() {
            return Err(
                "Sync server identity or protocol changed. Local notes were not uploaded.".into(),
            );
        }
        let protocol = protocol.unwrap_or(1);
        self.prepare_cycle(protocol)?;
        while let Some((seq, op)) = self.next_outbox_operation()? {
            progress("Uploading changes…");
            let receipt = push_operation(&http, url, token, &op)?;
            self.record_push_receipt(seq, &op, receipt)?;
        }
        loop {
            let (after, target) = self.pull_cursor()?;
            if target == Some(after) {
                break;
            }
            progress("Downloading changes…");
            let page = pull_page(&http, url, token, after, target)?;
            self.stage_page(page)?;
        }
        progress("Saving synced notes…");
        self.finish_sync()?;
        self.record_protocol_warnings(protocol)?;
        Ok(Outcome {
            library: self.library()?,
            status: self.sync_status()?,
        })
    }
    #[cfg_attr(not(test), allow(dead_code))]
    pub fn prepare_sync(&mut self) -> Result<()> {
        self.prepare_cycle(PROTOCOL)
    }
    pub(super) fn prepare_cycle(&mut self, protocol: i64) -> Result<()> {
        let active: bool = self
            .conn
            .query_row("SELECT active FROM sync_state", [], |r| r.get(0))
            .map_err(db_err)?;
        if active {
            return Ok(());
        }
        let mut dirty = {
            let mut stmt=self.conn.prepare("SELECT kind,id FROM sync_dirty WHERE kind!='notebook' OR id NOT IN(SELECT id FROM sync_local_notebooks) ORDER BY kind,id").map_err(db_err)?;
            let items = stmt
                .query_map([], |r| Ok((r.get::<_, String>(0)?, r.get::<_, String>(1)?)))
                .map_err(db_err)?
                .collect::<std::result::Result<Vec<_>, _>>()
                .map_err(db_err)?;
            items
        };
        dirty.retain(|(kind, _)| kind_supported(kind, protocol));
        let mut books = self.notebooks()?;
        let local_only = {
            let mut q = self
                .conn
                .prepare("SELECT id FROM sync_local_notebooks")
                .map_err(db_err)?;
            let ids = q
                .query_map([], |r| r.get::<_, String>(0))
                .map_err(db_err)?
                .collect::<std::result::Result<Vec<_>, _>>()
                .map_err(db_err)?;
            ids
        };
        books.retain(|b| !local_only.contains(&b.id));
        let book_by_id: HashMap<&str, &Notebook> =
            books.iter().map(|b| (b.id.as_str(), b)).collect();
        // Order without loading multi-MB bodies: live notebooks (parents first), then notes/tasks/
        // check-ins, then notebook tombstones (so membership updates precede deletions).
        dirty.sort_by_key(|(kind, id)| {
            if kind == "notebook" {
                let Some(book) = book_by_id.get(id.as_str()).filter(|b| b.root_id.is_none()) else {
                    return (2, 0);
                };
                let mut depth = 0;
                let mut parent = book.parent_id.as_deref();
                let mut seen = std::collections::HashSet::new();
                while let Some(p) = parent {
                    if !seen.insert(p) {
                        break;
                    }
                    depth += 1;
                    parent = book_by_id.get(p).and_then(|b| b.parent_id.as_deref());
                }
                (0, depth)
            } else if matches!(kind.as_str(), "note" | "task" | "habitCheckin") {
                (1, 0)
            } else {
                (0, 0)
            }
        });
        let syncable_book_ids: std::collections::HashSet<String> = books
            .iter()
            .filter(|b| b.root_id.is_none())
            .map(|b| b.id.clone())
            .collect();
        let linked_book_ids: std::collections::HashSet<String> = books
            .iter()
            .filter(|b| b.root_id.is_some())
            .map(|b| b.id.clone())
            .collect();
        let owned_books: HashMap<String, Notebook> = books
            .into_iter()
            .filter(|b| b.root_id.is_none())
            .map(|b| (b.id.clone(), b))
            .collect();
        let tx = self.conn.transaction().map_err(db_err)?;
        for (kind, id) in dirty {
            let project_kind = is_project_kind(&kind);
            let base_revision = tx
                .query_row(
                    "SELECT revision FROM sync_versions WHERE kind=? AND id=?",
                    params![kind, id],
                    |r| r.get(0),
                )
                .optional()
                .map_err(db_err)?
                .unwrap_or(0);
            let data = if kind == "project" {
                projects::synced_project(&tx, &id)?
            } else if kind == "task" {
                projects::synced_task(&tx, &id)?
            } else if kind == "habit" {
                habits::synced_habit(&tx, &id)?
            } else if kind == "habitCheckin" {
                habits::synced_checkin(&tx, &id)?
            } else if kind == "note" {
                let exists: bool = tx
                    .query_row(
                        "SELECT EXISTS(SELECT 1 FROM notes WHERE id=? AND id NOT IN(SELECT note_id FROM linked_notes))",
                        [&id],
                        |r| r.get(0),
                    )
                    .map_err(db_err)?;
                if exists {
                    let mut note = load_note_on_conn(&tx, &id)?;
                    note.notebook_ids
                        .retain(|book_id| syncable_book_ids.contains(book_id));
                    Some(serde_json::to_value(note).map_err(db_err)?)
                } else {
                    None
                }
            } else {
                owned_books
                    .get(&id)
                    .map(|b| {
                        let mut b = b.clone();
                        if b.parent_id
                            .as_ref()
                            .is_some_and(|p| linked_book_ids.contains(p))
                        {
                            b.parent_id = None;
                        }
                        serde_json::to_value(b).map_err(db_err)
                    })
                    .transpose()?
            };
            // Projects and tasks delete softly, so they never send a tombstone.
            if data.is_none() && (base_revision == 0 || project_kind) {
                continue;
            }
            let op = Operation {
                operation_id: uuid::Uuid::new_v4().to_string(),
                kind,
                id,
                base_revision,
                deleted: data.is_none(),
                data: data.unwrap_or(json!({})),
            };
            tx.execute(
                "INSERT INTO sync_outbox(operation) VALUES(?)",
                [serde_json::to_string(&op).map_err(db_err)?],
            )
            .map_err(db_err)?;
        }
        // Kinds the server can't store stay queued for a later, updated server.
        let held: Vec<&str> = PROJECT_KINDS.into_iter().filter(|kind| !kind_supported(kind, protocol)).collect();
        tx.execute(
            &format!(
                "DELETE FROM sync_dirty WHERE kind NOT IN('{}')",
                held.join("','")
            ),
            [],
        )
        .map_err(db_err)?;
        tx.execute("UPDATE sync_state SET active=1,target=NULL,page_cursor=cursor,warnings='[]'", [])
            .map_err(db_err)?;
        tx.commit().map_err(db_err)
    }
    pub fn stage_page(&mut self, page: Page) -> Result<()> {
        let (identity, after, target): (String, i64, Option<i64>) = self
            .conn
            .query_row(
                "SELECT library_id,page_cursor,target FROM sync_state",
                [],
                |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?)),
            )
            .map_err(db_err)?;
        if page.library_id != identity
            || page.target < after
            || page.cursor < after
            || page.cursor > page.target
            || target.is_some_and(|t| t != page.target)
        {
            return Err("Invalid sync cursor or server identity.".into());
        }
        let mut last = after;
        for e in &page.changes {
            if e.revision != last + 1
                || e.revision > page.target
                || !matches!(e.kind.as_str(), "note" | "notebook" | "project" | "task" | "habit" | "habitCheckin")
            {
                return Err("Incomplete or unsupported sync changes.".into());
            }
            last = e.revision;
        }
        if last != page.cursor || (page.cursor == after && page.target != after) {
            return Err("Sync download made no progress.".into());
        }
        let tx = self.conn.transaction().map_err(db_err)?;
        for e in page.changes {
            tx.execute("INSERT INTO sync_inbox VALUES(?,?,?) ON CONFLICT(kind,id) DO UPDATE SET record=excluded.record",params![e.kind,e.id,serde_json::to_string(&e).map_err(db_err)?]).map_err(db_err)?;
        }
        tx.execute(
            "UPDATE sync_state SET page_cursor=?,target=?",
            params![page.cursor, page.target],
        )
        .map_err(db_err)?;
        tx.commit().map_err(db_err)
    }
    pub fn finish_sync(&mut self) -> Result<()> {
        let tx = self.conn.transaction().map_err(db_err)?;
        let ready: bool = tx
            .query_row(
                "SELECT active=1 AND target=page_cursor AND NOT EXISTS(SELECT 1 FROM sync_outbox) FROM sync_state",
                [],
                |r| r.get(0),
            )
            .map_err(db_err)?;
        if !ready {
            return Err("Sync download is not complete.".into());
        }
        // Collect lightweight keys in apply order so multi-MB records stream one at a time.
        let keys: Vec<(String, String)> = {
            let mut stmt = tx
                .prepare(
                    "SELECT kind,id FROM sync_inbox
                     ORDER BY CASE kind WHEN 'notebook' THEN 0 WHEN 'habit' THEN 0 WHEN 'project' THEN 1 ELSE 2 END, kind, id",
                )
                .map_err(db_err)?;
            let rows = stmt
                .query_map([], |r| Ok((r.get(0)?, r.get(1)?)))
                .map_err(db_err)?;
            rows.collect::<std::result::Result<_, _>>().map_err(db_err)?
        };
        tx.execute_batch("UPDATE sync_state SET applying=1; PRAGMA defer_foreign_keys=ON;")
            .map_err(db_err)?;
        // Notebook rows precede notes and projects precede tasks. Deferred foreign keys support
        // parent ordering across pages.
        for (kind, id) in keys {
            let raw: String = tx
                .query_row(
                    "SELECT record FROM sync_inbox WHERE kind=? AND id=?",
                    params![kind, id],
                    |r| r.get(0),
                )
                .map_err(db_err)?;
            let e: Entity = serde_json::from_str(&raw).map_err(db_err)?;
            drop(raw);
            let dirty: bool = tx
                .query_row(
                    "SELECT EXISTS(SELECT 1 FROM sync_dirty WHERE kind=? AND id=?)",
                    params![e.kind, e.id],
                    |r| r.get(0),
                )
                .map_err(db_err)?;
            // Edits made after a failed cycle stay local with their old base revision. The next
            // click sends them with conflict detection, rather than replacing them during pull.
            if dirty {
                continue;
            }
            let linked: bool = if is_project_kind(&e.kind) {
                false
            } else if e.kind == "note" {
                tx.query_row(
                    "SELECT EXISTS(SELECT 1 FROM linked_notes WHERE note_id=?)",
                    [&e.id],
                    |r| r.get(0),
                )
                .map_err(db_err)?
            } else {
                tx.query_row(
                    "SELECT EXISTS(SELECT 1 FROM notebooks WHERE id=? AND root_id IS NOT NULL)",
                    [&e.id],
                    |r| r.get(0),
                )
                .map_err(db_err)?
            };
            if !linked {
                if is_project_kind(&e.kind) {
                    if e.deleted {
                        return Err("Unsupported synced project or task deletion.".into());
                    }
                    match e.kind.as_str() {
                        "project" => projects::apply_synced_project(&tx, &e.id, e.data)?,
                        "task" => projects::apply_synced_task(&tx, &e.id, e.data)?,
                        "habit" => habits::apply_synced_habit(&tx, &e.id, e.data)?,
                        _ => habits::apply_synced_checkin(&tx, &e.id, e.data)?,
                    }
                } else if e.kind == "notebook" {
                    if e.deleted {
                        tx.execute("DELETE FROM note_notebooks WHERE notebook_id=? AND note_id NOT IN(SELECT note_id FROM linked_notes)",[&e.id]).map_err(db_err)?;
                        let needed:bool=tx.query_row("SELECT EXISTS(SELECT 1 FROM note_notebooks WHERE notebook_id=?) OR EXISTS(SELECT 1 FROM notebooks WHERE parent_id=? AND root_id IS NOT NULL)",[&e.id,&e.id],|r|r.get(0)).map_err(db_err)?;
                        // Keep a local-only shell if a linked note/root still uses this notebook.
                        if needed {
                            tx.execute(
                                "INSERT OR IGNORE INTO sync_local_notebooks VALUES(?)",
                                [&e.id],
                            )
                            .map_err(db_err)?;
                        }
                        if !needed {
                            tx.execute(
                                "UPDATE notebooks SET parent_id=NULL WHERE parent_id=?",
                                [&e.id],
                            )
                            .map_err(db_err)?;
                            tx.execute("DELETE FROM notebooks WHERE id=?", [&e.id])
                                .map_err(db_err)?;
                        }
                    } else {
                        let b: Notebook = serde_json::from_value(e.data).map_err(db_err)?;
                        if b.id != e.id || b.root_id.is_some() || !valid_notebook_icon(&b.icon) {
                            return Err("Invalid synced notebook.".into());
                        }
                        tx.execute("INSERT INTO notebooks(id,name,color,icon,parent_id) VALUES(?,?,?,?,?) ON CONFLICT(id) DO UPDATE SET name=excluded.name,color=excluded.color,icon=excluded.icon,parent_id=excluded.parent_id",params![b.id,b.name,b.color,b.icon,b.parent_id]).map_err(db_err)?;
                    }
                } else if e.deleted {
                    tx.execute("DELETE FROM note_tags WHERE note_id=?", [&e.id])
                        .map_err(db_err)?;
                    tx.execute("DELETE FROM note_notebooks WHERE note_id=?", [&e.id])
                        .map_err(db_err)?;
                    tx.execute("DELETE FROM tag_body_migrations WHERE note_id=?", [&e.id])
                        .map_err(db_err)?;
                    tx.execute("DELETE FROM notes WHERE id=?", [&e.id])
                        .map_err(db_err)?;
                } else {
                    let n: Note = serde_json::from_value(e.data).map_err(db_err)?;
                    if n.id != e.id || n.document_version != 1 || n.source.is_some() {
                        return Err("Unsupported synced note format.".into());
                    }
                    validate_status(n.status.as_deref())?;
                    let body = n.content.ok_or("Missing synced document.")?;
                    validate_document(&body)?;
                    let body_json = body.to_string();
                    // A remote change never silently replaces a local body: keep it as a version.
                    versions::before_body_change(&tx, &n.id, &body_json, true)?;
                    tx.execute("INSERT INTO notes(id,title,body,document_version,plain_text,has_tasks,pinned,trashed_at,created,updated,revision,last_op,quick_access,status) VALUES(?,?,?,1,?,?,?,?,?,?,1,'sync',?,?) ON CONFLICT(id) DO UPDATE SET title=excluded.title,body=excluded.body,plain_text=excluded.plain_text,has_tasks=excluded.has_tasks,pinned=excluded.pinned,trashed_at=excluded.trashed_at,created=excluded.created,updated=excluded.updated,revision=notes.revision+1,last_op='sync',quick_access=excluded.quick_access,status=excluded.status",params![n.id,n.title,body_json,n.text,has_tasks(&body),n.pinned,if n.trashed{Some(n.trashed_at.unwrap_or(n.updated))}else{None},n.created,n.updated,n.quick_access,n.status]).map_err(db_err)?;
                    tx.execute("DELETE FROM note_tags WHERE note_id=?", [&n.id])
                        .map_err(db_err)?;
                    for tag in document_tags(&body) {
                        tx.execute(
                            "INSERT OR IGNORE INTO note_tags VALUES(?,?)",
                            params![n.id, tag],
                        )
                        .map_err(db_err)?;
                    }
                    replace_document_references(&tx, &n.id, &body)?;
                    tx.execute("DELETE FROM note_notebooks WHERE note_id=?", [&n.id])
                        .map_err(db_err)?;
                    for id in n.notebook_ids {
                        tx.execute("INSERT OR IGNORE INTO note_notebooks SELECT ?,id FROM notebooks WHERE id=?",params![n.id,id]).map_err(db_err)?;
                    }
                }
            }
            tx.execute("INSERT INTO sync_versions VALUES(?,?,?) ON CONFLICT(kind,id) DO UPDATE SET revision=excluded.revision",params![e.kind,e.id,e.revision]).map_err(db_err)?;
        }
        tx.execute("UPDATE sync_state SET cursor=page_cursor,last_success=?,applying=0,active=0,target=NULL",[now()]).map_err(db_err)?;
        tx.execute("DELETE FROM sync_inbox", []).map_err(db_err)?;
        tx.commit().map_err(db_err)
    }
}

fn load_note_on_conn(conn: &Connection, id: &str) -> Result<Note> {
    let mut note = conn
        .query_row(
            "SELECT id,title,quick_access,plain_text,pinned,trashed_at,created,updated,revision,document_version,has_tasks,status FROM notes WHERE id=?",
            [id],
            Note::from_summary_row,
        )
        .map_err(db_err)?;
    note.validate_document_version()?;
    let json: String = conn
        .query_row("SELECT body FROM notes WHERE id=?", [id], |r| r.get(0))
        .map_err(db_err)?;
    let content: Value = serde_json::from_str(&json).map_err(db_err)?;
    validate_document(&content)?;
    note.content = Some(content);
    let mut stmt = conn
        .prepare("SELECT tag FROM note_tags WHERE note_id=? ORDER BY tag")
        .map_err(db_err)?;
    note.tags = stmt
        .query_map([id], |r| r.get(0))
        .map_err(db_err)?
        .collect::<std::result::Result<Vec<_>, _>>()
        .map_err(db_err)?;
    let mut stmt = conn
        .prepare("SELECT notebook_id FROM note_notebooks WHERE note_id=? ORDER BY rowid")
        .map_err(db_err)?;
    note.notebook_ids = stmt
        .query_map([id], |r| r.get(0))
        .map_err(db_err)?
        .collect::<std::result::Result<Vec<_>, _>>()
        .map_err(db_err)?;
    Ok(note)
}
