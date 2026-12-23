import Foundation

/// A calendar date without a time zone, stored as YYYY-MM-DD like in the library.
public struct Day: Hashable, Comparable, Codable, Sendable {
  public let year: Int, month: Int, day: Int

  /// Nil when there is no such date.
  public init?(_ year: Int, _ month: Int, _ day: Int) {
    guard (1000...9999).contains(year), (1...12).contains(month), day >= 1, day <= Self.length(year, month) else {
      return nil
    }
    (self.year, self.month, self.day) = (year, month, day)
  }
  public init?(_ text: String) {
    let parts = text.split(separator: "-", omittingEmptySubsequences: false).map { Int($0) }
    guard text.utf8.count == 10, parts.count == 3, let year = parts[0], let month = parts[1], let day = parts[2] else {
      return nil
    }
    self.init(year, month, day)
  }
  public init(_ date: Date, calendar: Calendar = .current) {
    let parts = calendar.dateComponents([.year, .month, .day], from: date)
    (year, month, day) = (parts.year!, parts.month!, parts.day!)
  }
  public static var today: Day { Day(Date()) }

  public var text: String { String(format: "%04d-%02d-%02d", year, month, day) }
  public init(from decoder: Decoder) throws {
    let text = try decoder.singleValueContainer().decode(String.self)
    guard let day = Day(text) else {
      throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Not a date: \(text)"))
    }
    self = day
  }
  public func encode(to encoder: Encoder) throws {
    var container = encoder.singleValueContainer()
    try container.encode(text)
  }
  public static func < (a: Day, b: Day) -> Bool { (a.year, a.month, a.day) < (b.year, b.month, b.day) }

  static func length(_ year: Int, _ month: Int) -> Int {
    if month == 2 { return year % 4 == 0 && (year % 100 != 0 || year % 400 == 0) ? 29 : 28 }
    return [4, 6, 9, 11].contains(month) ? 30 : 31
  }
  /// Days since 1 January 1970.
  private var number: Int {
    let y = month <= 2 ? year - 1 : year
    let yearOfEra = y % 400, era = y / 400
    let dayOfYear = (153 * ((month + 9) % 12) + 2) / 5 + day - 1
    return era * 146_097 + yearOfEra * 365 + yearOfEra / 4 - yearOfEra / 100 + dayOfYear - 719_468
  }
  /// 0 is Sunday.
  public var weekday: Int { (number % 7 + 11) % 7 }
  public func days(until other: Day) -> Int { other.number - number }

  /// Nil past the year 9999.
  public func adding(days: Int) -> Day? {
    let shifted = number + days + 719_468
    let era = shifted / 146_097, dayOfEra = shifted % 146_097
    let yearOfEra = (dayOfEra - dayOfEra / 1460 + dayOfEra / 36_524 - dayOfEra / 146_096) / 365
    let dayOfYear = dayOfEra - (365 * yearOfEra + yearOfEra / 4 - yearOfEra / 100)
    let m = (5 * dayOfYear + 2) / 153
    let month = m < 10 ? m + 3 : m - 9
    return Day(yearOfEra + era * 400 + (month <= 2 ? 1 : 0), month, dayOfYear - (153 * m + 2) / 5 + 1)
  }
  /// Keeps to the end of a shorter month instead of running into the next one.
  public func adding(months: Int) -> Day? {
    let total = year * 12 + month - 1 + months
    let year = total / 12, month = total % 12 + 1
    return Day(year, month, min(day, Self.length(year, month)))
  }

  /// Noon, so that no change of the clocks moves it to another day.
  public var date: Date {
    Calendar.current.date(from: DateComponents(year: year, month: month, day: day, hour: 12))!
  }
  /// "Today", "Tomorrow", "Yesterday" or "Fri 25 Dec".
  public func name(today: Day = .today) -> String {
    switch today.days(until: self) {
    case 0: "Today"
    case 1: "Tomorrow"
    case -1: "Yesterday"
    default: Self.format(self, year == today.year ? "EEE d MMM" : "d MMM yyyy")
    }
  }
  public static func format(_ day: Day, _ pattern: String) -> String {
    let formatter = formatters[pattern] ?? {
      let formatter = DateFormatter()
      formatter.locale = Locale(identifier: "en_US")
      formatter.dateFormat = pattern
      formatters[pattern] = formatter
      return formatter
    }()
    return formatter.string(from: day.date)
  }
  nonisolated(unsafe) private static var formatters: [String: DateFormatter] = [:]
}

/// A local wall clock time, stored as HH:mm.
public struct Clock: Hashable, Comparable, Codable, Sendable {
  public let minutes: Int
  public init?(hour: Int, minute: Int) {
    guard (0...23).contains(hour), (0...59).contains(minute) else { return nil }
    minutes = hour * 60 + minute
  }
  public init?(minutes: Int) { self.init(hour: minutes / 60, minute: minutes % 60) }
  public init?(_ text: String) {
    let parts = text.split(separator: ":").map { Int($0) }
    guard parts.count == 2, let hour = parts[0], let minute = parts[1] else { return nil }
    self.init(hour: hour, minute: minute)
  }
  /// Goes on after midnight. Nil without a length.
  public func adding(minutes: Int?) -> Clock? { minutes.flatMap { Clock(minutes: (self.minutes + $0) % 1440) } }
  /// Leading zero for storage.
  public var text: String { String(format: "%02d:%02d", minutes / 60, minutes % 60) }
  /// As shown in lists: "9:30".
  public var label: String { String(format: "%d:%02d", minutes / 60, minutes % 60) }
  public static func < (a: Clock, b: Clock) -> Bool { a.minutes < b.minutes }
  public init(from decoder: Decoder) throws {
    let text = try decoder.singleValueContainer().decode(String.self)
    guard let clock = Clock(text) else {
      throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Not a time: \(text)"))
    }
    self = clock
  }
  public func encode(to encoder: Encoder) throws {
    var container = encoder.singleValueContainer()
    try container.encode(text)
  }
}
