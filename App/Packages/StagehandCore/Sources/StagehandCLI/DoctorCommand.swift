#if os(macOS)
import ArgumentParser
import Dependencies
import Foundation
import StagehandCore
import StagehandModel

struct DoctorCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(commandName: "doctor", abstract: "Check that Stagehand can render and find its library.")
    
    @Option(help: "Also save the test render here.")
    var output: String?
    
    @MainActor
    func run() async throws {
        @Dependency(\.ubiquity) var ubiquity
        @Dependency(\.fileManager) var fileManager
        let library = await ubiquity.libraryURL()
        print("bundle: \(Bundle.main.bundlePath)")
        print("library: \(library.path(percentEncoded: false)) (iCloud: \(await ubiquity.isUsingICloud()))")
        print("bezels: \(BezelLibrary(libraryURL: library, fileManager: fileManager).load().bezels.count)")
        print("template sets: \(StyleLibrary(libraryURL: library, fileManager: fileManager).list().count)")
        print("screenshot sizes: \(DeviceTable.standard.targets.count)")
        
        let coordinator = ProjectCoordinator(document: ProjectDocument(contents: ProjectContents(project: .fixture())))
        await coordinator.start()
        
        guard let set = coordinator.project.sets.first,
              let slide = coordinator.project.slides(in: set).first,
              let target = set.resolvedTargets().first,
              let scene = coordinator.scene(for: CellID(setID: set.id, slideID: slide.id, targetID: target.id)) else {
            throw ValidationError("The sample project has nothing to render.")
        }
        
        let png = try SceneRenderer.exportPNG(scene, images: coordinator.images(for: scene), name: "doctor")
        print("render: \(png.count) bytes at \(Int(scene.canvas.width)) × \(Int(scene.canvas.height))")
        
        if let output {
            try png.write(to: URL(filePath: output))
        }
    }
}
#endif
