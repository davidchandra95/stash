use super::*;
use stash_core::{conversion::Document, linked, linked_markdown::parse};

#[derive(Deserialize)]
pub struct Folder {
    #[serde(default)]
    id: String,
    #[serde(default)]
    path: String,
    #[serde(default)]
    name: String,
    parent: Option<String>,
}

pub fn command(service: &Service, action: &str, request: Folder) -> Result<Value> {
    let Folder {
        id,
        path,
        name,
        parent,
    } = request;
    match action {
        "scan_folder" => return Ok(json!(linked::scan(&path)?)),
        "link_folder" => service.access(|s| s.link_folder(&path, &name, parent))?,
        "reselect_folder" => service.access(|s| s.reselect_root(&id, &path))?,
        "create_child" => service.access(|s| s.create_child(&id, &name))?,
        "refresh_folder" => service.refresh_folder(&id)?,
        "resolve_file" => {
            service.resolve_file_conflict(&id)?;
            service.clear_file_conflict(&id)?;
            return Ok(json!(true));
        }
        "convert_folder" => {
            let prep = service.access(|s| s.prepare_conversion(&id))?;
            let mut docs = vec![];
            for note in prep.notes {
                let mut source = note.source.ok_or("Missing file")?;
                let text = source.markdown.take().ok_or("Missing Markdown")?;
                let mut content = parse(&text)["content"].take();
                service.access(|s| s.markdown_links(&source, &mut content, true))?;
                images(&mut content, &mut |href| {
                    service.access(|s| s.conversion_image(&prep.token, &note.id, href))
                })?;
                docs.push(Document {
                    id: note.id,
                    content,
                    text,
                });
            }
            service.access(|s| s.commit_conversion(&prep.token, docs))?
        }
        _ => return Err("Unknown folder action".into()),
    };
    Ok(json!(true))
}

fn images(node: &mut Value, load: &mut impl FnMut(&str) -> Result<String>) -> Result<()> {
    if node["type"] == "image" {
        if let Some(src) = node["attrs"]["src"].as_str() {
            if !["https:", "http:", "data:image/"]
                .iter()
                .any(|prefix| src.starts_with(prefix))
            {
                node["attrs"]["src"] = json!(load(src)?);
            }
        }
    }
    if let Some(children) = node.get_mut("content").and_then(Value::as_array_mut) {
        for child in children {
            images(child, load)?;
        }
    }
    Ok(())
}

pub fn note(service: &Service, id: &str) -> Result<Value> {
    let note = service.access(|s| s.load_note(id))?;
    let mut result = json!(note);
    if let Some(mut source) = note.source {
        let markdown = source.markdown.take().ok_or("Missing Markdown")?;
        let mut parsed = parse(&markdown);
        result["hrefs"] =
            service.access(|s| s.markdown_links(&source, &mut parsed["content"], false))?;
        let mut assets = json!({});
        images(&mut parsed["content"], &mut |href| {
            if let Ok(data) = service.read_note_asset(id, href) {
                assets[&data] = json!(href);
                Ok(data)
            } else {
                Ok(href.to_owned())
            }
        })?;
        result["assets"] = assets;
        result["content"] = parsed["content"].take();
        result["originals"] = parsed["originals"].take();
        result["prefix"] = parsed["prefix"].take();
    }
    Ok(result)
}
