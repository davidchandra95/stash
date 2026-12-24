import AppKit
import ImageIO
import StashDocument
import UniformTypeIdentifiers

/// A picture stored inside a note. Its size is known at once, and its pixels load in the background.
final class NoteImage {
  let size: NSSize
  private(set) var pixels: CGImage?
  private(set) var failed = false
  private let waiting = NSHashTable<BlockTextView>.weakObjects()
  private static let cache: NSCache<NSString, NoteImage> = {
    let cache = NSCache<NSString, NoteImage>()
    cache.countLimit = 100
    return cache
  }()
  /// Enough for a full width picture on a Retina screen.
  private static let largestSide = 2000

  /// Nil when the picture is not stored in the note or cannot be read.
  static func load(_ source: String) -> NoteImage? {
    if let image = cache.object(forKey: source as NSString) { return image }
    guard let comma = source.firstIndex(of: ","), source.hasPrefix("data:image/"), source[..<comma].hasSuffix(";base64")
    else { return nil }
    let encoded = source[source.index(after: comma)...]
    // The size is near the start of the file, so large pictures do not have to be decoded for it.
    guard let size = size(Data(base64Encoded: String(encoded.prefix(1 << 18)))) ?? size(Data(base64Encoded: String(encoded)))
    else { return nil }
    let image = NoteImage(size)
    cache.setObject(image, forKey: source as NSString)
    Task.detached(priority: .userInitiated) {
      let pixels = Data(base64Encoded: String(encoded)).flatMap(decode)
      await MainActor.run { image.finish(pixels) }
    }
    return image
  }
  private init(_ size: NSSize) { self.size = size }
  @MainActor private func finish(_ pixels: CGImage?) {
    self.pixels = pixels
    failed = pixels == nil
    // One pass per view updates every occurrence of this picture.
    for view in waiting.allObjects { view.imageLoaded(self) }
    waiting.removeAllObjects()
  }
  func notifyWhenLoaded(_ view: BlockTextView) { waiting.add(view) }

  private static func size(_ data: Data?) -> NSSize? {
    guard let data, let source = CGImageSourceCreateWithData(data as CFData, nil),
      let info = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
      let width = info[kCGImagePropertyPixelWidth] as? CGFloat, let height = info[kCGImagePropertyPixelHeight] as? CGFloat,
      width > 0, height > 0
    else { return nil }
    // Photos can be stored on their side.
    let isTurned = (info[kCGImagePropertyOrientation] as? Int ?? 1) > 4
    return isTurned ? NSSize(width: height, height: width) : NSSize(width: width, height: height)
  }
  private static func decode(_ data: Data) -> CGImage? {
    guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
    return CGImageSourceCreateThumbnailAtIndex(
      source, 0,
      [
        kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
        kCGImageSourceShouldCacheImmediately: true, kCGImageSourceThumbnailMaxPixelSize: largestSide,
      ] as CFDictionary)
  }
}

/// A picture in a line of text.
final class ImageAttachment: NSTextAttachment {
  /// Let AppKit reuse its scale-aware drawing of a loaded picture while text changes.
  /// Keep only the last requested size per picture, and let macOS evict it under pressure.
  private static let rendered: NSCache<NoteImage, NSImage> = {
    let cache = NSCache<NoteImage, NSImage>()
    cache.totalCostLimit = 32 * 1024 * 1024
    cache.countLimit = 32
    return cache
  }()
  let node: Node
  /// Width while the picture is being resized, before the change is part of the note.
  var previewWidth: CGFloat?
  private var requested = false
  private(set) lazy var picture: NoteImage? = {
    requested = true
    if node.type.name != "drawing" { return node.attrs["src"]?.string.flatMap(NoteImage.load) }
    // Only the stored PNG can be displayed. Never interpret or rewrite the scene.
    guard let data = node.attrs["data"], data["version"]?.int == 1,
      let revision = data["revision"]?.int, revision >= 0, revision == data["previewRevision"]?.int,
      let preview = data["preview"]?.string, preview.hasPrefix("data:image/png;base64,") else { return nil }
    let png = preview.replacing("\r", with: "").replacing("\n", with: "")
    return png.hasPrefix("data:image/png;base64,iVBORw0KGgo") ? NoteImage.load(png) : nil
  }()
  /// Checking another attachment's completion must not start loading an offscreen image.
  func uses(_ image: NoteImage) -> Bool { requested && picture === image }
  private lazy var placeholder: NSImage = {
    if node.type.name == "drawing" { return LeafAttachment.pill("Drawing preview unavailable", size: 14, height: 34) }
    let name = node.attrs["alt"]?.string.flatMap { $0.isEmpty ? nil : $0 } ?? "Image"
    return LeafAttachment.pill("\(name) (can’t be shown)", size: 14, height: 34)
  }()

  init(_ node: Node) {
    self.node = node
    super.init(data: nil, ofType: nil)
    image = NSImage(size: NSSize(width: 1, height: 1))
  }
  required init?(coder: NSCoder) { nil }
  override func isEqual(_ object: Any?) -> Bool { (object as? ImageAttachment)?.node === node }
  override var hash: Int { ObjectIdentifier(node).hashValue }

  /// Width divided by height.
  var ratio: CGFloat { picture.map { $0.size.width / $0.size.height } ?? 1 }
  private var isReadable: Bool { picture.map { !$0.failed } ?? false }
  override func attachmentBounds(
    for attributes: [NSAttributedString.Key: Any], location: any NSTextLocation, textContainer: NSTextContainer?,
    proposedLineFragment: CGRect, position: CGPoint
  ) -> CGRect {
    guard isReadable, let natural = picture?.size else { return CGRect(origin: CGPoint(x: 0, y: -10), size: placeholder.size) }
    let style = attributes[.block] as? BlockStyle
    let limit = max(
      ImageFrame.minimum.width, (textContainer?.size.width ?? 0) - (style?.indent ?? 0) - (style?.panel == nil ? 0 : 18))
    let number = { (name: String) in self.node.attrs[name]?.double.map { CGFloat($0) } }
    let width = min(limit, previewWidth ?? number("width") ?? number("height").map { $0 * ratio } ?? natural.width)
    return CGRect(x: 0, y: 0, width: width, height: (width / ratio).rounded())
  }
  override func image(
    for bounds: CGRect, attributes: [NSAttributedString.Key: Any], location: any NSTextLocation, textContainer: NSTextContainer?
  ) -> NSImage? {
    guard isReadable, let picture else { return placeholder }
    if let cached = Self.rendered.object(forKey: picture), cached.size == bounds.size { return cached }
    if picture.pixels == nil, let view = textContainer?.textView as? BlockTextView {
      picture.notifyWhenLoaded(view)
    }
    let result = NSImage(size: bounds.size, flipped: false) { rect in
      let shape = NSBezierPath(roundedRect: rect, xRadius: 8, yRadius: 8)
      guard let pixels = picture.pixels, let context = NSGraphicsContext.current?.cgContext else {
        Theme.fill.setFill()
        shape.fill()
        return true
      }
      shape.addClip()
      context.interpolationQuality = .high
      context.draw(pixels, in: rect)
      return true
    }
    // Estimate four bytes per pixel at 2x. A temporary loading fill must never stick.
    let bytes = bounds.width * bounds.height * 16
    if picture.pixels != nil, bytes > 0, bytes <= CGFloat(Self.rendered.totalCostLimit) {
      Self.rendered.setObject(result, forKey: picture, cost: Int(bytes))
    }
    return result
  }
}

/// The outline and corner handles around the selected picture.
final class ImageFrame: NSView {
  static let minimum = NSSize(width: 32, height: 24)
  private static let margin: CGFloat = 6
  private var location = 0
  private var textView: BlockTextView? { superview as? BlockTextView }
  private var picture: NSRect { bounds.insetBy(dx: Self.margin, dy: Self.margin) }
  override var isFlipped: Bool { true }

  func show(around rect: NSRect, in view: BlockTextView, location: Int) {
    self.location = location
    if superview !== view { view.addSubview(self) }
    let frame = rect.insetBy(dx: -Self.margin, dy: -Self.margin)
    if self.frame != frame { self.frame = frame }
    needsDisplay = true
  }

  private var corners: [NSRect] {
    [(picture.minX, picture.minY), (picture.maxX, picture.minY), (picture.minX, picture.maxY), (picture.maxX, picture.maxY)]
      .map { NSRect(x: $0 - 5, y: $1 - 5, width: 10, height: 10) }
  }
  override func draw(_ dirtyRect: NSRect) {
    let outline = NSBezierPath(roundedRect: picture, xRadius: 8, yRadius: 8)
    outline.lineWidth = 2
    Theme.accent.setStroke()
    outline.stroke()
    for corner in corners {
      let dot = NSBezierPath(ovalIn: corner.insetBy(dx: 1, dy: 1))
      NSColor.white.setFill()
      dot.fill()
      dot.lineWidth = 2
      dot.stroke()
    }
  }
  /// Only the corners take clicks. The rest belongs to the text below.
  override func hitTest(_ point: NSPoint) -> NSView? {
    guard let superview else { return nil }
    let local = convert(point, from: superview)
    return corners.contains { $0.insetBy(dx: -4, dy: -4).contains(local) } ? self : nil
  }
  override func resetCursorRects() {
    for (index, corner) in corners.enumerated() {
      let position: NSCursor.FrameResizePosition = [.topLeft, .topRight, .bottomLeft, .bottomRight][index]
      addCursorRect(corner.insetBy(dx: -4, dy: -4), cursor: .frameResize(position: position, directions: .all))
    }
  }

  override func mouseDown(with event: NSEvent) {
    guard let window, let view = textView,
      let attachment = view.textStorage!.attribute(.attachment, at: location, effectiveRange: nil) as? ImageAttachment
    else { return }
    let start = event.locationInWindow, local = convert(start, from: nil)
    let size = picture.size
    let fromLeft = local.x < picture.midX, fromTop = local.y < picture.midY
    var result: NSSize?
    while let next = window.nextEvent(matching: [.leftMouseDragged, .leftMouseUp, .keyDown]) {
      if next.type == .leftMouseUp { break }
      if next.type == .keyDown {
        guard next.keyCode == 53 else { continue }
        result = nil
        break
      }
      let delta = NSPoint(x: next.locationInWindow.x - start.x, y: start.y - next.locationInWindow.y)
      result = Self.resized(
        size, by: NSSize(width: fromLeft ? -delta.x : delta.x, height: fromTop ? -delta.y : delta.y),
        ratio: attachment.ratio, limit: view.textContainer!.size.width)
      attachment.previewWidth = result!.width
      view.relayout(NSRange(location: location, length: 1))
      view.layoutSubtreeIfNeeded()
    }
    attachment.previewWidth = nil
    guard let result, result.width != size.width else { return view.relayout(NSRange(location: location, length: 1)) }
    let pos = view.docPosition(location)
    view.perform {
      try $0.setAttributes(at: pos, ["width": .int(Int(result.width)), "height": .int(Int(result.height))])
    }
  }
  /// Keeps the picture's shape. The direction that moved further decides the size.
  static func resized(_ size: NSSize, by delta: NSSize, ratio: CGFloat, limit: CGFloat) -> NSSize {
    let wide = abs(delta.width / size.width) >= abs(delta.height / size.height)
    let width = wide ? size.width + delta.width : (size.height + delta.height) * ratio
    let smallest = max(minimum.width, minimum.height * ratio)
    let clamped = max(min(smallest, limit), min(limit, width)).rounded()
    return NSSize(width: clamped, height: max(1, (clamped / ratio).rounded()))
  }
}

/// A picture from a file or the clipboard, ready to be stored in a note.
public struct ImageFile {
  struct Failure: Error { let message: String }
  let source: String
  let name: String
  /// Formats every Stash app can show.
  private static let shared: [UTType] = [.png, .jpeg, .gif, .webP, .bmp, UTType("public.avif")].compactMap { $0 }

  public init(_ url: URL) throws {
    let data: Data
    do { data = try Data(contentsOf: url) } catch {
      throw Failure(message: "“\(url.lastPathComponent)” could not be read.")
    }
    try self.init(data, name: url.lastPathComponent)
  }
  init(_ data: Data, name: String) throws {
    guard let source = CGImageSourceCreateWithData(data as CFData, nil),
      let type = (CGImageSourceGetType(source) as String?).flatMap({ UTType($0) }), CGImageSourceGetCount(source) > 0
    else { throw Failure(message: "“\(name)” is not a picture that can be opened.") }
    var data = data, mime = type.preferredMIMEType
    if !Self.shared.contains(type) || mime == nil {
      // Other formats, such as HEIC photos, are converted so the note opens everywhere.
      let target: UTType = type.conforms(to: .heic) || type.conforms(to: .heif) ? .jpeg : .png
      let output = NSMutableData()
      guard let writer = CGImageDestinationCreateWithData(output, target.identifier as CFString, 1, nil) else {
        throw Failure(message: "“\(name)” could not be converted.")
      }
      CGImageDestinationAddImageFromSource(
        writer, source, 0, [kCGImageDestinationLossyCompressionQuality: 0.9] as CFDictionary)
      guard CGImageDestinationFinalize(writer) else { throw Failure(message: "“\(name)” could not be converted.") }
      (data, mime) = (output as Data, target.preferredMIMEType)
    }
    self.source = "data:\(mime!);base64,\(data.base64EncodedString())"
    self.name = name
  }
  /// A picture copied from another app.
  init?(_ board: NSPasteboard) {
    guard let data = board.data(forType: .png) ?? board.data(forType: .tiff),
      let image = try? ImageFile(data, name: "Pasted image.png")
    else { return nil }
    self = image
  }

  private static func urls(on board: NSPasteboard) -> [URL] {
    board.readObjects(
      forClasses: [NSURL.self],
      options: [.urlReadingFileURLsOnly: true, .urlReadingContentsConformToTypes: [UTType.image.identifier]]) as? [URL] ?? []
  }
  static func isOffered(by board: NSPasteboard) -> Bool {
    !urls(on: board).isEmpty || (board.string(forType: .string) == nil && board.availableType(from: [.png, .tiff]) != nil)
  }
  static func files(on board: NSPasteboard) -> [Result<ImageFile, Error>] {
    urls(on: board).map { url in Result { try ImageFile(url) } }
  }
}

extension BlockTextView {
  /// Adds pictures as their own undo step. A file that cannot be read is reported, and the rest are added.
  @discardableResult
  func insertImages(_ files: [Result<ImageFile, Error>], at pos: Int? = nil, replacing query: WritingQuery? = nil) -> Bool {
    var images: [(src: String, name: String)] = []
    var failure: Error?
    for file in files {
      switch file {
      case .success(let image): images.append((image.source, image.name))
      case .failure(let error): failure = failure ?? error
      }
    }
    var inserted = false
    if !images.isEmpty {
      editor.closeUndoGroup()
      inserted = perform { edit in
        if let query {
          guard edit.state.writingQuery == query else { return false }
          edit.setSelection(.text(edit.doc, query.from, query.to))
        }
        return try edit.insertImages(images, at: pos)
      }
      editor.closeUndoGroup()
      if !inserted, failure == nil { failure = ImageFile.Failure(message: "Pictures can’t go inside code.") }
    }
    if let failure { report(failure) }
    return inserted
  }

  func imageLoaded(_ picture: NoteImage) {
    let storage = content.textStorage!
    storage.enumerateAttribute(.attachment, in: NSRange(location: 0, length: storage.length)) { value, range, _ in
      if (value as? ImageAttachment)?.uses(picture) == true { relayout(range) }
    }
  }
}

extension NoteTextView {
  /// Adds pictures at the caret.
  public func insertImages(from urls: [URL], replacing query: WritingQuery? = nil) {
    insertImages(urls.map { url in Result { try ImageFile(url) } }, replacing: query)
    focus()
  }
}
