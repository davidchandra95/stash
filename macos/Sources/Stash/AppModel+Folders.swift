import AppKit
import StashModel
import StashStorage

extension AppModel {
  func folderTask(_ action: @escaping @MainActor (Storage) async throws -> Void) {
    guard let storage else { return }
    settle()
    Task {
      do { try await action(storage) }
      catch { say(error.localizedDescription) }
    }
  }

  private func confirmFolder(_ title: String, _ explanation: String, _ action: String) async -> Bool {
    guard let window else { return false }
    let alert = NSAlert()
    alert.messageText = title
    alert.informativeText = explanation
    alert.addButton(withTitle: action)
    alert.addButton(withTitle: "Cancel")
    return await alert.beginSheetModal(for: window) == .alertFirstButtonReturn
  }

  func chooseFolder(replacing root: String? = nil) {
    guard let window else { return }
    folderTask { [self] storage in
      let panel = NSOpenPanel()
      panel.canChooseDirectories = true
      panel.canChooseFiles = false
      panel.allowsMultipleSelection = false
      panel.prompt = root == nil ? "Link Folder" : "Locate Folder"
      guard await panel.beginSheetModal(for: window) == .OK, let url = panel.url else { return }
      let scan = try await storage.scanFolder(url)
      let count = "\(scan.files) Markdown \(scan.files == 1 ? "file" : "files")"
      let message = """
        \(scan.path)
        \(count) found. Edits, renames and moves in Stash will change the files here. Linked files stay on this Mac and are excluded from Stash sync.
        """
      guard await confirmFolder("Link “\(url.lastPathComponent)”?", message, root == nil ? "Link Folder" : "Use This Folder") else { return }
      if let root { try await storage.locateFolder(root, at: url) }
      else { try await storage.linkFolder(scan, named: url.lastPathComponent) }
      if let id = storage.roots.first(where: { $0.path == scan.path })?.id,
        let book = library.notebooks.first(where: { $0.rootID == id && $0.relativePath == "" }) {
        open(book)
      }
    }
  }

  func convertFolder(_ book: Notebook) {
    folderTask { [self] storage in
      guard await confirmFolder("Convert “\(book.name)” to a Stash notebook?",
        "Stash will stop following the folder and keep its notes in your library. The original files stay where they are. The new notes can sync with your other devices.", "Convert")
      else { return }
      try await storage.convertFolder(book.id)
      say("Converted “\(book.name)” to a Stash notebook")
    }
  }

  func folderURL(_ book: Notebook) -> URL? {
    guard let root = storage?.roots.first(where: { $0.id == book.rootID }) else { return nil }
    return URL(fileURLWithPath: root.path, isDirectory: true).appending(path: book.relativePath ?? "")
  }

  func folderChoices(_ book: Notebook, root: String) -> [MenuChoice] {
    var items = [
      MenuChoice("New Note Here", "notebook-pen") { self.newNote(in: book.id) },
      MenuChoice("New Subfolder…", "folder.badge.plus") { self.newNotebook(in: book.id) },
      .divider,
      MenuChoice("Refresh Folder", "arrow.clockwise") {
        self.folderTask { storage in
          try await storage.refreshFolder(root)
          self.say("Folder refreshed")
        }
      },
      MenuChoice("Show in Finder", "folder") {
        if let url = self.folderURL(book) { NSWorkspace.shared.activateFileViewerSelecting([url]) }
      },
      MenuChoice("Export…", "download") { self.export(notebook: book) },
    ]
    if book.relativePath == "" {
      items += [
        .divider,
        MenuChoice("Locate Folder…", "magnifyingglass") { self.chooseFolder(replacing: root) },
        MenuChoice("Convert to Stash Notebook…", "notebook") { self.convertFolder(book) },
      ]
    }
    return items
  }
}
