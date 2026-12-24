import Foundation

/// A JSON value that keeps integers, decimals and booleans distinct.
public enum JSONValue: Hashable {
  case null
  case bool(Bool)
  case int(Int)
  case double(Double)
  case string(String)
  case array([JSONValue])
  case object([String: JSONValue])

  public init(data: Data) throws {
    self.init(any: try JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]))
  }

  /// JSONSerialization owns a Foundation collection tree. Read it directly rather
  /// than converting every nested dictionary and array to a Swift collection first.
  private init(any value: Any) {
    switch value as AnyObject {
    case let value as NSString: self = .string(value as String)
    case let value as NSDictionary:
      var object: [String: JSONValue] = [:]
      object.reserveCapacity(value.count)
      // JSONSerialization only produces string keys.
      for (key, item) in value { object[key as! String] = JSONValue(any: item) }
      self = .object(object)
    case let value as NSArray: self = .array(value.map(JSONValue.init(any:)))
    case let value as NSNumber:
      if CFGetTypeID(value) == CFBooleanGetTypeID() {
        self = .bool(value.boolValue)
      } else if CFNumberIsFloatType(value) {
        // JavaScript has one number type, so 1.0 and 1 are the same value.
        let double = value.doubleValue
        self = double.rounded() == double && abs(double) < 9_007_199_254_740_992
          ? .int(Int(double)) : .double(double)
      } else {
        self = .int(value.intValue)
      }
    default: self = .null
    }
  }

  var any: Any {
    switch self {
    case .null: return NSNull()
    case .bool(let value): return value
    case .int(let value): return value
    case .double(let value): return value
    case .string(let value): return value
    // Give the Foundation writer native collections so it doesn't repeatedly
    // bridge each nested Swift collection while traversing a large document.
    case .array(let value):
      let array = NSMutableArray(capacity: value.count)
      for item in value { array.add(item.any) }
      return array
    case .object(let value):
      let object = NSMutableDictionary(capacity: value.count)
      for (key, item) in value { object[key] = item.any }
      return object
    }
  }

  public func data(sortedKeys: Bool = false) throws -> Data {
    try JSONSerialization.data(
      withJSONObject: any,
      options: sortedKeys
        ? [.fragmentsAllowed, .withoutEscapingSlashes, .sortedKeys]
        : [.fragmentsAllowed, .withoutEscapingSlashes])
  }

  public subscript(key: String) -> JSONValue? {
    if case .object(let value) = self { return value[key] }
    return nil
  }
  public var string: String? { if case .string(let value) = self { value } else { nil } }
  public var int: Int? { if case .int(let value) = self { value } else { nil } }
  public var bool: Bool? { if case .bool(let value) = self { value } else { nil } }
  public var array: [JSONValue]? { if case .array(let value) = self { value } else { nil } }
  public var object: [String: JSONValue]? { if case .object(let value) = self { value } else { nil } }
  public var double: Double? {
    switch self {
    case .int(let value): return Double(value)
    case .double(let value): return value
    default: return nil
    }
  }
  public var isNull: Bool { self == .null }
}

public typealias Attrs = [String: JSONValue]
