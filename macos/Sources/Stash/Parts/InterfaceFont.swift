import SwiftUI

extension NSFont {
  // Load the bundled face directly. It stays local to the interface, even when
  // another version of Inter is installed on the Mac.
  private static let inter: NSFontDescriptor? = {
    guard let url = Bundle.module.url(forResource: "Inter", withExtension: "ttf"),
      let faces = CTFontManagerCreateFontDescriptorsFromURL(url as CFURL) as? [NSFontDescriptor]
    else { return nil }
    return faces.first
  }()
  private static let interfaceFonts = NSCache<NSString, NSFont>()

  static func interface(size: CGFloat, weight: Weight = .regular) -> NSFont {
    let key = "\(size)/\(weight.rawValue)" as NSString
    if let font = interfaceFonts.object(forKey: key) { return font }
    let value: Int = switch weight {
    case .medium: 500
    case .semibold: 600
    case .bold: 700
    case .heavy: 800
    default: 400
    }
    // Inter has two variable axes, wght and opsz (optical size).
    let axes: [Int: CGFloat] = [0x77676874: CGFloat(value), 0x6f70737a: min(32, max(14, size))]
    if let face = inter?.addingAttributes([.variation: axes]), let font = NSFont(descriptor: face, size: size) {
      interfaceFonts.setObject(font, forKey: key)
      return font
    }
    return .systemFont(ofSize: size, weight: weight)
  }
}

extension Font {
  static func interface(size: CGFloat, weight: NSFont.Weight = .regular) -> Font {
    Font(NSFont.interface(size: size, weight: weight))
  }
}

/// Shared roles for interface text. Editor content follows the user's writing preferences.
enum InterfaceType {
  static let fieldSize: CGFloat = 15
  static let field = Font.interface(size: fieldSize)
  static let listTitle = Font.interface(size: 15, weight: .medium)
  static let supporting = Font.interface(size: 13)
  static let metadata = Font.interface(size: 12)
  static let message = Font.interface(size: 14)
  static let propertyLabel = Font.interface(size: 14)
  static let propertyValue = Font.interface(size: 15, weight: .medium)
  static let panelHeading = Font.interface(size: 17, weight: .bold)
  static let documentTitle = Font.interface(size: 15, weight: .semibold)
  static let cardTitle = Font.interface(size: 22, weight: .heavy)
  static let projectName = Font.interface(size: 15, weight: .semibold)
  static let projectProgress = Font.interface(size: 14)
  static let overdue = Font.interface(size: 13, weight: .semibold)
  static let weekday = Font.interface(size: 12, weight: .medium)

  static func calendarDay(emphasized: Bool) -> Font {
    .interface(size: 14, weight: emphasized ? .bold : .medium)
  }
}
