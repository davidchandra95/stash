import Foundation

/// Finds dates, times, tags and priorities in the text of a task.
/// A port of `src/projects/smartInput.ts`, checked against it by `fixtures/tasks/input.json`.
/// Positions are UTF-16 offsets.
public enum SmartInput {
  public struct Match<Value: Equatable>: Equatable {
    public var range: NSRange
    public let text: String
    public let value: Value
  }
  public struct Time: Equatable {
    public let start: Clock
    public let end: Clock?
  }

  private static let weekdays = ["sunday", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday"]
  private static let months = [
    "january", "february", "march", "april", "may", "june", "july", "august", "september", "october", "november",
    "december",
  ]
  private static func names(_ list: [String]) -> String { list.map { "\($0)|\($0.prefix(3))" }.joined(separator: "|") }

  /// Compiles a JavaScript pattern. There, `\b` and `\d` only know unaccented letters and digits.
  private static func regex(_ pattern: String) -> NSRegularExpression {
    let word = "[A-Za-z0-9_]"
    let translated = pattern
      .replacingOccurrences(of: #"\b"#, with: "(?:(?<=\(word))(?!\(word))|(?<!\(word))(?=\(word)))")
      .replacingOccurrences(of: #"\d"#, with: "[0-9]")
    return try! NSRegularExpression(pattern: translated, options: .caseInsensitive)
  }

  private static let repeatSchedule = regex(
    #"\b(?:every|each)\s+(?:(?:other|single|\d+)\s+)?(?:\#(names(weekdays))|days?|weeks?|months?|years?|weekdays?|weekends?)(?:s)?\b"#)
  /// "by" belongs to the deadline, except in "stop by tomorrow", where it belongs to the verb.
  private static let by = #"(?:due\s+)?(?<!\b(?:stop|drop|swing|come|pass|go)\s{1,50})by"#
  private static let ordinal = #"\d{1,2}(?:st|nd|rd|th)?"#
  private static let namedDate =
    #"(?:(?:\#(names(months)))\.? \#(ordinal)|\#(ordinal) (?:\#(names(months)))\.?)(?:,? \d{4})?"#
  private static let dateExpression = regex(
    #"(?<![\p{L}\p{N}_/@.-])(?:on |\#(by) |due )?(?:"#
      + #"\d{4}-\d{2}-\d{2}|\#(namedDate)|"#
      + #"(?:in \d{1,3} (?:days?|weeks?|months?|years?))|"#
      + #"(?:\d{1,3} (?:days?|weeks?|months?|years?) later)|"#
      + #"(?:next (?:week|month|year))|"#
      + #"(?:(?:next |this )?(?:\#(names(weekdays))))|today|tomorrow|tod|td|tmr)"#
      + #"(?![\p{L}\p{N}_/@-]|\.[\p{L}\p{N}])"#)
  private static let timeToken = #"(?:\d{1,2}(?::\d{2})?\s*(?:am|pm)|\d{1,2}:\d{2})"#
  private static let timeExpression = regex(
    #"(?<![\p{L}\p{N}_/@.:-])(?:@|at\s+|\#(by)\s+)?\#(timeToken)(?![\p{L}\p{N}_/@:-]|\.[\p{L}\p{N}])"#)
  private static let timeRange = regex(
    #"(?<![\p{L}\p{N}_/@.:-])(?:@|at\s+|from\s+)?(\#(timeToken))\s*(?:to|until|[-–])\s*(\#(timeToken))(?![\p{L}\p{N}_/@:-])"#)

  private static let protects = regex(#"\b(?:not|remind(?:\s+me)?)\s+$"#)
  private static let joins = regex(#"^\s*(?:to|through|thru|until|[-–])\s*$"#)
  private static let and = regex(#"^\s*and\s*$"#)
  private static let between = regex(#"\bbetween\s*$"#)
  private static let badBefore = regex(#"\b(?:every(?:\s+other)?|each|not|until|from|remind(?:\s+me)?)\s+$"#)
  private static let badJoinBefore = regex(#"(?:\b(?:to|through|thru|until)|[-–])\s*$"#)
  private static let badAfter = regex(#"^\s*(?:(?:to|through|thru|until)\b|[-–])"#)
  private static let clock = regex(#"^(?:@|at\s+|(?:due\s+)?by\s+)?(\d{1,2})(?::(\d{2}))?\s*(am|pm)?$"#)
  private static let datePrefix = regex(#"^(?:on|(?:due\s+)?by|due) "#)
  private static let isoDate = regex(#"^\d{4}-\d{2}-\d{2}$"#)
  private static let relative = regex(#"^(?:in )?(\d+) (days?|weeks?|months?|years?)(?: later)?$"#)
  private static let nextUnit = regex(#"^next (week|month|year)$"#)
  private static let weekdayName = regex(#"^(?:(next|this) )?([a-z]+)$"#)
  private static let named = regex(
    #"^(?:([a-z]+)\.? (\d+)(?:st|nd|rd|th)?|(\d+)(?:st|nd|rd|th)? ([a-z]+)\.?)(?:,? (\d{4}))?$"#)
  private static let priority = regex(#"(^|\s)((?:!!|p)([1-4]))(?=\s|$|[.,;!?])"#)

  // MARK: Context

  private static func isBlocked(_ text: NSString) -> Bool {
    if repeatSchedule.matches(text) { return true }
    let found = (dateExpression.ranges(text) + timeExpression.ranges(text)).sorted { $0.location < $1.location }
    // A protected date also protects its following time, rather than defaulting that time to today.
    if found.contains(where: { protects.matches(text.head($0.location)) }) { return true }
    for (previous, next) in zip(found, found.dropFirst()) {
      let end = NSMaxRange(previous)
      let gap = end < next.location ? text.part(end, next.location) : ""
      if joins.matches(gap),
        !timeRange.ranges(text).contains(where: { previous.location >= $0.location && next.location < NSMaxRange($0) })
      {
        return true
      }
      if and.matches(gap), between.matches(text.head(previous.location)) { return true }
    }
    return false
  }
  private static func isUnsupported(_ text: NSString, _ range: NSRange) -> Bool {
    let before = text.head(range.location), after = text.tail(NSMaxRange(range))
    return badBefore.matches(before) || badJoinBefore.matches(before) || badAfter.matches(after)
  }

  // MARK: Times

  private static func time(_ text: String) -> Clock? {
    let text = text.trimmingCharacters(in: .whitespacesAndNewlines) as NSString
    guard let parts = clock.groups(text), var hour = parts[1].flatMap({ Int($0) }) else { return nil }
    let minute = parts[2].flatMap { Int($0) } ?? 0
    if let half = parts[3] {
      guard (1...12).contains(hour) else { return nil }
      hour = hour % 12 + (half.lowercased() == "pm" ? 12 : 0)
    }
    return Clock(hour: hour, minute: minute)
  }
  public static func times(in string: String) -> [Match<Time>] {
    let text = string as NSString
    if isBlocked(text) { return [] }
    let ranges = timeRange.matches(in: string, range: text.all)
    var matches: [Match<Time>] = []
    for range in ranges where !isUnsupported(text, range.range) {
      guard let start = time(text.substring(with: range.range(at: 1))),
        let end = time(text.substring(with: range.range(at: 2))), start != end
      else { continue }
      matches.append(.init(range: range.range, text: text.substring(with: range.range), value: Time(start: start, end: end)))
    }
    for range in timeExpression.ranges(text) {
      if ranges.contains(where: { NSLocationInRange(range.location, $0.range) }) || isUnsupported(text, range) { continue }
      let part = text.substring(with: range)
      if let start = time(part) { matches.append(.init(range: range, text: part, value: Time(start: start, end: nil))) }
    }
    return matches.sorted { $0.range.location < $1.range.location }
  }

  // MARK: Dates

  private static func shift(_ day: Day, _ amount: Int, _ unit: String) -> Day? {
    if unit.hasPrefix("day") { return day.adding(days: amount) }
    if unit.hasPrefix("week") { return day.adding(days: amount * 7) }
    return day.adding(months: unit.hasPrefix("year") ? amount * 12 : amount)
  }
  private static func resolve(_ text: String, _ today: Day) -> Day? {
    let lower = text.lowercased()
    let phrase = datePrefix.stringByReplacingMatches(in: lower, range: (lower as NSString).all, withTemplate: "")
    let ns = phrase as NSString
    if isoDate.matches(ns) { return Day(phrase) }
    if ["today", "tod", "td"].contains(phrase) { return today }
    if ["tomorrow", "tmr"].contains(phrase) { return shift(today, 1, "day") }
    if let parts = relative.groups(ns) { return shift(today, Int(parts[1]!)!, parts[2]!) }
    if let parts = nextUnit.groups(ns) { return shift(today, 1, parts[1]!) }
    if let parts = weekdayName.groups(ns), let index = weekdays.firstIndex(where: { $0.hasPrefix(parts[2]!) }) {
      let distance = (index - today.weekday + 7) % 7
      return today.adding(days: distance > 0 ? distance : parts[1] == "next" ? 7 : 0)
    }
    guard let parts = named.groups(ns), let name = parts[1] ?? parts[4],
      let month = months.firstIndex(where: { $0.hasPrefix(name) }), let day = (parts[2] ?? parts[3]).flatMap({ Int($0) })
    else { return nil }
    if let year = parts[5].flatMap({ Int($0) }) { return Day(year, month + 1, day) }
    // Missing years use the next valid occurrence, including leap day.
    return (today.year..<today.year + 8).lazy.compactMap { Day($0, month + 1, day) }.first { $0 >= today }
  }
  public static func dates(in string: String, today: Day) -> [Match<Day>] {
    let text = string as NSString
    if isBlocked(text) { return [] }
    return dateExpression.ranges(text).compactMap { range in
      if isUnsupported(text, range) { return nil }
      let part = text.substring(with: range)
      return resolve(part, today).map { .init(range: range, text: part, value: $0) }
    }
  }

  // MARK: Tags and priorities

  private static let closing: Set<Character> = [
    ".", ",", "!", "?", ";", ":", ")", "]", "}", ">", "\"", "'", "”", "’",
  ]
  /// `#tag` words. A bare number stays text, so "Fix bug #123" is not tagged.
  public static func tags(in text: String) -> [Match<String>] {
    var matches: [Match<String>] = []
    var index = text.startIndex
    while index < text.endIndex {
      guard text[index] == "#", index == text.startIndex || text[text.index(before: index)].isWhitespace else {
        index = text.index(after: index)
        continue
      }
      var end = text[index...].firstIndex(where: \.isWhitespace) ?? text.endIndex
      let next = end
      while end > text.index(after: index), closing.contains(text[text.index(before: end)]) { end = text.index(before: end) }
      let raw = text[text.index(after: index)..<end]
      if !raw.isEmpty, !raw.hasPrefix("#"), !raw.allSatisfy({ $0.isASCII && $0.isNumber }) {
        matches.append(
          .init(range: NSRange(index..<end, in: text), text: String(text[index..<end]), value: String(raw.lowercased().prefix(50))))
      }
      index = next
    }
    return matches
  }
  /// Standalone `p1` or `!!1` (high) to `p4` or `!!4` (none).
  public static func priorities(in string: String) -> [Match<Priority>] {
    let text = string as NSString
    return priority.matches(in: string, range: text.all).map { match in
      let range = match.range(at: 2)
      let level = Priority(rawValue: 4 - Int(text.substring(with: match.range(at: 3)))!)!
      return .init(range: range, text: text.substring(with: range), value: level)
    }
  }

  // MARK: Title

  private static let spaceBeforePunctuation = regex(#"\s+([,.;!?])"#)
  /// The text without the words that were understood. Nothing but those words still makes a title.
  public static func title(_ text: String, without spans: [NSRange]) -> String {
    var title = text as NSString
    for span in spans.sorted(by: { $0.location > $1.location }) {
      let before = title.head(span.location).trimmed(.end), after = title.tail(NSMaxRange(span)).trimmed(.start)
      title = [before, after].filter { !$0.isEmpty }.joined(separator: " ") as NSString
    }
    let result = spaceBeforePunctuation
      .stringByReplacingMatches(in: title as String, range: title.all, withTemplate: "$1")
      .trimmingCharacters(in: .whitespacesAndNewlines)
    return result.isEmpty ? text.trimmingCharacters(in: .whitespacesAndNewlines) : result
  }
}

extension NSString {
  fileprivate var all: NSRange { NSRange(location: 0, length: length) }
  fileprivate func head(_ end: Int) -> String { substring(to: end) }
  fileprivate func tail(_ start: Int) -> String { substring(from: start) }
  fileprivate func part(_ start: Int, _ end: Int) -> String { substring(with: NSRange(location: start, length: end - start)) }
}
extension String {
  fileprivate enum Edge { case start, end }
  fileprivate func trimmed(_ edge: Edge) -> String {
    switch edge {
    case .start: String(drop(while: \.isWhitespace))
    case .end: String(self[..<(lastIndex { !$0.isWhitespace }.map(index(after:)) ?? startIndex)])
    }
  }
}
extension NSRegularExpression {
  fileprivate func ranges(_ text: NSString) -> [NSRange] { matches(in: text as String, range: text.all).map(\.range) }
  fileprivate func matches(_ text: NSString) -> Bool { firstMatch(in: text as String, range: text.all) != nil }
  fileprivate func matches(_ text: String) -> Bool { matches(text as NSString) }
  /// The groups of the first match. Groups that took no part are nil.
  fileprivate func groups(_ text: NSString) -> [String?]? {
    firstMatch(in: text as String, range: text.all).map { match in
      (0..<match.numberOfRanges).map { match.range(at: $0).location == NSNotFound ? nil : text.substring(with: match.range(at: $0)) }
    }
  }
}
