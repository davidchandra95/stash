import Foundation
import StashCore
import StashDocument

/// Why the library didn't do what was asked, in words for the person using it.
public struct StorageError: Error, Equatable, LocalizedError {
  public let message: String
  var code: String? = nil
  /// The file itself failed, for example on a full disk. Otherwise this one record was refused.
  public var isFile: Bool { message.hasPrefix(Self.prefix) }
  private static let prefix = "Storage error"
  /// Without the marks the library puts in front for programs.
  public var errorDescription: String? {
    for mark in ["Storage error: ", "REVISION_CONFLICT: "] where message.hasPrefix(mark) { return String(message.dropFirst(mark.count)) }
    return message
  }
}

/// A library folder, read and written by the shared Rust storage away from the main thread.
/// Only one app at a time can have it open.
public final class LibraryFile: @unchecked Sendable {
  public let folder: URL
  private let library: OpaquePointer
  private let queue = DispatchQueue(label: "local.upnote2.native.library", qos: .userInitiated)
  /// For calls that wait for a server, so that saving goes on meanwhile.
  private let network = DispatchQueue(label: "local.upnote2.native.sync", qos: .utility)

  public init(folder: URL) {
    self.folder = folder
    // Swift strings are always valid UTF-8, the only thing it can refuse.
    library = stash_open(folder.path(percentEncoded: false))!
  }
  /// Every call holds on to this object, so none is running here.
  deinit { stash_close(library) }

  /// Runs one call. The input is made and the reply read on the same background queue.
  func call<Reply>(
    _ name: String, _ input: @escaping () throws -> Data = { Data() }, usesNetwork: Bool = false, reply read: @escaping (Data) throws -> Reply
  ) async throws -> Reply {
    try await withCheckedThrowingContinuation { continuation in
      (usesNetwork ? network : queue).async { [self] in continuation.resume(with: Result { try read(send(name, input())) }) }
    }
  }
  func call<Reply: Decodable>(_ name: String, _ input: some Encodable, usesNetwork: Bool = false) async throws -> Reply {
    try await call(name, { try JSONEncoder().encode(input) }, usesNetwork: usesNetwork, reply: Self.decode)
  }
  func call<Reply: Decodable>(_ name: String, usesNetwork: Bool = false) async throws -> Reply {
    try await call(name, usesNetwork: usesNetwork, reply: Self.decode)
  }

  private func send(_ name: String, _ input: Data) -> Data {
    var length = 0
    let reply = input.withUnsafeBytes { stash_call(library, name, $0.bindMemory(to: UInt8.self).baseAddress, input.count, &length) }
    return Data(bytesNoCopy: reply, count: length, deallocator: .custom { pointer, length in
      stash_free(pointer.assumingMemoryBound(to: UInt8.self), length)
    })
  }
  static func decode<Reply: Decodable>(_ data: Data) throws -> Reply {
    let envelope = try JSONDecoder().decode(Envelope<Reply>.self, from: data)
    guard let reply = envelope.ok else { throw StorageError(message: envelope.error ?? "Storage error: No reply.", code: envelope.code) }
    return reply
  }
  /// A note's content, which has its own reader that checks it against the note format.
  func content(of id: String) async throws -> Node { try await loadedNote(id).content }

  func loadedNote(_ id: String) async throws -> (record: NoteRecord, content: Node, markdown: MarkdownSource?) {
    try await call("note", { try JSONEncoder().encode(["id": id]) }) { data in
      let reply = try JSONValue(data: data)
      guard let content = reply["ok"]?["content"] else {
        throw StorageError(message: reply["error"]?.string ?? "Storage error: The note has no content.")
      }
      let record: NoteRecord = try Self.decode(data)
      let doc = try Node(json: content)
      return (record, doc, try MarkdownSource(record, doc))
    }
  }
}

private struct Envelope<Reply: Decodable>: Decodable {
  let ok: Reply?
  let error: String?
  let code: String?
}
