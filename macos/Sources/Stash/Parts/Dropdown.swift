import StashModel
import SwiftUI

/// Shared by in-window dropdowns and the corresponding native context menus.
struct MenuChoice {
  let title: String
  let icon: String
  var tint: Color = .ink
  var taskStage: TaskStage?
  var selected = false
  var enabled = true
  var destructive = false
  var children: (() -> [MenuChoice])?
  var notebooks: (() -> NotebookOptions)?
  var action: () -> Void = {}

  init(_ title: String, _ icon: String, tint: Color = .ink, selected: Bool = false,
       enabled: Bool = true, destructive: Bool = false, action: @escaping () -> Void) {
    self.title = title
    self.icon = icon
    self.tint = tint
    self.selected = selected
    self.enabled = enabled
    self.destructive = destructive
    self.action = action
  }

  static func group(_ title: String, _ icon: String, children: @escaping () -> [MenuChoice]) -> Self {
    var item = Self(title, icon) {}
    item.children = children
    return item
  }
  static var divider: Self { Self("", "", enabled: false) {} }
  var isDivider: Bool { icon.isEmpty }
}

struct NativeChoices: View {
  let items: [MenuChoice]
  var body: some View {
    ForEach(items.indices, id: \.self) { index in
      let item = items[index]
      if item.isDivider {
        Divider()
      } else if let options = item.notebooks {
        Button(item.title + "…", icon: item.icon) { options().showFromContextMenu() }
      } else if let children = item.children {
        Menu { NativeChoices(items: children()) } label: { MenuLabel(title: item.title, icon: item.icon) }
      } else if let stage = item.taskStage, let icon = stage.menuImage {
        Toggle(isOn: Binding(get: { item.selected }, set: { _ in item.action() })) {
          Label { Text(stage.label) } icon: { Image(nsImage: icon).renderingMode(.original) }
            .labelStyle(.titleAndIcon)
        }
      } else if item.selected {
        Toggle(isOn: Binding(get: { true }, set: { _ in item.action() })) { MenuLabel(title: item.title, icon: item.icon) }
      } else {
        Button(role: item.destructive ? .destructive : nil, action: item.action) { MenuLabel(title: item.title, icon: item.icon) }
          .disabled(!item.enabled)
      }
    }
  }
}

extension View {
  func dropdownPresentation() -> some View {
    presentationBackground(Color.raised).presentationCornerRadius(DropdownList.radius)
  }
}

/// The leading icon and title share a column across menus, even with a shortcut or check on the right.
struct MenuRowLabel<Content: View>: View {
  @ViewBuilder let content: Content

  var body: some View {
    HStack(spacing: DropdownList.gap) { content }
      .padding(.horizontal, DropdownList.rowInset)
      .frame(height: DropdownList.rowHeight)
      .contentShape(.rect)
  }
}

struct MenuCheckmark: View {
  var body: some View {
    Icon("check", size: IconSize.compact).foregroundStyle(Color.accent)
  }
}

/// Search in a compact picker. The picker handles its own arrow keys and selection.
struct PickerSearchField: View {
  static let height: CGFloat = 34
  @Binding var text: String
  let placeholder: String
  let onKey: (FieldKey, NSRange) -> Bool
  @State private var focus: FieldFocus = .none

  var body: some View {
    HStack(spacing: DropdownList.gap) {
      Icon("search", size: IconSize.compact).foregroundStyle(Color.secondaryInk)
      InputField(text: $text, placeholder: placeholder, takesFocus: true, onFocus: { focus = $0 }, onKey: onKey)
      if !text.isEmpty {
        Button { text = "" } label: { Icon("x", size: 14).frame(width: 24, height: 26).contentShape(.rect) }
          .buttonStyle(.stashPlain).focusable(false).accessibilityLabel("Clear search")
      }
    }
    .padding(.leading, DropdownList.rowInset).padding(.trailing, DropdownList.inset).frame(height: Self.height)
    .background(Color.raisedFill, in: .rect(cornerRadius: CornerRadius.field))
    .overlay(FieldOutline(focus: focus))
    .padding(.horizontal, DropdownList.inset)
  }
}

/// Build choices only while open. A project or notebook list can be long.
struct Dropdown<Label: View>: View {
  var width: CGFloat = DropdownList.defaultWidth
  var edge: Edge = .bottom
  var allowsMultiple = false
  let choices: () -> [MenuChoice]
  @ViewBuilder let label: Label
  @State private var open = false

  var body: some View {
    Button { open.toggle() } label: { label }
      .buttonStyle(.stashPlain)
      // Let SwiftUI restore focus to the trigger instead of selecting a nearby text field.
      .focusable()
      .popover(isPresented: $open, arrowEdge: edge) {
        DropdownList(items: choices(), width: width, allowsMultiple: allowsMultiple) { open = false }
          .dropdownPresentation()
      }
  }
}

/// Submenus stay in the same popover. Only a leaf action dismisses it.
struct DropdownNavigation {
  private(set) var pages: [[MenuChoice]] = []

  func rows(_ root: [MenuChoice]) -> [MenuChoice] {
    guard let page = pages.last else { return root }
    return [MenuChoice("Back", "chevron-left") {}, .divider] + page
  }

  mutating func goBack() { _ = pages.popLast() }

  mutating func navigate(_ item: MenuChoice, at index: Int) -> Bool {
    if index == 0, !pages.isEmpty {
      goBack()
    } else if let children = item.children {
      pages.append(children())
    } else {
      return false
    }
    return true
  }
}

extension ButtonStyle where Self == RowButtonStyle {
  @MainActor static func menuRow(selected: Bool = false) -> Self {
    RowButtonStyle(isSelected: selected, radius: DropdownList.rowRadius, isRaised: true)
  }
}

struct DropdownList: View {
  static let defaultWidth: CGFloat = 172
  static let rowHeight: CGFloat = 32
  static let inset: CGFloat = 5
  static let radius: CGFloat = 12
  static let rowRadius: CGFloat = 7
  static let rowInset: CGFloat = 9
  static let gap: CGFloat = 8
  static let rowFont = Font.interface(size: 14, weight: .medium)
  // A checked choice persists when the keyboard highlight moves to another row.
  static func rowFont(selected: Bool) -> Font {
    selected ? .interface(size: 14, weight: .bold) : rowFont
  }
  static let dividerHeight: CGFloat = 9
  let items: [MenuChoice]
  let width: CGFloat
  var allowsMultiple = false
  let close: () -> Void
  @State private var navigation = DropdownNavigation()
  @State private var notebooks: NotebookOptions?
  @State private var highlight: Int?
  @FocusState private var focused: Bool

  private func back() {
    if navigation.pages.isEmpty { close() } else { navigation.goBack() }
    highlight = nil
  }

  private func choose(_ item: MenuChoice, at index: Int) {
    guard item.enabled else { return }
    if let options = item.notebooks {
      notebooks = options()
      highlight = nil
    } else if navigation.navigate(item, at: index) {
      highlight = nil
    } else if allowsMultiple {
      item.action()
    } else {
      close()
      DispatchQueue.main.async(execute: item.action)
    }
  }

  var body: some View {
    if let notebooks {
      NotebookPicker(options: notebooks, back: { self.notebooks = nil }, close: close)
    } else {
      menu
    }
  }

  @ViewBuilder private var menu: some View {
    let choices = navigation.rows(items)
    let height = choices.reduce(CGFloat.zero) { $0 + ($1.isDivider ? Self.dividerHeight : Self.rowHeight) }
    ScrollViewReader { proxy in
      StashScrollView(rowInset: DropdownList.inset) {
        LazyVStack(spacing: 0) {
          ForEach(choices.indices, id: \.self) { index in
            let item = choices[index]
            if item.isDivider {
              Divider().frame(height: Self.dividerHeight)
            } else {
              Button { choose(item, at: index) } label: {
                MenuRowLabel {
                  Icon(item.icon, size: IconSize.compact).foregroundStyle(item.destructive ? Color.late : item.tint)
                  Text(item.title).lineLimit(1).truncationMode(.middle)
                    .foregroundStyle(item.destructive ? Color.late : .ink)
                  Spacer(minLength: 0)
                  if item.selected { MenuCheckmark() }
                  if item.children != nil || item.notebooks != nil { Icon("chevron-right", size: IconSize.disclosure).foregroundStyle(Color.secondaryInk) }
                }
                .font(DropdownList.rowFont(selected: item.selected))
              }
              .buttonStyle(.menuRow(selected: highlight == index))
              .focusable(false).disabled(!item.enabled)
              .accessibilityLabel(item.title).accessibilityAddTraits(item.selected ? .isSelected : [])
              .help(item.title).id(index)
            }
          }
        }
      }
      .scrollBounceBehavior(.basedOnSize)
      .frame(height: min(height, 420))
      .onChange(of: navigation.pages.count, initial: true) {
        proxy.scrollTo(choices.firstIndex(where: \.selected) ?? 0, anchor: .center)
      }
      .onChange(of: highlight) { if let highlight { proxy.scrollTo(highlight) } }
    }
    .padding(.vertical, Self.inset).frame(width: width)
    .background(Color.raised, in: .rect(cornerRadius: Self.radius))
    .overlay(RoundedRectangle(cornerRadius: Self.radius).strokeBorder(Color.raisedLine, lineWidth: 1).allowsHitTesting(false))
    .focusable().focusEffectDisabled().focused($focused).onAppear { focused = true }
    .onKeyPress(keys: [.upArrow, .downArrow, .return, .escape, .leftArrow, .rightArrow, .space]) { key in
      let available = choices.indices.filter { choices[$0].enabled }
      switch key.key {
      case .escape: close()
      case .leftArrow: back()
      case .upArrow, .downArrow:
        guard !available.isEmpty else { return .ignored }
        let down = key.key == .downArrow
        let current = highlight ?? choices.firstIndex(where: \.selected)
        let start = current.flatMap { available.firstIndex(of: $0) } ?? (down ? -1 : 0)
        highlight = available[(start + (down ? 1 : -1) + available.count) % available.count]
      default:
        guard let index = highlight, choices.indices.contains(index) else { return .ignored }
        if key.key != .rightArrow || choices[index].children != nil || choices[index].notebooks != nil { choose(choices[index], at: index) }
      }
      return .handled
    }
  }
}

extension MenuChoice {
  @MainActor static func priorities(_ current: Priority, choose: @escaping (Priority) -> Void) -> [Self] {
    Priority.allCases.reversed().map { priority in
      Self(priority.label, priority == .none ? "flag" : "flag.fill",
           tint: priority == .none ? .ink : priority.color, selected: priority == current) { choose(priority) }
    }
  }

  @MainActor static func stages(_ current: TaskStage, choose: @escaping (TaskStage) -> Void) -> [Self] {
    TaskStage.allCases.map { stage in
      var choice = Self(stage.label, stage.menuIcon, tint: stage.color, selected: stage == current) { choose(stage) }
      choice.taskStage = stage
      return choice
    }
  }

  @MainActor static func projects(_ library: Library, _ current: String?, choose: @escaping (String?) -> Void) -> [Self] {
    [Self("Inbox", "inbox", selected: current == nil) { choose(nil) }] + library.projects.map { project in
      Self(project.name, "target", tint: project.tint.waves[0], selected: project.id == current) { choose(project.id) }
    }
  }
}

extension NoteStatus {
  var menuIcon: String {
    switch self {
    case .active: "circle-play"
    case .onHold: "circle-pause"
    case .completed: "circle-check"
    case .dropped: "circle-x"
    }
  }
}

extension MenuChoice {
  static func statuses(_ current: NoteStatus?, none: String, choose: @escaping (NoteStatus?) -> Void) -> [Self] {
    [Self(none, "circle", selected: current == nil) { choose(nil) }] + NoteStatus.allCases.map { status in
      Self(status.label, status.menuIcon, selected: current == status) { choose(status) }
    }
  }

  static func projectStatuses(_ current: ProjectStatus, choose: @escaping (ProjectStatus) -> Void) -> [Self] {
    ProjectStatus.allCases.map { status in
      let icon = switch status {
      case .active: "circle-play"
      case .planned: "circle"
      case .onHold: "circle-pause"
      case .done: "circle-check"
      case .cancelled: "circle-x"
      }
      return Self(status.label, icon, selected: status == current) { choose(status) }
    }
  }
}
