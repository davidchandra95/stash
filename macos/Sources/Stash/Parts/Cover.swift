import StashModel
import SwiftUI

/// Stacked paper waves in a notebook's color. The seed varies them, so no two covers match.
struct Cover: View {
  let tint: Tint
  let seed: String
  /// How much of the height the waves take.
  var waves: CGFloat = 0.46

  var body: some View {
    Canvas { context, size in
      context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(tint.cover))
      let height = size.height * waves
      context.translateBy(x: 0, y: size.height - height)
      context.scaleBy(x: size.width / 200, y: height / 100)
      for (path, color) in zip(Self.paths(seed), tint.waves) { context.fill(path, with: .color(color)) }
    }
    .accessibilityHidden(true)
  }

  private static func paths(_ seed: String) -> [Path] {
    let hash = seed.utf16.reduce(7) { ($0 * 31 + Int($1)) % 9973 }
    return (0..<3).map { index in
      let y = CGFloat(14 + index * 28)
      let a = CGFloat(9 + (hash >> index) % 15) * ((hash >> (index + 2)) % 2 == 1 ? 1 : -1)
      var path = Path()
      path.move(to: CGPoint(x: 0, y: y + a * 0.4))
      path.addCurve(
        to: CGPoint(x: 100, y: y), control1: CGPoint(x: 30, y: y - a), control2: CGPoint(x: 62, y: y - a * 0.7))
      path.addCurve(
        to: CGPoint(x: 200, y: y - a * 0.5), control1: CGPoint(x: 138, y: y + a * 0.7),
        control2: CGPoint(x: 170, y: y + a * 1.3))
      path.addLine(to: CGPoint(x: 200, y: 101))
      path.addLine(to: CGPoint(x: 0, y: 101))
      path.closeSubpath()
      return path
    }
  }
}

/// A small square cover.
struct Thumbnail: View {
  let tint: Tint
  let seed: String
  var size: CGFloat = 44
  var body: some View {
    Cover(tint: tint, seed: seed, waves: 0.72)
      .frame(width: size, height: size)
      .clipShape(.rect(cornerRadius: size * 0.25))
  }
}

/// A colored label with the name of a notebook, project or status.
struct Badge: View {
  let title: String
  let tint: Tint
  /// On a cover the badge is white, so it stands out.
  var isOnCover = false
  var showsChevron = false
  var maxWidth: CGFloat = 150
  @Environment(\.colorScheme) private var scheme
  var body: some View {
    HStack(spacing: 4) {
      Text(title)
      if showsChevron { Icon("chevron-down", size: 13) }
    }
    .font(.interface(size: 13, weight: .semibold))
    .lineLimit(1)
    .foregroundStyle(isOnCover ? tint.coverInk : tint.badgeInk(scheme))
    .padding(.horizontal, 10)
    .frame(height: 25)
    .background(isOnCover ? .white.opacity(0.91) : tint.badgeFill(scheme), in: .capsule)
    .frame(maxWidth: maxWidth, alignment: .trailing)
    .fixedSize(horizontal: true, vertical: false)
    .help(title)
  }
}
