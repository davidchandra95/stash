import AppKit
import StashDocument
import StashStorage
import UniformTypeIdentifiers

@MainActor @Observable
final class PDFDesk {
  var library = PDFLibrary()
  var tabs = [String]()
  var reader: PDFReader?
  var companion: String?
  var busy = false
  var importing = false
  var problem: String?
  var showingLibrary = false
  var compactNote = false
  var fraction = 0.6

  func document(_ id: String) -> ManagedPDF? { library.documents.first { $0.id == id } }
  func owner(_ id: String) -> ManagedPDF? {
    guard let key = library.companions.first(where: { $0.value == id })?.key else { return nil }
    return document(key)
  }
}

extension AppModel {
  var pdfNote: OpenNote? {
    guard let id = pdfs.companion, noteWindows[id] == nil, library.note(id)?.isTrashed == false else { return nil }
    return openNote(id)
  }
  var readingPDF: PDFReader? {
    guard keyNoteID == nil else { return nil }
    if let note = pdfNote, let responder = window?.firstResponder as? NSView, responder.isDescendant(of: note.scroll) { return nil }
    return pdfs.reader
  }

  func refreshPDFs() async {
    guard let storage else { return }
    do {
      pdfs.library = try await storage.listPDFs()
      pdfs.problem = nil
    } catch { pdfs.problem = error.localizedDescription }
  }

  func choosePDF() {
    let panel = NSOpenPanel()
    panel.allowedContentTypes = [.pdf]
    panel.prompt = "Import"
    panel.message = "Stash keeps a local copy. The PDF stays on this Mac."
    panel.begin { [weak self] result in
      guard result == .OK, let url = panel.url else { return }
      Task { await self?.importPDF(url) }
    }
  }

  func importPDF(_ url: URL) async {
    guard let storage, !pdfs.importing else { return }
    pdfs.importing = true
    defer { pdfs.importing = false }
    let access = url.startAccessingSecurityScopedResource()
    defer { if access { url.stopAccessingSecurityScopedResource() } }
    do {
      guard await save() else { return }
      var item = try await storage.importPDF(url)
      if let previous = pdfs.document(item.id) { item.reading = previous.reading }
      pdfs.library.documents.removeAll { $0.id == item.id }
      pdfs.library.documents.insert(item, at: 0)
      openPDF(item)
    } catch { say("Couldn’t import the PDF. \(error.localizedDescription)") }
  }

  func openPDF(_ item: ManagedPDF, citation: PDFCitation? = nil, withNote: Bool = false) {
    guard let storage else { return }
    if let reader = pdfs.reader, reader.item.id == item.id, reader.error == nil {
      if let citation { reader.navigate(citation); pdfs.compactNote = false }
      return
    }
    show(.notes)
    pdfs.showingLibrary = true
    let reader = PDFReader(pdfs.document(item.id) ?? item, citation: citation)
    pdfs.reader = reader
    if !pdfs.tabs.contains(item.id) { pdfs.tabs.append(item.id) }
    let defaults = UserDefaults.standard
    let ratio = defaults.double(forKey: "pdf.split." + item.id)
    pdfs.fraction = ratio > 0 && ratio < 1 ? ratio : 0.6
    pdfs.compactNote = citation == nil && defaults.bool(forKey: "pdf.notePane." + item.id)
    reader.onPosition = { [weak self] reading in
      guard let self, let index = pdfs.library.documents.firstIndex(where: { $0.id == item.id }) else { return }
      pdfs.library.documents[index].reading = reading
      storage.rememberPDF(item.id, reading: reading)
    }
    Task { [weak self, weak reader] in
      do {
        let url = try await storage.pdfURL(item.id)
        guard let self, let reader, pdfs.reader === reader else { return }
        reader.load(url)
        if let citation, citation.page > reader.count, reader.count > 0 { say("That page is outside this PDF.") }
        if let id = pdfs.library.companions[item.id], library.note(id)?.isTrashed == false,
          withNote || defaults.bool(forKey: "pdf.notes." + item.id) {
          try await storage.load(id)
          if pdfs.reader === reader { attachPDFNote(id) }
        }
      } catch {
        guard let self, let reader, pdfs.reader === reader else { return }
        if reader.count > 0 { say(error.localizedDescription) } else { reader.error = error.localizedDescription }
      }
    }
  }

  func leavePDF() {
    guard let reader = pdfs.reader else { return }
    pdfNote?.settle()
    UserDefaults.standard.set(pdfs.compactNote, forKey: "pdf.notePane." + reader.item.id)
    reader.stop()
    pdfs.reader = nil
    pdfs.companion = nil
    isFocusMode = false
  }

  func closePDF(_ id: String) {
    pdfs.tabs.removeAll { $0 == id }
    guard pdfs.reader?.item.id == id else { return }
    leavePDF()
    if let last = pdfs.tabs.last, let item = pdfs.document(last) { openPDF(item) }
    else if let note = tabs.last { open(note) }
  }

  func hidePDFNote() {
    guard let reader = pdfs.reader else { return }
    pdfNote?.settle()
    pdfs.companion = nil
    pdfs.compactNote = false
    UserDefaults.standard.set(false, forKey: "pdf.notes." + reader.item.id)
  }

  func followPDF(_ link: String, from source: String) {
    guard let citation = PDFCitation(link: link) else { return say("This PDF link is invalid.") }
    guard let item = pdfs.document(citation.id) ?? pdfs.library.documents.first(where: { $0.fingerprint == citation.fingerprint }) else {
      return say("Import the original PDF on this Mac to open this link.")
    }
    if let reader = pdfs.reader, item.id == reader.item.id, citation.page > reader.count { return say("That page is outside this PDF.") }
    if item.fingerprint != citation.fingerprint { say("This PDF has changed. The quoted area may have moved.") }
    if keyNoteID != nil { showMain() }
    openPDF(item, citation: citation, withNote: pdfs.library.companions[item.id] == source)
  }

  enum PDFActionKind { case takeNotes, quote, reference }
  func pdfAction(_ action: PDFActionKind) async {
    guard let reader = pdfs.reader, let storage, !pdfs.busy, !storage.sync.isRunning else { return }
    let id = reader.item.id
    let capture = action == .takeNotes ? nil : reader.capture(quote: action == .quote)
    if action != .takeNotes && capture == nil { return say("Select a shorter passage to quote.") }
    pdfs.busy = true
    defer { pdfs.busy = false }
    do {
      settle()
      let noteID = try await storage.ensureCompanion(for: id)
      pdfs.library.companions[id] = noteID
      guard pdfs.reader === reader, !storage.sync.isRunning else { return }
      guard library.note(noteID)?.isTrashed == false else {
        return say("The companion note is in the Trash.", action: "Restore") { [weak self] in
          self?.library.updateNote(noteID) { $0.isTrashed = false }
          if self?.pdfs.reader === reader { self?.attachPDFNote(noteID) }
        }
      }
      if noteWindows[noteID] != nil { openInMainWindow(noteID, besidePDF: true) }
      attachPDFNote(noteID)
      guard let note = pdfNote else { return }
      pdfs.compactNote = true
      if let (source, quote) = capture {
        let editor = note.view.editor
        editor.closeUndoGroup()
        let inserted = note.view.perform({ try $0.appendCitation(source, quote: quote) }, requireHandled: true)
        editor.closeUndoGroup()
        guard inserted else { return say("Couldn’t insert that citation.") }
        note.settle()
        let capture = note.doc.child(note.doc.childCount - 2)
        // Nodes are immutable. Only the exact block that was inserted can be removed,
        // even after unrelated typing shifts it elsewhere in the document.
        func block(_ note: OpenNote) -> WritingBlock? {
          var position = 0
          for child in note.doc.content.children {
            if child === capture { return WritingBlock(note.doc, at: position) }
            position += child.nodeSize
          }
          return nil
        }
        sayCapture(quote == nil ? "Page reference added" : "Quote added") { [weak self, weak note] in
          guard let self, let note, let added = block(note) else { return }
          if pdfNote !== note { open(note.id, inNewTab: true) }
          pdfs.compactNote = true
          let end = min(added.end + 1, note.doc.content.size)
          note.view.editor.placeCursor(near: end)
          note.view.reveal(end)
          note.focus()
        } undo: { [weak self, weak note] in
          guard let self, let note, openNote(note.id) === note, let added = block(note) else {
            self?.say("This capture has been edited or removed.")
            return
          }
          note.view.editor.closeUndoGroup()
          note.view.perform { try $0.changeBlock(added, .delete) }
          note.view.editor.closeUndoGroup()
          note.settle()
        }
      } else { note.focus() }
    } catch { say(error.localizedDescription) }
  }
}
