#if os(macOS)
import Dependencies
import Foundation
import StagehandCore
import StagehandModel

/// The library's template sets and bezels.
@MainActor
struct LibraryAccess {
    let url: URL
    let isUsingICloud: Bool
    let styles: StyleLibrary
    let bezels: BezelLibrary
    
    /// Set when the command isn't using the library the app does.
    let warnings: [String]
    
    static func open() async -> LibraryAccess {
        @Dependency(\.ubiquity) var ubiquity
        @Dependency(\.fileManager) var fileManager
        let url = await ubiquity.libraryURL()
        let isUsingICloud = await ubiquity.isUsingICloud()
        let isDefault = ubiquity is LiveUbiquity
        
        return LibraryAccess(
            url: url,
            isUsingICloud: isUsingICloud,
            styles: StyleLibrary(libraryURL: url, fileManager: fileManager),
            bezels: BezelLibrary(libraryURL: url, fileManager: fileManager),
            warnings: isDefault && !isUsingICloud ? ["iCloud isn't available to this command, so it's using the library at \(url.plainPath). If the app uses iCloud, run the command the app installs, or pass --library."] : []
        )
    }
    
    // MARK: - Functions
    
    func style(_ name: String) throws -> LibraryStyle {
        try Lookup.find(name, kind: "template set in the library", in: styles.list(), id: \.styleID.uuidString, name: \.name)
    }
    
    func newProject(templateSet name: String, devices: [DeviceClass]) throws -> ProjectContents {
        let contents = try styles.load(try style(name))
        var project = LibraryCoordinator.newProject(from: contents.project.style, fonts: contents.fonts, devices: devices)
        project.bezels = contents.bezels
        return project
    }
    
    /// Pins the library's best bezels for templates still on Library Default, as a new project in the app does.
    func pinningBezels(_ contents: ProjectContents) -> ProjectContents {
        var contents = contents
        BezelPinning.pinLibraryDefaults(in: &contents, catalog: bezels.load()) { try? bezels.imageData(for: $0) }
        return contents
    }
}
#endif
