import AppKit
import StashEditor
import StashModel

extension Preferences.Mode {
  /// Nil follows the Mac.
  var appearance: NSAppearance? {
    switch self {
    case .system: nil
    case .light, .paper: NSAppearance(named: .aqua)
    case .dark: NSAppearance(named: .darkAqua)
    }
  }
}
extension Preferences.Accent {
  private var hexes: (color: (UInt32, UInt32), selection: (UInt32, UInt32)) {
    switch self {
    case .blue: ((0x1b4dff, 0x8ea6ff), (0xc9d5ff, 0x36458c))
    case .violet: ((0x7650d8, 0xbba4ff), (0xded5f6, 0x4c3a85))
    case .teal: ((0x08705d, 0x5fd3b9), (0xc4ddd8, 0x1d5a4c))
    case .coral: ((0xc23a17, 0xff9d80), (0xf0d0c7, 0x7a3524))
    case .pink: ((0xb8296a, 0xff9cc8), (0xeeccdb, 0x75304f))
    }
  }
  var color: NSColor { .adaptive(hexes.color.0, hexes.color.1) }
  var selection: NSColor { .adaptive(hexes.selection.0, hexes.selection.1) }
}
extension Preferences {
  /// Whether open notes can stay as they are.
  func looks(like other: Preferences) -> Bool {
    (mode == .paper) == (other.mode == .paper)
      && (activeAccent, activeNoteFont, textSize, writingWidth, lineSpacing) == (other.activeAccent, other.activeNoteFont, other.textSize, other.writingWidth, other.lineSpacing)
      && (usesMarkdownShortcuts, checksSpelling, isTypewriter) == (other.usesMarkdownShortcuts, other.checksSpelling, other.isTypewriter)
  }
}
extension Look {
  func follow(_ preferences: Preferences) {
    isPaper = preferences.mode == .paper
    (accent, selection) = (preferences.activeAccent.color, preferences.activeAccent.selection)
    design = switch preferences.activeNoteFont { case .sans: .default; case .serif: .serif; case .mono: .monospaced }
    size = switch preferences.textSize { case .small: 15; case .medium: 17; case .large: 19 }
    writingWidth = switch preferences.writingWidth { case .narrow: 580; case .normal: 660; case .wide: 820 }
    lineHeight = switch preferences.lineSpacing { case .tight: 1.5; case .normal: 1.65; case .airy: 1.85 }
    (checksSpelling, usesShortcuts, isTypewriter) = (preferences.checksSpelling, preferences.usesMarkdownShortcuts, preferences.isTypewriter)
  }
}
