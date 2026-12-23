import AppKit
import StashDocument
import StashEditor
import StashModel
import SwiftUI

/// Shared by the Insert menu, slash search, the block menu and text selection.
@MainActor
struct WritingMenu {
  typealias Edit = (StashDocument.Transaction) throws -> Bool
  let note: OpenNote
  var query: WritingQuery? = nil

  func command(_ title: String, _ icon: String, selected: Bool = false, _ edit: @escaping Edit) -> MenuChoice {
    MenuChoice(title, icon, selected: selected) { [weak note, query] in note?.runWriting(query, edit) }
  }

  var headings: [MenuChoice] {
    let edit = note.view.editor.state.transaction
    return (1...6).map { level in
      command("Heading \(level)", level == 3 ? "heading-3" : "heading-2",
        selected: edit.isActive("heading", ["level": .int(level)])) { try $0.setBlock("heading", ["level": .int(level)]) }
    } + [command("Normal text", "pilcrow", selected: edit.isActive("paragraph")) { try $0.setBlock("paragraph") }]
  }
  var formats: [MenuChoice] {
    let edit = note.view.editor.state.transaction
    return [("Bold", "bold", "bold"), ("Italic", "italic", "italic"), ("Underline", "underline", "underline"),
      ("Strikethrough", "strikethrough", "strike"), ("Inline code", "code", "code"),
      ("Subscript", "type", "subscript"), ("Superscript", "type", "superscript")].map { title, icon, name in
      command(title, icon, selected: edit.isMarkActive(name)) { try $0.toggleMark(name) }
    }
  }
  func colors(highlight: Bool) -> [MenuChoice] {
    // Same saved values as src/editor/slashOptions.ts, including highlight opacity.
    let names = [highlight ? "None" : "Default", "Red", "Orange", "Yellow", "Green", "Blue", "Purple"]
    let values = highlight ? ["", "dc726033", "e8a84140", "e3d84a45", "64ae7040", "5b9cd440", "a885cc40"]
      : ["", "a83432", "ad5b13", "7b6513", "387342", "216f9c", "7655ae"]
    return zip(names, values).map { title, hex in
      var item = command(title, highlight ? "highlighter" : "baseline") {
        try $0.setColor(hex.isEmpty ? nil : "#" + hex, highlight: highlight)
      }
      if let rgb = UInt32(hex.prefix(6), radix: 16) { item.tint = Color(hex: rgb) }
      return item
    }
  }
  var colorMenus: [MenuChoice] {
    [.group("Text color", "baseline") { colors(highlight: false) }, .group("Highlight", "highlighter") { colors(highlight: true) }]
  }
  var lists: [MenuChoice] {
    [command("Checklist", "list-checks") { try $0.toggleListKind(.task) },
     command("Bullet list", "list") { try $0.toggleListKind(.bullet) },
     command("Numbered list", "list-ordered") { try $0.toggleListKind(.number) },
     command("Indent", "arrow-right") { try $0.sinkListItem() },
     command("Outdent", "arrow-left") { try $0.liftListItem() },
     command("Inline checkbox", "square") { try $0.insertCheckbox() }]
  }
  var alignment: [MenuChoice] {
    ["left", "center", "right", "justify"].map { value in
      command(value.capitalized, value == "center" ? "text-align-center" : "text-align-start") { try $0.alignText(value) }
    }
  }
  var tables: [MenuChoice] {
    if note.isInTable {
      return TableCommand.allCases.filter { $0.isEnabled(note.view.editor.state) }.map { action in command(action.title, "table", action.run) }
    }
    return (2...10).map { n in
      command("\(n)×\(n)", "table") { try $0.insertTable(rows: n, columns: n, headerRow: false) }
    }
  }
  var blocks: [MenuChoice] {
    [command("Quote", "quote") { try $0.toggleQuote() },
     command("Code block", "code") { try $0.setBlock($0.isActive("codeBlock") ? "paragraph" : "codeBlock") },
     command("Collapsible section", "chevrons-down-up") { try $0.insertSection() },
     command("Divider", "minus") { try $0.insertDivider() }]
  }
  static func dateText(_ date: Date, _ format: String) -> String {
    let formatter = DateFormatter()
    formatter.dateFormat = format
    return formatter.string(from: date)
  }
  func dates(_ formats: [String]) -> [MenuChoice] {
    formats.map { format in
      command(Self.dateText(Date(), format), format.hasPrefix("H") || format.hasPrefix("h") ? "clock" : "calendar-days") {
        try $0.insertText(Self.dateText(Date(), format))
        return true
      }
    }
  }
  var choices: [MenuChoice] {
    var items: [MenuChoice] = [
      .group("Heading", "heading-2") { headings },
      .group("Format", "bold") { formats },
    ]
    items += colorMenus
    items += [
      .group("List", "list") { lists },
      .group("Text align", "text-align-start") { alignment },
      .group("Table", "table") { tables },
      MenuChoice("Date", "calendar-days") { [weak note, query] in note?.showWritingPanel(.date, query) },
      MenuChoice("Task", "circle-check") { [weak note, query] in note?.showWritingPanel(.task, query) },
      .group("Today", "calendar-days") {
        dates(["EEEE, MMMM d, yyyy 'at' h:mm a", "EEEE, MMMM d, yyyy", "MMM d, yyyy, h:mm a", "MMM d, yyyy", "h:mm a",
          "dd/MM/yyyy", "dd-MM-yyyy", "yyyy-MM-dd", "yyyy/MM/dd"])
      },
      .group("Time", "clock") { dates(["h:mm a", "HH:mm"]) },
    ]
    items += blocks
    items += [
      .group("Section actions", "chevrons-down-up") {
        [command("Wrap in section", "chevrons-down-up") { try $0.insertSection(wrapping: true) },
         command("Unwrap section", "chevrons-down-up") { try $0.changeSection(.unwrap) },
         command("Toggle section", "chevrons-down-up") { try $0.changeSection(.toggle) },
         command("Expand all", "chevrons-down-up") { try $0.changeSection(.expandAll) },
         command("Collapse all", "chevrons-down-up") { try $0.changeSection(.collapseAll) }]
      },
      MenuChoice("Link", "link") { [weak note, query] in note?.showWritingPanel(.link, query) },
      command("Link to a Note…", "notebook") { try $0.insertText("[["); return true },
      MenuChoice("Image…", "image") { [weak note, query] in note?.chooseImages(replacing: query) },
    ]
    return items
  }

  func matching(_ text: String) -> [MenuChoice] {
    let words = text.lowercased().split(whereSeparator: \.isWhitespace)
    guard !words.isEmpty else { return choices }
    var matches: [MenuChoice] = []
    for item in choices {
      if item.title == "Today", !words.contains(where: { "today".hasPrefix($0) }) { continue }
      for var leaf in item.children?() ?? [item] {
        let synonyms = item.title == "Task" ? "new task create todo" : ""
        let path = item.title + " " + leaf.title
        let haystack = (path + " " + synonyms + " " + path.replacingOccurrences(of: "×", with: "x")
          + " " + leaf.title.replacingOccurrences(of: "Heading ", with: "h")).lowercased()
        if words.allSatisfy({ haystack.contains($0) }) {
          if item.children != nil, !leaf.title.hasPrefix(item.title) {
            leaf = MenuChoice(item.title + " › " + leaf.title, leaf.icon, tint: leaf.tint, selected: leaf.selected, action: leaf.action)
          }
          matches.append(leaf)
        }
      }
    }
    return matches
  }
}

extension OpenNote {
  @discardableResult
  func runWriting(_ query: WritingQuery? = nil, _ command: WritingMenu.Edit) -> Bool {
    let editor = view.editor
    guard query == nil || editor.state.writingQuery == query else { return false }
    closeLinks()
    editor.closeUndoGroup()
    let applied = view.perform({ edit in
      if let query {
        edit.setSelection(.text(edit.doc, query.from, query.to))
        try edit.insertText("")
      }
      return try command(edit)
    }, requireHandled: true)
    editor.closeUndoGroup()
    view.focus()
    return applied
  }

  func makeTasks() {
    guard let app = writingApp else { return }
    let tasks = view.editor.state.taskSources.map { source in
      var task = TaskItem(title: source.title)
      task.stage = source.checked ? .done : source.doing ? .doing : .toDo
      return task
    }
    guard !tasks.isEmpty, runWriting(nil, { try $0.makeTaskReferences(tasks.map(\.id)) }) else { return }
    // Library.add puts each new task at the top of the Inbox.
    for task in tasks.reversed() { app.library.add(task) }
    view.renameReferences()
    settle()
  }
}
