//! Projects and tasks. Triggers queue every change for sync; see documents/SYNC.md.
use super::*;

#[derive(Clone, Debug, Serialize, Deserialize, PartialEq)]
#[serde(rename_all = "camelCase")]
pub struct Project {
    pub id: String,
    pub name: String,
    pub description: String,
    pub status: String,
    pub start_date: Option<String>,
    pub end_date: Option<String>,
    pub completed_at: Option<i64>,
    pub notebook_id: Option<String>,
    pub color: String,
    pub sort: f64,
    pub deleted_at: Option<i64>,
    pub created: i64,
    pub updated: i64,
    pub revision: i64,
}
#[derive(Clone, Debug, Serialize, Deserialize, PartialEq)]
#[serde(rename_all = "camelCase")]
pub struct Task {
    pub id: String,
    pub title: String,
    pub description: String,
    pub status: String,
    pub project_id: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub notebook_id: Option<String>,
    pub priority: i64,
    pub start_date: Option<String>,
    pub due_date: Option<String>,
    pub due_time: Option<String>,
    #[serde(default)]
    pub schedule: Option<TaskSchedule>,
    #[serde(default)]
    pub due_linked: bool,
    /// Minutes before the task's moment. `None` is the default; empty turns reminders off.
    #[serde(default)]
    pub reminders: Option<Vec<i64>>,
    /// Omitted when empty, so an untagged task reads the same as one from before tags.
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pub tags: Vec<String>,
    /// Subtasks. Omitted when empty, like tags.
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pub checklist: Vec<ChecklistItem>,
    #[serde(default)]
    pub repeat: Option<TaskRepeat>,
    pub completed_at: Option<i64>,
    pub sort: f64,
    pub deleted_at: Option<i64>,
    pub created: i64,
    pub updated: i64,
    pub revision: i64,
}
/// One subtask: a checklist line inside its task, completed on its own.
#[derive(Clone, Debug, Serialize, Deserialize, PartialEq)]
#[serde(rename_all = "camelCase")]
pub struct ChecklistItem {
    pub id: String,
    pub title: String,
    pub done: bool,
}
pub(super) const MAX_CHECKLIST_ITEMS: usize = 100;
pub(super) const MAX_CHECKLIST_TITLE: usize = 500;

/// The schedule is task-owned; all-day ends and timed range ends are exclusive.
#[derive(Clone, Debug, Serialize, Deserialize, PartialEq)]
#[serde(tag = "kind", rename_all = "camelCase", rename_all_fields = "camelCase", deny_unknown_fields)]
pub enum TaskSchedule {
    AllDay { start: String, end: String },
    Point { start: i64, time_zone: String },
    Range { start: i64, end: i64, time_zone: String },
}

/// How a task comes back once completed. `weekdays` are ISO numbers (Monday is 1); `month_day`
/// remembers a day that a shorter month clamped, such as the 31st.
#[derive(Clone, Debug, Serialize, Deserialize, PartialEq)]
#[serde(rename_all = "camelCase", deny_unknown_fields)]
pub struct TaskRepeat {
    pub unit: String,
    pub interval: i64,
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pub weekdays: Vec<i64>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub month_day: Option<i64>,
    pub from: String,
}

#[derive(Clone, Debug, Default, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ProjectData {
    pub projects: Vec<Project>,
    pub tasks: Vec<Task>,
}
/// A full record to create (`expected_revision` 0) or replace. Timestamps, `completed_at`
/// and the revision are set by the store.
#[derive(Clone, Debug, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct SaveProject {
    pub id: String,
    pub name: String,
    pub description: String,
    pub status: String,
    pub start_date: Option<String>,
    pub end_date: Option<String>,
    pub notebook_id: Option<String>,
    pub color: String,
    pub sort: f64,
    pub deleted: bool,
    pub expected_revision: i64,
}
#[derive(Clone, Debug, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct SaveTask {
    pub id: String,
    pub title: String,
    pub description: String,
    pub status: String,
    pub project_id: Option<String>,
    #[serde(default)]
    pub notebook_id: Option<String>,
    pub priority: i64,
    pub start_date: Option<String>,
    pub due_date: Option<String>,
    pub due_time: Option<String>,
    #[serde(default)]
    pub schedule: Option<TaskSchedule>,
    #[serde(default)]
    pub due_linked: bool,
    #[serde(default)]
    pub reminders: Option<Vec<i64>>,
    #[serde(default)]
    pub tags: Vec<String>,
    #[serde(default)]
    pub checklist: Vec<ChecklistItem>,
    pub repeat: Option<TaskRepeat>,
    pub sort: f64,
    pub deleted: bool,
    pub expected_revision: i64,
}
#[derive(Clone, Debug, Default, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ProjectChanges {
    #[serde(default)]
    pub projects: Vec<SaveProject>,
    #[serde(default)]
    pub tasks: Vec<SaveTask>,
}

const PROJECT_COLUMNS: &str = "id,name,description,status,start_date,end_date,completed_at,notebook_id,color,sort,deleted_at,created,updated,revision";
const TASK_COLUMNS: &str = "id,title,description,status,project_id,priority,start_date,due_date,completed_at,sort,deleted_at,created,updated,revision,due_time,schedule,due_linked,repeat,reminders,tags,checklist,notebook_id";

fn project_row(r: &rusqlite::Row<'_>) -> rusqlite::Result<Project> {
    Ok(Project {
        id: r.get(0)?,
        name: r.get(1)?,
        description: r.get(2)?,
        status: r.get(3)?,
        start_date: r.get(4)?,
        end_date: r.get(5)?,
        completed_at: r.get(6)?,
        notebook_id: r.get(7)?,
        color: r.get(8)?,
        sort: r.get(9)?,
        deleted_at: r.get(10)?,
        created: r.get(11)?,
        updated: r.get(12)?,
        revision: r.get(13)?,
    })
}
fn task_row(r: &rusqlite::Row<'_>) -> rusqlite::Result<Task> {
    Ok(Task {
        id: r.get(0)?,
        title: r.get(1)?,
        description: r.get(2)?,
        status: r.get(3)?,
        project_id: r.get(4)?,
        notebook_id: r.get(21)?,
        priority: r.get(5)?,
        start_date: r.get(6)?,
        due_date: r.get(7)?,
        due_time: r.get(14)?,
        schedule: r.get::<_, Option<String>>(15)?.map(|json| serde_json::from_str(&json)
            .map_err(|error| rusqlite::Error::FromSqlConversionFailure(15, rusqlite::types::Type::Text, Box::new(error)))).transpose()?,
        due_linked: r.get(16)?,
        repeat: r.get::<_, Option<String>>(17)?.map(|json| serde_json::from_str(&json)
            .map_err(|error| rusqlite::Error::FromSqlConversionFailure(17, rusqlite::types::Type::Text, Box::new(error)))).transpose()?,
        tags: serde_json::from_str(&r.get::<_, String>(19)?)
            .map_err(|error| rusqlite::Error::FromSqlConversionFailure(19, rusqlite::types::Type::Text, Box::new(error)))?,
        checklist: serde_json::from_str(&r.get::<_, String>(20)?)
            .map_err(|error| rusqlite::Error::FromSqlConversionFailure(20, rusqlite::types::Type::Text, Box::new(error)))?,
        reminders: r.get::<_, Option<String>>(18)?.map(|json| serde_json::from_str(&json)
            .map_err(|error| rusqlite::Error::FromSqlConversionFailure(18, rusqlite::types::Type::Text, Box::new(error)))).transpose()?,
        completed_at: r.get(8)?,
        sort: r.get(9)?,
        deleted_at: r.get(10)?,
        created: r.get(11)?,
        updated: r.get(12)?,
        revision: r.get(13)?,
    })
}
pub(super) fn valid_record_id(id: &str) -> bool {
    !id.is_empty()
        && id.len() <= 128
        && id
            .bytes()
            .all(|b| b.is_ascii_alphanumeric() || b == b'_' || b == b'-')
}
/// A calendar date written as YYYY-MM-DD.
pub(super) fn valid_date(date: &Option<String>) -> bool {
    let Some(date) = date else { return true };
    let parts: Vec<&str> = date.split('-').collect();
    if parts.len() != 3
        || parts[0].len() != 4
        || parts[1].len() != 2
        || parts[2].len() != 2
        || !date.bytes().all(|b| b.is_ascii_digit() || b == b'-')
    {
        return false;
    }
    let (year, month, day): (i32, u32, u32) = (
        parts[0].parse().unwrap_or(0),
        parts[1].parse().unwrap_or(0),
        parts[2].parse().unwrap_or(0),
    );
    let leap = (year % 4 == 0 && year % 100 != 0) || year % 400 == 0;
    let days = match month {
        1 | 3 | 5 | 7 | 8 | 10 | 12 => 31,
        4 | 6 | 9 | 11 => 30,
        2 if leap => 29,
        2 => 28,
        _ => return false,
    };
    year > 0 && (1..=days).contains(&day)
}
pub(super) fn valid_color(color: &str) -> bool {
    color.len() == 7
        && color.starts_with('#')
        && color[1..].bytes().all(|b| b.is_ascii_hexdigit())
}
fn validate_project(p: &SaveProject) -> Result<()> {
    if !valid_record_id(&p.id) {
        return Err("Invalid project ID.".into());
    }
    if p.name.trim().is_empty() || p.name.chars().count() > 200 {
        return Err("A project needs a name of up to 200 characters.".into());
    }
    if p.description.chars().count() > 10_000 {
        return Err("The project description is too long.".into());
    }
    if !matches!(
        p.status.as_str(),
        "planned" | "active" | "on_hold" | "done" | "cancelled"
    ) {
        return Err("Invalid project status.".into());
    }
    if !valid_date(&p.start_date) || !valid_date(&p.end_date) {
        return Err("Project dates must be valid calendar dates.".into());
    }
    if let (Some(start), Some(end)) = (&p.start_date, &p.end_date) {
        if end < start {
            return Err("A project can't end before it starts.".into());
        }
    }
    if p.notebook_id.as_deref().is_some_and(|id| !valid_record_id(id)) {
        return Err("Invalid notebook ID.".into());
    }
    if !valid_color(&p.color) {
        return Err("Invalid project color.".into());
    }
    if !p.sort.is_finite() {
        return Err("Invalid project order.".into());
    }
    Ok(())
}
fn validate_task(t: &SaveTask) -> Result<()> {
    if !valid_record_id(&t.id) {
        return Err("Invalid task ID.".into());
    }
    if t.title.trim().is_empty() || t.title.chars().count() > 500 {
        return Err("A task needs a title of up to 500 characters.".into());
    }
    if t.description.chars().count() > 10_000 {
        return Err("The task description is too long.".into());
    }
    if !matches!(t.status.as_str(), "todo" | "doing" | "done" | "cancelled") {
        return Err("Invalid task status.".into());
    }
    if !(0..=3).contains(&t.priority) {
        return Err("Invalid task priority.".into());
    }
    if !valid_date(&t.start_date) || !valid_date(&t.due_date) {
        return Err("Task dates must be valid calendar dates.".into());
    }
    if let Some(time) = &t.due_time {
        let bytes = time.as_bytes();
        if t.due_date.is_none()
            || bytes.len() != 5
            || bytes[2] != b':'
            || ![0, 1, 3, 4].iter().all(|i| bytes[*i].is_ascii_digit())
            || &time[..2] > "23"
            || &time[3..] > "59"
        {
            return Err("A task due time needs a due date and a valid HH:mm time.".into());
        }
    }
    if t.due_linked && (t.schedule.is_none() || t.due_date.is_some() || t.due_time.is_some()) {
        return Err("A linked deadline must use its schedule only.".into());
    }
    if let Some(schedule) = &t.schedule {
        let valid_instant = |value: i64| (-62_135_596_800_000..=253_402_300_799_999).contains(&value);
        let valid_zone = |zone: &str| zone.parse::<chrono_tz::Tz>().is_ok();
        let valid = match schedule {
            TaskSchedule::AllDay { start, end } => valid_date(&Some(start.clone())) && valid_date(&Some(end.clone())) && end > start,
            TaskSchedule::Point { start, time_zone } => valid_instant(*start) && valid_zone(time_zone),
            TaskSchedule::Range { start, end, time_zone } => valid_instant(*start) && valid_instant(*end) && end > start && valid_zone(time_zone),
        };
        if !valid { return Err("Invalid task schedule. Check the dates, duration and named time zone.".into()); }
    }
    if let Some(reminders) = &t.reminders {
        let unique: std::collections::HashSet<_> = reminders.iter().collect();
        if reminders.len() > 5
            || unique.len() != reminders.len()
            || reminders.iter().any(|minutes| !(0..=40_320).contains(minutes))
        {
            return Err("A task can have up to 5 different reminders, up to 4 weeks ahead.".into());
        }
    }
    if let Some(repeat) = &t.repeat {
        let mut weekdays = repeat.weekdays.clone();
        weekdays.sort_unstable();
        weekdays.dedup();
        let valid = matches!(repeat.unit.as_str(), "day" | "week" | "month" | "year")
            && matches!(repeat.from.as_str(), "schedule" | "completion")
            && (1..=99).contains(&repeat.interval)
            && weekdays.len() == repeat.weekdays.len()
            && weekdays.iter().all(|day| (1..=7).contains(day))
            && (weekdays.is_empty() || (repeat.unit == "week" && repeat.from == "schedule"))
            && repeat.month_day.is_none_or(|day| (1..=31).contains(&day) && matches!(repeat.unit.as_str(), "month" | "year"));
        if !valid { return Err("Invalid task repeat. Check the interval and weekdays.".into()); }
    }
    let unique: std::collections::HashSet<_> = t.tags.iter().collect();
    if t.tags.len() > 20
        || unique.len() != t.tags.len()
        || t.tags.iter().any(|tag| {
            tag.is_empty() || tag.chars().count() > 50 || tag.starts_with('#') || tag.chars().any(char::is_whitespace)
        })
    {
        return Err("A task can have up to 20 different tags of up to 50 characters, without spaces.".into());
    }
    let item_ids: std::collections::HashSet<_> = t.checklist.iter().map(|item| &item.id).collect();
    if t.checklist.len() > MAX_CHECKLIST_ITEMS
        || item_ids.len() != t.checklist.len()
        || t.checklist.iter().any(|item| {
            !valid_record_id(&item.id)
                || item.title.trim().is_empty()
                || item.title.chars().count() > MAX_CHECKLIST_TITLE
                || item.title.contains(['\n', '\r'])
        })
    {
        return Err("A task can have up to 100 subtasks, each one line of up to 500 characters.".into());
    }
    if t.project_id.as_deref().is_some_and(|id| !valid_record_id(id)) {
        return Err("Invalid project ID.".into());
    }
    if t.notebook_id.as_deref().is_some_and(|id| !valid_record_id(id)) {
        return Err("Invalid notebook ID.".into());
    }
    if t.project_id.is_some() && t.notebook_id.is_some() {
        return Err("Choose either a project or a notebook for this task.".into());
    }
    if !t.sort.is_finite() {
        return Err("Invalid task order.".into());
    }
    Ok(())
}
/// The stored record must still be at the revision the caller edited.
pub(super) fn check_revision(current: Option<i64>, expected: i64, kind: &str) -> Result<i64> {
    match current {
        None if expected == 0 => Ok(0),
        Some(revision) if revision == expected => Ok(revision),
        None => Err(format!("This {kind} no longer exists.")),
        Some(_) => Err(format!(
            "This {kind} changed since it was opened. Reload and try again."
        )),
    }
}
/// `completed_at` follows the status: set when it becomes done, cleared when it leaves done.
fn completion(
    status: &str,
    previous: Option<(&str, Option<i64>)>,
    at: i64,
) -> Option<i64> {
    if status != "done" {
        return None;
    }
    match previous {
        Some(("done", Some(completed))) => Some(completed),
        _ => Some(at),
    }
}

/// What a device uploads for a project. A notebook that stays on this device is left out.
pub(super) fn synced_project(conn: &Connection, id: &str) -> Result<Option<Value>> {
    let project = conn
        .query_row(&format!("SELECT {PROJECT_COLUMNS} FROM projects WHERE id=?"), [id], project_row)
        .optional()
        .map_err(db_err)?;
    let Some(mut project) = project else { return Ok(None) };
    if local_notebook(conn, project.notebook_id.as_deref())? {
        project.notebook_id = None;
    }
    serde_json::to_value(project).map(Some).map_err(db_err)
}
pub(super) fn synced_task(conn: &Connection, id: &str) -> Result<Option<Value>> {
    let task = conn.query_row(&format!("SELECT {TASK_COLUMNS} FROM tasks WHERE id=?"), [id], task_row)
        .optional()
        .map_err(db_err)?;
    let Some(mut task) = task else { return Ok(None) };
    if local_notebook(conn, task.notebook_id.as_deref())? {
        task.notebook_id = None;
    }
    serde_json::to_value(task).map(Some).map_err(db_err)
}
fn local_notebook(conn: &Connection, id: Option<&str>) -> Result<bool> {
    let Some(id) = id else { return Ok(false) };
    conn.query_row(
        "SELECT EXISTS(SELECT 1 FROM sync_local_notebooks WHERE id=?1) OR EXISTS(SELECT 1 FROM notebooks WHERE id=?1 AND root_id IS NOT NULL)",
        [id],
        |r| r.get(0),
    )
    .map_err(db_err)
}
/// Applies a downloaded project. A device-only notebook link survives, because uploads omit it.
pub(super) fn apply_synced_project(conn: &Connection, id: &str, data: Value) -> Result<()> {
    let p: Project = serde_json::from_value(data).map_err(db_err)?;
    validate_project(&SaveProject {
        id: p.id.clone(),
        name: p.name.clone(),
        description: p.description.clone(),
        status: p.status.clone(),
        start_date: p.start_date.clone(),
        end_date: p.end_date.clone(),
        notebook_id: p.notebook_id.clone(),
        color: p.color.clone(),
        sort: p.sort,
        deleted: p.deleted_at.is_some(),
        expected_revision: 0,
    })?;
    if p.id != id {
        return Err("Invalid synced project.".into());
    }
    let local: Option<Option<String>> = conn
        .query_row("SELECT notebook_id FROM projects WHERE id=?", [id], |r| r.get(0))
        .optional()
        .map_err(db_err)?;
    let local = local.flatten();
    let notebook_id = match p.notebook_id {
        None if local_notebook(conn, local.as_deref())? => local,
        incoming => incoming,
    };
    conn.execute(
        "INSERT INTO projects(id,name,description,status,start_date,end_date,completed_at,notebook_id,color,sort,deleted_at,created,updated,revision)
         VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,1)
         ON CONFLICT(id) DO UPDATE SET name=excluded.name,description=excluded.description,status=excluded.status,
         start_date=excluded.start_date,end_date=excluded.end_date,completed_at=excluded.completed_at,
         notebook_id=excluded.notebook_id,color=excluded.color,sort=excluded.sort,deleted_at=excluded.deleted_at,
         created=excluded.created,updated=excluded.updated,revision=projects.revision+1",
        params![p.id, p.name, p.description, p.status, p.start_date, p.end_date, p.completed_at, notebook_id, p.color, p.sort, p.deleted_at, p.created, p.updated],
    )
    .map_err(db_err)?;
    Ok(())
}
pub(super) fn apply_synced_task(conn: &Connection, id: &str, data: Value) -> Result<()> {
    let t: Task = serde_json::from_value(data).map_err(db_err)?;
    validate_task(&SaveTask {
        id: t.id.clone(),
        title: t.title.clone(),
        description: t.description.clone(),
        status: t.status.clone(),
        project_id: t.project_id.clone(),
        notebook_id: t.notebook_id.clone(),
        priority: t.priority,
        start_date: t.start_date.clone(),
        due_date: t.due_date.clone(),
        due_time: t.due_time.clone(),
        schedule: t.schedule.clone(),
        due_linked: t.due_linked,
        repeat: t.repeat.clone(),
        reminders: t.reminders.clone(),
        tags: t.tags.clone(),
        checklist: t.checklist.clone(),
        sort: t.sort,
        deleted: t.deleted_at.is_some(),
        expected_revision: 0,
    })?;
    if t.id != id {
        return Err("Invalid synced task.".into());
    }
    let mut notebook_id = t.notebook_id;
    if t.project_id.is_none() && notebook_id.is_none() {
        let local: Option<String> = conn
            .query_row("SELECT notebook_id FROM tasks WHERE id=?", [id], |r| r.get(0))
            .optional().map_err(db_err)?.flatten();
        if local_notebook(conn, local.as_deref())? {
            notebook_id = local;
        }
    }
    conn.execute(
        "INSERT INTO tasks(id,title,description,status,project_id,priority,start_date,due_date,completed_at,sort,deleted_at,created,updated,revision,due_time,schedule,due_linked,repeat,reminders,tags,checklist,notebook_id)
         VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,1,?,?,?,?,?,?,?,?)
         ON CONFLICT(id) DO UPDATE SET title=excluded.title,description=excluded.description,status=excluded.status,
         project_id=excluded.project_id,priority=excluded.priority,start_date=excluded.start_date,due_date=excluded.due_date,
         completed_at=excluded.completed_at,sort=excluded.sort,deleted_at=excluded.deleted_at,created=excluded.created,
         updated=excluded.updated,revision=tasks.revision+1,due_time=excluded.due_time,schedule=excluded.schedule,due_linked=excluded.due_linked,repeat=excluded.repeat,reminders=excluded.reminders,tags=excluded.tags,checklist=excluded.checklist,notebook_id=excluded.notebook_id",
        params![t.id, t.title, t.description, t.status, t.project_id, t.priority, t.start_date, t.due_date, t.completed_at, t.sort, t.deleted_at, t.created, t.updated, t.due_time, t.schedule.as_ref().map(serde_json::to_string).transpose().map_err(db_err)?, t.due_linked, t.repeat.as_ref().map(serde_json::to_string).transpose().map_err(db_err)?, t.reminders.as_ref().map(serde_json::to_string).transpose().map_err(db_err)?, serde_json::to_string(&t.tags).map_err(db_err)?, serde_json::to_string(&t.checklist).map_err(db_err)?, notebook_id],
    )
    .map_err(db_err)?;
    Ok(())
}

impl Store {
    pub fn project_data(&self) -> Result<ProjectData> {
        let mut stmt = self
            .conn
            .prepare(&format!(
                "SELECT {PROJECT_COLUMNS} FROM projects ORDER BY sort,rowid"
            ))
            .map_err(db_err)?;
        let projects = stmt
            .query_map([], project_row)
            .map_err(db_err)?
            .collect::<std::result::Result<_, _>>()
            .map_err(db_err)?;
        let mut stmt = self
            .conn
            .prepare(&format!("SELECT {TASK_COLUMNS} FROM tasks ORDER BY sort,rowid"))
            .map_err(db_err)?;
        let tasks = stmt
            .query_map([], task_row)
            .map_err(db_err)?
            .collect::<std::result::Result<_, _>>()
            .map_err(db_err)?;
        Ok(ProjectData { projects, tasks })
    }

    /// Applies every change in one transaction and returns the saved records. Any invalid or
    /// stale change rejects the whole batch.
    pub fn save_project_changes(&mut self, changes: &ProjectChanges) -> Result<ProjectData> {
        for project in &changes.projects {
            validate_project(project)?;
        }
        for task in &changes.tasks {
            validate_task(task)?;
        }
        let at = now();
        let tx = self.conn.transaction().map_err(db_err)?;
        let mut saved = ProjectData::default();
        for p in &changes.projects {
            let current: Option<(i64, i64, String, Option<i64>, Option<i64>)> = tx
                .query_row(
                    "SELECT revision,created,status,completed_at,deleted_at FROM projects WHERE id=?",
                    [&p.id],
                    |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?, r.get(3)?, r.get(4)?)),
                )
                .optional()
                .map_err(db_err)?;
            let revision = check_revision(
                current.as_ref().map(|c| c.0),
                p.expected_revision,
                "project",
            )?;
            let created = current.as_ref().map_or(at, |c| c.1);
            let completed_at = completion(
                &p.status,
                current.as_ref().map(|c| (c.2.as_str(), c.3)),
                at,
            );
            let deleted_at = p
                .deleted
                .then(|| current.as_ref().and_then(|c| c.4).unwrap_or(at));
            tx.execute(
                "INSERT INTO projects(id,name,description,status,start_date,end_date,completed_at,notebook_id,color,sort,deleted_at,created,updated,revision)
                 VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?)
                 ON CONFLICT(id) DO UPDATE SET name=excluded.name,description=excluded.description,status=excluded.status,
                 start_date=excluded.start_date,end_date=excluded.end_date,completed_at=excluded.completed_at,
                 notebook_id=excluded.notebook_id,color=excluded.color,sort=excluded.sort,deleted_at=excluded.deleted_at,
                 updated=excluded.updated,revision=excluded.revision",
                params![
                    p.id,
                    p.name.trim(),
                    p.description,
                    p.status,
                    p.start_date,
                    p.end_date,
                    completed_at,
                    p.notebook_id,
                    p.color.to_lowercase(),
                    p.sort,
                    deleted_at,
                    created,
                    at,
                    revision + 1
                ],
            )
            .map_err(db_err)?;
        }
        for t in &changes.tasks {
            if let Some(project) = &t.project_id {
                let exists: bool = tx
                    .query_row(
                        "SELECT EXISTS(SELECT 1 FROM projects WHERE id=?)",
                        [project],
                        |r| r.get(0),
                    )
                    .map_err(db_err)?;
                if !exists {
                    return Err("This task's project no longer exists.".into());
                }
            }
            let current: Option<(i64, i64, String, Option<i64>, Option<i64>)> = tx
                .query_row(
                    "SELECT revision,created,status,completed_at,deleted_at FROM tasks WHERE id=?",
                    [&t.id],
                    |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?, r.get(3)?, r.get(4)?)),
                )
                .optional()
                .map_err(db_err)?;
            let revision = check_revision(
                current.as_ref().map(|c| c.0),
                t.expected_revision,
                "task",
            )?;
            let created = current.as_ref().map_or(at, |c| c.1);
            let completed_at = completion(
                &t.status,
                current.as_ref().map(|c| (c.2.as_str(), c.3)),
                at,
            );
            let deleted_at = t
                .deleted
                .then(|| current.as_ref().and_then(|c| c.4).unwrap_or(at));
            tx.execute(
                "INSERT INTO tasks(id,title,description,status,project_id,priority,start_date,due_date,completed_at,sort,deleted_at,created,updated,revision,due_time,schedule,due_linked,repeat,reminders,tags,checklist,notebook_id)
                 VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)
                 ON CONFLICT(id) DO UPDATE SET title=excluded.title,description=excluded.description,status=excluded.status,
                 project_id=excluded.project_id,priority=excluded.priority,start_date=excluded.start_date,due_date=excluded.due_date,due_time=excluded.due_time,schedule=excluded.schedule,due_linked=excluded.due_linked,repeat=excluded.repeat,reminders=excluded.reminders,tags=excluded.tags,checklist=excluded.checklist,notebook_id=excluded.notebook_id,
                 completed_at=excluded.completed_at,sort=excluded.sort,deleted_at=excluded.deleted_at,
                 updated=excluded.updated,revision=excluded.revision",
                params![
                    t.id,
                    t.title.trim(),
                    t.description,
                    t.status,
                    t.project_id,
                    t.priority,
                    t.start_date,
                    t.due_date,
                    completed_at,
                    t.sort,
                    deleted_at,
                    created,
                    at,
                    revision + 1,
                    t.due_time,
                    t.schedule.as_ref().map(serde_json::to_string).transpose().map_err(db_err)?,
                    t.due_linked,
                    t.repeat.as_ref().map(serde_json::to_string).transpose().map_err(db_err)?,
                    t.reminders.as_ref().map(serde_json::to_string).transpose().map_err(db_err)?,
                    serde_json::to_string(&t.tags).map_err(db_err)?,
                    serde_json::to_string(&t.checklist).map_err(db_err)?,
                    t.notebook_id,
                ],
            )
            .map_err(db_err)?;
        }
        for p in &changes.projects {
            saved.projects.push(
                tx.query_row(
                    &format!("SELECT {PROJECT_COLUMNS} FROM projects WHERE id=?"),
                    [&p.id],
                    project_row,
                )
                .map_err(db_err)?,
            );
        }
        for t in &changes.tasks {
            saved.tasks.push(
                tx.query_row(
                    &format!("SELECT {TASK_COLUMNS} FROM tasks WHERE id=?"),
                    [&t.id],
                    task_row,
                )
                .map_err(db_err)?,
            );
        }
        tx.commit().map_err(db_err)?;
        Ok(saved)
    }
}

/// Whether linked Markdown mentions the task via a `stash://task/<id>` link.
pub(super) fn markdown_mentions(markdown: &str, task_id: &str) -> bool {
    let link = format!("stash://task/{task_id}");
    markdown.match_indices(&link).any(|(at, _)| {
        !markdown[at + link.len()..]
            .bytes()
            .next()
            .is_some_and(|b| b.is_ascii_alphanumeric() || b == b'_' || b == b'-')
    })
}
impl Store {
    /// Notes outside Trash that mention a task, newest first. Native notes use the
    /// `note_task_mentions` index (avoiding full-table `notes.body` scans), while linked
    /// Markdown notes scan `linked_notes.markdown` directly.
    pub fn task_mentions(&self, task_id: &str) -> Result<Vec<String>> {
        if !valid_record_id(task_id) {
            return Err("Invalid task ID.".into());
        }
        let mut matches: Vec<(i64, String)> = {
            let mut stmt = self
                .conn
                .prepare(
                    "SELECT m.note_id,n.updated FROM note_task_mentions m
                     JOIN notes n ON n.id=m.note_id
                     WHERE m.task_id=?1 AND n.trashed_at IS NULL
                       AND NOT EXISTS(SELECT 1 FROM linked_notes l WHERE l.note_id=m.note_id)",
                )
                .map_err(db_err)?;
            let rows = stmt
                .query_map([task_id], |r| Ok((r.get::<_, i64>(1)?, r.get::<_, String>(0)?)))
                .map_err(db_err)?;
            rows.collect::<std::result::Result<_, _>>().map_err(db_err)?
        };
        // IDs contain only [A-Za-z0-9_-], so they need no LIKE escaping beyond `_`.
        let pattern = format!("%{}%", task_id.replace('_', "\\_"));
        let mut stmt = self
            .conn
            .prepare(
                "SELECT l.note_id,n.updated,l.markdown FROM linked_notes l
                 JOIN notes n ON n.id=l.note_id
                 WHERE n.trashed_at IS NULL AND l.markdown LIKE ?1 ESCAPE '\\'",
            )
            .map_err(db_err)?;
        let rows = stmt
            .query_map([&pattern], |r| {
                Ok((
                    r.get::<_, String>(0)?,
                    r.get::<_, i64>(1)?,
                    r.get::<_, String>(2)?,
                ))
            })
            .map_err(db_err)?;
        for row in rows {
            let (id, updated, markdown) = row.map_err(db_err)?;
            if markdown_mentions(&markdown, task_id) {
                matches.push((updated, id));
            }
        }
        matches.sort_by(|a, b| b.0.cmp(&a.0));
        Ok(matches.into_iter().map(|(_, id)| id).collect())
    }
}
