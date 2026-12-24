import StashModel
import SwiftUI

extension View {
  func notebookPopover(_ app: AppModel, draft: Binding<Notebook?>, editing: Bool = false) -> some View {
    popover(item: draft, arrowEdge: .bottom) { notebook in
      NotebookForm(app: app, draft: notebook, editing: editing) { draft.wrappedValue = nil }
        .presentationBackground(Color.raised)
        .presentationCornerRadius(14)
    }
  }
}

struct NotebookForm: View {
  let app: AppModel
  @State var draft: Notebook
  var editing = false
  let close: () -> Void
  @State private var focused = false
  private var parent: Notebook? { app.library.notebook(draft.parentID) }
  private var isFolder: Bool { parent?.rootID != nil }
  private var canSave: Bool { !draft.name.allSatisfy(\.isWhitespace) }

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      Text(editing ? "Edit notebook" : isFolder ? "New subfolder" : "New notebook")
        .font(.system(size: 19, weight: .bold)).accessibilityAddTraits(.isHeader)
      InputField(text: $draft.name, placeholder: "Name", takesFocus: true, selectsOnOpen: editing, onFocus: { focused = $0 }, onKey: { key, _ in
        switch key {
        case .submit: save()
        case .escape: close()
        default: return false
        }
        return true
      })
      .padding(.horizontal, 12).frame(height: 38)
      .background(Color.raisedFill, in: .rect(cornerRadius: 9))
      .overlay(RoundedRectangle(cornerRadius: 12).stroke(focused ? Color.accent : .clear, lineWidth: 2).padding(-3))
      .padding(.top, 14)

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
        .buttonStyle(.plain).font(.system(size: 14, weight: .medium)).foregroundStyle(Color.late)
        .frame(maxWidth: .infinity, minHeight: 34).padding(.top, 5)
      } else if !isFolder {
        Divider().overlay(Color.line).padding(.top, 16)
        Button {
          close()
          DispatchQueue.main.async { app.chooseFolder() }
        } label: {
          HStack(spacing: 11) {
            Icon("folder-symlink", size: 17)
            Text("Link a Markdown folder").font(.system(size: 15, weight: .medium))
            Spacer(minLength: 0)
          }
          .padding(.horizontal, 7).frame(height: 34).contentShape(.rect)
        }
        .buttonStyle(RowButtonStyle(radius: 7, isRaised: true))
        .disabled(app.storage == nil || app.storage?.workingOnFolder == true)
        .padding(.horizontal, -7).padding(.top, 6)
      }
    }
    .padding(.horizontal, 19).padding(.top, 20).padding(.bottom, isFolder ? 19 : 9)
    .frame(width: 344).foregroundStyle(Color.ink).background(Color.raised)
    .onExitCommand(perform: close)
  }

  private var inside: some View {
    HStack(spacing: 8) {
      Text("Inside").font(.system(size: 14)).foregroundStyle(Color.secondaryInk).frame(width: 76, alignment: .leading)
      if isFolder {
        Text(parent?.name ?? "").lineLimit(1).truncationMode(.middle)
      } else {
        NotebookDropdown {
          NotebookOptions(app.library, current: draft.parentID, linked: false) { draft.parentID = $0 }
        } label: {
          HStack(spacing: 8) {
            Text(parent?.name ?? "Nothing").lineLimit(1).truncationMode(.middle)
            Spacer(minLength: 0)
            Icon("chevron-down", size: 14)
          }
          .padding(.leading, 14).padding(.trailing, 9).frame(height: 38)
          .background(Color.raisedFill, in: .rect(cornerRadius: 9)).contentShape(.rect)
        }
        .accessibilityLabel("Inside, \(parent?.name ?? "Nothing")")
      }
    }
    .font(.system(size: 15)).padding(.top, 10)
  }

  private func save() {
    guard canSave else { return }
    close()
    if editing { app.save(draft) } else { app.addNotebook(draft) }
  }
}
