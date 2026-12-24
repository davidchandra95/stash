import StashModel
import SwiftUI

/// Use the button's live bounds so the form follows resizing and compact page headers.
struct CreationAnchors: PreferenceKey {
  typealias Value = [AppModel.CreationOrigin: Anchor<CGRect>]
  static var defaultValue: Value { [:] }
  static func reduce(value: inout Value, nextValue: () -> Value) {
    value.merge(nextValue()) { _, next in next }
  }
}

extension View {
  func creationAnchor(_ origin: AppModel.CreationOrigin) -> some View {
    anchorPreference(key: CreationAnchors.self, value: .bounds) { [origin: $0] }
  }
}

/// Keep the entire card inside the window, even after expanding Options.
struct CreationPlacement: Layout {
  let source: CGRect?

  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    proposal.replacingUnspecifiedDimensions()
  }

  func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
    guard let card = subviews.first else { return }
    let size = card.sizeThatFits(.unspecified)
    let x = (source?.midX ?? bounds.width - 56) - size.width / 2
    let y = (source?.maxY ?? 46) + 8
    let origin = CGPoint(x: bounds.minX + max(8, min(x, bounds.width - size.width - 8)),
                         y: bounds.minY + max(8, min(y, bounds.height - size.height - 8)))
    card.place(at: origin, anchor: .topLeading, proposal: ProposedViewSize(size))
  }
}

/// The shared 38 pt value field for notebook, schedule and status choices.
struct CreationValue: View {
  let title: String
  let icon: String
  let isEmpty: Bool

  init(_ value: String?, placeholder: String = "None", icon: String = "chevron-down") {
    self.title = value ?? placeholder
    self.icon = icon
    self.isEmpty = value == nil
  }

  var body: some View {
    HStack(spacing: 6) {
      Text(title).lineLimit(1).truncationMode(.middle)
        .font(isEmpty ? InterfaceType.propertyLabel : InterfaceType.propertyValue)
        .foregroundStyle(isEmpty ? Color.secondaryInk : .ink)
      Spacer(minLength: 0)
      Icon(icon, size: IconSize.disclosure)
    }
    .padding(.leading, 14).padding(.trailing, 9).frame(height: 38)
    .background(Color.raisedFill, in: .rect(cornerRadius: CornerRadius.field)).contentShape(.rect).help(title)
  }
}

struct CreationRow<Content: View>: View {
  let title: String
  @ViewBuilder let content: () -> Content
  var body: some View {
    HStack(alignment: .top, spacing: 8) {
      Text(title).font(InterfaceType.propertyLabel).foregroundStyle(Color.secondaryInk)
        .frame(width: 76, height: 38, alignment: .leading)
      content()
    }
  }
}

struct CreationForm<Fields: View>: View {
  let app: AppModel
  let title: String
  let placeholder: String
  @Binding var name: String
  var tint: Binding<Tint>?
  var options = ""
  var summary = ""
  var submitTitle: String?
  var editing = false
  var error: String?
  let save: () -> Void
  @ViewBuilder let fields: (Bool) -> Fields
  @State private var expanded = false
  @State private var focused: FieldFocus = .none

  private var heading: String { editing ? "Edit \(title)" : "New \(title)" }
  private var canSave: Bool { error == nil && !name.allSatisfy(\.isWhitespace) }

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      HStack {
        Text(heading).font(.interface(size: 19, weight: .bold)).accessibilityAddTraits(.isHeader)
        Spacer()
        if let tint {
          Button { expanded.toggle() } label: {
            HStack(spacing: 5) {
              Circle().fill(tint.wrappedValue.waves[0]).frame(width: 11, height: 11)
              Text(options).font(.interface(size: 13, weight: .medium))
              Icon(expanded ? "chevron-up" : "chevron-down", size: 13)
            }
            .foregroundStyle(Color.secondaryInk).frame(height: 24).contentShape(.rect)
          }
          .buttonStyle(.stashPlain).accessibilityValue(expanded ? "Expanded" : "Collapsed")
        } else {
          Text(summary).font(.interface(size: 13)).monospacedDigit().foregroundStyle(Color.secondaryInk)
        }
      }
      InputField(text: $name, placeholder: placeholder, takesFocus: true, selectsOnOpen: editing, onFocus: { focused = $0 }) { key, _ in
        switch key {
        case .submit: if canSave { save() }
        case .escape: app.dismissOverlay()
        default: return false
        }
        return true
      }
      .padding(.horizontal, Spacing.fieldInset).frame(height: 38)
      .background(Color.raisedFill, in: .rect(cornerRadius: CornerRadius.field))
      .overlay(FieldOutline(focus: focused))
      .padding(.top, Spacing.formHeading)
      VStack(alignment: .leading, spacing: 5) {
        fields(expanded)
        if expanded, let tint { TintPicker(tint: tint, large: true) }
        if let error { Text(error).font(InterfaceType.message).foregroundStyle(Color.late) }
      }
      .padding(.top, 7)
      Button(action: save) {
        Text(submitTitle ?? "Create \(title)").frame(maxWidth: .infinity)
      }
      .buttonStyle(BlockButtonStyle(isPrimary: true)).disabled(!canSave).padding(.top, error == nil ? 14 : 10)
    }
    .padding(.horizontal, 19).padding(.top, Spacing.formTop).padding(.bottom, error == nil ? 17 : 12)
    .frame(width: 344).foregroundStyle(Color.ink)
    .background {
      RoundedRectangle(cornerRadius: CornerRadius.form).fill(Color.raised)
        .shadow(color: .black.opacity(0.12), radius: 17, y: 8)
        .shadow(color: .black.opacity(0.07), radius: 3, y: 1)
    }
    .onExitCommand { app.dismissOverlay() }
    .accessibilityElement(children: .contain)
    .accessibilityLabel(heading)
  }
}

struct ProjectForm: View {
  let app: AppModel
  @State var project: Project
  let editing: Bool
  @FocusState private var descriptionFocused: Bool
  private var dateError: String? {
    guard let start = project.start, let end = project.end, start > end else { return nil }
    return "The end has to be on or after the start."
  }

  var body: some View {
    CreationForm(app: app, title: "project", placeholder: "Paint the hallway", name: $project.name,
                 tint: $project.tint, options: "Options", submitTitle: editing ? "Save project" : nil,
                 editing: editing, error: dateError, save: save) { expanded in
      CreationRow(title: "Notebook") {
        NotebookDropdown {
          NotebookOptions(app.library, current: project.notebookID) { project.notebookID = $0 }
        } label: {
          CreationValue(app.library.notebook(project.notebookID)?.name)
        }
      }
      if expanded {
        CreationRow(title: "Status") {
          Dropdown {
            MenuChoice.projectStatuses(project.status) { project.status = $0 }
          } label: { CreationValue(project.status.label) }
        }
        CreationRow(title: "Starts") { DayPill(title: "Start", day: $project.start, inForm: true) }
      }
      CreationRow(title: "Ends") { DayPill(title: "End", day: $project.end, inForm: true) }
      TextField("Description", text: $project.details, axis: .vertical)
        .textFieldStyle(.plain).font(InterfaceType.field).lineLimit(3, reservesSpace: true)
        .padding(.horizontal, Spacing.fieldInset).frame(height: 70)
        .background(Color.raisedFill, in: .rect(cornerRadius: CornerRadius.field))
        .focused($descriptionFocused).fieldOutline(isFocused: descriptionFocused).padding(.top, 5)
    }
  }

  private func save() {
    project.name = project.name.trimmingCharacters(in: .whitespacesAndNewlines)
    app.save(project)
  }
}

struct HabitForm: View {
  let app: AppModel
  @State var habit: Habit

  var body: some View {
    CreationForm(app: app, title: "habit", placeholder: "Stretch in the morning", name: $habit.name,
                 tint: $habit.tint, options: "Color", save: save) { _ in
      CreationRow(title: "Starts") {
        DayPill(title: "Start", day: Binding(get: { habit.start }, set: { habit.start = $0 ?? habit.start }),
                isRequired: true, inForm: true)
      }
      CreationRow(title: "Repeat") { FrequencyPicker(frequency: $habit.frequency, inForm: true) }
    }
  }

  private func save() {
    habit.name = Habit.limited(habit.name.trimmingCharacters(in: .whitespacesAndNewlines), to: Habit.maxName)
    app.add(habit)
  }
}
