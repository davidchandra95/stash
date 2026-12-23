import Foundation

public struct SpeechModel: Decodable, Identifiable, Sendable {
  public let id: String
  public let bytes: Int
  public let installed: Bool
}

public struct SpeechProgress: Decodable, Sendable {
  public let phase: String
  public let seconds: Int
  public let level: Double
  public let downloaded: Int
  public let transcript: String?
  public let error: String?
}

extension Storage {
  public func speechModels() async throws -> [SpeechModel] {
    try await file.call("dictation", ["action": "models", "session": "models", "model": "", "language": ""])
  }
  public func startSpeech(_ session: String, model: String, language: String, download: Bool) async throws {
    let _: Bool = try await file.call("dictation", ["action": download ? "download" : "record", "session": session, "model": model, "language": language])
  }
  public func removeSpeechModel(_ model: String) async throws {
    let _: Bool = try await file.call("dictation", ["action": "remove", "session": "remove", "model": model, "language": ""])
  }
  public enum SpeechAction: String { case progress, stop, cancel }
  public func speech(_ session: String, _ action: SpeechAction) async throws -> SpeechProgress {
    try await file.call("dictation", ["action": action.rawValue, "session": session, "model": "", "language": ""])
  }
}
