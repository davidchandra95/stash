import AppKit
import StashDocument
import StashEditor
import SwiftUI

/// The bar lives on the page, so it follows the selected words when the page scrolls.
struct SelectionBar: View {
  weak var note: OpenNote?
  let formats: [MenuChoice]
  let canMakeTask: Bool
  let compact: Bool
  var body: some View {
    HStack(spacing: 1) {
      ForEach(0..<(compact ? 3 : 5), id: \.self) { index in
        let item = formats[index]
        button(item.title, item.icon, selected: item.selected, action: item.action)
      }
      Dropdown(width: 205, edge: .bottom) {
        guard let note else { return [] }
        let menu = WritingMenu(note: note)
        return menu.colorMenus + [.group("Format", "type") { menu.formats }, .group("Heading", "heading-2") { menu.headings },
          .group("Text align", "text-align-start") { menu.alignment }]
      } label: {
        Icon("baseline", size: 16).frame(width: 30, height: 30).contentShape(.rect)
      }.help("Color and format").accessibilityLabel("Color and format")
      if !compact {
        button("Highlight", "highlighter", selected: note?.view.editor.state.transaction.isMarkActive("highlight") == true) {
          note?.runWriting { try $0.toggleMark("highlight", ["color": .string("#e3d84a45")]) }
        }
        button("Heading", "heading-2") { note?.apply(.heading) }
      }
      Rectangle().fill(Color.line).frame(width: 1, height: 17).padding(.horizontal, 3)
      Dropdown(width: 198) {
        [MenuChoice("Link to a Note…", "notebook") { note?.showWritingPanel(.note) },
         MenuChoice("Web or email link…", "link") { note?.showWritingPanel(.link) }]
      } label: {
        Icon("link", size: 16).frame(width: 30, height: 30).contentShape(.rect)
      }.help("Link").accessibilityLabel("Link")
      if canMakeTask { button(note?.writingApp?.commandHelp("Create task", .createTask) ?? "Create task", "circle-check") { note?.makeTasks() } }
    }
    .foregroundStyle(Color.ink).padding(4).floating(radius: 12)
    .accessibilityElement(children: .contain).accessibilityLabel("Format selection")
  }

  private func button(_ name: String, _ icon: String, selected: Bool = false, action: @escaping () -> Void) -> some View {
    Button(action: action) { Icon(icon, size: 16).frame(width: 30, height: 30).contentShape(.rect) }
      .buttonStyle(RowButtonStyle(isSelected: selected, radius: 7, isRaised: true)).focusable(false)
      .help(name).accessibilityLabel(name).accessibilityAddTraits(selected ? .isSelected : [])
  }
}

extension OpenNote {
  func updateSelectionBar(repositionOnly: Bool = false) {
    let state = view.editor.state, selection = state.selection
    guard selection.kind == .text, !selection.isEmpty, view.window != nil, !view.isSelectingText,
      !selection.start.parent.type.code, view.visibleRect.width >= 212,
      let start = view.rect(at: selection.from), let end = view.rect(at: selection.to) else {
      selectionBar?.removeFromSuperview()
      selectionBar = nil
      return
    }
    let page = view.writingRect
    let compact = page.width < 346
    // Scrolling does not change the formatting or the lines eligible for task conversion.
    if !repositionOnly || selectionBar?.rootView.compact != compact {
      let bar = SelectionBar(note: self, formats: WritingMenu(note: self).formats,
        canMakeTask: writingApp != nil && !state.taskSources.isEmpty, compact: compact)
      if let selectionBar { selectionBar.rootView = bar }
      else { selectionBar = NSHostingView(rootView: bar) }
    }
    guard let host = selectionBar else { return }
    host.isHidden = start.minY >= page.maxY || end.maxY <= page.minY
    guard !host.isHidden else { return }
    let size = host.fittingSize
    let center = abs(start.minY - end.minY) < 1 ? (start.minX + end.minX) / 2 : start.minX
    let x = min(max(page.minX + 6, center - size.width / 2), page.maxX - size.width - 6)
    let above = start.minY - size.height - 8
    let below = end.maxY + 8
    let y: CGFloat
    if above >= page.minY + 4 { y = above }
    else if below + size.height <= page.maxY - 4 { y = below }
    else { y = page.minY + 4 }
    host.frame = NSRect(origin: NSPoint(x: x, y: y), size: size).integral
    if host.superview == nil { view.addSubview(host) }
  }
}
