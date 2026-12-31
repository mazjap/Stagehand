#if os(macOS)
import ArgumentParser
import Foundation

/// `Documentation/reference.md`, written from the commands themselves so it can't drift from them.
enum CommandReference {
    /// One command as ArgumentParser describes it.
    struct Command {
        var path: [String]
        var abstract: String
        var discussion: String
        var arguments: [Argument]
        var subcommands: [Command]
        
        /// Every command that does something, in order.
        var leaves: [Command] {
            subcommands.isEmpty ? [self] : subcommands.flatMap(\.leaves)
        }
        
        /// The example lines in its discussion, which are indented and start with `stagehand`.
        var examples: [String] {
            discussion.split(separator: "\n").filter { $0.hasPrefix("  stagehand ") }.map { $0.trimmingCharacters(in: .whitespaces) }
        }
    }
    
    struct Argument {
        /// Like `--device <device>`, `-p, --project <path>` or `<slide>`.
        var usage: String
        var name: String
        var help: String
        var isOptional: Bool
        var isRepeating: Bool
        var isPositional: Bool
        var defaultValue: String?
        var values: [String]
    }
    
    /// Options nearly every command takes, described once.
    static let commonNames: Set<String> = ["json", "library", "project", "dry-run", "help"]
    
    // MARK: - Reading
    
    static func root() throws -> Command {
        let dump = try JSONDecoder().decode(JSONValue.self, from: Data(StagehandCommand._dumpHelp().utf8))
        
        guard let command = dump["command"] else {
            throw CommandError(.failure, "The commands couldn't be described.")
        }
        
        return self.command(command, parents: [])
    }
    
    private static func command(_ value: JSONValue, parents: [String]) -> Command {
        let path = parents + [value["commandName"]?.stringValue ?? ""]
        return Command(
            path: path,
            abstract: value["abstract"]?.stringValue ?? "",
            discussion: value["discussion"]?.stringValue ?? "",
            arguments: list(value["arguments"]).filter { $0["shouldDisplay"] != false }.map(argument),
            subcommands: list(value["subcommands"]).filter { $0["commandName"] != "help" }.map { command($0, parents: path) }
        )
    }
    
    private static func argument(_ value: JSONValue) -> Argument {
        let names = list(value["names"]).compactMap { name in
            name["name"]?.stringValue.map { (name["kind"] == "long" ? "--" : "-") + $0 }
        }
        let valueName = value["valueName"]?.stringValue ?? ""
        let isPositional = value["kind"] == "positional"
        let usage = if isPositional {
            "<\(valueName)>"
        } else {
            names.sorted { $0.count < $1.count }.joined(separator: ", ") + (value["kind"] == "flag" ? "" : " <\(valueName)>")
        }
        
        return Argument(
            usage: usage,
            name: isPositional ? valueName : names.max { $0.count < $1.count }.map { String($0.trimmingPrefix("--")) } ?? valueName,
            help: value["abstract"]?.stringValue ?? "",
            isOptional: value["isOptional"] == true,
            isRepeating: value["isRepeating"] == true,
            isPositional: isPositional,
            defaultValue: value["defaultValue"]?.stringValue,
            values: list(value["allValues"]).compactMap(\.stringValue)
        )
    }
    
    private static func list(_ value: JSONValue?) -> [JSONValue] {
        if case let .array(values)? = value { values } else { [] }
    }
    
    // MARK: - Writing
    
    static func markdown() throws -> String {
        let root = try root()
        var lines = [
            "# Command reference",
            "",
            "Every command and option. This file is written from the commands themselves; don't edit it by hand.",
            "",
            "These work on every command that they apply to, so they aren't repeated below:",
            "",
        ]
        
        var common: [String: Argument] = [:]
        for argument in root.leaves.flatMap(\.arguments) where commonNames.contains(argument.name) && common[argument.name] == nil {
            common[argument.name] = argument
        }
        
        lines += common.values.sorted { $0.name < $1.name }.map(line)
        
        lines += ["", "## Exit statuses", "", "| Status | `error.code` | Meaning |", "|---|---|---|"]
        lines += ExitStatus.allCases.map { "| \($0.rawValue) | `\($0.code)` | \($0.summary) |" }
        
        for group in root.subcommands {
            lines += ["", "## \(group.path.last ?? "")", "", group.abstract]
            
            for command in group.leaves {
                if command.path != group.path {
                    lines += ["", "### \(command.path.dropFirst().joined(separator: " "))", "", command.abstract]
                }
                
                lines += body(of: command)
            }
        }
        
        return lines.joined(separator: "\n") + "\n"
    }
    
    private static func body(of command: Command) -> [String] {
        let arguments = command.arguments.filter { !commonNames.contains($0.name) }
        let positional = arguments.filter(\.isPositional).map { argument in
            argument.isOptional ? "[\(argument.usage)]" : argument.usage + (argument.isRepeating ? " ..." : "")
        }
        let required = arguments.filter { !$0.isPositional && !$0.isOptional }.map(\.usage)
        let hasOptions = arguments.contains { !$0.isPositional && $0.isOptional }
        let usage = command.path + positional + required + (hasOptions ? ["[options]"] : [])
        var lines = ["", "```", usage.joined(separator: " "), "```"]
        
        let parts = command.discussion.components(separatedBy: "Examples:")
        let notes = parts[0].trimmingCharacters(in: .whitespacesAndNewlines)
        
        if !notes.isEmpty {
            lines += ["", notes]
        }
        
        if !arguments.isEmpty {
            lines += [""] + arguments.map(line)
        }
        
        if parts.count > 1 {
            let examples = parts[1].split(separator: "\n", omittingEmptySubsequences: false).map { $0.hasPrefix("  ") ? String($0.dropFirst(2)) : String($0) }
            lines += ["", "Examples:", "", "```sh", examples.joined(separator: "\n").trimmingCharacters(in: .newlines), "```"]
        }
        
        return lines
    }
    
    private static func line(_ argument: Argument) -> String {
        var text = "- `\(argument.usage)`: \(argument.help)"
        
        if !argument.values.isEmpty {
            text += " One of \(argument.values.map { "`\($0)`" }.joined(separator: ", "))."
        }
        
        if let value = argument.defaultValue, !value.isEmpty {
            text += " Default: `\(value)`."
        }
        
        return text
    }
}
#endif
