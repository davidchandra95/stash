import AppKit
import StashEditor
import SwiftUI

enum WritingDock {
  static let buttonHeight: CGFloat = 36
  static let padding: CGFloat = 5
  static let bottom = Spacing.dockBottom
  static let inset = buttonHeight + 2 * padding + bottom
}

/// The page of a note with its floating toolbar.
struct NoteScreen: View {
  let app: AppModel
  let note: OpenNote
  /// Otherwise the toolbar fades while typing.
  private var keepsToolbar: Bool { app.preferences.alwaysShowsToolbar }
  @State private var isAtToolbar = false

  var body: some View {
    NoteScrollView(note: note)
      .id(ObjectIdentifier(note))
      .overlay(alignment: .bottom) {
        if let session = note.dictation {
          DictationPanel(note: note, session: session).padding(.bottom, WritingDock.bottom)
        } else {
          FadingDock(note: note, typing: note.isTyping, staysVisible: keepsToolbar || isAtToolbar)
            .id(ObjectIdentifier(note))
            .padding(.bottom, WritingDock.bottom)
            .onHover { isAtToolbar = $0 }
        }
      }
      .overlay(alignment: .top) {
        if let error = note.error {
          HStack(spacing: 12) {
            Text(error).font(InterfaceType.message)
            Button("Dismiss") { note.dismissError() }.buttonStyle(.stashPlain).fontWeight(.semibold)
          }
          .padding(.horizontal, 16).padding(.vertical, 10)
          .background(Color.fill, in: .capsule)
          .padding(.top, 14)
        }
      }
      .overlay(alignment: .topTrailing) {
        if let finder = note.finder { FindBar(app: app, note: note, finder: finder).padding(.top, 10).padding(.horizontal, 18) }
      }
      .background(Color.paper)
  }
}

/// Animate just the toolbar layer. A SwiftUI opacity animation here lays out
/// the whole window on every frame while the toolbar fades out and back in.
private struct FadingDock: NSViewControllerRepresentable {
  let note: OpenNote
  let typing: Bool
  let staysVisible: Bool

  private var opacity: CGFloat { typing && !staysVisible ? 0.14 : 1 }

  final class Coordinator {
    var wasTyping = false
  }

  func makeCoordinator() -> Coordinator { Coordinator() }

  func makeNSViewController(context: Context) -> NSHostingController<Dock> {
    let host = NSHostingController(rootView: Dock(note: note))
    host.view.wantsLayer = true
    host.view.clipsToBounds = false
    context.coordinator.wasTyping = typing
    host.view.alphaValue = opacity
    return host
  }

  func updateNSViewController(_ host: NSHostingController<Dock>, context: Context) {
    let view = host.view
    let changed = context.coordinator.wasTyping != typing
    context.coordinator.wasTyping = typing
    guard view.alphaValue != opacity else { return }
    NSAnimationContext.runAnimationGroup { animation in
      animation.duration = changed && !context.environment.accessibilityReduceMotion ? 0.3 : 0
      animation.timingFunction = CAMediaTimingFunction(name: .easeOut)
      view.animator().alphaValue = opacity
    }
  }

  func sizeThatFits(_ proposal: ProposedViewSize, nsViewController host: NSHostingController<Dock>, context: Context) -> CGSize? {
    host.sizeThatFits(in: CGSize(width: proposal.width ?? .greatestFiniteMagnitude, height: WritingDock.inset))
  }
}

/// The floating toolbar.
private struct Dock: View {
  let note: OpenNote

  var body: some View {
    HStack(spacing: 2) {
      ViewThatFits(in: .horizontal) {
        HStack(spacing: 2) {
          ForEach(BlockFormat.allCases) { format in
            DockButton(title: format.title, symbol: format.symbol, isOn: note.active.contains(format)) {
              note.apply(format)
            }
          }
        }.fixedSize()
        DockMenu(title: "Blocks", symbol: "pilcrow") {
          BlockFormat.allCases.map { format in
            MenuChoice(format.title, format.symbol, selected: note.active.contains(format)) { note.apply(format) }
          }
        }
      }
      Rectangle().fill(.white.opacity(0.2)).frame(width: 1, height: 20).padding(.horizontal, 5)
      DockMenu(title: "Insert", symbol: "plus") { InsertItems(note: note).choices }
      DockMenu(title: "Color and format", symbol: "baseline") {
        let menu = WritingMenu(note: note)
        return menu.colorMenus + [.divider] + menu.formats
      }
      if note.isInTable { DockMenu(title: "Table", symbol: "table") { TableItems(note: note).choices } }
      if let storage = note.writingApp?.storage {
        DockButton(title: "Dictation", symbol: "mic") { note.dictation = Dictation(storage) }
      }
      DockButton(title: "Undo", symbol: "undo-2") { note.view.undo(nil) }.disabled(!note.canUndo)
      DockButton(title: "Redo", symbol: "redo-2") { note.view.redo(nil) }.disabled(!note.canRedo)
    }
    .padding(WritingDock.padding)
    .background(Color.dock, in: .capsule)
    .shadow(color: .black.opacity(0.18), radius: 14, y: 6)
    .accessibilityElement(children: .contain)
    .accessibilityLabel("Format")
  }
}

private struct DockMenu: View {
  let title: String
  let symbol: String
  let items: () -> [MenuChoice]
  @State private var isHovered = false

  var body: some View {
    Dropdown(width: 234, edge: .top, choices: items) {
      Icon(symbol)
        .foregroundStyle(.white)
        .frame(width: 40, height: WritingDock.buttonHeight)
        .background(.white.opacity(isHovered ? 0.15 : 0), in: .capsule)
        .contentShape(.capsule)
    }
    .fixedSize()
    .onHover { isHovered = $0 }
    .help(title)
    .accessibilityLabel(title)
  }
}

/// What can be added to a note. Shared by the toolbar and the menu bar.
struct InsertItems: View {
  let note: OpenNote
  var body: some View { NativeChoices(items: choices) }
  var choices: [MenuChoice] {
    [
      MenuChoice("Table", "table") { note.insertTable() },
      MenuChoice("Image…", "image") { note.chooseImages() },
      MenuChoice("Divider", "minus") { note.insertDivider() },
      MenuChoice("Link to a Note…", "link") { note.startLink() },
      .divider,
      MenuChoice("Task", "circle-check") { note.showWritingPanel(.task) },
      MenuChoice("Date", "calendar-days") { note.showWritingPanel(.date) },
      MenuChoice("Collapsible section", "chevrons-down-up") { note.runWriting { try $0.insertSection() } },
      .group("All commands", "list") { WritingMenu(note: note).choices },
    ]
  }
}

struct TableItems: View {
  let note: OpenNote
  var body: some View { NativeChoices(items: choices) }
  var choices: [MenuChoice] {
    var items: [MenuChoice] = []
    for command in TableCommand.allCases {
      if command.startsGroup { items.append(.divider) }
      let icon = switch command {
      case .rowAbove: "arrow-up"
      case .rowBelow: "arrow-down"
      case .columnBefore: "arrow-left"
      case .columnAfter: "arrow-right"
      case .merge: "square"
      case .split: "columns-2"
      case .headerRow, .headerColumn, .headerCell: "table"
      case .deleteRow, .deleteColumn, .deleteTable: "trash"
      }
      items.append(MenuChoice(command.title, icon, enabled: command.isEnabled(note.view.editor.state)) { note.run(command) })
    }
    items.append(.divider)
    items.append(.group("Cell color", "palette") {
      [MenuChoice("None", "minus") { note.setCellColor(nil) }] + CellColor.allCases.map { color in
        MenuChoice(color.title, "square.fill", tint: Color(hex: UInt32(color.rawValue.dropFirst().prefix(6), radix: 16) ?? 0)) {
          note.setCellColor(color)
        }
      }
    })
    return items
  }
}

private struct DockButton: View {
  let title: String
  let symbol: String
  var isOn = false
  let action: () -> Void
  @Environment(\.isEnabled) private var isEnabled
  @State private var isHovered = false

  var body: some View {
    Button(action: action) {
      Icon(symbol)
        .foregroundStyle(isOn ? Color.black : .white)
        .frame(width: 40, height: WritingDock.buttonHeight)
        .background(isOn ? .white : .white.opacity(isHovered && isEnabled ? 0.15 : 0), in: .capsule)
        .contentShape(.capsule)
    }
    .buttonStyle(.stashPlain)
    .focusable(false)
    .onHover { isHovered = $0 }
    .help(title)
    .accessibilityLabel(title)
    .accessibilityAddTraits(isOn ? .isSelected : [])
  }
}

private struct NoteScrollView: NSViewRepresentable {
  let note: OpenNote

  /// The note keeps its own scroll view, so switching tabs keeps its place.
  func makeNSView(context: Context) -> NSScrollView {
    DispatchQueue.main.async {
      if note.takesFocus { note.focus() }
      note.takesFocus = true
    }
    return note.scroll
  }
  func updateNSView(_ view: NSScrollView, context: Context) {}
}
