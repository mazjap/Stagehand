#if os(macOS)
import ArgumentParser
import Dependencies
import Foundation
import StagehandCore
import StagehandModel

/// Which document a command works on.
struct DocumentOptions: ParsableArguments {
    @Option(name: [.customShort("p"), .long], help: ArgumentHelp("The .stagehand project (or .stagehandstyle template set). Defaults to $STAGEHAND_PROJECT, or the only one in this folder.", valueName: "path"))
    var project: String?
    
    @MainActor
    func url() throws -> URL {
        @Dependency(\.fileManager) var fileManager
        
        if let path = project ?? ProcessInfo.processInfo.environment["STAGEHAND_PROJECT"], !path.isEmpty {
            return Paths.url(path)
        }
        
        let found = ((try? fileManager.contentsOfDirectory(at: Paths.url("."))) ?? []).filter { $0.pathExtension == "stagehand" }
        
        guard let only = found.first, found.count == 1 else {
            let names = found.map(\.lastPathComponent).sorted().joined(separator: ", ")
            throw CommandError(.notFound, found.isEmpty ? "No project was given, and there's none in this folder." : "This folder has more than one project: \(names).", hint: "Pass one with --project <path>.")
        }
        
        return only
    }
}

/// What commands that change a document take.
struct EditOptions: ParsableArguments {
    @OptionGroup var document: DocumentOptions
    
    @Flag(help: "Show what would change, without saving it.")
    var dryRun = false
}

/// A document open in a coordinator of its own, the same one the app's editor uses.
///
/// Many of the coordinator's intents act on what's selected, so ``select(slide:device:target:locale:page:)`` and
/// ``select(template:device:)`` come first. Errors the app would show in an alert are thrown.
@MainActor
final class ProjectSession {
    let url: URL
    let coordinator: ProjectCoordinator
    let canvas: CanvasCoordinator
    
    /// The session `batch` runs its commands in, instead of each opening the document.
    @TaskLocal static var shared: ProjectSession?
    
    init(url: URL, loaded: LoadedDocument) async throws {
        self.url = url
        let document: any EditableDocument = switch loaded.kind {
        case .project: ProjectDocument(contents: loaded.contents)
        case .style: StyleDocument(contents: loaded.contents)
        }
        self.coordinator = ProjectCoordinator(document: document)
        self.canvas = CanvasCoordinator(project: coordinator)
        await coordinator.start()
        try throwAlert()
    }
    
    // MARK: - Opening
    
    /// Opens a document to read.
    static func open(_ options: DocumentOptions) async throws -> ProjectSession {
        if let shared {
            return shared
        }
        
        let url = try options.url()
        return try await ProjectSession(url: url, loaded: try await CurrentDocumentStore(url: url).loadForReading())
    }
    
    /// How many times an edit is made again when the document changes underneath it.
    private static let attempts = 3
    
    /// Opens a document, changes it and saves it. `body` can run more than once: when something else changed the
    /// document in the meantime, it's opened again and the edit made to the new version.
    static func edit(_ name: String, _ options: EditOptions, retrying: Bool = true, _ body: (ProjectSession) async throws -> CommandResult) async throws -> CommandResult {
        if let shared {
            return try await body(shared)
        }
        
        let url = try options.document.url()
        let store = CurrentDocumentStore(url: url)
        var attempt = 1
        
        while true {
            let loaded = try await store.load()
            let session = try await ProjectSession(url: url, loaded: loaded)
            var result = try await body(session)
            let contents = session.coordinator.document.contents
            let changes = try changes(from: loaded.contents, to: contents)
            
            if !changes.isEmpty && !options.dryRun {
                do {
                    try await store.save(contents, kind: loaded.kind, replacing: loaded.revision, name: name)
                } catch let error as CommandError where error.status == .conflict && retrying && attempt < attempts {
                    try await Task.sleep(for: .milliseconds(100 * attempt))
                    attempt += 1
                    continue
                }
            }
            
            if case var .object(data) = result.data {
                data["changes"] = .array(changes.map(JSONValue.string))
                data["saved"] = .bool(!changes.isEmpty && !options.dryRun)
                data["openInApp"] = .bool(store.isOpenInApp)
                result.data = .object(data)
            }
            
            if store.isOpenInApp && !changes.isEmpty && !options.dryRun {
                result.text += "\nIt's open in Stagehand, so the change was made there. Undo it with ⌘Z."
            }
            
            if changes.isEmpty {
                result.text += (result.text.isEmpty ? "" : "\n") + "Nothing changed."
            } else if options.dryRun {
                result.text += "\nDry run, nothing saved. Would change:\n" + changes.map { "  " + $0 }.joined(separator: "\n")
            }
            
            return result
        }
    }
    
    /// What differs between two versions of a document, as paths into its JSON and its files.
    static func changes(from old: ProjectContents, to new: ProjectContents) throws -> [String] {
        var paths = JSONValue.changedPaths(from: try JSONValue(encoding: old.project), to: try JSONValue(encoding: new.project))
        
        func compare<Key: Hashable, Value: Equatable>(_ folder: String, _ old: [Key: Value], _ new: [Key: Value], _ name: (Key) -> String) {
            paths += Set(old.keys).union(new.keys).filter { old[$0] != new[$0] }.map { "\(folder)/\(name($0))" }.sorted()
        }
        
        compare("captures", old.captureFiles, new.captureFiles, \.relativePath)
        compare("fonts", old.fonts, new.fonts) { $0 }
        compare("assets", old.assets, new.assets) { $0 }
        compare("bezels", old.bezels, new.bezels) { $0 }
        
        if paths.isEmpty && old != new {
            paths.append("captures/index.json")
        }
        
        return paths
    }
    
    // MARK: - Editing
    
    var project: Project {
        coordinator.project
    }
    
    /// Sends the coordinator an intent, throwing what the app would show in an alert.
    func send(_ intent: ProjectCoordinator.Intent) throws {
        coordinator.handle(intent)
        try throwAlert()
    }
    
    func throwAlert() throws {
        if let alert = coordinator.alert {
            coordinator.alert = nil
            throw CommandError(.invalid, "\(alert.title): \(alert.message)")
        }
    }
    
    /// Selects a slide (and the device, size, language and lineup an edit is for).
    func select(slide: Slide, device: DeviceClass? = nil, target: DeviceTarget? = nil, locale: LocaleID? = nil, page: ShotSet? = nil) throws {
        let set = page ?? project.sets(containing: slide.id).first ?? project.mainLineup
        let target = try target ?? self.target(for: device)
        
        if let locale {
            try checkLocale(locale)
        }
        
        coordinator.handle(.selectLocale(locale ?? project.sourceLocale))
        coordinator.handle(.selectCell(CellID(setID: set.id, slideID: slide.id, targetID: target.id)))
    }
    
    /// Selects a template in the template editor, on a device.
    func select(template: Template, device: DeviceClass? = nil) throws {
        coordinator.handle(.selectTemplate(template.id))
        
        // Selecting a template moves to a device it has a layout for, so the device is chosen after.
        if let device {
            coordinator.handle(.selectTarget(try target(for: device).id))
        }
    }
    
    /// The first size a device exports, or the project's first device's.
    func target(for device: DeviceClass?) throws -> DeviceTarget {
        guard let device = device ?? project.devices.first else {
            throw CommandError(.invalid, "The document has no devices.", hint: "Add one with `stagehand device add iphone`.")
        }
        
        guard project.devices.contains(device) else {
            throw CommandError(.notFound, "The document doesn't include \(device.displayName).", hint: "It has \(project.devices.map(\.argument).joined(separator: ", ")). Add another with `stagehand device add \(device.argument)`.")
        }
        
        let resolved = project.targets.compactMap(DeviceTable.standard.target(id:)).first { $0.deviceClass == device }
        
        guard let target = resolved else {
            throw CommandError(.invalid, "The document exports no sizes for \(device.displayName).", hint: "Add one with `stagehand target add <size>`; `stagehand target list` shows them.")
        }
        
        return target
    }
    
    func checkLocale(_ locale: LocaleID) throws {
        guard project.allLocales.contains(locale) else {
            throw CommandError(.notFound, "The document has no \(locale) language.", hint: "It has \(project.allLocales.joined(separator: ", ")). Add another with `stagehand locale add \(locale)`.")
        }
    }
}
#endif
