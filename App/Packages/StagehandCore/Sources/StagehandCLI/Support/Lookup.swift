#if os(macOS)
import ArgumentParser
import Foundation
import StagehandCore
import StagehandModel

/// Finds what a name typed on the command line means: an ID, an exact name (in any case), or its slug.
enum Lookup {
    static func find<Item>(_ query: String, kind: String, in items: [Item], id: (Item) -> String, name: (Item) -> String) throws -> Item {
        let query = query.trimmingCharacters(in: .whitespaces)
        
        if let match = items.first(where: { id($0).caseInsensitiveCompare(query) == .orderedSame }) {
            return match
        }
        
        for matches in [
            items.filter { name($0) == query },
            items.filter { name($0).caseInsensitiveCompare(query) == .orderedSame },
            items.filter { !query.isEmpty && name($0).slugified == query.slugified },
        ] where !matches.isEmpty {
            guard matches.count == 1 else {
                let list = matches.map { "\(name($0)) (\(id($0)))" }.joined(separator: ", ")
                throw CommandError(.notFound, "More than one \(kind) is called “\(query)”: \(list).", hint: "Use the ID.")
            }
            
            return matches[0]
        }
        
        let names = items.map(name).joined(separator: ", ")
        throw CommandError(.notFound, "There's no \(kind) called “\(query)”.", hint: items.isEmpty ? "There are none yet." : "There's \(names).")
    }
}

extension ProjectSession {
    /// A slide by its number in a lineup (from 1), ID, title or slug.
    func slide(_ query: String, in page: ShotSet? = nil) throws -> Slide {
        let ordered = project.slides(in: page ?? project.mainLineup)
        
        if let number = Int(query.hasPrefix("#") ? String(query.dropFirst()) : query) {
            guard ordered.indices.contains(number - 1) else {
                throw CommandError(.notFound, "There's no slide \(number).", hint: "There \(ordered.count == 1 ? "is 1 slide" : "are \(ordered.count) slides").")
            }
            
            return ordered[number - 1]
        }
        
        let rest = project.slides.values.filter { slide in !ordered.contains { $0.id == slide.id } }.sorted { $0.title < $1.title }
        return try Lookup.find(query, kind: "slide", in: ordered + rest, id: \.id.uuidString, name: \.title)
    }
    
    func template(_ query: String) throws -> Template {
        try Lookup.find(query, kind: "template", in: project.style.templates, id: \.id.rawValue, name: \.name)
    }
    
    /// A lineup: `main` (or its name), or a custom product page.
    func page(_ query: String?) throws -> ShotSet {
        guard let query, query != "main" else {
            return project.mainLineup
        }
        
        return try Lookup.find(query, kind: "custom product page", in: project.sets, id: \.id.uuidString, name: \.name)
    }
    
    /// An element: `primary`, `secondary`, `device`, or one of a template's extra elements by name or ID.
    func element(_ query: String, in template: Template) throws -> ElementRef {
        switch query.lowercased() {
        case "primary": .primary
        case "secondary": .secondary
        case "device": .device
        default: .extra(try Lookup.find(query, kind: "element in \(template.name)", in: template.elements, id: \.id, name: \.name).id)
        }
    }
    
    /// A size to export, by ID.
    static func target(_ query: String) throws -> DeviceTarget {
        try Lookup.find(query, kind: "size", in: DeviceTable.standard.targets, id: \.id, name: \.name)
    }
}

extension DeviceClass: @retroactive ExpressibleByArgument {
    /// The name commands use, like `iphone` and `duo-inner`. The saved names (`phone`, `duoInner`) work too.
    var argument: String {
        switch self {
        case .phone: "iphone"
        case .duoOuter: "duo-outer"
        case .duoInner: "duo-inner"
        case .pad: "ipad"
        case .mac: "mac"
        case .watch: "watch"
        }
    }
    
    public init?(argument: String) {
        let match = Self.allCases.first { [$0.argument, $0.rawValue.lowercased()].contains(argument.lowercased()) }
        
        guard let match else {
            return nil
        }
        
        self = match
    }
    
    public static var allValueStrings: [String] {
        allCases.map(\.argument)
    }
    
    public var defaultValueDescription: String {
        argument
    }
}
#endif
