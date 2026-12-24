import StashEditor
import SwiftUI

/// What is being looked for in an open note.
@MainActor @Observable
final class Finder {
  @ObservationIgnored private unowned let view: NoteTextView
  var query = "" { didSet { if query != oldValue { view.find(query) } } }
  var replacement = ""
  var replaces = false
  private(set) var count = 0
  private(set) var current: Int?
  /// Counts requests to type in the field, so that the shortcut works again while it is open.
  private(set) var focusNumber = 0

  init(_ view: NoteTextView) {
    self.view = view
    view.onFind = { [weak self] in self?.update() }
  }
  private func update() {
    if count != view.matches.count { count = view.matches.count }
    if current != view.currentMatch { current = view.currentMatch }
  }
  func focus() { focusNumber += 1 }
  func move(_ direction: Int) { view.moveMatch(direction) }
  func replace() { view.replaceMatch(with: replacement) }
  /// Returns what to tell about it.
  func replaceAll() -> String {
    let replaced = view.replaceAllMatches(with: replacement)
    return replaced == 0 ? "Nothing to replace" : "Replaced \(replaced) \(replaced == 1 ? "match" : "matches")"
  }
  func end() {
    view.endFind()
    view.onFind = nil
  }
  var status: String { query.isEmpty ? "" : current.map { "\($0 + 1) of \(count)" } ?? "None" }
}

/// Floats over the top right corner of a note.
struct FindBar: View {
  let app: AppModel
  let note: OpenNote
  @Bindable var finder: Finder
  @State private var cursor: Int?
  @State private var queryFocus: FieldFocus = .none
  @State private var replaceFocus: FieldFocus = .none

  var body: some View {
    VStack(alignment: .trailing, spacing: 0) {
      HStack(spacing: 2) {
        IconButton(title: finder.replaces ? "Hide replace" : "Replace (⌥⌘F)", symbol: finder.replaces ? "chevron-down" : "chevron-right") {
          finder.replaces.toggle()
        }
        field($finder.query, "Find in note", focus: $queryFocus, takesFocus: true, cursor: $cursor) { finder.move(NSEvent.modifierFlags.contains(.shift) ? -1 : 1) }
        Text(finder.status).font(InterfaceType.supporting).monospacedDigit().foregroundStyle(Color.secondaryInk).frame(width: 74, alignment: .trailing)
          .padding(.trailing, 4)
        HStack(spacing: Spacing.findActions) {
          IconButton(title: "Previous match (⇧⌘G)", symbol: "chevron-up") { finder.move(-1) }.disabled(finder.count == 0)
          IconButton(title: "Next match (⌘G)", symbol: "chevron-down") { finder.move(1) }.disabled(finder.count == 0)
          IconButton(title: "Close find (Esc)", symbol: "x") { note.endFind() }
        }
      }
      if finder.replaces {
        HStack(spacing: 6) {
          field($finder.replacement, "Replace with", focus: $replaceFocus) { finder.replace() }.padding(.leading, 38)
          Button("Replace") { finder.replace() }.buttonStyle(PillStyle(isRaised: true))
          Button("All") { app.say(finder.replaceAll()) }.buttonStyle(PillStyle(isRaised: true)).accessibilityLabel("Replace all")
        }
        .disabled(finder.count == 0)
        .padding(.trailing, 6).padding(.bottom, 4)
      }
    }
    .padding(4)
    .frame(width: 420)
    .floating(radius: 14)
    .onChange(of: finder.focusNumber) { cursor = finder.query.utf16.count }
    .accessibilityElement(children: .contain)
    .accessibilityLabel("Find in note")
  }
  private func field(
    _ text: Binding<String>, _ placeholder: String, focus: Binding<FieldFocus>, takesFocus: Bool = false, cursor: Binding<Int?> = .constant(nil), submit: @escaping () -> Void
  ) -> some View {
    InputField(text: text, placeholder: placeholder, takesFocus: takesFocus, cursor: cursor, onFocus: { focus.wrappedValue = $0 }, onKey: { key, _ in
      switch key {
      case .submit, .down: submit()
      case .up: finder.move(-1)
      case .escape: note.endFind()
      default: return false
      }
      return true
    })
    .frame(maxWidth: .infinity).padding(.horizontal, 6).frame(height: 32)
    .overlay(FieldOutline(focus: focus.wrappedValue))
  }
}
