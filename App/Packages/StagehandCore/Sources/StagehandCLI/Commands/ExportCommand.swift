#if os(macOS)
import ArgumentParser
import Dependencies
import Foundation
import StagehandCore
import StagehandModel

struct ExportCommand: ToolCommand {
    static let configuration = CommandConfiguration(
        commandName: "export",
        abstract: "Export the finished screenshots, at every size the project includes.",
        discussion: """
        Writes <language>/<size>/<number>-<slide>.png, inside a folder of its own for each custom product page. Files already there with the same names are replaced; others are left alone.
        
        Examples:
          stagehand export -p Shots.stagehand -o Export
          stagehand export -p Shots.stagehand -o Export --device iphone --locale en-US --slide 1
        """
    )
    
    @OptionGroup var output: OutputOptions
    @OptionGroup var document: DocumentOptions
    
    @Option(name: [.customShort("o"), .customLong("output")], help: ArgumentHelp("The folder to export into.", valueName: "folder"))
    var folder: String
    
    @Option(name: .customLong("slide"), help: "Only this slide. Repeat it for more.")
    var slides: [String] = []
    
    @Option(name: .customLong("device"), help: "Only this device. Repeat it for more.")
    var devices: [DeviceClass] = []
    
    @Option(name: .customLong("locale"), help: "Only this language. Repeat it for more.")
    var locales: [String] = []
    
    @Flag(help: "Export even when validation finds errors, like a slide with no capture.")
    var allowErrors = false
    
    func execute() async throws -> CommandResult {
        @Dependency(\.fileManager) var fileManager
        let session = try await ProjectSession.open(document)
        let coordinator = session.coordinator
        
        guard coordinator.document.kind == .project else {
            throw CommandError(.invalid, "Template sets aren't exported.", hint: "Draw one with `stagehand render template`.")
        }
        
        let slideIDs = Set(try slides.map { try session.slide($0).id })
        try locales.forEach(session.checkLocale)
        
        let items = ProjectExporter().items(for: session.project).filter { item in
            (slideIDs.isEmpty || slideIDs.contains(item.slideID))
                && (devices.isEmpty || devices.contains(item.target.deviceClass))
                && (locales.isEmpty || locales.contains(item.locale))
        }
        
        var problems: [String] = []
        var scenes: [ExportItem: ResolvedScene] = [:]
        
        for item in items {
            let scene = coordinator.scene(for: CellID(setID: item.setID, slideID: item.slideID, targetID: item.target.id), locale: item.locale)
            scenes[item] = scene
            problems += (scene?.flags ?? []).filter { $0.severity == .error }.map { "\(item.relativePath): \($0.message)" }
        }
        
        guard problems.isEmpty || allowErrors else {
            throw CommandError(.invalid, "Nothing was exported, since some slides aren't finished:\n" + problems.joined(separator: "\n"), hint: "Fix them, or export anyway with --allow-errors.")
        }
        
        let urls = try ProjectExporter().export(items, to: Paths.url(folder), fileManager: fileManager) { item throws(ExportError) in
            guard let scene = scenes[item] else {
                throw .renderFailed(item.relativePath)
            }
            
            return try SceneRenderer.exportPNG(scene, images: coordinator.images(for: scene), name: item.relativePath)
        }
        
        return CommandResult(
            "Exported \(urls.count) images to \(Paths.url(folder).plainPath).",
            data: ["folder": .string(Paths.url(folder).plainPath), "files": .array(items.map { .string($0.relativePath) })],
            warnings: problems + session.placeholderWarnings(Set(items.map(\.slideID)).compactMap { session.project.slides[$0] }.sorted { $0.title < $1.title })
        )
    }
}
#endif
