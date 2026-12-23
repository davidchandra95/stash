import Foundation
import StashDocument
import StashModel

public enum PDFZoom: Codable, Equatable, Sendable {
  case width, page, height, scale(Double)

  public init(from decoder: Decoder) throws {
    let value = try decoder.singleValueContainer()
    if let scale = try? value.decode(Double.self), (0.25...5).contains(scale) {
      self = .scale(scale)
    } else {
      switch try value.decode(String.self) {
      case "width": self = .width
      case "page": self = .page
      case "height": self = .height
      default: throw DecodingError.dataCorruptedError(in: value, debugDescription: "Invalid PDF zoom")
      }
    }
  }

  public func encode(to encoder: Encoder) throws {
    var value = encoder.singleValueContainer()
    switch self {
    case .width: try value.encode("width")
    case .height: try value.encode("height")
    case .page: try value.encode("page")
    case .scale(let scale): try value.encode(scale)
    }
  }
}

public struct PDFReading: Codable, Equatable, Sendable {
  public var page: Int, x: Double, y: Double, zoom: PDFZoom
  public init(page: Int = 1, x: Double = 0, y: Double = 0, zoom: PDFZoom = .width) {
    (self.page, self.x, self.y, self.zoom) = (page, x, y, zoom)
  }
}

public struct ManagedPDF: Identifiable, Decodable, Sendable {
  public let id: String, name: String, fingerprint: String, size: Int64, unavailable: Bool
  public var reading: PDFReading
}

public struct PDFLibrary: Decodable, Sendable {
  public var documents: [ManagedPDF] = []
  public var companions: [String: String] = [:]
  public init() {}
}

extension Storage {
  public func listPDFs() async throws -> PDFLibrary { try await file.call("list_pdfs") }

  public func importPDF(_ url: URL) async throws -> ManagedPDF {
    try await file.call("import_pdf", ["path": url.path(percentEncoded: false)])
  }

  public func pdfURL(_ id: String) async throws -> URL {
    let path: String = try await file.call("pdf_path", ["id": id])
    return URL(filePath: path)
  }

  /// The Rust transaction creates both the ordinary note and its unique association.
  /// Leave any existing open draft and undo history alone.
  public func ensureCompanion(for id: String) async throws -> String {
    guard await save(), !sync.isRunning else {
      throw StorageError(message: problem ?? "Please wait for sync to finish.")
    }
    let record: NoteRecord = try await file.call("ensure_pdf_companion", ["id": id])
    if library.note(record.id) == nil {
      let note = Note(record, progress: nil)
      stored.notes[note.id] = StoredNote(revision: record.revision, note: note)
      library.storedNotes.insert(note.id)
      library.add(note)
    }
    try await load(record.id)
    return record.id
  }
}
