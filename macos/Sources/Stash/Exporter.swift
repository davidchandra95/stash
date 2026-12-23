import AppKit
import StashDocument
import StashEditor
import StashModel
import UniformTypeIdentifiers

/// Writes notes to files. The rules are those of `src/export/exporter.ts`.
@MainActor
struct Exporter {
  let library: Library
  /// Reads a note that isn't in memory.
  let read: (Note) async throws -> Node
  struct Result { let place: URL, count: Int, failed: [String] }
  struct Failure: LocalizedError { let errorDescription: String? }

  private var export: NoteExport {
    var export = NoteExport()
    let names = Dictionary(library.notes.map { ($0.id, $0.displayTitle) }) { first, _ in first }
    export.titles = { $0.type.name == "noteReference" ? $0.referenceID.flatMap { names[$0] } : nil }
    return export
  }

  /// One note, with its images in a folder next to it, or as one page.
  func write(_ note: Note, asHTML: Bool, to file: URL) async throws {
    let content = try await read(note)
    var export = export
    if asHTML { return try Data(export.html(title: note.title, content).utf8).write(to: file, options: .atomic) }
    // Only the note's own file was agreed on in the dialog, so a folder that is there stays as it is.
    let parent = file.deletingLastPathComponent(), name = file.deletingPathExtension().lastPathComponent + " images"
    let folder = (1...).lazy.map { $0 == 1 ? name : "\(name) \($0)" }.first { !FileManager.default.fileExists(atPath: parent.appending(path: $0).path(percentEncoded: false)) }!
    let images = ImageFiles()
    export.image = { images.add($0).map { Self.link("\(folder)/\($0)") } ?? $0 }
    let text = export.markdown(title: note.title, content)
    try images.write(to: parent.appending(path: folder, directoryHint: .isDirectory))
    try Data(text.utf8).write(to: file, options: .atomic)
  }

  /// A notebook, or everything, in a new folder. Notebooks become folders and links between the notes lead to their files.
  func write(notebook: Notebook?, into parent: URL) async throws -> Result {
    var folders: [String: String] = [:], names: [String: FileNames] = [:]
    // This name is for the images.
    _ = names["", default: FileNames()].add("images")
    func visit(_ book: Notebook, _ folder: String) {
      folders[book.id] = folder
      for child in library.children(of: book.id) where folders[child.id] == nil {
        visit(child, folder + names[folder, default: FileNames()].add(NoteExport.fileName(child.name)) + "/")
      }
    }
    if let notebook { visit(notebook, "") } else {
      for book in library.children(of: nil) { visit(book, names["", default: FileNames()].add(NoteExport.fileName(book.name)) + "/") }
    }
    var places: [(note: Note, path: String)] = []
    for note in library.recentNotes {
      guard let folder = note.notebookIDs.lazy.compactMap({ folders[$0] }).first ?? (notebook == nil ? "" : nil) else { continue }
      places.append((note, folder + names[folder, default: FileNames()].add(NoteExport.fileName(note.displayTitle), ".md")))
    }
    guard !places.isEmpty else { throw Failure(errorDescription: "There are no notes to export.") }

    let root = try Self.newFolder(NoteExport.fileName(notebook?.name ?? "Stash export \(Day.today.text)"), in: parent)
    let paths = Dictionary(uniqueKeysWithValues: places.map { ($0.note.id, $0.path) })
    let images = ImageFiles()
    var export = export, failed: [String] = [], count = 0
    for (note, path) in places {
      let content: Node
      do { content = try await read(note) } catch {
        failed.append(note.displayTitle)
        continue
      }
      let up = String(repeating: "../", count: path.count { $0 == "/" })
      export.noteLink = { paths[$0].map { Self.link(Self.relative(path, $0)) } ?? Node.link(toNote: $0) }
      export.image = { images.add($0).map { Self.link("\(up)images/\($0)") } ?? $0 }
      let file = root.appending(path: path)
      try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
      try Data(export.markdown(title: note.title, content).utf8).write(to: file, options: .atomic)
      count += 1
    }
    try images.write(to: root.appending(path: "images", directoryHint: .isDirectory))
    return Result(place: root, count: count, failed: failed)
  }

  /// Never one that is there already.
  private static func newFolder(_ name: String, in parent: URL) throws -> URL {
    var number = 1
    while true {
      let folder = parent.appending(path: number == 1 ? name : "\(name) \(number)", directoryHint: .isDirectory)
      do {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        return folder
      } catch CocoaError.fileWriteFileExists { number += 1 }
    }
  }
  static func relative(_ from: String, _ to: String) -> String {
    let start = from.split(separator: "/").dropLast(), end = to.split(separator: "/")
    let shared = zip(start, end.dropLast()).prefix { $0 == $1 }.count
    return (Array(repeating: "..", count: start.count - shared) + end[shared...].map(String.init)).joined(separator: "/")
  }
  private static let allowed = CharacterSet.alphanumerics.union(.init(charactersIn: "-._~/"))
  private static func link(_ path: String) -> String { path.addingPercentEncoding(withAllowedCharacters: allowed) ?? path }
}

/// The images of the notes, each written once.
private final class ImageFiles {
  private var names: [String: String] = [:]
  private var files: [(name: String, data: Data)] = []

  func add(_ source: String) -> String? {
    if let name = names[source] { return name }
    guard source.hasPrefix("data:image/"), let comma = source.firstIndex(of: ","), source[..<comma].hasSuffix(";base64"),
      let data = Data(base64Encoded: String(source[source.index(after: comma)...]))
    else { return nil }
    let type = source.dropFirst("data:image/".count).prefix { $0 != ";" }.lowercased()
    let ending = ["jpeg": "jpg", "svg+xml": "svg"][type] ?? NoteExport.fileName(type)
    let name = "\(files.count + 1).\(ending)"
    names[source] = name
    files.append((name, data))
    return name
  }
  func write(to folder: URL) throws {
    guard !files.isEmpty else { return }
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    for file in files { try file.data.write(to: folder.appending(path: file.name), options: .atomic) }
  }
}

extension AppModel {
  private var exporter: Exporter {
    Exporter(library: library) { [storage] note in
      if let storage { return try await storage.content(of: note.id) }
      guard let content = note.content else { throw Exporter.Failure(errorDescription: "The note has no content.") }
      return content
    }
  }
  func export(_ id: String, asHTML: Bool) {
    settle()
    guard let note = library.note(id) else { return }
    let panel = NSSavePanel()
    panel.nameFieldStringValue = NoteExport.fileName(note.displayTitle)
    panel.allowedContentTypes = [asHTML ? .html : UTType("net.daringfireball.markdown") ?? UTType(filenameExtension: "md")!]
    panel.begin { [weak self] response in
      guard response == .OK, let file = panel.url, let self else { return }
      Task {
        do {
          try await self.exporter.write(note, asHTML: asHTML, to: file)
          self.exported("Exported “\(note.displayTitle)”", file)
        } catch { self.say("“\(note.displayTitle)” could not be exported. \(error.localizedDescription)") }
      }
    }
  }
  /// Without a notebook everything is exported.
  func export(notebook: Notebook?) {
    settle()
    let panel = NSOpenPanel()
    (panel.canChooseDirectories, panel.canChooseFiles, panel.canCreateDirectories) = (true, false, true)
    panel.message = "Choose where the new folder goes"
    panel.prompt = "Export"
    panel.begin { [weak self] response in
      guard response == .OK, let folder = panel.url, let self else { return }
      Task {
        do {
          let result = try await self.exporter.write(notebook: notebook, into: folder)
          let failed = result.failed.isEmpty ? "" : ". \(result.failed.count) could not be read: \(result.failed.prefix(3).joined(separator: ", "))"
          self.exported("Exported \(result.count) \(result.count == 1 ? "note" : "notes")\(failed)", result.place)
        } catch { self.say("The notes could not be exported. \(error.localizedDescription)") }
      }
    }
  }
  private func exported(_ message: String, _ file: URL) {
    say(message, action: "Show") { NSWorkspace.shared.activateFileViewerSelecting([file]) }
  }
}
