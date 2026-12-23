import AppKit
import Observation

/// What the user chose about how notes look and behave. A note that is open takes on changes with `NoteTextView.init`.
@Observable
public final class Look {
  /// Shared, like the fixed parts of `Theme`. Views that read the accent follow it.
  public static let current = Look()

  public var accent = NSColor.adaptive(0x1b4dff, 0x8ea6ff)
  public var selection = NSColor.adaptive(0xc9d5ff, 0x36458c)
  public var design = NSFontDescriptor.SystemDesign.default
  public var size: CGFloat = 17
  public var lineHeight: CGFloat = 1.65
  public var writingWidth: CGFloat = 660
  public var checksSpelling = true
  /// Whether typing Markdown formats the note.
  public var usesShortcuts = true
  /// Keeps the line that is being written in the middle.
  public var isTypewriter = false
}
