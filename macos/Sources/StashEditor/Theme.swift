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
  public static let accent = NSColor.adaptive(0x1b4dff, 0x8ea6ff)
  public static let highlight = NSColor.adaptive(0xffe27a, 0x6b5400)
  public static let selection = NSColor.adaptive(0xc9d5ff, 0x36458c)
  public static let done = NSColor.adaptive(0x3d57d6, 0x7b90f2)

  static let size: CGFloat = 17
  /// Text in tables.
  static let cellSize: CGFloat = 15.5
  static let lineHeight: CGFloat = 1.65
  static let blockSpacing: CGFloat = 12
  /// Width of one list level, including its marker.
  static let listIndent: CGFloat = 30
  public static let writingWidth: CGFloat = 660

  static func font(size: CGFloat, weight: NSFont.Weight, italic: Bool = false, code: Bool = false) -> NSFont {
    let font =
      code
      ? NSFont.monospacedSystemFont(ofSize: size, weight: weight)
      : NSFont.systemFont(ofSize: size, weight: weight)
    guard italic else { return font }
    return NSFont(descriptor: font.fontDescriptor.withSymbolicTraits(.italic), size: size) ?? font
  }
}
