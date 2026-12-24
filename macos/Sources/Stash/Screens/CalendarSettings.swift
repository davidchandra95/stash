import StashModel
import SwiftUI

/// The options popover and the Calendar page in Settings share these controls.
struct CalendarHoursPicker: View {
  @Binding var hours: CalendarHours
  var raised = false

  var body: some View {
    HStack(spacing: 6) {
      picker(first: true)
      Text("to").foregroundStyle(Color.secondaryInk)
      picker(first: false)
    }.font(.system(size: 14)).fixedSize()
  }
  private func picker(first: Bool) -> some View {
    let value = first ? hours.first : hours.last
    let title = first ? "First hour" : "Last hour"
    let range = first ? 0...12 : 13...24
    return Dropdown(width: 148) {
      range.map { hour in
        MenuChoice(Self.label(hour), "clock", selected: value == hour) {
          hours = CalendarHours(first: first ? hour : hours.first, last: first ? hours.last : hour)
        }
      }
    } label: {
      MenuPill(title: Self.label(value), isRaised: raised).monospacedDigit()
    }
    .help(title)
    .accessibilityLabel("\(title), \(Self.label(value))")
  }
  static func label(_ hour: Int) -> String { String(format: "%02d:00", hour) }
}

struct CalendarZonePicker: View {
  @Binding var zone: String?
  var raised = false
  @State private var open = false

  var body: some View {
    let title = zone.map(Self.city) ?? "This Mac"
    Button { open = true } label: {
      MenuPill(title: title, symbol: "clock", isRaised: raised)
        .truncationMode(.middle).frame(maxWidth: 185, alignment: .trailing)
    }
    .buttonStyle(.plain)
    .accessibilityLabel("Display time zone, " + (zone ?? "This Mac, \(TimeZone.current.identifier)"))
    .help(zone ?? TimeZone.current.identifier)
    .popover(isPresented: $open, arrowEdge: .bottom) {
      CalendarZoneList(selected: zone) { zone = $0; open = false }
        .presentationBackground(Color.raised).presentationCornerRadius(12)
    }
  }
  static func city(_ name: String) -> String {
    String(name.split(separator: "/").last ?? "").replacingOccurrences(of: "_", with: " ")
  }
}

struct CalendarZoneList: View {
  let selected: String?
  let choose: (String?) -> Void
  @Environment(\.dismiss) private var dismiss
  @State private var query = ""
  @State private var highlight: Int?
  private let now = Date()

  private static let names = ["", "UTC"] + CalendarClock.identifiers.filter { $0 != "UTC" }
  static func matches(_ query: String) -> [String] {
    let words = query.replacingOccurrences(of: "_", with: " ").split(whereSeparator: \.isWhitespace)
    guard !words.isEmpty else { return names }
    return names.filter { id in
      let text = (id.isEmpty ? "This Mac" : id).replacingOccurrences(of: "_", with: " ")
      return words.allSatisfy { text.localizedStandardContains($0) }
    }
  }

  private func offset(_ name: String) -> String {
    let zone = TimeZone(identifier: name) ?? .current
    let minutes = zone.secondsFromGMT(for: now) / 60
    if minutes == 0 { return "UTC" }
    let sign = minutes < 0 ? "−" : "+"
    return String(format: "UTC%@%d:%02d", sign, abs(minutes) / 60, abs(minutes) % 60)
  }

  private func select(_ name: String) { choose(name.isEmpty ? nil : name) }

  var body: some View {
    let names = Self.matches(query)
    let current = names.firstIndex(of: selected ?? "")
    VStack(spacing: 6) {
      HStack(spacing: 7) {
        Icon("search", size: 15).foregroundStyle(Color.secondaryInk)
        InputField(text: $query, placeholder: "Find a city or time zone", takesFocus: true, onKey: { key, _ in
          switch key {
          case .escape:
            if query.isEmpty { dismiss() } else { query = "" }
          case .down where !names.isEmpty:
            highlight = ((highlight ?? current ?? -1) + 1) % names.count
          case .up where !names.isEmpty:
            highlight = ((highlight ?? current ?? 0) + names.count - 1) % names.count
          case .submit:
            if let index = highlight ?? current ?? names.indices.first, names.indices.contains(index) { select(names[index]) }
          default: return false
          }
          return true
        })
      }
      .padding(.horizontal, 10).frame(height: 34)
      .background(Color.raisedFill, in: .rect(cornerRadius: 9)).padding(.horizontal, 7)
      if names.isEmpty {
        Text("No matching time zones").font(.system(size: 14)).foregroundStyle(Color.secondaryInk)
          .frame(maxWidth: .infinity, minHeight: 48)
      } else {
        ScrollViewReader { proxy in
          StashScrollView(rowInset: 5) {
            LazyVStack(spacing: 0) {
              ForEach(names.indices, id: \.self) { index in
                let name = names[index], isOn = index == current
                let title = name.isEmpty ? "This Mac · \(CalendarZonePicker.city(TimeZone.current.identifier))" : name.replacingOccurrences(of: "_", with: " ")
                Button { select(name) } label: {
                  HStack(spacing: 6) {
                    Icon(name.isEmpty ? "monitor" : "clock", size: 15).foregroundStyle(Color.secondaryInk)
                    Text(title).lineLimit(1).truncationMode(.middle)
                    Spacer(minLength: 0)
                    Text(offset(name)).font(.system(size: 12)).monospacedDigit().foregroundStyle(Color.secondaryInk).fixedSize()
                    Icon("check", size: 15).foregroundStyle(Color.accent).opacity(isOn ? 1 : 0)
                  }
                  .font(.system(size: 14, weight: .medium))
                  .padding(.horizontal, 8).frame(height: DropdownList.rowHeight).contentShape(.rect)
                }
                .buttonStyle(RowButtonStyle(isSelected: highlight == index, radius: 7, isRaised: true))
                .focusable(false).help(name.isEmpty ? TimeZone.current.identifier : name)
                .accessibilityAddTraits(isOn ? .isSelected : []).id(index)
              }
            }
          }
          .frame(height: CGFloat(min(8, names.count)) * DropdownList.rowHeight)
          .onChange(of: query, initial: true) {
            highlight = query.isEmpty ? nil : names.indices.first
            if !names.isEmpty { proxy.scrollTo(max(0, (highlight ?? current ?? 0) - 3), anchor: .top) }
          }
          .onChange(of: highlight) { if let highlight { proxy.scrollTo(highlight) } }
        }
      }
    }
    .foregroundStyle(Color.ink).padding(.vertical, 7).frame(width: 338).background(Color.raised)
  }
}
