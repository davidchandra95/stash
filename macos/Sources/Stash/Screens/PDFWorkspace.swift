import PDFKit
import StashStorage
import SwiftUI

struct PDFShelf: View {
  let app: AppModel

  var body: some View {
    StashScrollView {
      VStack(alignment: .leading, spacing: 16) {
        HStack(spacing: 10) {
          IconButton(title: "Back to notes", symbol: "arrow-left") { app.pdfs.showingLibrary = false }
          PageTitle("PDFs")
          Spacer()
          Button { app.choosePDF() } label: {
            Label(app.pdfs.importing ? "Importing…" : "Import PDF", icon: "plus")
          }
          .buttonStyle(BlockButtonStyle(isPrimary: true)).disabled(app.pdfs.importing)
        }
        Text("PDFs stay on this Mac. Companion notes sync like other notes.")
          .font(.system(size: 14)).foregroundStyle(Color.secondaryInk)
        if let problem = app.pdfs.problem {
          Text(problem).foregroundStyle(Color.late)
          Button("Retry") { Task { await app.refreshPDFs() } }.buttonStyle(BlockButtonStyle())
        } else if app.pdfs.library.documents.isEmpty {
          EmptyMessage(title: "No PDFs yet", message: "Import a PDF to read it and take notes alongside it.")
        } else {
          LazyVStack(spacing: 2) {
            ForEach(app.pdfs.library.documents) { item in
              Button { app.openPDF(item) } label: {
                HStack(spacing: 14) {
                  Icon("file-text", size: 22).frame(width: 42, height: 48).background(Color.fill, in: .rect(cornerRadius: 9))
                  VStack(alignment: .leading, spacing: 5) {
                    Text(item.name).font(.system(size: 16, weight: .semibold)).lineLimit(1).truncationMode(.middle)
                    Text(ByteCountFormatter.string(fromByteCount: item.size, countStyle: .file))
                      .font(.system(size: 13)).foregroundStyle(Color.secondaryInk)
                  }
                  Spacer()
                  if let id = app.pdfs.library.companions[item.id], app.library.note(id)?.isTrashed == false {
                    Icon("notebook-pen", size: 16).help("Has a companion note")
                  }
                  Text(item.unavailable ? "File unavailable" : "Page \(item.reading.page)")
                    .font(.system(size: 14)).monospacedDigit().foregroundStyle(item.unavailable ? Color.late : .secondaryInk)
                  Icon("chevron-right", size: 15).foregroundStyle(Color.secondaryInk)
                }
                .padding(12)
              }
              .buttonStyle(RowButtonStyle()).help(item.name)
              Divider().overlay(Color.line)
            }
          }
        }
      }
      .padding(28).frame(maxWidth: 1100).frame(maxWidth: .infinity)
    }
  }
}

struct PDFWorkspace: View {
  let app: AppModel
  let reader: PDFReader
  @State private var initial: CGFloat?
  @FocusState private var resizing: Bool
  @State private var page = ""
  @FocusState private var editingPage: Bool
  @FocusState private var finding: Bool

  var body: some View {
    GeometryReader { geometry in
      let width = geometry.size.width
      let compact = width < 728 && app.pdfNote != nil
      let noteOnly = compact && app.pdfs.compactNote
      VStack(spacing: 0) {
        header(compact)
        if !app.isFocusMode, app.tabs.count + app.pdfs.tabs.count > 1 { TabRow(app: app) }
        Divider().overlay(Color.line)
        if reader.showsFind { findBar }
        HStack(spacing: 0) {
          let split = min(max(360, (width - 8) * app.pdfs.fraction), max(360, width - 368))
          canvas
            .frame(width: app.pdfNote == nil || compact ? width : split)
            .frame(width: noteOnly ? 0 : nil).clipped().accessibilityHidden(noteOnly)
          if let note = app.pdfNote {
            if !compact { divider(width - 8, split) }
            NoteScreen(app: app, note: note)
              .frame(width: compact ? width : max(0, width - split - 8))
              .frame(width: compact && !noteOnly ? 0 : nil).clipped().accessibilityHidden(compact && !noteOnly)
          }
        }
        .frame(maxHeight: .infinity)
      }
    }
    .onChange(of: reader.position.page, initial: true) { if !editingPage { page = "\(reader.position.page)" } }
    .onChange(of: editingPage) { if !editingPage { page = "\(reader.position.page)" } }
    .onChange(of: reader.showsFind) { if reader.showsFind { app.pdfs.compactNote = false; finding = true } }
  }

  @ViewBuilder private var canvas: some View {
    if let error = reader.error {
      VStack {
        EmptyMessage(title: "Can’t open this PDF", message: error)
        Button("Import PDF…") { app.choosePDF() }.buttonStyle(BlockButtonStyle())
      }
      .frame(maxHeight: .infinity)
    } else {
      PDFCanvas(reader: reader)
        .overlay { if reader.count == 0 { ProgressView().controlSize(.small) } }
    }
  }

  private func header(_ compact: Bool) -> some View {
    @Bindable var desk = app.pdfs
    return HStack(spacing: 4) {
      IconButton(title: "Back to PDFs", symbol: "arrow-left") { app.leavePDF() }
      if compact {
        Tabs("Pane", selection: $desk.compactNote, [false: "PDF", true: "Notes"])
      } else {
        Text(reader.item.name).font(.system(size: 15, weight: .semibold)).lineLimit(1)
          .truncationMode(.middle).help(reader.item.name)
      }
      Spacer(minLength: 2)
      if reader.count > 0 {
        if !compact || !desk.compactNote {
          if let outline = reader.view.document?.outlineRoot, outline.numberOfChildren > 0 {
            Dropdown(width: 280) { outlineChoices(outline) } label: {
              Icon("list-tree").frame(width: 32, height: 36).contentShape(.rect)
            }.accessibilityLabel("Contents").help("Contents")
          }
          navigation
          Dropdown(width: 180) { zoomChoices } label: { MenuPill(title: zoomLabel) }.fixedSize()
          IconButton(title: app.commandHelp("Find in PDF", .find), symbol: "search", isOn: reader.showsFind) {
            if reader.showsFind { dismissFind() } else { reader.showsFind = true }
          }
          IconButton(title: "Add page reference", symbol: "bookmark") { Task { await app.pdfAction(.reference) } }
            .disabled(busy)
          IconButton(title: "Add selected quote to note", symbol: "quote", isOn: reader.hasSelection) { Task { await app.pdfAction(.quote) } }
            .disabled(busy || !reader.hasSelection).opacity(reader.hasSelection ? 1 : 0.4)
        }
      }
      if app.pdfNote != nil {
        IconButton(title: "Hide companion note", symbol: "panel-right", isOn: true) { app.hidePDFNote() }
      } else if reader.count > 0 || app.pdfs.library.companions[reader.item.id] != nil {
        Button { Task { await app.pdfAction(.takeNotes) } } label: {
          Label(companionTitle, icon: "notebook-pen")
        }
        .buttonStyle(BlockButtonStyle()).fixedSize().disabled(busy)
      }
      IconButton(title: app.isFocusMode ? "Leave focus mode" : "Focus mode", symbol: app.isFocusMode ? "minimize-2" : "maximize-2") {
        app.isFocusMode.toggle()
      }
    }
    .padding(.horizontal, 12).frame(height: 48)
  }

  private var busy: Bool { app.pdfs.busy || app.storage?.sync.isRunning == true }
  private var companionTitle: String {
    guard let id = app.pdfs.library.companions[reader.item.id], let note = app.library.note(id) else { return "Take notes" }
    return note.isTrashed ? "Note in Trash" : "Show notes"
  }

  private var navigation: some View {
    HStack(spacing: 0) {
      IconButton(title: "Previous page", symbol: "chevron-left") { reader.go(reader.position.page - 1) }
        .disabled(reader.position.page <= 1)
      TextField("Page", text: $page).textFieldStyle(.plain).multilineTextAlignment(.center)
        .frame(width: 42, height: 28).background(Color.fill, in: .rect(cornerRadius: 7)).focused($editingPage)
        .onSubmit {
          if let number = Int(page) { reader.go(number) }
          editingPage = false
          page = "\(reader.position.page)"
        }
      Text(" / \(reader.count)").foregroundStyle(Color.secondaryInk).fixedSize()
      IconButton(title: "Next page", symbol: "chevron-right") { reader.go(reader.position.page + 1) }
        .disabled(reader.position.page >= reader.count)
    }.font(.system(size: 14)).monospacedDigit()
  }

  private var zoomLabel: String {
    switch reader.position.zoom {
    case .scale: "\(Int((reader.scale * 100).rounded()))%"
    case .width: "Fit width"
    case .page: "Fit page"
    case .height: "Fit height"
    }
  }
  private var zoomChoices: [MenuChoice] {
    let options: [(String, PDFZoom)] = [("Fit width", .width), ("Fit page", .page), ("Fit height", .height)]
    return [
      MenuChoice("Zoom in", "plus") { reader.zoom(.scale(min(5, max(0.25, reader.scale * 1.25)))) },
      MenuChoice("Zoom out", "minus") { reader.zoom(.scale(min(5, max(0.25, reader.scale / 1.25)))) },
    ] + (options + [50, 75, 100, 125, 150, 200].map { ("\($0)%", .scale(Double($0) / 100)) }).map { title, zoom in
      MenuChoice(title, "maximize-2", selected: reader.position.zoom == zoom) { reader.zoom(zoom) }
    }
  }
  private func outlineChoices(_ parent: PDFOutline) -> [MenuChoice] {
    (0..<parent.numberOfChildren).compactMap { index in
      guard let child = parent.child(at: index) else { return nil }
      let name = child.label ?? "Section \(index + 1)"
      let destination = child.destination ?? (child.action as? PDFActionGoTo)?.destination
      let jump = MenuChoice(name, "bookmark", enabled: destination != nil) {
        if let destination { reader.view.go(to: destination) }
      }
      if child.numberOfChildren > 0 {
        return .group(name, "list-tree") { (destination == nil ? [] : [jump]) + outlineChoices(child) }
      }
      return jump
    }
  }

  private var findBar: some View {
    @Bindable var reader = reader
    return HStack(spacing: 8) {
      Icon("search", size: 16)
      TextField("Find in PDF", text: $reader.query).textFieldStyle(.plain).focused($finding)
        .onSubmit { reader.moveMatch(NSEvent.modifierFlags.contains(.shift) ? -1 : 1) }
        .onExitCommand { dismissFind() }
      if reader.searching { ProgressView().controlSize(.small) }
      if !reader.query.isEmpty {
        Text(reader.matches.isEmpty ? (reader.searching ? "Searching…" : "No matches") : "\(reader.match + 1) of \(reader.matches.count)")
          .foregroundStyle(Color.secondaryInk).monospacedDigit()
      }
      IconButton(title: "Previous match", symbol: "chevron-up") { reader.moveMatch(-1) }
      IconButton(title: "Next match", symbol: "chevron-down") { reader.moveMatch(1) }
      IconButton(title: "Close search", symbol: "x", action: dismissFind)
    }
    .font(.system(size: 14)).padding(.horizontal, 16).frame(height: 42)
    .overlay(alignment: .bottom) { Divider().overlay(Color.line) }
  }
  private func dismissFind() { reader.query = ""; reader.showsFind = false }

  private func divider(_ available: CGFloat, _ split: CGFloat) -> some View {
    func move(_ to: CGFloat) {
      app.pdfs.fraction = max(360, min(available - 360, to)) / available
      UserDefaults.standard.set(app.pdfs.fraction, forKey: "pdf.split." + reader.item.id)
    }
    return Rectangle().fill(resizing ? Color.accent : .line).frame(width: 1)
      .frame(width: 8).contentShape(.rect).pointerStyle(.frameResize(position: .trailing))
      .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .global).onChanged { drag in
        if initial == nil { initial = split }
        move((initial ?? split) + drag.translation.width)
      }.onEnded { _ in initial = nil })
      .focusable().focused($resizing)
      .onKeyPress(.leftArrow) { move(split - 20); return .handled }
      .onKeyPress(.rightArrow) { move(split + 20); return .handled }
      .onKeyPress(.home) { move(360); return .handled }
      .onKeyPress(.end) { move(available - 360); return .handled }
      .accessibilityLabel("PDF pane width")
      .accessibilityAdjustableAction { move(split + ($0 == .increment ? 20 : -20)) }
  }
}

private struct PDFCanvas: NSViewRepresentable {
  let reader: PDFReader
  func makeNSView(context: Context) -> PDFView {
    DispatchQueue.main.async { reader.reflow() }
    return reader.view
  }
  func updateNSView(_ view: PDFView, context: Context) {}
}
