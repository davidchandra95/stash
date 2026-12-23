import StashDocument
import StashModel
import StashStorage
import SwiftUI

/// What the note has in it and what is connected to it.
struct InfoPane: View {
  let app: AppModel
  let note: OpenNote
  @State private var backlinks: [String]?
  @State private var unreadable = 0
  @State private var problem: String?

  var body: some View {
    // The note as it was when typing last paused.
    let doc = note.settledDoc, headings = doc.outline, words = doc.wordCount
    PaneFrame(title: "About this note", close: { app.notePane = nil }) {
      section("Contents") {
        if headings.isEmpty { hint("Headings will be listed here.") }
        let top = headings.map(\.level).min() ?? 1
        ForEach(headings) { heading in
          PaneRow(action: { note.jump(to: heading) }) {
            Text((heading.number.map { "\($0). " } ?? "") + heading.title).font(.system(size: 15, weight: heading.level == top ? .semibold : .regular)).lineLimit(2)
              .multilineTextAlignment(.leading)
          }
          .padding(.leading, CGFloat(min(heading.level - top, 4)) * 14)
        }
      }
      section("Linked from") {
        if let problem { hint(problem) } else if let backlinks {
          let notes = backlinks.compactMap { app.library.note($0) }.filter { !$0.isTrashed }
          if notes.isEmpty, unreadable == 0 { hint("No other note links here yet.") }
          ForEach(notes) { other in
            PaneRow(action: { app.open(other.id, inNewTab: NSEvent.modifierFlags.contains(.command), followedFrom: note.id) }) {
              Thumbnail(tint: app.tint(of: other), seed: other.id, size: 24)
              Text(other.displayTitle).font(.system(size: 15)).lineLimit(1)
            }
            .contextMenu { NoteItems(app: app, note: other) }
          }
          if unreadable > 0 { hint("\(unreadable) more \(unreadable == 1 ? "note" : "notes") could not be checked.") }
        }
      }
      let tasks = doc.mentionedTasks.compactMap { app.library.task($0) }
      if !tasks.isEmpty {
        section("Tasks") {
          ForEach(tasks) { task in
            PaneRow(action: { app.reveal(task) }) {
              Image(systemName: task.isDone ? "checkmark.circle.fill" : "circle").foregroundStyle(Color.secondaryInk)
              Text(task.title).font(.system(size: 15)).lineLimit(1)
            }
          }
        }
      }
      section("Details") {
        hint(words == 0 ? "No words yet" : "\(words.formatted()) \(words == 1 ? "word" : "words"), about \(max(1, Int((Double(words) / 200).rounded()))) min to read").monospacedDigit()
        if app.storage != nil {
          Button("Version history") { app.notePane = .history }.buttonStyle(BlockButtonStyle()).focusable(false).padding(.top, 12)
        }
      }
    }
    // Looked up again when a note was saved, not while typing.
    .task(id: Lookup(id: note.id, change: app.library.recentNotes.first?.updated)) { await findBacklinks() }
  }
  private struct Lookup: Equatable { let id: String, change: Date? }
  private func findBacklinks() async {
    guard let storage = app.storage else {
      return backlinks = app.library.recentNotes.filter { $0.id != note.id && $0.content?.linkedNotes.contains(note.id) == true }.map(\.id)
    }
    do {
      let found = try await storage.backlinks(to: note.id)
      (backlinks, unreadable, problem) = (found.notes, found.unreadable, nil)
    } catch is CancellationError {} catch { problem = "Links to this note could not be read. \(error.localizedDescription)" }
  }
  private func hint(_ text: String) -> some View {
    Text(text).font(.system(size: 14)).foregroundStyle(Color.secondaryInk).fixedSize(horizontal: false, vertical: true)
  }
  private func section(_ title: String, @ViewBuilder _ content: () -> some View) -> some View {
    VStack(alignment: .leading, spacing: 0) {
      Text(title).font(.system(size: 17, weight: .bold)).padding(.bottom, 6).accessibilityAddTraits(.isHeader)
      content()
    }
    .padding(.top, 22)
  }
}

/// Earlier versions of the note, to look at and to bring back.
struct HistoryPane: View {
  let app: AppModel
  let note: OpenNote
  @State private var versions: [NoteVersion]?
  @State private var chosen: NoteVersion?
  @State private var content: Node?
  @State private var problem: String?

  var body: some View {
    PaneFrame(title: "Version history", close: { app.notePane = nil }) {
      VStack(alignment: .leading, spacing: 0) {
        PaneRow(isSelected: chosen == nil, action: { chosen = nil }) { Text("Current version").font(.system(size: 15, weight: .medium)) }
          .padding(.top, 12)
        ForEach(days, id: \.day) { group in
          Text(group.day.name(today: app.today)).font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.secondaryInk).padding(.top, 14).padding(.bottom, 2)
          ForEach(group.versions) { version in
            PaneRow(isSelected: chosen == version, action: { chosen = version }) {
              VStack(alignment: .leading, spacing: 2) {
                Text(version.date.formatted(date: .omitted, time: .shortened)).font(.system(size: 15, weight: .medium)).monospacedDigit()
                Text((version.title == note.title ? "" : "“\(version.title.isEmpty ? "Untitled" : version.title)” ") + (version.preview.isEmpty ? "No text" : version.preview.split(whereSeparator: \.isWhitespace).joined(separator: " ")))
                  .font(.system(size: 13)).foregroundStyle(Color.secondaryInk).lineLimit(2).multilineTextAlignment(.leading)
              }
              .padding(.vertical, 3)
            }
          }
        }
        if versions?.isEmpty == true {
          hint("No earlier versions yet. A version is kept when the note changes, at most every 10 minutes.")
        }
        if let problem { hint(problem) }
      }
    }
    .safeAreaInset(edge: .bottom, spacing: 0) {
      if let chosen {
        VStack(alignment: .leading, spacing: 12) {
          Text(content?.plainText ?? "").font(.system(size: 14)).lineSpacing(3).lineLimit(nil).textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .topLeading).padding(14)
            .inScroll(height: 220)
            .background(Color.fill, in: .rect(cornerRadius: 12))
          Button("Restore this version") { restore(chosen) }.buttonStyle(BlockButtonStyle(isPrimary: true)).focusable(false).disabled(content == nil)
        }
        .padding(18)
        .background(Color.paper)
        .overlay(alignment: .top) { Divider().overlay(Color.line) }
      }
    }
    .task(id: note.id) { await read() }
    .task(id: chosen?.id) {
      content = nil
      guard let chosen, let storage = app.storage else { return }
      do {
        let read = try await storage.content(of: chosen)
        if !Task.isCancelled { content = read }
      } catch { problem = "That version could not be read. \(error.localizedDescription)" }
    }
  }
  private var days: [(day: Day, versions: [NoteVersion])] {
    var days: [(day: Day, versions: [NoteVersion])] = []
    for version in versions ?? [] {
      let day = Day(version.date)
      if days.last?.day == day { days[days.count - 1].versions.append(version) } else { days.append((day, [version])) }
    }
    return days
  }
  private func hint(_ text: String) -> some View {
    Text(text).font(.system(size: 14)).foregroundStyle(Color.secondaryInk).fixedSize(horizontal: false, vertical: true).padding(.top, 14)
  }
  private func read() async {
    guard let storage = app.storage else { return versions = [] }
    note.settle()
    chosen = nil
    do { (versions, problem) = (try await storage.versions(of: note.id), nil) } catch {
      problem = "The versions could not be read. \(error.localizedDescription)"
    }
  }
  private func restore(_ version: NoteVersion) {
    guard let content else { return }
    Task {
      await app.restore(version, content, in: note)
      await read()
    }
  }
}
extension View {
  fileprivate func inScroll(height: CGFloat) -> some View { ScrollView { self }.frame(height: height) }
}

/// A second note, to read or write next to the first.
struct BesidePane: View {
  let app: AppModel
  let note: OpenNote
  var body: some View {
    VStack(spacing: 0) {
      HStack(spacing: 10) {
        if let entry = app.library.note(note.id) {
          Thumbnail(tint: app.tint(of: entry), seed: entry.id, size: 22)
          Text(entry.displayTitle).font(.system(size: 15, weight: .semibold)).lineLimit(1)
        }
        Spacer(minLength: 0)
        IconButton(title: "Open on its own", symbol: "arrow.up.left.and.arrow.down.right") { app.open(note.id) }
        IconButton(title: "Close", symbol: "xmark") { app.notePane = nil }
      }
      .padding(.leading, 18).padding(.trailing, 10)
      .frame(height: 48)
      Divider().overlay(Color.line)
      NoteScreen(app: app, note: note)
    }
  }
}

/// The frame of a narrow pane.
private struct PaneFrame<Content: View>: View {
  let title: String
  let close: () -> Void
  @ViewBuilder let content: Content
  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 0) { content }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 18).padding(.bottom, 28)
    }
    .safeAreaInset(edge: .top, spacing: 0) {
      HStack {
        Text(title).font(.system(size: 17, weight: .bold)).accessibilityAddTraits(.isHeader)
        Spacer()
        IconButton(title: "Close", symbol: "xmark", action: close)
      }
      .padding(.leading, 18).padding(.trailing, 10)
      .frame(height: 52)
      .background(Color.paper)
    }
  }
}
private struct PaneRow<Content: View>: View {
  var isSelected = false
  let action: () -> Void
  @ViewBuilder let content: Content
  var body: some View {
    Button(action: action) {
      HStack(spacing: 10) { content }
        .frame(maxWidth: .infinity, minHeight: 34, alignment: .leading)
        .padding(.horizontal, 8)
    }
    .buttonStyle(RowButtonStyle(isSelected: isSelected, radius: 9))
    .focusable(false)
    .padding(.horizontal, -8)
    .accessibilityAddTraits(isSelected ? .isSelected : [])
  }
}

/// The name and color of a notebook.
struct NotebookForm: View {
  let app: AppModel
  @State private var notebook: Notebook
  init(app: AppModel, notebook: Notebook) {
    self.app = app
    _notebook = State(initialValue: notebook)
  }
  private var canSave: Bool { !notebook.name.allSatisfy(\.isWhitespace) }

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      Text("Edit notebook").font(.system(size: 15, weight: .semibold)).foregroundStyle(Color.secondaryInk)
      InputField(text: $notebook.name, placeholder: "Notebook name", size: 24, weight: .bold, takesFocus: true, onKey: { key, _ in
        switch key {
        case .submit: save()
        case .escape: app.dismissOverlay()
        default: return false
        }
        return true
      })
      .padding(.top, 6).padding(.bottom, 14)
      Divider().overlay(Color.line)
      HStack(spacing: 8) {
        Text("Color").font(.system(size: 14)).foregroundStyle(Color.secondaryInk).frame(width: 84, alignment: .leading)
        TintPicker(tint: $notebook.tint)
      }
      .frame(minHeight: 42).padding(.top, 10)
      HStack(spacing: 8) {
        Button("Delete…") {
          app.dismissOverlay()
          app.askToDeleteNotebook(notebook.id)
        }
        .buttonStyle(BlockButtonStyle(isRaised: true))
        Spacer()
        Button("Cancel") { app.dismissOverlay() }.buttonStyle(BlockButtonStyle(isRaised: true)).keyboardShortcut(.cancelAction)
        Button("Save", action: save).buttonStyle(BlockButtonStyle(isPrimary: true)).disabled(!canSave).opacity(canSave ? 1 : 0.4)
      }
      .padding(.top, 18)
    }
    .padding(22)
    .frame(maxWidth: 500)
    .floating(radius: 16)
    .onExitCommand { app.dismissOverlay() }
    .accessibilityElement(children: .contain)
    .accessibilityLabel("Edit notebook")
  }
  private func save() { if canSave { app.save(notebook) } }
}
