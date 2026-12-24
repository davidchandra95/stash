import StashEditor
import StashModel
import SwiftUI

extension TaskStage {
  var menuIcon: String {
    switch self {
    case .toDo: "circle.dotted"
    case .doing: "circle-play"
    case .done: "circle-check"
    case .cancelled: "circle-x"
    }
  }

  private var ink: NSColor {
    switch self {
    case .toDo: .adaptive(0x5c626c, 0xbcc1c9)
    case .doing: .adaptive(0x0862bf, 0x72b7ff)
    case .done: .adaptive(0x0f703b, 0x61d493)
    case .cancelled: .adaptive(0xb92d30, 0xff8786)
    }
  }

  var color: Color { Color(nsColor: ink) }

  /// AppKit menus need a colored image. Only text attachments add a background.
  @MainActor private static func images(withBackground: Bool) -> [Self: NSImage] {
    var images: [Self: NSImage] = [:]
    let inset: CGFloat = withBackground ? 2 : 0
    let side = IconSize.compact + 2 * inset
    for stage in allCases {
      guard let icon = Icons.image(stage.menuIcon, size: IconSize.compact)
        ?? NSImage(systemSymbolName: stage.menuIcon, accessibilityDescription: nil) else { continue }
      let color = stage.ink
      images[stage] = NSImage(size: NSSize(width: side, height: side), flipped: false) { bounds in
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        guard let context = NSGraphicsContext.current?.cgContext else { return false }
        context.beginTransparencyLayer(auxiliaryInfo: nil)
        icon.draw(in: bounds.insetBy(dx: inset, dy: inset))
        color.setFill()
        bounds.fill(using: .sourceIn)
        context.endTransparencyLayer()
        if withBackground {
          color.withAlphaComponent(0.13).setFill()
          NSBezierPath(roundedRect: bounds, xRadius: 6, yRadius: 6).fill()
        }
        return true
      }
    }
    return images
  }
  @MainActor private static let menuImages = images(withBackground: false)
  @MainActor private static let marks = images(withBackground: true)
  @MainActor var menuImage: NSImage? { Self.menuImages[self] }
  @MainActor var mark: NSImage? { Self.marks[self] }
}

struct TaskStageBadge: View {
  let stage: TaskStage
  var joined = false
  var hovered = false

  var body: some View {
    HStack(spacing: 6) {
      Icon(stage.menuIcon, size: IconSize.compact)
      Text(stage.label).font(DropdownList.rowFont)
    }
    .fixedSize()
    .foregroundStyle(stage.color)
    .padding(.horizontal, 7).frame(height: 25)
    .background(stage.color.opacity(hovered ? 0.21 : 0.13),
      in: .rect(topLeadingRadius: 6, bottomLeadingRadius: 6,
                bottomTrailingRadius: joined ? 0 : 6, topTrailingRadius: joined ? 0 : 6))
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(stage.label)
  }
}

struct TaskStageMark: View {
  let stage: TaskStage
  var size: CGFloat = 18
  var body: some View {
    Icon(stage.menuIcon, size: size)
      .foregroundStyle(stage.color)
      .padding(3)
      .background(stage.color.opacity(0.13), in: .rect(cornerRadius: 7))
      .accessibilityLabel(stage.label)
  }
}

struct TaskCheck: View {
  let task: TaskItem
  var hitHeight: CGFloat = 40

  var body: some View {
    Hoverable { hovered in
      TaskStageMark(stage: hovered && !task.isDone ? .done : task.stage, size: 20)
        .overlay(alignment: .bottomTrailing) {
          if task.isOpen && task.priority != .none {
            Icon("flag.fill", size: 10).foregroundStyle(task.priority.color).offset(x: 4, y: 2)
          }
        }
        .frame(width: 36, height: hitHeight)
        .contentShape(.rect)
    }
    .accessibilityValue(task.isOpen && task.priority != .none ? "\(task.stage.label), \(task.priority.label) priority" : task.stage.label)
  }
}
