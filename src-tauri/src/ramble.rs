//! Voice-to-tasks ("Ramble") parsing backed by DeepSeek Chat API.
//! The API key is stored in the macOS Keychain and never returned to the frontend.
use serde::{Deserialize, Serialize};
use std::{collections::HashSet, time::Duration};

const DEEPSEEK_API_URL: &str = "https://api.deepseek.com/chat/completions";
const DEEPSEEK_MODEL: &str = "deepseek-chat";
#[cfg(target_os = "macos")]
const KEYCHAIN_SERVICE: &str = "local.upnote2.prototype.ai";
#[cfg(target_os = "macos")]
const KEYCHAIN_ACCOUNT: &str = "deepseek-api-key";

#[derive(Clone, Debug, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct DeepSeekKeyStatus {
    pub configured: bool,
    pub hint: Option<String>,
}

#[derive(Clone, Debug, Deserialize, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct RambleProject {
    pub id: String,
    pub name: String,
}

#[derive(Clone, Debug, PartialEq, Eq, Deserialize, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct RambleTaskDraft {
    pub title: String,
    #[serde(default)]
    pub description: String,
    #[serde(default)]
    pub project_id: Option<String>,
    #[serde(default)]
    pub due_date: Option<String>,
    #[serde(default)]
    pub due_time: Option<String>,
    #[serde(default)]
    pub priority: u8,
    #[serde(default)]
    pub tags: Vec<String>,
}

#[derive(Debug, Deserialize)]
struct ChatResponse {
    choices: Vec<ChatChoice>,
}

#[derive(Debug, Deserialize)]
struct ChatChoice {
    message: ChatMessage,
}

#[derive(Debug, Deserialize)]
struct ChatMessage {
    content: Option<String>,
}

#[derive(Debug, Deserialize)]
struct ParsedPayload {
    #[serde(default)]
    tasks: Vec<RawTaskDraft>,
}

#[derive(Debug, Deserialize)]
#[serde(rename_all = "camelCase")]
struct RawTaskDraft {
    #[serde(default)]
    title: String,
    #[serde(default)]
    description: Option<String>,
    #[serde(default)]
    project_id: Option<String>,
    #[serde(default)]
    due_date: Option<String>,
    #[serde(default)]
    due_time: Option<String>,
    #[serde(default)]
    priority: Option<i64>,
    #[serde(default)]
    tags: Option<Vec<String>>,
}

fn mask_key(key: &str) -> String {
    let trimmed = key.trim();
    let chars: Vec<char> = trimmed.chars().collect();
    if chars.len() <= 8 {
        return "••••".into();
    }
    let prefix: String = chars.iter().take(3).collect();
    let suffix: String = chars[chars.len() - 4..].iter().collect();
    format!("{prefix}…{suffix}")
}

fn load_api_key() -> Result<Option<String>, String> {
    #[cfg(target_os = "macos")]
    {
        match security_framework::passwords::get_generic_password(
            KEYCHAIN_SERVICE,
            KEYCHAIN_ACCOUNT,
        ) {
            Ok(bytes) => {
                let value = String::from_utf8(bytes)
                    .map_err(|_| "Saved DeepSeek API key is invalid.".to_string())?;
                let trimmed = value.trim().to_string();
                if trimmed.is_empty() {
                    Ok(None)
                } else {
                    Ok(Some(trimmed))
                }
            }
            Err(err) if err.code() == -25300 => Ok(None), // errSecItemNotFound
            Err(_) => Err("Could not read the DeepSeek API key from Keychain.".into()),
        }
    }
    #[cfg(not(target_os = "macos"))]
    {
        Ok(None)
    }
}

fn save_api_key(key: &str) -> Result<(), String> {
    #[cfg(target_os = "macos")]
    {
        security_framework::passwords::set_generic_password(
            KEYCHAIN_SERVICE,
            KEYCHAIN_ACCOUNT,
            key.as_bytes(),
        )
        .map_err(|_| "Could not save the DeepSeek API key in Keychain.".into())
    }
    #[cfg(not(target_os = "macos"))]
    {
        let _ = key;
        Err("Secure key storage is only available on macOS.".into())
    }
}

fn delete_api_key() -> Result<(), String> {
    #[cfg(target_os = "macos")]
    {
        match security_framework::passwords::delete_generic_password(
            KEYCHAIN_SERVICE,
            KEYCHAIN_ACCOUNT,
        ) {
            Ok(()) => Ok(()),
            Err(err) if err.code() == -25300 => Ok(()), // errSecItemNotFound
            Err(_) => Err("Could not remove the DeepSeek API key from Keychain.".into()),
        }
    }
    #[cfg(not(target_os = "macos"))]
    {
        Ok(())
    }
}

#[tauri::command]
pub fn deepseek_key_status() -> Result<DeepSeekKeyStatus, String> {
    match load_api_key()? {
        Some(key) => Ok(DeepSeekKeyStatus {
            configured: true,
            hint: Some(mask_key(&key)),
        }),
        None => Ok(DeepSeekKeyStatus {
            configured: false,
            hint: None,
        }),
    }
}

#[tauri::command]
pub fn save_deepseek_key(api_key: String) -> Result<DeepSeekKeyStatus, String> {
    let trimmed = api_key.trim();
    if trimmed.is_empty() {
        return Err("Enter your DeepSeek API key.".into());
    }
    save_api_key(trimmed)?;
    Ok(DeepSeekKeyStatus {
        configured: true,
        hint: Some(mask_key(trimmed)),
    })
}

#[tauri::command]
pub fn delete_deepseek_key() -> Result<(), String> {
    delete_api_key()
}

fn is_valid_date(value: &str) -> bool {
    let bytes = value.as_bytes();
    if bytes.len() != 10 || bytes[4] != b'-' || bytes[7] != b'-' {
        return false;
    }
    let year: u32 = match value[0..4].parse() {
        Ok(v) if (1970..=9999).contains(&v) => v,
        _ => return false,
    };
    let month: u32 = match value[5..7].parse() {
        Ok(v) if (1..=12).contains(&v) => v,
        _ => return false,
    };
    let day: u32 = match value[8..10].parse() {
        Ok(v) => v,
        _ => return false,
    };
    let max_day = match month {
        1 | 3 | 5 | 7 | 8 | 10 | 12 => 31,
        4 | 6 | 9 | 11 => 30,
        2 => {
            if (year % 4 == 0 && year % 100 != 0) || year % 400 == 0 {
                29
            } else {
                28
            }
        }
        _ => return false,
    };
    (1..=max_day).contains(&day)
}

fn is_valid_time(value: &str) -> bool {
    let bytes = value.as_bytes();
    if bytes.len() != 5 || bytes[2] != b':' {
        return false;
    }
    let hour: u32 = match value[0..2].parse() {
        Ok(v) if v <= 23 => v,
        _ => return false,
    };
    let minute: u32 = match value[3..5].parse() {
        Ok(v) if v <= 59 => v,
        _ => return false,
    };
    hour <= 23 && minute <= 59
}

fn normalize_tag(raw: &str) -> Option<String> {
    let cleaned = raw
        .trim()
        .trim_start_matches('#')
        .to_lowercase()
        .replace(|c: char| c.is_whitespace(), "-");
    let collapsed: String = cleaned
        .chars()
        .filter(|c| c.is_alphanumeric() || *c == '-' || *c == '_')
        .collect();
    if collapsed.is_empty() {
        None
    } else {
        Some(collapsed)
    }
}

fn strip_code_fences(raw: &str) -> &str {
    let trimmed = raw.trim();
    if let Some(rest) = trimmed.strip_prefix("```") {
        let rest = rest
            .strip_prefix("json")
            .or_else(|| rest.strip_prefix("JSON"))
            .unwrap_or(rest);
        let rest = rest.trim_start_matches(['\r', '\n']);
        if let Some(body) = rest.strip_suffix("```") {
            return body.trim();
        }
    }
    trimmed
}

fn parse_and_sanitize(content: &str, projects: &[RambleProject]) -> Result<Vec<RambleTaskDraft>, String> {
    let json_text = strip_code_fences(content);
    let payload: ParsedPayload = serde_json::from_str(json_text)
        .map_err(|_| "DeepSeek returned an unexpected response format. Try again.".to_string())?;
    let valid_projects: HashSet<&str> = projects.iter().map(|p| p.id.as_str()).collect();
    let mut out = Vec::new();
    for raw in payload.tasks {
        let title = raw.title.trim().to_string();
        if title.is_empty() {
            continue;
        }
        let description = raw.description.unwrap_or_default().trim().to_string();
        let project_id = raw
            .project_id
            .map(|id| id.trim().to_string())
            .filter(|id| !id.is_empty() && valid_projects.contains(id.as_str()));
        let due_date = raw
            .due_date
            .map(|d| d.trim().to_string())
            .filter(|d| is_valid_date(d));
        let due_time = if due_date.is_some() {
            raw.due_time
                .map(|t| t.trim().to_string())
                .filter(|t| is_valid_time(t))
        } else {
            None
        };
        let priority = raw.priority.unwrap_or(0).clamp(0, 3) as u8;
        let mut seen_tags = HashSet::new();
        let tags = raw
            .tags
            .unwrap_or_default()
            .into_iter()
            .filter_map(|t| normalize_tag(&t))
            .filter(|t| seen_tags.insert(t.clone()))
            .collect();
        out.push(RambleTaskDraft {
            title,
            description,
            project_id,
            due_date,
            due_time,
            priority,
            tags,
        });
    }
    Ok(out)
}

fn build_system_prompt(today: &str, weekday: &str, timezone: &str, projects: &[RambleProject]) -> String {
    let projects_json = serde_json::to_string(projects).unwrap_or_else(|_| "[]".into());
    format!(
        "You convert spoken voice rambles into clean, structured tasks.\n\
         Current local date: {today} ({weekday}), timezone: {timezone}.\n\
         Available projects (JSON array of {{id, name}}): {projects_json}\n\n\
         Rules:\n\
         1. Split a brain dump into one or more distinct, actionable tasks.\n\
         2. Handle mid-sentence self-corrections (e.g. \"tomorrow, actually make that Friday\" -> use Friday; \"never mind that last one\" -> omit it).\n\
         3. Strip conversational filler (\"um\", \"remind me to\", \"oh and also\", \"add it to the Work project\") from task titles.\n\
         4. Keep each title concise and in the same language the user spoke.\n\
         5. Resolve relative dates (\"today\", \"tomorrow\", \"next Monday\", \"in 3 days\") to YYYY-MM-DD using {today} ({weekday}).\n\
         6. If a time is mentioned (e.g. \"at 5pm\", \"17:00\"), set dueTime as 24-hour HH:mm (and set dueDate to {today} if no date was spoken).\n\
         7. Only set projectId to an exact `id` from the available projects list when the user clearly refers to that project; otherwise set projectId to null (Inbox).\n\
         8. Set priority: 0 = none (default), 1 = low, 2 = medium, 3 = high/urgent.\n\
         9. Extract explicit tags/labels if mentioned as lowercase single tokens without `#`; otherwise [].\n\n\
         Return ONLY a valid JSON object matching this exact schema:\n\
         {{\n\
           \"tasks\": [\n\
             {{\n\
               \"title\": \"string\",\n\
               \"description\": \"string\",\n\
               \"projectId\": \"string or null\",\n\
               \"dueDate\": \"YYYY-MM-DD or null\",\n\
               \"dueTime\": \"HH:mm or null\",\n\
               \"priority\": 0,\n\
               \"tags\": [\"string\"]\n\
             }}\n\
           ]\n\
         }}"
    )
}

#[tauri::command]
pub async fn ramble_parse_tasks(
    transcript: String,
    today: String,
    weekday: String,
    timezone: String,
    projects: Vec<RambleProject>,
) -> Result<Vec<RambleTaskDraft>, String> {
    let text = transcript.trim();
    if text.is_empty() {
        return Ok(Vec::new());
    }
    let api_key = load_api_key()?.ok_or_else(|| {
        "Add your DeepSeek API key in Settings › Editor › Dictation to parse voice tasks."
            .to_string()
    })?;

    let client = reqwest::Client::builder()
        .timeout(Duration::from_secs(30))
        .build()
        .map_err(|e| format!("Could not initialize HTTP client: {e}"))?;

    let system_prompt = build_system_prompt(&today, &weekday, &timezone, &projects);
    let body = serde_json::json!({
        "model": DEEPSEEK_MODEL,
        "temperature": 0.1,
        "response_format": { "type": "json_object" },
        "messages": [
            { "role": "system", "content": system_prompt },
            { "role": "user", "content": text }
        ]
    });

    let response = client
        .post(DEEPSEEK_API_URL)
        .bearer_auth(api_key)
        .json(&body)
        .send()
        .await
        .map_err(|e| {
            if e.is_timeout() {
                "DeepSeek took too long to respond. Try again.".to_string()
            } else {
                "Could not reach DeepSeek. Check your internet connection.".to_string()
            }
        })?;

    let status = response.status();
    if !status.is_success() {
        return Err(match status.as_u16() {
            401 => "DeepSeek API key was rejected. Check it in Settings › Editor › Dictation.".into(),
            402 => "DeepSeek account balance is insufficient.".into(),
            429 => "DeepSeek rate limit reached. Wait a moment and try again.".into(),
            code => format!("DeepSeek request failed (HTTP {code})."),
        });
    }

    let parsed: ChatResponse = response
        .json()
        .await
        .map_err(|_| "Could not read DeepSeek response.".to_string())?;
    let content = parsed
        .choices
        .into_iter()
        .next()
        .and_then(|c| c.message.content)
        .unwrap_or_default();

    parse_and_sanitize(&content, &projects)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn masks_api_keys_safely() {
        assert_eq!(mask_key("sk-1234567890abcdef"), "sk-…cdef");
        assert_eq!(mask_key("short"), "••••");
    }

    #[test]
    fn validates_dates_and_times() {
        assert!(is_valid_date("2026-12-10"));
        assert!(is_valid_date("2024-02-29"));
        assert!(!is_valid_date("2026-02-29"));
        assert!(!is_valid_date("2026-13-01"));
        assert!(!is_valid_date("12-10-2026"));

        assert!(is_valid_time("00:00"));
        assert!(is_valid_time("17:30"));
        assert!(!is_valid_time("24:00"));
        assert!(!is_valid_time("5:00"));
    }

    #[test]
    fn sanitizes_multiple_tasks_and_drops_invalid_fields() {
        let projects = vec![RambleProject {
            id: "proj-work".into(),
            name: "Work".into(),
        }];
        let raw = r##"```json
        {
          "tasks": [
            {
              "title": "  Send proposal  ",
              "description": "Attach Q4 deck",
              "projectId": "proj-work",
              "dueDate": "2026-12-10",
              "dueTime": "17:00",
              "priority": 3,
              "tags": ["#Client", "follow up", "client"]
            },
            {
              "title": "Buy milk",
              "projectId": "unknown-id",
              "dueDate": "bad-date",
              "dueTime": "09:00",
              "priority": 99
            },
            {
              "title": "   "
            }
          ]
        }
        ```"##;
        let tasks = parse_and_sanitize(raw, &projects).unwrap();
        assert_eq!(tasks.len(), 2);
        assert_eq!(
            tasks[0],
            RambleTaskDraft {
                title: "Send proposal".into(),
                description: "Attach Q4 deck".into(),
                project_id: Some("proj-work".into()),
                due_date: Some("2026-12-10".into()),
                due_time: Some("17:00".into()),
                priority: 3,
                tags: vec!["client".into(), "follow-up".into()],
            }
        );
        assert_eq!(
            tasks[1],
            RambleTaskDraft {
                title: "Buy milk".into(),
                description: "".into(),
                project_id: None,
                due_date: None,
                due_time: None,
                priority: 3,
                tags: vec![],
            }
        );
    }
}
