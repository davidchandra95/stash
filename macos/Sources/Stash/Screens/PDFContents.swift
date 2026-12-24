import PDFKit
import SwiftUI

/// Use the document's outline when available. Files without bookmarks
/// still have a navigable list, without extracting text from every page.
struct PDFContents: View {
  let reader: PDFReader
  var dismissOnJump = false

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      Text("Contents").font(.system(size: 17, weight: .bold)).accessibilityAddTraits(.isHeader)
        .padding(.horizontal, 22).padding(.top, 14)
      ScrollViewReader { proxy in
        StashScrollView(rowInset: 10) {
          LazyVStack(alignment: .leading, spacing: 2) {
            if let root = reader.view.document?.outlineRoot, root.numberOfChildren > 0 {
              PDFBookmarks(parent: root, contents: self)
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
        Text(name).font(.system(size: 15, weight: .semibold)).lineLimit(1)
        if showPage, let page {
          Text("Page \(page)").font(.system(size: 13)).foregroundStyle(Color.secondaryInk)
        }
      }
      .padding(.vertical, 9).padding(.horizontal, 12)
      .frame(maxWidth: .infinity, alignment: .leading)
    }
    .buttonStyle(RowButtonStyle(isSelected: current)).help(name)
    .accessibilityAddTraits(current ? .isSelected : [])
  }
}

private struct PDFBookmarks: View {
  let parent: PDFOutline
  let contents: PDFContents

  var body: some View {
    ForEach(0..<parent.numberOfChildren, id: \.self) { index in
      if let child = parent.child(at: index) {
        if child.numberOfChildren > 0 {
          DisclosureGroup {
            PDFBookmarks(parent: child, contents: contents)
          } label: { label(child, index) }
        } else { label(child, index) }
      }
    }
  }

  @ViewBuilder private func label(_ child: PDFOutline, _ index: Int) -> some View {
    let name = child.label ?? "Section \(index + 1)"
    let view = contents.reader.view
    if let destination = child.destination ?? (child.action as? PDFActionGoTo)?.destination,
       let page = destination.page, let document = view.document, page.document === document {
      contents.entry(name, page: document.index(for: page) + 1) { view.go(to: destination) }
    } else {
      Text(name).font(.system(size: 14, weight: .semibold)).lineLimit(1).padding(10)
    }
  }
}
