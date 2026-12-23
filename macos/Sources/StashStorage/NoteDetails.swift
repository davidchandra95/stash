import Foundation
import StashDocument
import StashModel

/// How a note was at some time before.
public struct NoteVersion: Decodable, Identifiable, Equatable, Sendable {
  public let id: Int64
  public let title: String
  /// The start of its text.
  public let preview: String
  private let saved: Int64
  public var date: Date { Date(timeIntervalSince1970: Double(saved) / 1000) }
}

extension Storage {
  // MARK: Links

  /// Includes linked Markdown files. This lookup doesn't load note bodies into the library.
  public func taskMentions(_ id: String) async throws -> [String] {
    try await file.call("task_mentions", ["id": id])
  }

  /// The notes that link to this one, last edited first, and how many could not be read.
  public func backlinks(to id: String) async throws -> (notes: [String], unreadable: Int) {
    let candidates: [String] = try await file.call("backlinks", ["id": id])
    var found: Set<String> = [], unreadable = 0
    // What is open here may be newer than the file.
    let open = library.notes.filter { $0.content != nil && $0.id != id && !$0.isTrashed }
    for note in open where note.content!.linkedNotes.contains(id) { found.insert(note.id) }
    for other in Set(candidates).subtracting(open.map(\.id)) where other != id {
      do { if try await file.content(of: other).linkedNotes.contains(id) { found.insert(other) } } catch { unreadable += 1 }
      try Task.checkCancellation()
    }
    return (library.recentNotes.map(\.id).filter(found.contains), unreadable)
  }
  /// A note's content for reading it once. It isn't kept in memory.
  public func content(of id: String) async throws -> Node {
    if let content = draft(id)?.content ?? library.note(id)?.content { return content }
    return try await file.content(of: id)
  }

  // MARK: Versions

  /// Earlier versions, the last one first.
  public func versions(of id: String) async throws -> [NoteVersion] {
    _ = await save()
    return try await file.call("note_versions", ["id": id])
  }
  public func content(of version: NoteVersion) async throws -> Node {
    try await file.call("note_version", { try JSONEncoder().encode(["id": version.id]) }) { data in
      let reply = try JSONValue(data: data)
      guard let content = reply["ok"]?["content"] else { throw StorageError(message: reply["error"]?.string ?? "Storage error: The version has no content.") }
      return try Node(json: content)
    }
  }
  /// Keeps the note as it is now among its versions.
  public func keepVersion(of id: String) async throws {
    guard await save() else { throw StorageError(message: problem ?? "The note could not be saved.") }
    let _: Bool = try await file.call("keep_note_version", ["id": id])
  }

  // MARK: Notebooks

  /// Deletes a notebook in the file, with everything saved before it, and shows the result.
  public func deleteNotebook(_ id: String, _ deletion: Library.NotebookDeletion) async throws {
    struct Input: Encodable { let id: String, includeChildren: Bool, deleteNotes: Bool, operationId = newID() }
    let input = Input(id: id, includeChildren: deletion.includesChildren, deleteNotes: deletion.trashesNotes)
    var result: Result<Void, Error>?
    func add() {
      queue.add(.deleted) { [self] in
        if !queue.keys.subtracting([.synced]).isEmpty { return add() }
        do {
          let _: Bool = try await file.call("delete_notebook", input)
          try await takeStored()
          result = .success(())
        } catch { result = .failure(error) }
      }
    }
    add()
    do {
      while result == nil { try await queue.flush() }
    } catch {
      queue.remove(.deleted)
      throw error
    }
    try result!.get()
  }
}
