import AppKit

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
  public static let background = NSColor.adaptive(0xffffff, 0x111112)
  public static let ink = NSColor.adaptive(0x0c0c0d, 0xf5f5f6)
  public static let secondary = NSColor.adaptive(0x5c5c61, 0xa6a6ad)
  public static let fill = NSColor.adaptive(0xf3f3f4, 0x1d1d20)
  public static let line = NSColor.adaptive(0xe5e5e8, 0x2a2a2e)
  public static var accent: NSColor { Look.current.accent }
  public static let highlight = NSColor.adaptive(0xffe27a, 0x6b5400)
  /// The match that Find is at.
  static let currentMatch = NSColor.adaptive(0xffa62b, 0xb06a00)
  public static var selection: NSColor { Look.current.selection }
  public static let done = NSColor.adaptive(0x3d57d6, 0x7b90f2)

  static var size: CGFloat { Look.current.size }
  /// Text in tables.
  static var cellSize: CGFloat { size - 1.5 }
  static var lineHeight: CGFloat { Look.current.lineHeight }
  static let blockSpacing: CGFloat = 12
  /// Width of one list level, including its marker.
  static let listIndent: CGFloat = 30
  static var writingWidth: CGFloat { Look.current.writingWidth }

  static func font(size: CGFloat, weight: NSFont.Weight, italic: Bool = false, code: Bool = false) -> NSFont {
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
