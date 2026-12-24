import AppKit
import StashDocument
import StashStorage
import SwiftUI

extension OpenNote {
  /// Dictation uses the current caret, even if it moved while recording. Never overwrite a selection.
  func insertTranscript(_ text: String) -> Bool {
    guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
    return runWriting { edit in
      guard edit.selection.kind == .text, edit.selection.start.parent.isTextblock else { return false }
      edit.setSelection(.text(edit.doc, edit.selection.from))
      try edit.insertText(text)
      return true
    }
  }
}

/// Each open note keeps its own review text. The backend owns the single microphone session.
@MainActor @Observable
final class Dictation {
  let storage: Storage
  private(set) var models: [SpeechModel] = []
  private(set) var progress: SpeechProgress?
  private(set) var busy = false
  private(set) var reviewing = false
  var transcript = ""
  var error: String?
  @ObservationIgnored private var worker: Task<Void, Never>?
  @ObservationIgnored private var stopRequested = false

  init(_ storage: Storage) { self.storage = storage }
  func load() async {
    do { models = try await storage.speechModels() }
    catch { self.error = error.localizedDescription }
  }
  func remove(_ model: String) async {
    guard !busy else { return }
    do { try await storage.removeSpeechModel(model); await load() }
    catch { self.error = error.localizedDescription }
  }
  func stop() { stopRequested = true }
  func cancel() { worker?.cancel() }

  func start(model: String, language: String, download: Bool) {
    guard !busy else { return }
    busy = true
    stopRequested = false
    progress = nil
    error = nil
    let session = UUID().uuidString
    worker = Task {
      defer { busy = false; worker = nil; progress = nil }
      do {
        try Task.checkCancellation()
        try await storage.startSpeech(session, model: model, language: language, download: download)
        while true {
          try Task.checkCancellation()
          let action: Storage.SpeechAction = stopRequested ? .stop : .progress
          stopRequested = false
          let update = try await storage.speech(session, action)
          progress = update
          switch update.phase {
          case "installed": await load(); return
          case "review":
            transcript = update.transcript ?? ""
            reviewing = true
            return
          case "failed": error = update.error ?? "Dictation failed."; return
          case "cancelled": return
          default: try await Task.sleep(for: .milliseconds(120))
          }
        }
      } catch {
        _ = try? await storage.speech(session, .cancel)
        if !Task.isCancelled { self.error = error.localizedDescription }
      }
    }
  }
}

struct DictationPanel: View {
  let note: OpenNote
  @Bindable var session: Dictation
  @AppStorage("writing.speech.model") private var model = "small"
  @AppStorage("writing.speech.language") private var language = "auto"
  @State private var confirmRemoval = false
  private var selected: SpeechModel? { session.models.first { $0.id == model } }
  private var languages: [(String, String)] { [("auto", "Auto"), ("en", "English"), ("id", "Bahasa Indonesia")] }

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack {
        Icon("mic", size: 16)
        Text(session.reviewing ? "Review dictation" : "On-device dictation").fontWeight(.semibold)
        Spacer()
        IconButton(title: "Close", symbol: "x") { close() }
      }
      if session.reviewing {
        TextEditor(text: $session.transcript).font(.interface(size: 16)).scrollContentBackground(.hidden)
          .background(ScrollbarInstaller(forTextEditor: true))
          .frame(minHeight: 70, maxHeight: 130).padding(6).background(Color.raisedFill, in: .rect(cornerRadius: 9))
        HStack {
          Button("Copy") {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(session.transcript, forType: .string)
          }.actionPointer()
          Spacer()
          Button("Insert at cursor") {
            if note.insertTranscript(session.transcript) { close() }
            else { session.error = "Click in the note where you want to insert the text." }
          }.actionPointer().disabled(session.transcript.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
      } else if session.busy {
        status
      } else {
        HStack(spacing: 12) {
          Dropdown(width: 178) {
            session.models.map { item in
              MenuChoice(item.id.capitalized + " · " + size(item), "audio-lines", selected: model == item.id) { model = item.id }
            }
          } label: {
            HStack(spacing: 4) { Text(model.capitalized); Icon("chevron-down", size: 14) }
          }.accessibilityLabel("Speech model")
          Dropdown(width: 224) {
            languages.map { id, title in MenuChoice(title, "messages-square", selected: language == id) { language = id } }
          } label: {
            HStack(spacing: 4) { Text(languages.first { $0.0 == language }?.1 ?? "Auto"); Icon("chevron-down", size: 14) }
          }.accessibilityLabel("Language")
          Spacer(minLength: 0)
          if selected?.installed == true {
            IconButton(title: "Remove downloaded model", symbol: "trash") { confirmRemoval = true }
          }
        }
        if let selected {
          Text(selected.installed ? "Audio stays on this Mac. Record up to 5 minutes." : "Download the speech model once to dictate offline.")
            .foregroundStyle(Color.secondaryInk).font(.interface(size: 13))
          Button(selected.installed ? "Start recording" : "Download \(size(selected))") {
            session.start(model: model, language: language, download: !selected.installed)
          }.buttonStyle(BlockButtonStyle(isPrimary: true))
        }
      }
      if let error = session.error { Text(error).foregroundStyle(Color.late).fixedSize(horizontal: false, vertical: true) }
    }
    .font(.interface(size: 14)).foregroundStyle(Color.ink)
    .padding(.horizontal, 16).padding(.top, 6).padding(.bottom, 14)
    .frame(maxWidth: 420).floating(radius: 16).padding(.horizontal, 12)
    .task { await session.load() }
    .onDisappear { session.cancel() }
    .confirmationDialog("Remove the downloaded speech model?", isPresented: $confirmRemoval) {
      Button("Remove model", role: .destructive) { Task { await session.remove(model) } }
    }
  }
  private func size(_ model: SpeechModel) -> String { ByteCountFormatter.string(fromByteCount: Int64(model.bytes), countStyle: .file) }
  private func close() {
    session.cancel()
    note.dictation = nil
    note.view.focus()
  }
  @ViewBuilder private var status: some View {
    let update = session.progress
    switch update?.phase {
    case "recording":
      HStack(spacing: 12) {
        Circle().fill(Color.late).frame(width: 9, height: 9)
        let seconds = update?.seconds ?? 0
        Text(String(format: "%d:%02d", seconds / 60, seconds % 60)).monospacedDigit()
        ProgressView(value: min(1, (update?.level ?? 0) * 6)).accessibilityLabel("Microphone level")
        Button("Stop") { session.stop() }.actionPointer()
      }
    case "downloading":
      ProgressView("Downloading speech model", value: Double(update?.downloaded ?? 0), total: Double(selected?.bytes ?? 1))
    default:
      HStack {
        ProgressView().controlSize(.small)
        Text(update?.phase == "transcribing" ? "Transcribing on this Mac…" : "Preparing…")
      }
    }
  }
}
