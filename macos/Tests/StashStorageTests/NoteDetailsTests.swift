import Foundation
import StashDocument
import StashModel
import Testing

@testable import StashStorage

/// Links, versions and notebooks in real library folders.
@MainActor
final class NoteDetailsTests {
  private let folder = URL.temporaryDirectory.appending(path: "stash-tests-\(UUID().uuidString)", directoryHint: .isDirectory)
  deinit { try? FileManager.default.removeItem(at: folder) }

  private func open(_ use: (Library, Storage) async throws -> Void) async throws {
    let library = Library()
    var storage: Storage?
    for attempt in 0... {
      do {
        storage = try await Storage.open(folder, in: library, idle: .seconds(60), longest: .seconds(60))
        break
      } catch let error as StorageError where error.message.contains("already open") && attempt < 100 { try await Task.sleep(for: .milliseconds(20)) }
    }
    try await use(library, storage!)
    #expect(await storage!.save(), "\(storage!.problem ?? "")")
  }
  private func document(_ text: String, linkingTo id: String? = nil) throws -> Node {
    var parts: [JSONValue] = [.object(["type": .string("text"), "text": .string(text)])]
    if let id { parts.append(.object(["type": .string("noteReference"), "attrs": .object(["noteId": .string(id), "fallbackTitle": .string("Old")])])) }
    return try Node(json: .object(["type": .string("doc"), "content": .array([.object(["type": .string("paragraph"), "content": .array(parts)])])]))
  }

  @Test func findsSavedTaskMentionsWithoutLoadingNotes() async throws {
    var id = ""
    try await open { library, _ in
      id = library.addNote(titled: "Plans", in: nil).id
      let doc = try Node(json: JSONValue(data: Data("""
        {"type":"doc","content":[{"type":"paragraph","content":[
          {"type":"taskReference","attrs":{"taskId":"task-1","fallbackTitle":"Old name"}},
          {"type":"text","text":"Other task","marks":[{"type":"link","attrs":{"href":"stash://task/task-10"}}]}
        ]}]}
        """.utf8)))
      #expect(doc.mentionedTasks == ["task-1", "task-10"])
      library.updateNote(id) { $0.content = doc }
    }
    try await open { library, storage in
      let first = try await storage.taskMentions("task-1")
      #expect(first == [id])
      let second = try await storage.taskMentions("task-10")
      #expect(second == [id])
      let partial = try await storage.taskMentions("task")
      #expect(partial.isEmpty)
      #expect(library.note(id)?.content == nil)
    }
  }

  @Test func findsBacklinks() async throws {
    var target = "", saved = "", open = ""
    try await self.open { library, _ in
      target = library.addNote(titled: "Target", in: nil).id
      saved = library.addNote(titled: "Saved", in: nil).id
      open = library.addNote(titled: "Open", in: nil).id
      let trashed = library.addNote(titled: "Trashed", in: nil).id
      for id in [target, saved, open, trashed] { library.updateNote(id) { $0.content = try! self.document("See ", linkingTo: target) } }
      library.updateNote(trashed) { $0.isTrashed = true }
    }
    try await self.open { library, storage in
      let first = try await storage.backlinks(to: target)
      #expect(Set(first.notes) == [saved, open] && first.unreadable == 0)
      // The link was just taken out of the open note, and isn't saved yet.
      try await storage.load(open)
      library.updateNote(open) { $0.content = try! self.document("No link") }
      #expect(try await storage.backlinks(to: target).notes == [saved])
      #expect(library.note(saved)?.content == nil, "Notes that are only looked at are not kept in memory")
    }
  }

  @Test func keepsAndReadsVersions() async throws {
    try await open { library, storage in
      let first = try document("First"), id = library.addNote(titled: "Plan", in: nil).id
      library.updateNote(id) { $0.content = first }
      try await storage.keepVersion(of: id)
      let versions = try await storage.versions(of: id)
      #expect(versions.map(\.title) == ["Plan"] && versions.first?.preview == "First")
      library.updateNote(id) { ($0.title, $0.content) = ("Changed", try! self.document("Second")) }
      #expect(try await storage.content(of: versions[0]) == first)
    }
  }

  @Test func deletesNotebooks() async throws {
    var outer = "", inner = "", note = "", deep = "", typed = ""
    try await open { library, storage in
      let top = library.addNotebook(named: "Top", tint: .teal).id
      outer = library.addNotebook(named: "Outer", tint: .blue, parentID: top).id
      inner = library.addNotebook(named: "Inner", tint: .pink, parentID: outer).id
      note = library.addNote(titled: "In outer", in: outer).id
      deep = library.addNote(titled: "In inner", in: inner).id
      typed = library.addNote(titled: "Being written", in: inner).id
      #expect(await storage.save())
      let draft = try document("Not saved yet")
      storage.draft = { $0 == typed ? ("Being written", draft) : nil }
      storage.typed(in: typed)
      library.updateNotebook(inner) { ($0.name, $0.tint) = ("Renamed", .amber) }

      try await storage.deleteNotebook(outer, .init())
      #expect(library.notebook(outer) == nil && library.notebook(inner)?.parentID == top && library.notebook(inner)?.name == "Renamed")
      #expect(library.note(note)?.notebookIDs == [] && library.note(deep)?.notebookIDs == [inner] && library.note(note)?.isTrashed == false)
      #expect(library.note(typed)?.text == "Not saved yet")

      try await storage.deleteNotebook(top, .init(includesChildren: true, trashesNotes: true))
      #expect(library.notebooks.isEmpty && library.note(deep)?.isTrashed == true && library.note(note)?.isTrashed == false)
    }
    try await open { library, _ in
      #expect(library.notebooks.isEmpty && library.note(deep)?.isTrashed == true && library.note(typed)?.isTrashed == true)
      // Restored notes are saved as any other change.
      library.updateNote(deep) { $0.isTrashed = false }
    }
    try await open { library, _ in #expect(library.note(deep)?.isTrashed == false) }
  }
}
