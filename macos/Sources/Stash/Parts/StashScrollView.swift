import StashEditor
import SwiftUI

struct StashScrollView<Content: View>: View {
  let axes: Axis.Set
  let content: Content
  /// In compact lists the permanent scrollbar replaces the trailing row inset.
  let rowInset: CGFloat
  @State private var reservedSpace: CGFloat = 0
  private enum Space { case viewport }

  init(_ axes: Axis.Set = .vertical, rowInset: CGFloat = 0, @ViewBuilder content: () -> Content) {
    self.axes = axes
    self.rowInset = rowInset
    self.content = content()
  }

  var body: some View {
    let horizontal = axes == .horizontal
    // SwiftUI reserves the system track size even when AppKit tiles our narrower scrollbar.
    // Measure across the scroll direction so short content and overlay indicators keep their insets.
    let inset = reservedSpace > 0 ? NSScrollView.stashGutter - reservedSpace : rowInset
    ScrollView(axes) {
      content
        .padding(horizontal ? .top : .leading, rowInset)
        .padding(horizontal ? .bottom : .trailing, inset)
        .frame(maxWidth: horizontal ? nil : .infinity, maxHeight: horizontal ? .infinity : nil)
        .background(ScrollbarInstaller())
        .onGeometryChange(for: CGFloat.self) { proxy in
          guard let viewport = proxy.bounds(of: .named(Space.viewport)) else { return 0 }
          let gap = horizontal ? viewport.height - proxy.size.height : viewport.width - proxy.size.width
          return max(0, gap)
        } action: { reservedSpace = $0 }
    }
    .coordinateSpace(name: Space.viewport)
  }
}

struct ScrollbarInstaller: NSViewRepresentable {
  var forTextEditor = false

  func makeNSView(context: Context) -> Anchor {
    let anchor = Anchor()
    anchor.forTextEditor = forTextEditor
    return anchor
  }
  func updateNSView(_ view: Anchor, context: Context) {}

  final class Anchor: NSView {
    var forTextEditor = false

    override func viewDidMoveToWindow() {
      super.viewDidMoveToWindow()
      guard window != nil else { return }
      if forTextEditor {
        // TextEditor owns its scroll view. Locate its text field after SwiftUI lays it out.
        DispatchQueue.main.async { [weak self] in
          guard let self, let root = window?.contentView else { return }
          let point = convert(NSPoint(x: bounds.midX, y: bounds.midY), to: root.superview)
          let text = root.hitTest(point) as? NSTextView
          text?.enclosingScrollView?.useStashScrollbars()
        }
      } else {
        enclosingScrollView?.useStashScrollbars()
      }
    }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
  }
}
