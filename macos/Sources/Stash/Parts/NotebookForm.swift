import StashModel
import SwiftUI

extension View {
  func notebookPopover(_ app: AppModel, draft: Binding<Notebook?>, editing: Bool = false) -> some View {
    popover(item: draft, arrowEdge: .bottom) { notebook in
      NotebookForm(app: app, draft: notebook, editing: editing) { draft.wrappedValue = nil }
        .presentationBackground(Color.raised)
        .presentationCornerRadius(CornerRadius.form)
    }
  }
}

struct NotebookForm: View {
  let app: AppModel
  @State var draft: Notebook
  var editing = false
  let close: () -> Void
  @State private var focused: FieldFocus = .none
  private var parent: Notebook? { app.library.notebook(draft.parentID) }
  private var isFolder: Bool { parent?.rootID != nil }
  private var canSave: Bool { !draft.name.allSatisfy(\.isWhitespace) }

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      Text(editing ? "Edit notebook" : isFolder ? "New subfolder" : "New notebook")
        .font(.interface(size: 19, weight: .bold)).accessibilityAddTraits(.isHeader)
      InputField(text: $draft.name, placeholder: "Name", takesFocus: true, selectsOnOpen: editing, onFocus: { focused = $0 }, onKey: { key, _ in
        switch key {
        case .submit: save()
        case .escape: close()
        default: return false
        }
        return true
      })
      .padding(.horizontal, Spacing.fieldInset).frame(height: 38)
      .background(Color.raisedFill, in: .rect(cornerRadius: CornerRadius.field))
      .overlay(FieldOutline(focus: focused))
      .padding(.top, Spacing.formHeading)

      if !isFolder { TintPicker(tint: $draft.tint, large: true).padding(.top, 8) }
      if !editing { inside }

      Button(action: save) {
        Text(editing ? "Save" : isFolder ? "Create subfolder" : "Create notebook").frame(maxWidth: .infinity)
      }
      .buttonStyle(BlockButtonStyle(isPrimary: true)).disabled(!canSave).padding(.top, 14)
      if editing {
        Button("Delete notebook…") {
          close()
          DispatchQueue.main.async { app.askToDeleteNotebook(draft.id) }
        }
        .buttonStyle(.stashPlain).font(.interface(size: 14, weight: .medium)).foregroundStyle(Color.late)
        .frame(maxWidth: .infinity, minHeight: DropdownList.rowHeight).padding(.top, 5)
      } else if !isFolder {
        Divider().overlay(Color.line).padding(.top, 16)
        Button {
          close()
          DispatchQueue.main.async { app.chooseFolder() }
        } label: {
          MenuRowLabel {
            Icon("folder-symlink", size: IconSize.compact)
            Text("Link a Markdown folder").font(DropdownList.rowFont)
            Spacer(minLength: 0)
          }
        }
        .buttonStyle(.menuRow())
        .disabled(app.storage == nil || app.storage?.workingOnFolder == true)
        .padding(.horizontal, -DropdownList.rowInset).padding(.top, 6)
      }
    }
    .padding(.horizontal, 19).padding(.top, Spacing.formTop).padding(.bottom, isFolder ? 19 : 9)
    .frame(width: 344).foregroundStyle(Color.ink).background(Color.raised)
    .onExitCommand(perform: close)
  }

  private var inside: some View {
    HStack(spacing: 8) {
      Text("Inside").font(InterfaceType.propertyLabel).foregroundStyle(Color.secondaryInk).frame(width: 76, alignment: .leading)
      if isFolder {
        Text(parent?.name ?? "").lineLimit(1).truncationMode(.middle)
      } else {
        NotebookDropdown {
          NotebookOptions(app.library, current: draft.parentID, linked: false) { draft.parentID = $0 }
        } label: {
          CreationValue(parent?.name, placeholder: "Nothing")
        }
        .accessibilityLabel("Inside, \(parent?.name ?? "Nothing")")
      }
    }
    .font(InterfaceType.propertyValue).padding(.top, 10)
  }

  private func save() {
    guard canSave else { return }
    close()
    if editing { app.save(draft) } else { app.addNotebook(draft) }
  }
}
