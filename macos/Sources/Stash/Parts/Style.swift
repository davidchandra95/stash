import StashEditor
import StashModel
import SwiftUI

/// Layout shared by controls with the same role across screens.
enum Spacing {
  static let findActions: CGFloat = 4
  static let toolbar: CGFloat = 6
  static let pillLabel: CGFloat = 6
  static let filters: CGFloat = 8
  static let pageActions: CGFloat = 10
  static let formHeading: CGFloat = 12
  static let fieldInset: CGFloat = 12
  static let buttonInset: CGFloat = 14
  static let formTop: CGFloat = 18
  static let panelInset: CGFloat = 18
  static let dockBottom: CGFloat = 22
  static let pageInset: CGFloat = 32
}

enum CornerRadius {
  static let field: CGFloat = 9
  static let button: CGFloat = 10
  static let listRow: CGFloat = 10
  static let tile: CGFloat = 12
  static let form: CGFloat = 14
}

extension Color {
  // Read the palette in the view body so even a Light to Paper change updates every surface.
  static var ink: Color { Color(nsColor: Theme.ink) }
  static var selectionOutline: Color { ink.opacity(0.5) }
  static var paper: Color { Color(nsColor: Theme.background) }
  static var secondaryInk: Color { Color(nsColor: Theme.secondary) }
  static var fill: Color { Color(nsColor: Theme.fill) }
  static var strongFill: Color { Color(nsColor: Theme.strongFill) }
  static var line: Color { Color(nsColor: Theme.line) }

  private static let standardRaised = Color(nsColor: .adaptive(0xffffff, 0x1d1d1f))
  private static let standardCard = Color(nsColor: .adaptive(0xffffff, 0x2f2f34))
  private static let standardRaisedFill = Color(nsColor: .adaptive(0xf0f0f1, 0x2c2c30))
  private static let standardRaisedHover = Color(nsColor: .adaptive(0xe3e3e6, 0x3a3a40))
  private static let standardRaisedLine = Color(nsColor: .adaptive(0xdcdce0, 0x3a3a40))
  private static let standardThumb = Color(nsColor: .adaptive(0xffffff, 0x404046))
  private static let standardDock = Color(nsColor: .adaptive(0x0c0c0d, 0x2d2d31))
  private static let standardTrack = Color(nsColor: .adaptive(0xc9c9cf, 0x46464d))
  private static let paperRaised = Color(hex: 0xfbf5e6)
  static var raised: Color { Look.current.isPaper ? paperRaised : standardRaised }
  static var card: Color { Look.current.isPaper ? paperRaised : standardCard }
  static var raisedFill: Color { Look.current.isPaper ? Color(hex: 0xefe6d2) : standardRaisedFill }
  static var raisedHover: Color { Look.current.isPaper ? .strongFill : standardRaisedHover }
  static var raisedLine: Color { Look.current.isPaper ? Color(hex: 0xd4c6ad) : standardRaisedLine }
  static var thumb: Color { Look.current.isPaper ? paperRaised : standardThumb }
  static var dock: Color { Look.current.isPaper ? .ink : standardDock }
  static var switchTrack: Color { Look.current.isPaper ? Color(hex: 0xc6b69c) : standardTrack }
  /// Read while drawing a view, so that it follows the setting.
  static var accent: Color { Color(nsColor: Theme.accent) }
  static let late = Color(nsColor: .adaptive(0xc32414, 0xff8f7d))

  init(hex: UInt32) {
    self.init(
      .sRGB, red: Double(hex >> 16 & 0xff) / 255, green: Double(hex >> 8 & 0xff) / 255, blue: Double(hex & 0xff) / 255)
  }
}

extension Color {
  init(light: Color, dark: Color) {
    let (light, dark) = (NSColor(light), NSColor(dark))
    self.init(nsColor: NSColor(name: nil) { $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light })
  }
}
extension Tint {
  /// From light to dark: the cover, its three waves, and text on the cover.
  private var hexes: [UInt32] {
    switch self {
    case .coral: [0xff8f6b, 0xf4623a, 0xc93f1b, 0x7a1f08, 0x360c00]
    case .lime: [0xb5de7c, 0x7fbb3c, 0x467f1a, 0x234d0a, 0x102603]
    case .blue: [0x93b7ff, 0x4f86f7, 0x1f55d6, 0x0b2a86, 0x04123f]
    case .sky: [0x8fdcf5, 0x3fb4dd, 0x0c789f, 0x054763, 0x022130]
    case .violet: [0xd3bfff, 0xac8cf5, 0x7650d8, 0x3f1f94, 0x1d0a52]
    case .amber: [0xffd24a, 0xf5ae00, 0xc97f00, 0x6b3f00, 0x2e1a00]
    case .teal: [0x83dfc7, 0x2fb597, 0x0b7f69, 0x03483c, 0x00261f]
    case .pink: [0xffb0d3, 0xf071a9, 0xc23575, 0x741240, 0x35051c]
    case .grey: [0xcdcdd6, 0xa0a0ac, 0x6b6b78, 0x393943, 0x17171c]
    }
  }
  var cover: Color { Color(hex: hexes[0]) }
  var waves: [Color] { hexes[1...3].map { Color(hex: $0) } }
  var coverInk: Color { Color(hex: hexes[4]) }

  /// A habit on Home, still to do and done.
  var softDot: Color { Color(light: Color.white.mix(with: cover, by: 0.4), dark: Color(hex: 0x141416).mix(with: waves[1], by: 0.45)) }
  func badgeFill(_ scheme: ColorScheme) -> Color {
    scheme == .dark
      ? Color(hex: 0x141416).mix(with: Color(hex: hexes[2]), by: 0.52)
      : Color.white.mix(with: cover, by: 0.46)
  }
  func badgeInk(_ scheme: ColorScheme) -> Color {
    scheme == .dark ? Color.white.mix(with: cover, by: 0.45) : coverInk
  }
  /// Blocks on the calendar and timeline.
  var blockFill: Color {
    Color(light: Color.white.mix(with: cover, by: 0.52), dark: Color(hex: 0x141416).mix(with: Color(hex: hexes[2]), by: 0.58))
  }
  var blockInk: Color { Color(light: coverInk, dark: Color.white.mix(with: cover, by: 0.4)) }
  var label: String { rawValue.capitalized }
}

extension Priority {
  var color: Color {
    switch self {
    case .high: Color(nsColor: .adaptive(0xc42b1c, 0xff8f7d))
    case .medium: Color(nsColor: .adaptive(0xc77700, 0xffb648))
    case .low: Color(nsColor: .adaptive(0x2457d6, 0x8ea6ff))
    case .none: .secondaryInk
    }
  }
}

extension Date {
  /// "Just now", "10 min ago", "5 hr ago", "Yesterday" or "21 Dec".
  func ago(from now: Date = Date()) -> String {
    let minutes = Int((now.timeIntervalSince(self) / 60).rounded())
    switch minutes {
    case ..<1: return "Just now"
    case ..<60: return "\(minutes) min ago"
    case ..<1440: return "\(Int((Double(minutes) / 60).rounded())) hr ago"
    default: return Day(self).name(today: Day(now))
    }
  }
}

/// Keep the outline inside the control, even when Tab makes it more prominent.
struct FieldOutline: View {
  let focus: FieldFocus
  var radius: CGFloat = CornerRadius.field
  var resting: Color = .clear

  private var color: Color {
    switch focus {
    case .none: resting
    case .direct: .selectionOutline
    case .keyboard: .accent
    }
  }

  var body: some View {
    RoundedRectangle(cornerRadius: radius)
      .strokeBorder(color, lineWidth: focus == .keyboard ? 2 : 1)
      .allowsHitTesting(false)
  }
}

/// SwiftUI fields track focus as a Bool. Match the direct and Tab outlines of InputField.
private struct FocusedFieldOutline: ViewModifier {
  let isFocused: Bool
  @State private var keyboard = false

  func body(content: Content) -> some View {
    content
      .onChange(of: isFocused) { keyboard = isFocused && FieldFocus.isTabEvent }
      .simultaneousGesture(TapGesture().onEnded { keyboard = false })
      .overlay(FieldOutline(focus: isFocused ? (keyboard ? .keyboard : .direct) : .none))
  }
}

extension View {
  func fieldOutline(isFocused: Bool) -> some View { modifier(FocusedFieldOutline(isFocused: isFocused)) }
}

private struct ActionPointer: ViewModifier {
  @Environment(\.isEnabled) private var enabled
  var dimsDisabled = false

  func body(content: Content) -> some View {
    content.pointerStyle(enabled ? .link : .default).opacity(dimsDisabled && !enabled ? 0.4 : 1)
  }
}

extension View {
  func actionPointer() -> some View { modifier(ActionPointer()) }
  fileprivate func buttonFeedback() -> some View { modifier(ActionPointer(dimsDisabled: true)) }
}

struct StashPlainButtonStyle: PrimitiveButtonStyle {
  func makeBody(configuration: Configuration) -> some View {
    Button(configuration).buttonStyle(.plain).buttonFeedback()
  }
}

extension PrimitiveButtonStyle where Self == StashPlainButtonStyle {
  static var stashPlain: Self { Self() }
}

/// A row that lights up under the pointer.
struct RowButtonStyle: ButtonStyle {
  var isSelected = false
  var radius: CGFloat = CornerRadius.listRow
  /// In a popover.
  var isRaised = false
  func makeBody(configuration: Configuration) -> some View {
    Hoverable { isHovered in
      configuration.label
        .background(
          isSelected ? (isRaised ? Color.raisedHover : .strongFill) : isHovered || configuration.isPressed ? (isRaised ? .raisedFill : .fill) : .clear,
          in: .rect(cornerRadius: radius))
        .contentShape(.rect(cornerRadius: radius))
    }
    .buttonFeedback()
  }
}
struct Hoverable<Content: View>: View {
  @ViewBuilder let content: (Bool) -> Content
  @State private var isHovered = false
  @Environment(\.isEnabled) private var enabled
  var body: some View { content(enabled && isHovered).onHover { isHovered = $0 } }
}

/// The black button for the main action, or a quiet grey one.
struct BlockButtonStyle: ButtonStyle {
  var isPrimary = false
  /// On a popover or an open box.
  var isRaised = false
  func makeBody(configuration: Configuration) -> some View {
    Hoverable { isHovered in
      configuration.label
        .font(.interface(size: 15, weight: .semibold))
        .foregroundStyle(isPrimary ? Color.paper : .ink)
        .padding(.horizontal, Spacing.buttonInset)
        .frame(height: 36)
        .background(isPrimary ? Color.ink.opacity(isHovered ? 0.85 : 1) : isRaised ? (isHovered ? .raisedHover : .raisedFill) : isHovered ? .strongFill : .fill, in: .rect(cornerRadius: CornerRadius.button))
        .contentShape(.rect(cornerRadius: CornerRadius.button))
        .opacity(configuration.isPressed ? 0.8 : 1)
    }
    .buttonFeedback()
  }
}
struct PillStyle: ButtonStyle {
  var isOn = false
  var isTab = false
  /// On a floating box.
  var isRaised = false
  /// Less when it starts with a picture.
  var leading: CGFloat = 13
  func makeBody(configuration: Configuration) -> some View {
    Hoverable { isHovered in
      let fill: Color = isHovered || configuration.isPressed ? (isRaised ? .raisedHover : .strongFill) : isRaised ? .raisedFill : .fill
      let label = configuration.label
        .font(.interface(size: 14, weight: .medium))
        .foregroundStyle(isOn && !isTab ? Color.paper : .ink)
        .padding(.leading, leading).padding(.trailing, 13)
        .frame(height: 32)
        .contentShape(.capsule)
      if isTab { label.tabTarget(isOn, fill: fill) }
      else { label.background(isOn ? Color.ink : fill, in: .capsule) }
    }
    .buttonFeedback()
    .accessibilityAddTraits(isOn ? .isSelected : [])
  }
}
/// A few choices side by side on a grey tray, with the chosen one raised.
struct Tabs<Value: Hashable>: View {
  struct Choice {
    let value: Value
    let title: String
    /// Shown in place of the title.
    var symbol: String?
  }
  let title: String
  @Binding var selection: Value
  let choices: [Choice]
  /// In a popover.
  var isRaised = false

  init(_ title: String, selection: Binding<Value>, _ choices: [Choice], isRaised: Bool = false) {
    (self.title, _selection, self.choices, self.isRaised) = (title, selection, choices, isRaised)
  }
  init(_ title: String, selection: Binding<Value>, _ choices: KeyValuePairs<Value, String>, isRaised: Bool = false) {
    self.init(title, selection: selection, choices.map { Choice(value: $0.key, title: $0.value) }, isRaised: isRaised)
  }
  var body: some View {
    HStack(spacing: 0) {
      ForEach(choices, id: \.value) { choice in
        let isOn = choice.value == selection
        Button { selection = choice.value } label: {
          Hoverable { isHovered in
            Group {
              if let symbol = choice.symbol { Icon(symbol).frame(width: 34) } else { Text(choice.title).padding(.horizontal, 12) }
            }
            .font(.interface(size: 14, weight: .semibold))
            .foregroundStyle(isOn || isHovered ? Color.ink : .secondaryInk)
            .frame(height: 30)
            .tabTarget(isOn)
            .contentShape(.rect)
          }
        }
        .buttonStyle(.stashPlain)
        .focusable(false)
        .help(choice.symbol == nil ? "" : choice.title)
        .accessibilityLabel(choice.title)
        .accessibilityAddTraits(isOn ? .isSelected : [])
      }
    }
    .slidingTab(selection: selection) {
      RoundedRectangle(cornerRadius: 8).fill(Color.thumb).shadow(color: .black.opacity(0.13), radius: 1.5, y: 1)
    }
    .padding(3)
    .background(isRaised ? Color.raisedFill : .fill, in: .rect(cornerRadius: CornerRadius.button))
    .fixedSize()
    .accessibilityElement(children: .contain)
    .accessibilityLabel(title)
  }
}
/// The same hover target for toolbar actions and dropdown triggers.
struct ToolbarIcon: View {
  let symbol: String
  var isOn = false
  var isTurning = false

  var body: some View {
    Hoverable { hovered in
      Icon(symbol)
        .rotationEffect(.degrees(isTurning ? 360 : 0))
        .animation(isTurning ? .linear(duration: 1).repeatForever(autoreverses: false) : .default, value: isTurning)
        .foregroundStyle(Color.ink)
        .frame(width: 36, height: 36)
        .background(isOn ? Color.strongFill : hovered ? .raisedFill : .clear, in: .rect(cornerRadius: CornerRadius.button))
        .contentShape(.rect(cornerRadius: CornerRadius.button))
    }
  }
}

struct IconButton: View {
  let title: String
  let symbol: String
  var isOn = false
  var isTurning = false
  let action: () -> Void
  var body: some View {
    Button(action: action) {
      ToolbarIcon(symbol: symbol, isOn: isOn, isTurning: isTurning)
    }
    .buttonStyle(.stashPlain)
    .focusable(false)
    .help(title)
    .accessibilityLabel(title)
    .accessibilityAddTraits(isOn ? .isSelected : [])
  }
}

/// On is black, as everything chosen. The label is only read out.
struct SwitchStyle: ToggleStyle {
  func makeBody(configuration: Configuration) -> some View {
    Button { configuration.isOn.toggle() } label: {
      Capsule().fill(configuration.isOn ? Color.ink : .switchTrack)
        .frame(width: 42, height: 26)
        .overlay(alignment: configuration.isOn ? .trailing : .leading) {
          Circle().fill(configuration.isOn ? Color.paper : .white).shadow(color: .black.opacity(0.25), radius: 1, y: 1).padding(3)
        }
        .contentShape(.capsule)
    }
    .buttonStyle(.stashPlain)
    .animation(.easeOut(duration: 0.14), value: configuration.isOn)
    .accessibilityRepresentation { Toggle(isOn: configuration.$isOn) { configuration.label } }
  }
}

/// Things in a row, going on below when they don't fit.
struct Flow: Layout {
  var spacing: CGFloat
  private func places(_ width: CGFloat?, _ subviews: Subviews) -> (points: [(CGPoint, CGSize)], size: CGSize) {
    let width = width ?? .infinity
    var points: [(CGPoint, CGSize)] = [], x: CGFloat = 0, y: CGFloat = 0, height: CGFloat = 0, widest: CGFloat = 0
    for view in subviews {
      var size = view.sizeThatFits(.unspecified)
      if size.width > width { size = view.sizeThatFits(ProposedViewSize(width: width, height: nil)) }
      if x > 0, x + size.width > width { (x, y, height) = (0, y + height + spacing, 0) }
      // On whole points, or thin borders get blurred ends.
      size.width = min(size.width.rounded(.up), max(width.rounded(.down), 0))
      points.append((CGPoint(x: x, y: y), size))
      (widest, height) = (max(widest, x + size.width), max(height, size.height))
      x += size.width + spacing
    }
    return (points, CGSize(width: widest, height: y + height))
  }
  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize { places(proposal.width, subviews).size }
  func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
    for (view, place) in zip(subviews, places(bounds.width, subviews).points) {
      view.place(at: CGPoint(x: bounds.minX + place.0.x, y: bounds.minY + place.0.y), proposal: ProposedViewSize(place.1))
    }
  }
}

extension EnvironmentValues {
  /// Whether headings and tabs say how much is in them.
  @Entry var showsCounts = true
}

enum PageWidth: CGFloat {
  case list = 994
  case library = 1120
  case wide = 1364
}

extension View {
  /// Measure this frame before centering so timelines can use the actual content width.
  func pageFrame(_ width: PageWidth) -> some View {
    padding(.horizontal, Spacing.pageInset)
      .padding(.top, 28)
      .padding(.bottom, 60)
      .frame(maxWidth: width.rawValue)
  }
}

struct PageTitle: View {
  let title: String
  init(_ title: String) { self.title = title }
  var body: some View {
    Text(title).font(.interface(size: 32, weight: .heavy)).tracking(-0.7).accessibilityAddTraits(.isHeader)
  }
}
struct SectionHeading: View {
  let title: String
  var count: Int?
  var taskStage: TaskStage?
  var inPanel = false
  @Environment(\.showsCounts) private var showsCounts
  var body: some View {
    HStack(alignment: .firstTextBaseline, spacing: 9) {
      if let taskStage { TaskStageBadge(stage: taskStage) }
      else { Text(title).font(inPanel ? InterfaceType.panelHeading : .interface(size: 19, weight: .bold)) }
      if showsCounts, let count { Text("\(count)").font(.interface(size: 14, weight: .medium)).foregroundStyle(Color.secondaryInk).monospacedDigit() }
    }
    .accessibilityElement(children: .combine)
    .accessibilityAddTraits(.isHeader)
  }
}

struct EmptyMessage: View {
  let title: String
  let message: String
  var action: (title: String, run: () -> Void)? = nil
  var body: some View {
    VStack(spacing: 4) {
      Text(title).font(.interface(size: 19, weight: .semibold))
      Text(message).font(.interface(size: 15)).foregroundStyle(Color.secondaryInk).multilineTextAlignment(.center)
      if let action {
        Button(action.title, action: action.run).buttonStyle(BlockButtonStyle()).creationAnchor(.empty).padding(.top, 12)
      }
    }
    .frame(maxWidth: .infinity)
    .padding(.vertical, 56)
  }
}
