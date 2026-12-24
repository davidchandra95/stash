import Foundation
import ImageIO
import PDFKit
import StashDocument
import StashModel
import Testing

@testable import StashStorage

/// Runs on a copy of a real library, made by `test-library-copy.sh`. It must never print any content.
@MainActor
struct LibraryCopyTests {
  private struct Id: Encodable { let id: String }

  /// What differs between two notes: only names of the format, never any content.
  private func differences(_ a: JSONValue, _ b: JSONValue, _ path: String, _ found: inout [String: Int]) {
    if a == b { return }
    if let a = a.object, let b = b.object {
      let type = a["type"]?.string.map { "\($0)" } ?? path
      for key in Set(a.keys).union(b.keys) {
        if let old = a[key], let new = b[key] { differences(old, new, type + "." + key, &found) } else {
          found["\(type).\(key) \(a[key] == nil ? "added" : "removed")", default: 0] += 1
        }
      }
    } else if let a = a.array, let b = b.array {
      if a.count != b.count { found["\(path) count", default: 0] += 1 } else { for (a, b) in zip(a, b) { differences(a, b, path, &found) } }
    } else {
      found["\(path) value", default: 0] += 1
    }
  }

  @Test(.enabled(if: ProcessInfo.processInfo.environment["STASH_LIBRARY_COPY"] != nil))
  func keepsARealLibrary() async throws {
    let folder = URL(filePath: ProcessInfo.processInfo.environment["STASH_LIBRARY_COPY"]!)
    try #require(FileManager.default.fileExists(atPath: folder.appending(path: ".isolated-copy").path))
    var library: Library! = Library()
    let start = ContinuousClock.now
    var storage: Storage? = try await Storage.open(folder, in: library)
    print("Copy: opened in \(ContinuousClock.now - start)")
    let pdfs = try await storage!.listPDFs()
    for pdf in pdfs.documents {
      let path = try await storage!.pdfURL(pdf.id)
      let document = try #require(PDFDocument(url: path))
      try #require(document.pageCount > 0 && document.page(at: 0) != nil)
      try #require(path.deletingLastPathComponent().deletingLastPathComponent().standardizedFileURL.path == folder.standardizedFileURL.path)
    }
    print("Copy: \(pdfs.documents.count) PDFs, \(pdfs.companions.count) companion notes")
    let titles = library.referenceTitles
    let progress = Dictionary(uniqueKeysWithValues: library.notes.map { ($0.id, $0.progress) })
    #expect(await storage!.save())
    _ = storage
    (storage, library) = (nil, nil)
    try await Task.sleep(for: .seconds(1))

    let file = LibraryFile(folder: folder)
    func content(_ id: String) async throws -> JSONValue {
      let reply = try await file.call("note", { try JSONEncoder().encode(Id(id: id)) }) { try JSONValue(data: $0) }
      return try #require(reply["ok"]?["content"])
    }
    let main: LibraryRecord = try await file.call("library")
    var (notes, linked, unreadable, changed, texts, textsWithLinks, lists, tags, saved) = (0, 0, 0, 0, 0, 0, 0, 0, 0)
    var images = 0, references = 0, fallback = 0, renamed = 0, changedWords = 0
    var slowest = Duration.zero, kinds: [String: Int] = [:], words = 0
    for record in main.notes {
      if record.source != nil {
        linked += 1
        let loaded = try await file.loadedNote(record.id)
        try loaded.content.check()
        let rebuilt = try MarkdownSource.write(loaded.content, over: loaded.markdown)
        let matching = loaded.record.source?.markdown?.utf8.elementsEqual(rebuilt.utf8) == true
        try #require(matching, "Linked Markdown changed while reading")
        continue
      }
      notes += 1
      let before = try await content(record.id)
      let clock = ContinuousClock.now
      guard let node = try? Node(json: before) else { unreadable += 1; continue }
      slowest = max(slowest, ContinuousClock.now - clock)
      if node.json != before { changed += 1 }
      differences(before, node.json, "", &kinds)
      var hasLink = false, failedImage = false
      node.descendants { item, _, _, _ in
        if item.referenceID != nil {
          hasLink = true
          references += 1
          if titles(item) == nil { fallback += 1 }
          else if item.label(titles) != item.label() { renamed += 1 }
        }
        if item.type.name == "image" {
          images += 1
          guard let value = item.attrs["src"]?.string, let comma = value.firstIndex(of: ","),
            let data = Data(base64Encoded: String(value[value.index(after: comma)...])),
            let source = CGImageSourceCreateWithData(data as CFData, nil),
            CGImageSourceCreateThumbnailAtIndex(source, 0, [
              kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 256,
              kCGImageSourceShouldCacheImmediately: true,
            ] as CFDictionary) != nil else { failedImage = true; return false }
        }
        return true
      }
      try #require(!failedImage, "An embedded image could not be decoded")
      let text = node.plainText(titles: titles)
      if text != record.text {
        if text.filter({ !$0.isWhitespace }) == record.text.filter({ !$0.isWhitespace }) {
          texts += 1
          if Note.oneLine(text) != Note.oneLine(record.text) { changedWords += 1 }
          kinds["text spacing", default: 0] += 1
        } else if hasLink { textsWithLinks += 1 }
        else { words += 1 }
      }
      if Note(title: "", notebookIDs: [], content: node).progress != progress[record.id]! { lists += 1 }
      let input: [String: JSONValue] = [
        "id": .string(record.id), "title": .string(record.title), "notebookIds": .array(record.notebookIds.map { .string($0) }),
        "quickAccess": .bool(record.quickAccess), "tags": .array(record.tags.map { .string($0) }), "text": .string(text),
        "content": node.json, "pinned": .bool(record.pinned), "trashed": .bool(record.trashed),
        "status": record.status.map { .string($0) } ?? .null, "expectedRevision": .int(Int(record.revision)), "operationId": .string(newID()),
      ]
      let reply: SavedNote = try await file.call("save_note", { try JSONValue.object(input).data() }, reply: LibraryFile.decode)
      if reply.tags.sorted() != record.tags.sorted() { tags += 1 }
      let after = try await content(record.id)
      let preserved = after == node.json
      try #require(preserved, "Saving changed the decoded document")
      if after != before { saved += 1 }
    }
    print("Copy: \(notes) notes, \(linked) more in linked folders. Slowest to read \(slowest)")
    print("Copy: \(images) embedded images, \(references) links, renamed \(renamed), unavailable \(fallback)")
    print("Copy: unreadable \(unreadable), changed by reading \(changed), changed by saving \(saved)")
    print("Copy: spacing \(texts), different after normalization \(changedWords), link differences \(textsWithLinks), other checklist \(lists), other tags \(tags)")
    for (kind, count) in kinds.sorted(by: { $0.key < $1.key }) { print("Copy:   \(count) × \(kind)") }
    // Two differences are fine, and the current app makes them too: fields that the format got later are
    // filled in with their defaults, and text saved by older versions had other spacing.
    let others = kinds.filter { !$0.key.hasSuffix(" added") && $0.key != "text spacing" }
    #expect(others.isEmpty && unreadable + words + textsWithLinks + lists + tags == 0 && changed == saved)

    let projects: ProjectsRecord = try await file.call("projects")
    let otherProjects = projects.projects.count { $0.deletedAt == nil && ProjectRecord(Project($0), over: $0, sort: 0) != $0 }
    let live = projects.tasks.filter { $0.deletedAt == nil }
    let otherTasks = live.count { record in TaskItem(record).map { TaskRecord($0, over: record) != record } ?? false }
    let otherDates = live.count { record in TaskItem(record).map { TaskRecord($0, over: nil).shown.schedule != $0.schedule } ?? false }
    print("Copy: \(projects.projects.count) projects, \(otherProjects) changed. \(live.count) tasks, \(otherTasks) changed, \(otherDates) with other dates")
    let habits: HabitsRecord = try await file.call("habits")
    let otherHabits = habits.habits.count { record in record.deletedAt == nil && Habit(record).map { HabitRecord($0, over: record, sort: 0) } != record }
    print("Copy: \(habits.habits.count) habits, \(otherHabits) changed. \(habits.checkins.count) check-ins")
    #expect(otherProjects + otherTasks + otherDates + otherHabits == 0)
  }
}
