#if os(macOS)
import Foundation

/// A JSON value, for commands' `data`.
enum JSONValue: Hashable, Sendable, Codable {
    case null
    case bool(Bool)
    case int(Int)
    case double(Double)
    case string(String)
    case array([JSONValue])
    case object([String: JSONValue])
    
    init(_ value: String?) {
        self = value.map(JSONValue.string) ?? .null
    }
    
    /// Any encodable value, as it's saved in documents.
    init(encoding value: some Encodable) throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        self = try JSONDecoder().decode(JSONValue.self, from: encoder.encode(value))
    }
    
    init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        
        if container.decodeNil() {
            self = .null
        } else if let value = try? container.decode(Bool.self) {
            self = .bool(value)
        } else if let value = try? container.decode(Int.self) {
            self = .int(value)
        } else if let value = try? container.decode(Double.self) {
            self = .double(value)
        } else if let value = try? container.decode(String.self) {
            self = .string(value)
        } else if let value = try? container.decode([JSONValue].self) {
            self = .array(value)
        } else {
            self = .object(try container.decode([String: JSONValue].self))
        }
    }
    
    func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        
        switch self {
        case .null: try container.encodeNil()
        case let .bool(value): try container.encode(value)
        case let .int(value): try container.encode(value)
        case let .double(value): try container.encode(value)
        case let .string(value): try container.encode(value)
        case let .array(value): try container.encode(value)
        case let .object(value): try container.encode(value)
        }
    }
    
    // MARK: - Functions
    
    subscript(_ key: String) -> JSONValue? {
        if case let .object(object) = self { object[key] } else { nil }
    }
    
    subscript(_ index: Int) -> JSONValue? {
        if case let .array(array) = self, array.indices.contains(index) { array[index] } else { nil }
    }
    
    var stringValue: String? {
        if case let .string(value) = self { value } else { nil }
    }
    
    /// The paths whose values differ between two values, like `slides.<id>.title`.
    static func changedPaths(from old: JSONValue?, to new: JSONValue?, at path: String = "") -> [String] {
        guard old != new else {
            return []
        }
        
        guard case let .object(old)? = old, case let .object(new)? = new else {
            return [path]
        }
        
        return Set(old.keys).union(new.keys).sorted().flatMap { key in
            changedPaths(from: old[key], to: new[key], at: path.isEmpty ? key : "\(path).\(key)")
        }
    }
    
    /// On one line, for output that's one object per line.
    func compact() -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return (try? encoder.encode(self)).map { String(decoding: $0, as: UTF8.self) } ?? "null"
    }
    
    /// Formatted for people and agents alike, with sorted keys so output is stable.
    func formatted() -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return (try? encoder.encode(self)).map { String(decoding: $0, as: UTF8.self) } ?? "null"
    }
}

extension JSONValue: ExpressibleByStringLiteral, ExpressibleByStringInterpolation, ExpressibleByBooleanLiteral, ExpressibleByIntegerLiteral, ExpressibleByArrayLiteral, ExpressibleByDictionaryLiteral, ExpressibleByNilLiteral {
    init(stringLiteral value: String) { self = .string(value) }
    init(booleanLiteral value: Bool) { self = .bool(value) }
    init(integerLiteral value: Int) { self = .int(value) }
    init(arrayLiteral elements: JSONValue...) { self = .array(elements) }
    init(dictionaryLiteral elements: (String, JSONValue)...) { self = .object(Dictionary(elements) { $1 }) }
    init(nilLiteral: ()) { self = .null }
}
#endif
