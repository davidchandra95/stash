//! Read Markdown into the native editor's schema. Retain exact top-level source slices
//! alongside the editor tree, never inside a synced document. Unknown syntax is editable
//! as a literal source block instead of being discarded by the renderer.
use pulldown_cmark::{CodeBlockKind, Event, Options, Parser, Tag};
use serde_json::{json, Value};

fn literal(text: &str) -> Value {
    let body = text.trim_end_matches(['\r', '\n']);
    let content = if body.is_empty() {
        vec![]
    } else {
        vec![json!({"type":"text","text":body})]
    };
    json!({"type":"codeBlock","attrs":{"language":"markdown-source"},"content":content})
}

fn paragraph(content: Vec<Value>) -> Value {
    json!({"type":"paragraph","content":content})
}

fn text(value: &str, marks: &[Value]) -> Value {
    json!({"type":"text","text":value,"marks":marks})
}

fn inline(node: &Value) -> bool {
    matches!(
        node["type"].as_str(),
        Some("text" | "image" | "hardBreak" | "taskReference" | "noteReference")
    )
}

fn group_inline(nodes: Vec<Value>) -> Vec<Value> {
    let mut result = vec![];
    let mut run = vec![];
    for node in nodes {
        if inline(&node) {
            run.push(node);
        } else {
            if !run.is_empty() {
                result.push(paragraph(std::mem::take(&mut run)));
            }
            result.push(node);
        }
    }
    if !run.is_empty() {
        result.push(paragraph(run));
    }
    result
}

struct Events<'a, 'b> {
    iter: std::slice::Iter<'a, Event<'b>>,
}

impl Events<'_, '_> {
    fn children(&mut self, marks: &[Value], depth: usize) -> Option<Vec<Value>> {
        if depth > 64 {
            return None;
        }
        let mut nodes = Vec::new();
        while let Some(event) = self.iter.next() {
            let node = match event {
                Event::End(_) => break,
                Event::Rule => json!({"type":"horizontalRule"}),
                Event::SoftBreak => text(" ", marks),
                Event::HardBreak => json!({"type":"hardBreak"}),
                Event::Text(s) if s.is_empty() => continue,
                Event::Text(s) => text(s, marks),
                Event::Code(s) => text(s, &[json!({"type":"code"})]),
                Event::TaskListMarker(checked) => json!({"type":"marker","checked":checked}),
                Event::Start(tag) => {
                    let mark = match tag {
                        Tag::Emphasis => Some(json!({"type":"italic"})),
                        Tag::Strong => Some(json!({"type":"bold"})),
                        Tag::Strikethrough => Some(json!({"type":"strike"})),
                        Tag::Link {
                            dest_url, title, ..
                        } => Some(
                            json!({"type":"link","attrs":{"href":dest_url.as_ref(),"title":title.as_ref()}}),
                        ),
                        _ => None,
                    };
                    if let Some(mark) = mark {
                        let mut inner = marks.to_vec();
                        inner.push(mark);
                        nodes.extend(self.children(&inner, depth + 1)?);
                        continue;
                    }
                    let mut content = self.children(marks, depth + 1)?;
                    match tag {
                        Tag::Paragraph => paragraph(content),
                        Tag::Heading { level, .. } => {
                            json!({"type":"heading","attrs":{"level":*level as u8},"content":content})
                        }
                        Tag::BlockQuote(_) => json!({"type":"blockquote","content":content}),
                        Tag::CodeBlock(kind) => {
                            let lang = match kind {
                                CodeBlockKind::Indented => "plaintext",
                                CodeBlockKind::Fenced(s) => {
                                    s.split_whitespace().next().unwrap_or("plaintext")
                                }
                            };
                            let body = content
                                .iter()
                                .filter_map(|n| n["text"].as_str())
                                .collect::<String>();
                            let body = body.strip_suffix('\n').unwrap_or(&body);
                            let lines = if body.is_empty() {
                                vec![]
                            } else {
                                vec![text(body, &[])]
                            };
                            json!({"type":"codeBlock","attrs":{"language":lang},"content":lines})
                        }
                        Tag::List(start) => {
                            for item in &mut content {
                                if item["attrs"]["kind"] == "bullet" && start.is_some() {
                                    item["attrs"]["kind"] = json!("number");
                                }
                            }
                            json!({"type":"mixedList","attrs":{"start":start.unwrap_or(1)},"content":content})
                        }
                        Tag::Item => {
                            let mut attrs = json!({"kind":"bullet"});
                            if content.first().is_some_and(|node| node["type"] == "marker") {
                                attrs =
                                    json!({"kind":"task","checked":content.remove(0)["checked"]});
                            }
                            let mut blocks = group_inline(content);
                            if blocks.first().is_none_or(|n| n["type"] != "paragraph") {
                                blocks.insert(0, paragraph(vec![]));
                            }
                            let children = blocks[0]["content"].as_array_mut()?;
                            if children.first().is_some_and(|n| n["type"] == "marker") {
                                attrs =
                                    json!({"kind":"task","checked":children.remove(0)["checked"]});
                            }
                            if children
                                .iter()
                                .take(4)
                                .filter_map(|n| n["text"].as_str())
                                .collect::<String>()
                                .starts_with("[/] ")
                            {
                                let mut remaining = 4;
                                while remaining > 0 {
                                    let s = children[0]["text"].as_str()?;
                                    if s.len() <= remaining {
                                        remaining -= s.len();
                                        children.remove(0);
                                    } else {
                                        children[0]["text"] = json!(s.get(remaining..)?);
                                        remaining = 0;
                                    }
                                }
                                attrs = json!({"kind":"task","doing":true});
                            }
                            json!({"type":"mixedListItem","attrs":attrs,"content":blocks})
                        }
                        Tag::Image {
                            dest_url, title, ..
                        } => {
                            let alt = content
                                .iter()
                                .filter_map(|n| n["text"].as_str())
                                .collect::<String>();
                            json!({"type":"image","attrs":{"src":dest_url.as_ref(),"alt":alt,"title":title.as_ref()}})
                        }
                        Tag::Table(_) => json!({"type":"table","content":content}),
                        Tag::TableHead | Tag::TableRow => {
                            if matches!(tag, Tag::TableHead) {
                                for cell in &mut content {
                                    cell["type"] = json!("tableHeader");
                                }
                            }
                            json!({"type":"tableRow","content":content})
                        }
                        Tag::TableCell => {
                            json!({"type":"tableCell","content":[paragraph(content)]})
                        }
                        _ => return None,
                    }
                }
                _ => return None,
            };
            nodes.push(node);
        }
        Some(nodes)
    }
}

/// An empty document still needs a paragraph for the caret. Keep the BOM outside
/// the block text so changing the first paragraph cannot remove it.
pub fn parse(source: &str) -> Value {
    let input = source.strip_prefix('\u{feff}').unwrap_or(source);
    let options = Options::ENABLE_TASKLISTS
        | Options::ENABLE_TABLES
        | Options::ENABLE_STRIKETHROUGH
        | Options::ENABLE_YAML_STYLE_METADATA_BLOCKS;
    let mut events = vec![];
    let mut depth = 0;
    let mut start = 0;
    let mut blocks = Vec::new();
    let mut previous = 0;
    for (event, span) in Parser::new_ext(input, options).into_offset_iter() {
        if depth == 0 {
            start = span.start;
        }
        match event {
            Event::Start(_) => depth += 1,
            Event::End(_) => depth -= 1,
            _ => {}
        }
        events.push(event);
        if depth != 0 {
            continue;
        }
        if start > previous && !input[previous..start].trim().is_empty() {
            blocks.push((previous, literal(&input[previous..start])));
        }
        let raw = &input[start..span.end];
        let node = Events {
            iter: events.iter(),
        }
        .children(&[], 0)
        .and_then(|mut nodes| if nodes.len() == 1 { nodes.pop() } else { None })
        .unwrap_or_else(|| literal(raw));
        blocks.push((start, node));
        previous = span.end;
        events.clear();
    }
    if !input[previous..].trim().is_empty() {
        blocks.push((previous, literal(&input[previous..])));
    }
    if blocks.is_empty() {
        blocks.push((input.len(), paragraph(vec![])));
    }
    let mut content = vec![];
    let mut originals = vec![];
    let prefix = &source[..source.len() - input.len() + blocks[0].0];
    let mut end = input.len();
    for (start, node) in blocks.into_iter().rev() {
        content.push(node);
        originals.push(&input[start..end]);
        end = start;
    }
    content.reverse();
    originals.reverse();
    json!({"content":{"type":"doc","content":content},"originals":originals,"prefix":prefix})
}

/// Resolve local links against the file, never against the process directory.
/// Keep the original href so writing a changed paragraph can restore it.
impl super::Store {
    pub fn markdown_links(
        &self,
        source: &super::linked::FileSource,
        doc: &mut Value,
        converting: bool,
    ) -> super::Result<Value> {
        use reqwest::Url;
        use rusqlite::OptionalExtension;
        let base =
            Url::from_file_path(self.root_path(&source.root_id)?.join(&source.relative_path))
                .map_err(|_| "Invalid Markdown path")?;
        let roots = self.roots()?;
        let mut lookup = self.conn.prepare_cached("SELECT note_id FROM linked_notes WHERE root_id=? AND relative_path=? AND trash_path IS NULL").map_err(super::db_err)?;
        let mut hrefs = json!({});
        let mut stack = vec![doc];
        while let Some(node) = stack.pop() {
            if let Some(marks) = node.get_mut("marks").and_then(Value::as_array_mut) {
                for mark in marks {
                    let Some(href) = mark["attrs"]["href"].as_str() else {
                        continue;
                    };
                    let Ok(url) = base.join(href) else { continue };
                    let Ok(path) = url.to_file_path() else {
                        continue;
                    };
                    let mut resolved = None;
                    for root in &roots {
                        let Ok(rel) = path.strip_prefix(&root.path) else {
                            continue;
                        };
                        if let Some(id) = lookup
                            .query_row((&root.id, rel.to_str().unwrap_or_default()), |r| {
                                r.get::<_, String>(0)
                            })
                            .optional()
                            .map_err(super::db_err)?
                        {
                            let anchor = url
                                .fragment()
                                .map(|part| format!("#{part}"))
                                .unwrap_or_default();
                            resolved = Some(format!("upnote2://note/{id}{anchor}"));
                            break;
                        }
                    }
                    if let Some(target) = resolved.or_else(|| converting.then(|| url.to_string())) {
                        hrefs[&target] = json!(href);
                        mark["attrs"]["href"] = json!(target);
                    }
                }
            }
            if let Some(children) = node.get_mut("content").and_then(Value::as_array_mut) {
                stack.extend(children);
            }
        }
        Ok(hrefs)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn source_boundaries_are_lossless() {
        for source in [
            "",
            "\u{feff}---\r\na: b\r\n---\r\n\r\n# Title\r\n\r\nbody   \r\n",
            "  \n\n[ref]: /a\n\n# H\n\n* [x] **Done**\n",
            "html\n\n<div>test</div>",
            "one\n\n\ntwo",
        ] {
            let result = parse(source);
            let mut rebuilt = result["prefix"].as_str().unwrap().to_owned();
            for block in result["originals"].as_array().unwrap() {
                rebuilt.push_str(block.as_str().unwrap());
            }
            assert_eq!(rebuilt, source);
        }
        let doc = parse("# Hello\n\n- [x] done\n- [/] doing\n\n|a|b|\n|-|-|\n|1|2|\n");
        let nodes = &doc["content"]["content"];
        assert_eq!(nodes[0]["type"], "heading");
        assert_eq!(nodes[1]["content"][0]["attrs"]["checked"], true);
        assert_eq!(nodes[1]["content"][1]["attrs"]["doing"], true);
        assert_eq!(nodes[2]["type"], "table");
    }
}
