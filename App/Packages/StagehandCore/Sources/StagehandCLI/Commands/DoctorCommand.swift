#if os(macOS)
import ArgumentParser
import Foundation
import StagehandCore
import StagehandModel

struct DoctorCommand: ToolCommand {
    static let configuration = CommandConfiguration(
        commandName: "doctor",
        abstract: "Check that Stagehand can find its library and draw.",
        discussion: """
        Examples:
          stagehand doctor
          stagehand doctor --json
        """
    )
    
    @OptionGroup var output: OutputOptions
    
    func execute() async throws -> CommandResult {
        let library = await LibraryAccess.open()
        let bezels = library.bezels.load()
        let styles = library.styles.list()
        let coordinator = ProjectCoordinator(document: ProjectDocument(contents: ProjectContents(project: .fixture())))
        await coordinator.start()
        let set = coordinator.project.mainLineup
        
        guard let slide = coordinator.project.slides(in: set).first,
              let target = set.resolvedTargets().first,
              let scene = coordinator.scene(for: CellID(setID: set.id, slideID: slide.id, targetID: target.id)),
              let image = SceneRenderer.render(scene, images: coordinator.images(for: scene)),
              image.width == target.exportSize.width, image.height == target.exportSize.height else {
            throw CommandError(.failure, "Stagehand can't draw on this Mac.", hint: "Drawing needs macOS 27 and a logged-in user session.")
        }
        
        let missing = DeviceClass.allCases.filter { device in !bezels.bezels.values.contains { $0.deviceClass == device } }
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String
        
        return CommandResult(
            """
            Version:        \(version ?? "development build")
            Library:        \(library.url.plainPath)\(library.isUsingICloud ? " (iCloud)" : "")
            Template sets:  \(styles.count)
            Bezels:         \(bezels.bezels.count)\(missing.isEmpty ? "" : " (none for \(missing.map(\.argument).joined(separator: ", ")))")
            Drawing:        works
            """,
            data: [
                "version": JSONValue(version),
                "library": .string(library.url.plainPath),
                "isUsingICloud": .bool(library.isUsingICloud),
                "templateSets": .int(styles.count),
                "bezels": .int(bezels.bezels.count),
                "devicesWithoutBezels": .array(missing.map { .string($0.argument) }),
                "canDraw": true,
            ],
            warnings: library.warnings
        )
    }
}
#endif
