import SwiftUI

extension EnvironmentValues {
  @Entry var navigationMotion = true
}

/// Keep the highlight in the row's coordinate space, behind all the labels.
/// The resting fills also go here so they don't cover the highlight as it passes.
private struct TabBounds: PreferenceKey {
  struct Tab {
    let bounds: Anchor<CGRect>
    let selected: Bool
    let fill: Color
    let radius: CGFloat?
  }

  static var defaultValue: [Tab] { [] }
  static func reduce(value: inout [Tab], nextValue: () -> [Tab]) {
    value.append(contentsOf: nextValue())
  }
}

extension View {
  func tabTarget(_ selected: Bool, fill: Color = .clear, radius: CGFloat? = nil) -> some View {
    anchorPreference(key: TabBounds.self, value: .bounds) {
      [.init(bounds: $0, selected: selected, fill: fill, radius: radius)]
    }
  }

  func slidingTab(selection: some Equatable, @ViewBuilder highlight: () -> some View) -> some View {
    let highlight = highlight()
    return backgroundPreferenceValue(TabBounds.self) { tabs in
      GeometryReader { row in
        ForEach(tabs.indices, id: \.self) { index in
          let tab = tabs[index], rect = row[tab.bounds]
          RoundedRectangle(cornerRadius: tab.radius ?? rect.height / 2)
            .fill(tab.fill)
            .frame(width: rect.width, height: rect.height)
            .position(x: rect.midX, y: rect.midY)
        }
        if let selected = tabs.first(where: \.selected) {
          TabHighlight(selection: selection, rect: row[selected.bounds], highlight: highlight)
        }
      }
      .allowsHitTesting(false)
      .accessibilityHidden(true)
    }
  }

  /// The same moving capsule tints just the icons and text it covers.
  /// Draw the labels together so sourceAtop never tints the background.
  func slidingCapsule(selection: some Equatable) -> some View {
    overlayPreferenceValue(TabBounds.self) { tabs in
      GeometryReader { row in
        if let selected = tabs.first(where: \.selected) {
          TabHighlight(selection: selection, rect: row[selected.bounds], highlight: Capsule().fill(Color.paper))
        }
      }
      .blendMode(.sourceAtop)
      .allowsHitTesting(false)
      .accessibilityHidden(true)
    }
    .drawingGroup()
    .slidingTab(selection: selection) { Capsule().fill(Color.ink) }
  }

  func tabReveal(on selection: some Equatable) -> some View {
    modifier(NavigationReveal(selection: selection, isTab: true))
  }

  func pageReveal(on selection: some Equatable) -> some View {
    modifier(NavigationReveal(selection: selection, isTab: false))
  }
}

private struct TabHighlight<Selection: Equatable, Highlight: View>: View {
  let selection: Selection
  let rect: CGRect
  let highlight: Highlight
  @Environment(\.navigationMotion) private var enabled

  var body: some View {
    highlight
      .frame(width: rect.width, height: rect.height)
      .position(x: rect.midX, y: rect.midY)
      .animation(enabled ? .timingCurve(0.23, 1, 0.32, 1, duration: 0.2) : nil, value: selection)
  }
}

/// Animate the incoming content in place. Changing its identity here would
/// reset scroll positions and drafts, and retain outgoing views during a switch.
private struct NavigationReveal<Selection: Equatable>: ViewModifier {
  let selection: Selection
  let isTab: Bool
  @Environment(\.navigationMotion) private var enabled

  func body(content: Content) -> some View {
    let enabled = enabled
    return content.keyframeAnimator(initialValue: 1.0, trigger: selection) { view, progress in
      view.opacity(enabled ? progress : 1)
        .offset(y: enabled && isTab ? 4 * (1 - progress) : 0)
    } keyframes: { _ in
      MoveKeyframe(enabled ? 0 : 1)
      LinearKeyframe(1, duration: enabled ? (isTab ? 0.3 : 0.22) : 0, timingCurve: .easeOut)
    }
  }
}
