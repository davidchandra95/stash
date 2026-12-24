import PDFKit
import StashStorage
import SwiftUI

struct PDFShelf: View {
  let app: AppModel

  var body: some View {
    StashScrollView {
      VStack(alignment: .leading, spacing: 16) {
        HStack(spacing: Spacing.pageActions) {
          IconButton(title: "Back to notes", symbol: "arrow-left") { app.pdfs.showingLibrary = false }
          PageTitle("PDFs")
          Spacer()
          Button { app.choosePDF() } label: {
            Label(app.pdfs.importing ? "Importing…" : "Import PDF", icon: "plus")
          }
          .buttonStyle(BlockButtonStyle(isPrimary: true)).disabled(app.pdfs.importing)
        }
        Text("PDFs stay on this Mac. Companion notes sync like other notes.")
          .font(.interface(size: 14)).foregroundStyle(Color.secondaryInk)
        if let problem = app.pdfs.problem {
          Text(problem).font(InterfaceType.message).foregroundStyle(Color.late)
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
                    Text(item.name).font(.interface(size: 16, weight: .semibold)).lineLimit(1).truncationMode(.middle)
                    Text(ByteCountFormatter.string(fromByteCount: item.size, countStyle: .file))
                      .font(.interface(size: 13)).foregroundStyle(Color.secondaryInk)
                  }
                  Spacer()
                  if let id = app.pdfs.library.companions[item.id], app.library.note(id)?.isTrashed == false {
                    Icon("notebook-pen", size: 16).help("Has a companion note")
                  }
                  Text(item.unavailable ? "File unavailable" : "Page \(item.reading.page)")
                    .font(.interface(size: 14)).monospacedDigit().foregroundStyle(item.unavailable ? Color.late : .secondaryInk)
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
      .pageFrame(.library).frame(maxWidth: .infinity)
    }
  }
}

private extension AppModel {
  var pdfActionsBusy: Bool { pdfs.busy || storage?.sync.isRunning == true }
  func compactPDF(width: CGFloat) -> Bool { width < 728 && pdfNote != nil }
}

struct PDFBar: View {
  let app: AppModel
  let reader: PDFReader

  var body: some View {
    GeometryReader { geometry in
      let compact = app.compactPDF(width: geometry.size.width)
      if app.isFocusMode && !compact { FocusBar(app: app) }
      else { header(compact, width: geometry.size.width) }
    }
    .frame(height: 56)
  }

  private func header(_ compact: Bool, width: CGFloat) -> some View {
    @Bindable var desk = app.pdfs
    let noteOnly = compact && desk.compactNote
    return HStack(spacing: Spacing.toolbar) {
      Color.clear.frame(width: 70, height: 1)
      IconButton(title: app.commandHelp("Back to PDFs", .back), symbol: "arrow-left") { app.leavePDF() }
      IconButton(title: app.commandHelp(reader.showsContents ? "Hide contents" : "Show contents", .sidebar),
                 symbol: "panel-left", isOn: reader.showsContents && !noteOnly) {
        if noteOnly { desk.compactNote = false; reader.showsContents = true }
        else { reader.showsContents.toggle() }
      }
      .disabled(reader.count == 0)
      Spacer(minLength: 0)
      if compact {
        Tabs("Pane", selection: $desk.compactNote, [false: "PDF", true: "Notes"])
        IconButton(title: "Hide companion note", symbol: "panel-right", isOn: true) { app.hidePDFNote() }
      } else if reader.count > 0 || desk.library.companions[reader.item.id] != nil {
        let paired = app.pdfNote != nil
        Button {
          if paired { app.hidePDFNote() } else { Task { await app.pdfAction(.takeNotes) } }
        } label: {
          Label(companionTitle, icon: "columns-2")
        }
        .buttonStyle(BlockButtonStyle(isRaised: !paired)).fixedSize().disabled(!paired && app.pdfActionsBusy)
        .accessibilityAddTraits(paired ? .isSelected : [])
        .help(paired ? "Hide companion note" : "Open a note beside this PDF")
      }
      IconButton(title: app.commandHelp(app.isFocusMode ? "Leave focus mode" : "Focus mode", .focus),
                 symbol: app.isFocusMode ? "minimize-2" : "maximize-2") { app.isFocusMode.toggle() }
    }
    .padding(.horizontal, 14).frame(height: 56)
    .overlay {
      Text(reader.item.name).font(InterfaceType.documentTitle).lineLimit(1).truncationMode(.middle)
        .frame(maxWidth: max(60, width - (compact ? 488 : 424))).help(reader.item.name)
    }
    .background { WindowHandle().background(Color.paper) }
  }

  private var companionTitle: String {
    if let id = app.pdfs.library.companions[reader.item.id], app.library.note(id)?.isTrashed == true { return "Note in Trash" }
    return "Note beside"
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
      let compact = app.compactPDF(width: width)
      let noteOnly = compact && app.pdfs.compactNote
      VStack(spacing: 0) {
        if reader.showsFind { findBar }
        HStack(spacing: 0) {
          let split = min(max(360, (width - 8) * app.pdfs.fraction), max(360, width - 368))
          let pdfWidth = app.pdfNote == nil || compact ? width : split
          readingPane(width: pdfWidth)
            .frame(width: pdfWidth)
            .frame(width: noteOnly ? 0 : nil).clipped().accessibilityHidden(noteOnly)
          if let note = app.pdfNote {
            if !compact { divider(width - 8, split) }
            NoteScreen(app: app, note: note)
              .frame(width: compact ? width : max(0, width - split - 8))
              .frame(width: compact && !noteOnly ? 0 : nil).clipped().accessibilityHidden(compact && !noteOnly)
          }
        }
        .frame(maxHeight: .infinity)
        .pageReveal(on: app.pdfs.compactNote)
      }
    }
    .onChange(of: reader.position.page, initial: true) { if !editingPage { page = "\(reader.position.page)" } }
    .onChange(of: editingPage) { if !editingPage { page = "\(reader.position.page)" } }
    .onChange(of: reader.showsFind) { if reader.showsFind { app.pdfs.compactNote = false; finding = true } }
  }

  @ViewBuilder private func readingPane(width: CGFloat) -> some View {
    if let error = reader.error {
      VStack {
        EmptyMessage(title: "Can’t open this PDF", message: error)
        Button("Import PDF…") { app.choosePDF() }.buttonStyle(BlockButtonStyle())
      }
      .frame(maxHeight: .infinity)
    } else {
      // A narrow split keeps the document wide enough to read. The list floats
      // over it until a destination is chosen or the user clicks outside.
      let floating = width < 640
      let sidebar: CGFloat = reader.showsContents && !floating ? min(280, width - 360) : 0
      HStack(spacing: 0) {
        if sidebar > 0 { PDFContents(reader: reader).frame(width: sidebar) }
        PDFCanvas(reader: reader).clipped()
          .overlay(alignment: .bottom) {
            if reader.count > 0 { tools(width: width - sidebar).padding(.bottom, Spacing.dockBottom) }
          }
          .overlay { if reader.count == 0 { ProgressView().controlSize(.small) } }
      }
      .overlay(alignment: .leading) {
        if reader.showsContents && floating {
          ZStack(alignment: .leading) {
            Button { reader.showsContents = false } label: { Color.clear.contentShape(.rect) }
              .buttonStyle(.stashPlain).focusable(false).accessibilityLabel("Close contents")
            PDFContents(reader: reader, dismissOnJump: true).frame(width: 260)
          }
        }
      }
    }
  }


  private func tools(width: CGFloat) -> some View {
    let wide = width >= 550
    return HStack(spacing: 2) {
      tool("Previous page", "chevron-left", enabled: reader.position.page > 1) { reader.go(reader.position.page - 1) }
      TextField("Page", text: $page).textFieldStyle(.plain).multilineTextAlignment(.center)
        .frame(width: 40, height: 28).background(.white.opacity(0.13), in: .rect(cornerRadius: 7)).focused($editingPage)
        .accessibilityLabel("Page").onSubmit {
          if let number = Int(page) { reader.go(number) }
          editingPage = false
          page = "\(reader.position.page)"
        }
      Text(" / \(reader.count)").foregroundStyle(.white.opacity(0.8)).fixedSize()
      tool("Next page", "chevron-right", enabled: reader.position.page < reader.count) { reader.go(reader.position.page + 1) }
      separator
      if wide { tool("Zoom out", "minus") { changeZoom(0.8) } }
      Dropdown(width: 180, edge: .top) { zoomChoices } label: {
        Text(wide ? zoomLabel : "\(Int((reader.scale * 100).rounded()))%")
          .foregroundStyle(.white).padding(.horizontal, 6).frame(height: 34).contentShape(.rect)
      }
      .fixedSize().help("Zoom and fit").accessibilityLabel("Zoom, \(zoomLabel)")
      if wide { tool("Zoom in", "plus") { changeZoom(1.25) } }
      separator
      tool(app.commandHelp("Find in PDF", .find), "search", selected: reader.showsFind) {
        if reader.showsFind { dismissFind() } else { reader.showsFind = true }
      }
      tool("Add page reference", "bookmark", enabled: !app.pdfActionsBusy) { Task { await app.pdfAction(.reference) } }
      tool("Add selected quote to note", "quote", label: wide ? "Add to note" : nil,
           enabled: !app.pdfActionsBusy && reader.hasSelection) { Task { await app.pdfAction(.quote) } }
    }
    .font(.interface(size: 14, weight: .medium)).monospacedDigit().foregroundStyle(.white)
    .padding(6)
    .background {
      Capsule().fill(Color.dock)
        .shadow(color: .black.opacity(0.18), radius: 14, y: 6)
    }
    .accessibilityElement(children: .contain).accessibilityLabel("PDF tools")
  }

  private var separator: some View {
    Rectangle().fill(.white.opacity(0.2)).frame(width: 1, height: 20).padding(.horizontal, 3)
  }

  private func tool(_ title: String, _ icon: String, label: String? = nil,
                    selected: Bool = false, enabled: Bool = true, action: @escaping () -> Void) -> some View {
    Button(action: action) {
      Hoverable { hovered in
        HStack(spacing: 6) {
          Icon(icon, size: 16)
          if let label { Text(label).fontWeight(.semibold) }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, label == nil ? 0 : 10).frame(minWidth: 31, minHeight: 34)
        .background(.white.opacity(selected || hovered && enabled ? 0.16 : 0), in: .capsule)
        .contentShape(.rect)
      }
    }
    .buttonStyle(.stashPlain).focusable(false).fixedSize().disabled(!enabled).help(title).accessibilityLabel(title)
  }

  private func changeZoom(_ factor: Double) {
    reader.zoom(.scale(min(5, max(0.25, reader.scale * factor))))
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
      MenuChoice("Zoom in", "plus") { changeZoom(1.25) },
      MenuChoice("Zoom out", "minus") { changeZoom(0.8) },
    ] + (options + [50, 75, 100, 125, 150, 200].map { ("\($0)%", .scale(Double($0) / 100)) }).map { title, zoom in
      MenuChoice(title, "maximize-2", selected: reader.position.zoom == zoom) { reader.zoom(zoom) }
    }
  }
  private var findBar: some View {
    @Bindable var reader = reader
    return HStack(spacing: 8) {
      Icon("search", size: 16)
      TextField("Find in PDF", text: $reader.query).textFieldStyle(.plain).font(InterfaceType.field).focused($finding)
        .padding(.horizontal, 8).frame(height: 32).fieldOutline(isFocused: finding)
        .onSubmit { reader.moveMatch(NSEvent.modifierFlags.contains(.shift) ? -1 : 1) }
        .onExitCommand { dismissFind() }
      if reader.searching { ProgressView().controlSize(.small) }
      if !reader.query.isEmpty {
        Text(reader.matches.isEmpty ? (reader.searching ? "Searching…" : "No matches") : "\(reader.match + 1) of \(reader.matches.count)")
          .font(InterfaceType.supporting).foregroundStyle(Color.secondaryInk).monospacedDigit()
      }
      HStack(spacing: Spacing.findActions) {
        IconButton(title: "Previous match", symbol: "chevron-up") { reader.moveMatch(-1) }
        IconButton(title: "Next match", symbol: "chevron-down") { reader.moveMatch(1) }
        IconButton(title: "Close search", symbol: "x", action: dismissFind)
      }
    }
    .padding(.horizontal, 16).frame(height: 42)
    .overlay(alignment: .bottom) { Divider().overlay(Color.line) }
  }
  private func dismissFind() { reader.query = ""; reader.showsFind = false }

  private func divider(_ available: CGFloat, _ split: CGFloat) -> some View {
    func move(_ to: CGFloat) {
      app.pdfs.fraction = max(360, min(available - 360, to)) / available
      UserDefaults.standard.set(app.pdfs.fraction, forKey: "pdf.split." + reader.item.id)
    }
    return Rectangle().fill(resizing ? Color.accent : .line).frame(width: 1)
      .frame(width: 8).contentShape(.rect).pointerStyle(.columnResize)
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
