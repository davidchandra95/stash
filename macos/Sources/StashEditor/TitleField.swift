import AppKit

/// The note's title. It wraps, and grows the space above the text to fit.
public final class TitleField: NSTextField {
  init() {
    super.init(frame: .zero)
    isBordered = false
    drawsBackground = false
    focusRingType = .none
    font = Theme.font(size: 39, weight: .bold)
    textColor = Theme.ink
    placeholderAttributedString = NSAttributedString(
      string: "Untitled",
      attributes: [.font: Theme.font(size: 39, weight: .bold), .foregroundColor: Theme.secondary])
    lineBreakMode = .byWordWrapping
    maximumNumberOfLines = 0
    cell?.wraps = true
    cell?.isScrollable = false
    setAccessibilityLabel("Title")
  }
  required init?(coder: NSCoder) { nil }

  public override func becomeFirstResponder() -> Bool {
    let became = super.becomeFirstResponder()
    if became { (superview as? NoteTextView)?.onFocus?() }
    return became
  }

  func height(for width: CGFloat) -> CGFloat {
    // An empty field still needs room for one line.
    let bounds = NSRect(x: 0, y: 0, width: width, height: .greatestFiniteMagnitude)
    return max(48, ceil(cell?.cellSize(forBounds: bounds).height ?? 48))
  }
}

extension NoteTextView: NSTextFieldDelegate {
  public func controlTextDidChange(_ notification: Notification) {
    onTitleChange?(titleField.stringValue)
    layoutTitle()
  }
  public func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
    guard [#selector(insertNewline(_:)), #selector(insertTab(_:)), #selector(moveDown(_:))].contains(selector) else {
      return false
    }
    // Down only leaves the title from its last line.
    if selector == #selector(moveDown(_:)), textView.selectedRange().location < (textView.string as NSString).length,
      titleField.frame.height > 60
    {
      return false
    }
    window?.makeFirstResponder(self)
    setSelectedRange(NSRange(location: 0, length: 0))
    return true
  }
}
