import AppKit
import StashDocument
import StashModel
import SwiftUI

/// IDs and modifier order match src/shortcuts.ts. Keep the Mac app's existing
/// search, note list, focus mode and area keys when there is no override.
enum MacCommand: String, CaseIterable, Identifiable {
  case newNote = "new-note", newTask = "new-task", quickOpen = "quick-open", search, settings
  case back, forward, nextTab = "next-tab", previousTab = "previous-tab", closeTab = "close-tab"
  case sidebar, contents, focus, title, editor, find, pin, duplicate, copyLink = "copy-link", openWindow = "open-window"
  case bold, italic, underline, strike, inlineCode = "inline-code", link, createTask = "create-task"
  case paragraph, h1, h2, h3, h4, h5, h6, bullet, number, checklist
  case toggleSection = "toggle-section", expandAll = "expand-all", collapseAll = "collapse-all"

  var id: String { rawValue }
  var definition: (name: String, key: String) {
    switch self {
    case .newNote: ("New note", "Mod+n")
    case .newTask: ("New task", "Mod+Shift+n")
    case .quickOpen: ("Search everything", "Mod+k")
    case .search: ("Search note bodies", "Mod+Shift+f")
    case .settings: ("Settings", "Mod+,")
    case .back: ("Back", "Mod+[")
    case .forward: ("Forward", "Mod+]")
    case .nextTab: ("Next tab", "Ctrl+Tab")
    case .previousTab: ("Previous tab", "Ctrl+Shift+Tab")
    case .closeTab: ("Close tab", "Mod+w")
    case .sidebar: ("Show or hide the note list", "Mod+\\")
    case .contents: ("Note info and contents", "Mod+Alt+i")
    case .focus: ("Focus mode", "Mod+.")
    case .title: ("Focus note title", "Mod+Alt+t")
    case .editor: ("Focus note editor", "Mod+Alt+e")
    case .find: ("Find in note or PDF", "Mod+f")
    case .pin: ("Pin or unpin note", "Mod+Alt+p")
    case .duplicate: ("Duplicate note", "")
    case .copyLink: ("Copy note link", "")
    case .openWindow: ("Open note in new window", "Mod+Shift+o")
    case .bold: ("Bold", "Mod+b")
    case .italic: ("Italic", "Mod+i")
    case .underline: ("Underline", "Mod+u")
    case .strike: ("Strikethrough", "")
    case .inlineCode: ("Inline code", "")
    case .link: ("Insert or edit link", "Mod+Alt+k")
    case .createTask: ("Create task from text", "Mod+Shift+t")
    case .paragraph: ("Normal paragraph", "Mod+Alt+0")
    case .h1, .h2, .h3, .h4, .h5, .h6: ("Heading \(id.suffix(1))", "Mod+Alt+\(id.suffix(1))")
    case .bullet: ("Bullet list", "Mod+7")
    case .number: ("Numbered list", "Mod+8")
    case .checklist: ("Checklist", "Mod+9")
    case .toggleSection: ("Toggle section", "Mod+Alt+.")
    case .expandAll: ("Expand all sections", "Mod+Shift+.")
    case .collapseAll: ("Collapse all sections", "Mod+Shift+,")
    }
  }

  static let writing: [Self] = [.bold, .italic, .underline, .strike, .inlineCode, .link, .createTask]
  static let blocks: [Self] = [.paragraph, .h1, .h2, .h3, .h4, .h5, .h6, .bullet, .number, .checklist]
  static let sections: [Self] = [.toggleSection, .expandAll, .collapseAll]

  private static let reserved: Set<String> = [
    "Mod+a", "Mod+c", "Mod+x", "Mod+v", "Mod+Shift+v", "Mod+z", "Mod+Shift+z", "Mod+y", "Mod+q", "Mod+h",
    "Mod+m", "Mod+Alt+h", "Mod+Tab", "Mod+Shift+Tab", "Mod+o", "Mod+0", "Mod+-", "Mod+=", "Mod+Shift+=",
    "Mod+e", "Mod+Alt+f", "Mod+g", "Mod+Shift+g", "Mod+Enter", "Mod+Shift+?", "Mod+Shift+/", "Mod+Alt+Escape",
    "Mod+1", "Mod+2", "Mod+3", "Mod+4", "Mod+5", "Mod+6",
  ]

  static func binding(for event: NSEvent) -> String? {
    let key = event.keyCode == 48 ? "Tab" : event.keyCode == 36 ? "Enter" :
      (event.characters(byApplyingModifiers: []) ?? "").lowercased()
    let flags = event.modifierFlags
    return [(flags.contains(.command), "Mod"), (flags.contains(.control), "Ctrl"), (flags.contains(.option), "Alt"),
            (flags.contains(.shift), "Shift"), (true, key)].compactMap { $0.0 ? $0.1 : nil }.joined(separator: "+")
  }

  static func shortcut(_ key: String) -> KeyboardShortcut? {
    guard !reserved.contains(key), key.firstMatch(of: #/^(Mod\+|Ctrl\+)(Ctrl\+)?(Alt\+)?(Shift\+)?([a-z0-9.,;\/\[\]\\'=-]|Enter|Tab)$/#) != nil,
      !key.hasPrefix("Ctrl+Ctrl+"), !key.hasPrefix("Ctrl+") || key.hasSuffix("+Tab") || key.contains("Shift+") || key.contains("Alt+"),
      let last = key.split(separator: "+").last else { return nil }
    var modifiers: EventModifiers = []
    if key.contains("Mod+") { modifiers.insert(.command) }
    if key.contains("Ctrl+") { modifiers.insert(.control) }
    if key.contains("Alt+") { modifiers.insert(.option) }
    if key.contains("Shift+") { modifiers.insert(.shift) }
    let equivalent: KeyEquivalent = last == "Tab" ? .tab : last == "Enter" ? .return : KeyEquivalent(Character(String(last)))
    return KeyboardShortcut(equivalent, modifiers: modifiers)
  }

  static func label(_ key: String) -> String {
    let symbols = ["Mod": "⌘", "Alt": "⌥", "Ctrl": "⌃", "Shift": "⇧", "Tab": "Tab", "Enter": "↩"]
    let parts = key.components(separatedBy: "+")
    return ["Ctrl", "Alt", "Shift", "Mod"].filter { parts.contains($0) }.compactMap { symbols[$0] }.joined()
      + (symbols[parts.last!] ?? parts.last!.uppercased())
  }

  /// Give saved bindings priority over defaults added in a later release.
  func key(in preferences: Preferences) -> String {
    let bindings = preferences.shortcuts
    if let saved = bindings[id] {
      guard !saved.isEmpty, Self.shortcut(saved) != nil,
        Self.allCases.first(where: { bindings[$0.id] == saved }) == self else { return "" }
      return saved
    }
    let key = definition.key
    return Self.allCases.contains { bindings[$0.id] == key } ? "" : key
  }

  func conflict(_ key: String, in preferences: Preferences) -> String? {
    guard !key.isEmpty else { return nil }
    guard Self.shortcut(key) != nil else { return "Choose another combination with ⌘ or ⌃." }
    if let other = Self.allCases.first(where: { $0 != self && $0.key(in: preferences) == key }) {
      return "Already used by \(other.definition.name)."
    }
    return nil
  }
}

extension AppModel {
  func commandHelp(_ title: String, _ command: MacCommand) -> String {
    let keys = keyLabel(command)
    return keys.isEmpty ? title : "\(title) (\(keys))"
  }

  func shortcut(_ command: MacCommand) -> KeyboardShortcut? { MacCommand.shortcut(command.key(in: preferences)) }
  func keyLabel(_ command: MacCommand) -> String { MacCommand.label(command.key(in: preferences)) }

  /// Same order as the visible tab row, with PDFs before notes.
  func cycleTab(_ direction: Int) {
    guard keyNoteID == nil, overlay == nil else { return }
    let documents = pdfs.tabs.compactMap(pdfs.document)
    let count = documents.count + tabs.count
    guard count > 1 else { return }
    let current = documents.firstIndex { $0.id == pdfs.reader?.item.id } ?? tabs.firstIndex { $0 == noteID }.map { $0 + documents.count }
    guard let current else { return }
    let index = (current + count + direction) % count
    if index < documents.count { openPDF(documents[index]) } else { open(tabs[index - documents.count]) }
  }

  func runNoteCommand(_ command: MacCommand) {
    guard let note = writingNote, keyNoteID != nil || overlay == nil else { return }
    switch command {
    case .title:
      note.view.scrollToBeginningOfDocument(nil)
      note.view.window?.makeFirstResponder(note.view.titleField)
    case .editor:
      note.view.focus()
      note.view.scrollRangeToVisible(note.view.selectedRange())
    case .pin: library.updateNote(note.id) { $0.isPinned.toggle() }
    case .copyLink: copyLink(to: note.id)
    case .duplicate: duplicate(note.id)
    case .link: note.showWritingPanel(.link)
    case .createTask: note.makeTasks()
    case .bold, .italic, .underline, .strike, .inlineCode:
      note.runWriting { try $0.toggleMark(command == .inlineCode ? "code" : command.id) }
    case .paragraph: note.runWriting { try $0.setBlock("paragraph") }
    case .h1, .h2, .h3, .h4, .h5, .h6:
      note.runWriting { try $0.setBlock("heading", ["level": .int(Int(command.id.suffix(1))!)]) }
    case .bullet, .number, .checklist:
      note.apply(command == .bullet ? .bullet : command == .number ? .number : .task)
    case .toggleSection, .expandAll, .collapseAll:
      note.runWriting { try $0.changeSection(command == .toggleSection ? .toggle : command == .expandAll ? .expandAll : .collapseAll) }
    default: break
    }
  }
}
