import AppKit
import SwiftUI

enum IconSize {
  static let pillArrow: CGFloat = 13
  static let chip: CGFloat = 14
  static let pill: CGFloat = 15
  static let disclosure: CGFloat = 15
  static let compact: CGFloat = 16
  static let standard: CGFloat = 18
}

/// The Lucide icons of the design, read from `icons.json`. Their license is next to it.
@MainActor
enum Icons {
  private struct Key: Hashable { let name: String, size: CGFloat, stroke: CGFloat, isFilled: Bool }
  private static var made: [Key: NSImage] = [:]
  static let shapes: [String: String] = {
    let url = Bundle.module.url(forResource: "icons", withExtension: "json")!
    return try! JSONDecoder().decode([String: String].self, from: Data(contentsOf: url))
  }()

  /// Nil for a name that isn't one of them. The stroke counts in 24ths of the size, as in the design.
  static func image(_ name: String, size: CGFloat = IconSize.standard, stroke: CGFloat = 2, isFilled: Bool = false) -> NSImage? {
    let key = Key(name: name, size: size, stroke: stroke, isFilled: isFilled)
    if let image = made[key] { return image }
    guard let shape = shapes[name] else { return nil }
    let svg = """
      <svg xmlns="http://www.w3.org/2000/svg" width="24" height="24" viewBox="0 0 24 24" fill="\(isFilled ? "#000" : "none")" \
      stroke="#000" stroke-width="\(stroke)" stroke-linecap="round" stroke-linejoin="round">\
      \(shape.replacingOccurrences(of: "currentColor", with: "#000"))</svg>
      """
    guard let image = NSImage(data: Data(svg.utf8)) else { return nil }
    image.size = NSSize(width: size, height: size)
    image.isTemplate = true
    made[key] = image
    return image
  }
}

/// A line icon in the current color, or a solid one for a name that ends in ".fill". Also works in menus.
struct Icon: View {
  let name: String
  var size: CGFloat = IconSize.standard
  var stroke: CGFloat = 2
  var isFilled = false

  init(_ name: String, size: CGFloat = IconSize.standard, stroke: CGFloat = 2, isFilled: Bool = false) {
    let line = name.hasSuffix(".fill") ? String(name.dropLast(5)) : name
    let isSolid = line != name && Icons.shapes[line] != nil
    (self.name, self.size, self.stroke, self.isFilled) = (isSolid ? line : name, size, stroke, isFilled || isSolid)
  }
  var body: some View {
    if let image = Icons.image(name, size: size, stroke: stroke, isFilled: isFilled) {
      Image(nsImage: image)
    } else {
      // The name of a system symbol.
      Image(systemName: name).font(.system(size: size * 0.8, weight: .medium)).frame(width: size, height: size)
    }
  }
}

extension Label where Title == Text, Icon == Stash.Icon {
  init(_ title: String, icon: String, size: CGFloat = IconSize.standard) {
    self.init { Text(title) } icon: { Stash.Icon(icon, size: size) }
  }
}
/// A menu leaves out icons unless it is told to show them.
struct MenuLabel: View {
  let title: String
  let icon: String
  var body: some View { Label(title, icon: icon, size: IconSize.compact).labelStyle(.titleAndIcon) }
}
extension Button where Label == MenuLabel {
  init(_ title: String, icon: String, action: @escaping () -> Void) {
    self.init(action: action) { MenuLabel(title: title, icon: icon) }
  }
}
