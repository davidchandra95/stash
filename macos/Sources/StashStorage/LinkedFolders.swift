import Foundation
import StashDocument
import StashModel

public struct FolderScan: Decodable {
  public let path: String, files: Int, folders: Int
}

extension Storage {
  public func scanFolder(_ url: URL) async throws -> FolderScan {
    try await file.call("scan_folder", ["path": url.path])
  }

  public func linkFolder(_ scan: FolderScan, named name: String, parent: String? = nil) async throws {
    var input = ["path": scan.path, "name": name]
    input["parent"] = parent
    try await folderAction("link_folder", input)
  }

  public func createChild(_ parent: String, named name: String) async throws {
    try await folderAction("create_child", ["id": parent, "name": name])
  }
  public func refreshFolder(_ root: String) async throws {
    try await folderAction("refresh_folder", ["id": root])
    if let error = roots.first(where: { $0.id == root })?.error { throw StorageError(message: error) }
  }
  public func locateFolder(_ root: String, at url: URL) async throws {
    try await folderAction("reselect_folder", ["id": root, "path": url.path])
  }
  public func convertFolder(_ notebook: String) async throws {
    try await folderAction("convert_folder", ["id": notebook])
  }

  /// Persist an independent copy before releasing the failed operation. After
  /// a restart the durable conflict record is the only copy of the draft.
  public func keepBoth() async throws {
    guard !workingOnFolder, !sync.isRunning, let conflict = conflicts.first else { return }
    workingOnFolder = true
    defer { workingOnFolder = false }
    let id = conflict.draft.id
    let content: Node
    if let markdown = conflict.draft.markdown {
      content = try await file.call("parse_markdown", { try JSONEncoder().encode(["markdown": markdown]) }) { data in
        let reply = try JSONValue(data: data)
        guard let doc = reply["ok"] else { throw StorageError(message: "Couldn’t read the saved draft.") }
        return try Node(json: doc)
      }
    } else if let doc = draft(id)?.content ?? library.note(id)?.content {
      content = doc
    } else { content = try await file.content(of: id) }
    let copy = Note(title: conflict.draft.title + " (conflict copy)", notebookIDs: [], content: content)
    library.add(copy)
    try await queue.flush()
    guard stored.notes[copy.id] != nil else { throw StorageError(message: "Couldn’t save a copy.") }
    if stored.notes[id] == nil { library.discardNote(id) }
    workingOnFolder = false
    try await folderAction("resolve_file", ["id": id])
    clearRefusal(id)
  }

  /// Serialize with saves and sync. takeStored also merges edits made during a scan.
  private func folderAction(_ command: String, _ input: [String: String]) async throws {
    guard !workingOnFolder, !sync.isRunning else { throw StorageError(message: "Wait for the current update to finish.") }
    workingOnFolder = true
    defer { workingOnFolder = false }
    guard command == "resolve_file" || conflicts.isEmpty else { throw StorageError(message: "Resolve the file conflict first.") }
    try await queue.flush()
    if command != "resolve_file", let problem { throw StorageError(message: problem) }
    var result: Result<Void, Error>?
    queue.add(.folders) { [self] in
      do {
        let _: Bool = try await file.call(command, input)
        try await takeStored()
        result = .success(())
      } catch { result = .failure(error) }
    }
    do { while result == nil { try await queue.flush() } }
    catch { queue.remove(.folders); throw error }
    try result!.get()
  }
}
