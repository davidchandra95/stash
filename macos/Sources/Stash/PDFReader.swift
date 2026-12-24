import AppKit
import PDFKit
import StashDocument
import StashEditor
import StashStorage
import SwiftUI

/// Only navigate within the document. A PDF cannot open a URL, run a script or launch another file.
final class ReadingView: PDFView {
  var resized: (() -> Void)?
  override func perform(_ action: PDFAction) {
    if let destination = (action as? PDFActionGoTo)?.destination { go(to: destination) }
  }
  override func setFrameSize(_ newSize: NSSize) {
    let changed = frame.size != newSize
    // The scroll view adjusts its origin inside super. Freeze the old reading
    // position before those notifications, then restore after layout.
    if changed { resized?() }
    super.setFrameSize(newSize)
  }
}

@MainActor @Observable
final class PDFReader: NSObject, @MainActor PDFDocumentDelegate {
  let item: ManagedPDF
  let view = ReadingView()
  private(set) var position: PDFReading
  private(set) var count = 0
  private(set) var scale = 1.0
  private(set) var hasSelection = false
  var error: String?
  var showsContents = false
  var showsFind = false
  var query = "" { didSet { if query != oldValue { search() } } }
  private(set) var matches = [PDFSelection]()
  private(set) var match = 0
  private(set) var searching = false
  var onPosition: ((PDFReading) -> Void)?
  @ObservationIgnored private var restoring = false
  @ObservationIgnored private var layoutTask: Task<Void, Never>?
  @ObservationIgnored private var searchTask: Task<Void, Never>?
  @ObservationIgnored private var clearFlash: Task<Void, Never>?
  @ObservationIgnored private var flash: [PDFAnnotation] = []
  @ObservationIgnored private var pending: PDFCitation?
  private var scroll: NSScrollView? { view.documentView?.enclosingScrollView }
  private static let pixelsPerPoint = 96.0 / 72

  init(_ item: ManagedPDF, citation: PDFCitation? = nil) {
    self.item = item
    position = item.reading
    pending = citation
    super.init()
    view.displayMode = .singlePageContinuous
    view.displayDirection = .vertical
    view.displayBox = .cropBox
    view.autoScales = false
    view.minScaleFactor = 0.05
    view.maxScaleFactor = 12
    view.backgroundColor = .windowBackgroundColor
    view.resized = { [weak self] in self?.reflow() }
  }

  func load(_ url: URL) {
    guard let document = PDFDocument(url: url) else { error = "This file couldn’t be read as a PDF."; return }
    guard !document.isEncrypted else { error = "Password-protected PDFs aren’t supported."; return }
    guard document.pageCount > 0 else { error = "This PDF has no readable pages."; return }
    count = document.pageCount
    position.page = max(1, min(position.page, count))
    document.delegate = self
    view.document = document
    let center = NotificationCenter.default
    scroll?.useStashScrollbars()
    // Leave enough scroll range to read the last line above the floating tools.
    scroll?.automaticallyAdjustsContentInsets = false
    scroll?.contentInsets.bottom = 76
    if let clip = scroll?.contentView {
      clip.postsBoundsChangedNotifications = true
      center.addObserver(self, selector: #selector(scrolled), name: NSView.boundsDidChangeNotification, object: clip)
    }
    center.addObserver(self, selector: #selector(selectionChanged), name: .PDFViewSelectionChanged, object: view)
    center.addObserver(self, selector: #selector(scaleChanged), name: .PDFViewScaleChanged, object: view)
    reflow()
  }

  func stop() {
    scrolled()
    layoutTask?.cancel()
    searchTask?.cancel()
    clearFlash?.cancel()
    NotificationCenter.default.removeObserver(self)
    view.resized = nil
    view.document?.delegate = nil
    view.document?.cancelFindString()
    view.document = nil
    onPosition = nil
  }

  /// Use the top visible page, including the page's intrinsic rotation. PDFKit handles
  /// the transform from page space to the scroll view's displayed coordinates.
  private func rect(_ page: PDFPage, in clip: NSClipView) -> CGRect {
    clip.convert(view.convert(page.bounds(for: view.displayBox), from: page), from: view).standardized
  }

  @objc func scrolled() {
    guard !restoring, view.window != nil, let clip = scroll?.contentView, let document = view.document,
      clip.bounds.width > 0, clip.bounds.height > 0,
      let page = view.visiblePages.first(where: { rect($0, in: clip).intersects(clip.bounds) }) else { return }
    let displayed = rect(page, in: clip)
    guard displayed.width > 0, displayed.height > 0 else { return }
    let left = clip.bounds.minX - displayed.minX
    let top = clip.isFlipped ? clip.bounds.minY - displayed.minY : displayed.maxY - clip.bounds.maxY
    let pageIndex = document.index(for: page)
    guard pageIndex < count else { return }
    let reading = PDFReading(page: pageIndex + 1, x: min(1, max(0, left / displayed.width)),
                             y: min(1, max(0, top / displayed.height)), zoom: position.zoom)
    if reading.page != position.page || abs(reading.x - position.x) > 0.00001 || abs(reading.y - position.y) > 0.00001 {
      position = reading
      onPosition?(reading)
    }
  }

  @objc private func selectionChanged() { hasSelection = !(view.currentSelection?.string?.isEmpty ?? true) }
  @objc private func scaleChanged() {
    guard !restoring else { return }
    scale = min(5, max(0.25, view.scaleFactor / Self.pixelsPerPoint))
    position.zoom = .scale(scale)
    scrolled()
    onPosition?(position)
  }

  func zoom(_ zoom: PDFZoom) {
    scrolled()
    position.zoom = zoom
    onPosition?(position)
    reflow()
  }

  func go(_ number: Int) {
    guard (1...count).contains(number) else { return }
    position = PDFReading(page: number, zoom: position.zoom)
    onPosition?(position)
    reflow()
  }

  func reflow() {
    guard view.document != nil else { return }
    restoring = true
    layoutTask?.cancel()
    layoutTask = Task { [weak self] in
      await Task.yield()
      guard !Task.isCancelled, let self, view.bounds.width > 1, view.bounds.height > 1, view.window != nil else { return }
      if let citation = pending, citation.page <= count {
        position = PDFReading(page: citation.page, zoom: position.zoom)
      }
      guard let page = view.document?.page(at: position.page - 1) else { restoring = false; return }
      let bounds = page.bounds(for: view.displayBox)
      let rotated = abs(page.rotation) % 180 == 90
      let width = (view.bounds.width - 24) / max(1, rotated ? bounds.height : bounds.width)
      let height = (view.bounds.height - 16) / max(1, rotated ? bounds.width : bounds.height)
      let factor: Double
      switch position.zoom {
      case .width: factor = width
      case .height: factor = height
      case .page: factor = min(width, height)
      case .scale(let value): factor = value * Self.pixelsPerPoint
      }
      view.scaleFactor = max(view.minScaleFactor, min(view.maxScaleFactor, factor))
      scale = view.scaleFactor / Self.pixelsPerPoint
      view.layoutDocumentView()
      view.layoutSubtreeIfNeeded()
      view.go(to: page)
      await Task.yield()
      guard !Task.isCancelled else { return }
      if let scroll, let content = scroll.documentView {
        let clip = scroll.contentView
        let area = rect(page, in: clip)
        var origin = clip.bounds.origin
        if area.width > clip.bounds.width {
          origin.x = area.minX + area.width * position.x
        }
        origin.y = clip.isFlipped ? area.minY + area.height * position.y : area.maxY - area.height * position.y - clip.bounds.height
        clip.scroll(to: clip.constrainBoundsRect(CGRect(origin: origin, size: clip.bounds.size)).origin)
        scroll.reflectScrolledClipView(clip)
        content.needsDisplay = true
      }
      if let citation = pending {
        pending = nil
        reveal(citation)
        onPosition?(position)
      }
      restoring = false
      scrolled()
    }
  }

  func navigate(_ citation: PDFCitation) {
    pending = citation
    reflow()
  }

  private func reveal(_ citation: PDFCitation) {
    clearFlash?.cancel()
    removeFlash()
    guard citation.fingerprint == item.fingerprint, let document = view.document else { return }
    for region in citation.regions {
      guard region.page <= count, let page = document.page(at: region.page - 1) else { continue }
      let box = page.bounds(for: view.displayBox)
      for r in region.rects {
        let frame = CGRect(x: r[0], y: r[1], width: r[2] - r[0], height: r[3] - r[1])
        guard box.contains(frame) else { continue }
        let mark = PDFAnnotation(bounds: frame, forType: .square, withProperties: nil)
        mark.color = .controlAccentColor
        mark.shouldPrint = false
        page.addAnnotation(mark)
        flash.append(mark)
      }
    }
    if let first = flash.first, let page = first.page {
      view.go(to: first.bounds.insetBy(dx: -12, dy: -18), on: page)
      clearFlash = Task { [weak self] in
        try? await Task.sleep(for: .seconds(2))
        if !Task.isCancelled { self?.removeFlash() }
      }
    }
  }

  private func removeFlash() {
    for mark in flash { mark.page?.removeAnnotation(mark) }
    flash = []
  }

  func capture(quote: Bool) -> (PDFCitation, String?)? {
    var regions = [PDFCitation.Region]()
    var text: String?
    if quote {
      guard let selection = view.currentSelection, let document = view.document, let string = selection.string,
        !string.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
      text = string
      let lines = selection.selectionsByLine()
      for page in selection.pages {
        let rects = lines.compactMap { line -> [Double]? in
          guard line.pages.contains(page) else { return nil }
          let r = line.bounds(for: page)
          return r.isEmpty ? nil : [r.minX, r.minY, r.maxX, r.maxY]
        }
        if !rects.isEmpty { regions.append(.init(page: document.index(for: page) + 1, rects: rects)) }
      }
    }
    guard let citation = PDFCitation(id: item.id, fingerprint: item.fingerprint, page: regions.first?.page ?? position.page, regions: regions),
      citation.link != nil else { return nil }
    return (citation, text)
  }

  private func search() {
    searchTask?.cancel()
    view.document?.cancelFindString()
    matches = []
    match = 0
    view.highlightedSelections = nil
    let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
    searching = !term.isEmpty
    guard searching else { return }
    searchTask = Task { [weak self] in
      try? await Task.sleep(for: .milliseconds(180))
      guard !Task.isCancelled else { return }
      guard let self else { return }
      searching = true
      view.document?.beginFindString(term, withOptions: .caseInsensitive)
    }
  }
  func didMatchString(_ instance: PDFSelection) {
    guard searching else { return }
    matches.append(instance)
    if matches.count == 1 { moveMatch(0) }
  }
  func documentDidEndDocumentFind(_ notification: Notification) { searching = false }
  func moveMatch(_ direction: Int) {
    guard !matches.isEmpty else { showsFind = true; return }
    match = (match + direction + matches.count) % matches.count
    let result = matches[match]
    result.color = .systemYellow
    view.highlightedSelections = [result]
    view.go(to: result)
  }
}
