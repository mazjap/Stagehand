#if os(macOS)
import ArgumentParser
import Foundation

struct DocsCommand: ToolCommand {
    static let configuration = CommandConfiguration(
        commandName: "docs",
        abstract: "Read the guides. Agents: start with `stagehand docs agent`.",
        discussion: """
        Examples:
          stagehand docs
          stagehand docs agent
          stagehand docs recipes
        """
    )
    
    @OptionGroup var output: OutputOptions
    
    @Argument(help: "The guide to read. Leave it out to list them.")
    var topic: String?
    
    func execute() async throws -> CommandResult {
        let guides = try Documentation.guides()
        
        guard let topic else {
            let lines = guides.map { "  \($0.topic.padding(toLength: 18, withPad: " ", startingAt: 0))\($0.title)" }
            return CommandResult("Guides:\n" + lines.joined(separator: "\n") + "\n\nRead one with `stagehand docs <guide>`.", data: ["guides": .array(guides.map { ["topic": .string($0.topic), "title": .string($0.title)] })])
        }
        
        let guide = try Lookup.find(topic, kind: "guide", in: guides, id: \.topic, name: \.topic)
        return CommandResult(guide.text, data: ["topic": .string(guide.topic), "markdown": .string(guide.text)])
    }
}

/// The guides in this module's `Documentation` folder, which `docs/cli` in the repository links to.
enum Documentation {
    struct Guide: Hashable {
        var topic: String
        var text: String
        
        /// Its first heading.
        var title: String {
            text.split(separator: "\n").first { $0.hasPrefix("# ") }.map { String($0.dropFirst(2)) } ?? topic
        }
    }
    
    static func guides() throws -> [Guide] {
        let folder = (Bundle.module.resourceURL ?? Bundle.module.bundleURL).appending(path: "Documentation", directoryHint: .isDirectory)
        
        return try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "md" }
            .map { Guide(topic: $0.deletingPathExtension().lastPathComponent, text: try String(contentsOf: $0, encoding: .utf8)) }
            .sorted { $0.topic < $1.topic }
    }
}
#endif
