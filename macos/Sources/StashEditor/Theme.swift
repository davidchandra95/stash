import AppKit
import StashDocument

extension NSColor {
  convenience init(hex: UInt32) {
    self.init(
      srgbRed: CGFloat(hex >> 16 & 0xff) / 255, green: CGFloat(hex >> 8 & 0xff) / 255,
      blue: CGFloat(hex & 0xff) / 255, alpha: 1)
  }
  public static func adaptive(_ light: UInt32, _ dark: UInt32) -> NSColor {
    let light = NSColor(hex: light), dark = NSColor(hex: dark)
    return NSColor(name: nil) { $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light }
  }
}

/// Colors and type from the approved Stash 2.0 prototype.
public enum Theme {
  /// Keep the adaptive colors cached. Paper uses the same sepia base as the desktop preset.
  private struct Palette {
    let background, ink, secondary, fill, strongFill, line, highlight, currentMatch, done: NSColor
  }
  private static let standard = Palette(
    background: .adaptive(0xffffff, 0x111112), ink: .adaptive(0x0c0c0d, 0xf5f5f6), secondary: .adaptive(0x5c5c61, 0xa6a6ad),
    fill: .adaptive(0xf3f3f4, 0x1d1d20), strongFill: .adaptive(0xe7e7ea, 0x2b2b2f), line: .adaptive(0xe5e5e8, 0x2a2a2e),
    highlight: .adaptive(0xffe27a, 0x6b5400), currentMatch: .adaptive(0xffa62b, 0xb06a00), done: .adaptive(0x3d57d6, 0x7b90f2))
  private static let paper = Palette(
    background: NSColor(hex: 0xf6eedb), ink: NSColor(hex: 0x3b2f20), secondary: NSColor(hex: 0x62523f),
    fill: NSColor(hex: 0xebe2cd), strongFill: NSColor(hex: 0xdfd4be), line: NSColor(hex: 0xddd2bc),
    highlight: NSColor(hex: 0xead1a0), currentMatch: NSColor(hex: 0xe4af71), done: NSColor(hex: 0x99512a))
  private static var palette: Palette { Look.current.isPaper ? paper : standard }

  public static var background: NSColor { palette.background }
  public static var ink: NSColor { palette.ink }
  public static var secondary: NSColor { palette.secondary }
  public static var fill: NSColor { palette.fill }
  public static var strongFill: NSColor { palette.strongFill }
  public static var line: NSColor { palette.line }
  public static var accent: NSColor { Look.current.accent }
  public static var highlight: NSColor { palette.highlight }
  static var currentMatch: NSColor { palette.currentMatch }
  public static var selection: NSColor { Look.current.selection }
  public static var done: NSColor { palette.done }

  /// Tags have a color of their own, mixed with some ink to stay readable.
  public static func tag(_ tag: String) -> NSColor { tags[Hashtag.tone(of: tag)].text }
  public static func tagFill(_ tag: String) -> NSColor { tags[Hashtag.tone(of: tag)].fill }
  private static let tags: [(text: NSColor, fill: NSColor)] = [
    (0x494bcb, 0x8b8df0), (0x2b6cb0, 0x63a4e8), (0x2c7a7b, 0x4fc4ba), (0x2f855a, 0x68c98f),
    (0xc48a0e, 0xf2b01e), (0xdd6b20, 0xf6935a), (0xb83280, 0xf487b6), (0x6b46c1, 0xb794f4),
  ].map { (light: UInt32, dark: UInt32) in
    func color(_ make: (NSColor, _ ink: NSColor) -> NSColor) -> NSColor {
      let light = make(NSColor(hex: light), NSColor(hex: 0x0c0c0d)), dark = make(NSColor(hex: dark), NSColor(hex: 0xf5f5f6))
      return NSColor(name: nil) { $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light }
    }
    return (color { $0.blended(withFraction: 0.12, of: $1)! }, color { tone, _ in tone.withAlphaComponent(0.12) })
  }

  static var size: CGFloat { Look.current.size }
  /// Text in tables.
  static var cellSize: CGFloat { size - 1.5 }
  static var lineHeight: CGFloat { Look.current.lineHeight }
  static let blockSpacing: CGFloat = 12
  /// Width of one list level, including its marker.
  static let listIndent: CGFloat = 30
  static var writingWidth: CGFloat { Look.current.writingWidth }

  static func font(size: CGFloat, weight: NSFont.Weight, italic: Bool = false, code: Bool = false) -> NSFont {
    if !code, Look.current.isPaper, Look.current.design == .serif {
      let name = weight >= .semibold ? (italic ? "Georgia-BoldItalic" : "Georgia-Bold") : (italic ? "Georgia-Italic" : "Georgia")
      if let font = NSFont(name: name, size: size) { return font }
    }
    var font =
      code
      ? NSFont.monospacedSystemFont(ofSize: size, weight: weight)
      : NSFont.systemFont(ofSize: size, weight: weight)
    let design = Look.current.design
    if !code, design != .default, let other = font.fontDescriptor.withDesign(design) { font = NSFont(descriptor: other, size: size) ?? font }
    guard italic else { return font }
    return NSFont(descriptor: font.fontDescriptor.withSymbolicTraits(.italic), size: size) ?? font
  }
}
