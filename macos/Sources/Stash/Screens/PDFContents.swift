import PDFKit
import SwiftUI

/// Use the document's outline when available. Files without bookmarks
/// still have a navigable list, without extracting text from every page.
struct PDFContents: View {
  let reader: PDFReader
  var dismissOnJump = false

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      Text("Contents").font(InterfaceType.panelHeading).accessibilityAddTraits(.isHeader)
        .padding(.horizontal, 22).padding(.top, 14)
      ScrollViewReader { proxy in
        StashScrollView(rowInset: 10) {
          LazyVStack(alignment: .leading, spacing: 2) {
            if let root = reader.view.document?.outlineRoot, root.numberOfChildren > 0 {
              PDFBookmarks(root: root, contents: self).id(reader.item.id)
            } else {
              ForEach(0..<reader.count, id: \.self) { index in
                entry("Page \(index + 1)", page: index + 1, showPage: false) {
                  reader.go(index + 1)
                }
              }
            }
          }
        }
        .onChange(of: reader.position.page, initial: true) {
          if (reader.view.document?.outlineRoot?.numberOfChildren ?? 0) == 0 {
            proxy.scrollTo(reader.position.page - 1)
          }
        }
      }
    }
    .background(Color.paper)
    .overlay(alignment: .trailing) { Color.line.frame(width: 1) }
  }

  fileprivate func entry(_ name: String, page: Int?, showPage: Bool = true, jump: @escaping () -> Void) -> some View {
    let current = page == reader.position.page
    return Button {
      jump()
      if dismissOnJump { reader.showsContents = false }
    } label: {
      VStack(alignment: .leading, spacing: 3) {
        Text(name).font(.interface(size: 15, weight: .semibold)).lineLimit(1)
        if showPage, let page {
          Text("Page \(page)").font(.interface(size: 13)).foregroundStyle(Color.secondaryInk)
        }
      }
      .padding(.vertical, 9).padding(.horizontal, 12)
      .frame(maxWidth: .infinity, alignment: .leading)
    }
    .buttonStyle(RowButtonStyle(isSelected: current)).help(name)
    .accessibilityAddTraits(current ? .isSelected : [])
  }
}

/// Keep the list flat so expanding a deep outline cannot use up the whole sidebar.
struct PDFBookmarks: View {
  let root: PDFOutline
  let contents: PDFContents
  @State var expanded = Set<IndexPath>()

  struct Row: Identifiable {
    let id: IndexPath
    let bookmark: PDFOutline
    var indent: CGFloat { CGFloat(min(4, id.count - 1)) * 16 }
    var name: String { bookmark.label ?? "Section \((id.last ?? 0) + 1)" }
  }

  static func rows(_ root: PDFOutline, expanded: Set<IndexPath>) -> [Row] {
    var rows: [Row] = []
    var stack = [(root, IndexPath(), 0)]
    while let (parent, path, index) = stack.popLast() {
      guard index < parent.numberOfChildren else { continue }
      stack.append((parent, path, index + 1))
      guard let child = parent.child(at: index) else { continue }
      let id = path.appending(index)
      rows.append(Row(id: id, bookmark: child))
      if expanded.contains(id) { stack.append((child, id, 0)) }
    }
    return rows
  }

  var body: some View {
    ForEach(Self.rows(root, expanded: expanded)) { row in
      HStack(spacing: 0) {
        if row.bookmark.numberOfChildren > 0 {
          let open = expanded.contains(row.id)
          Button {
            if open { expanded.remove(row.id) } else { expanded.insert(row.id) }
          } label: {
            Icon(open ? "chevron-down" : "chevron-right", size: 13)
              .frame(width: 24, height: 30).contentShape(.rect)
          }
          .buttonStyle(RowButtonStyle(radius: 6))
          .accessibilityLabel("\(open ? "Collapse" : "Expand") \(row.name)")
        }
        label(row.bookmark, row.name)
          .padding(.leading, row.id.count > 1 && row.bookmark.numberOfChildren == 0 ? 24 : 0)
      }
      .padding(.leading, row.indent)
    }
  }

  @ViewBuilder private func label(_ child: PDFOutline, _ name: String) -> some View {
    let view = contents.reader.view
    if let destination = child.destination ?? (child.action as? PDFActionGoTo)?.destination,
       let page = destination.page, let document = view.document, page.document === document {
      contents.entry(name, page: document.index(for: page) + 1) { view.go(to: destination) }
    } else {
      Text(name).font(.interface(size: 14, weight: .semibold)).lineLimit(1).padding(10).help(name)
    }
  }
}
