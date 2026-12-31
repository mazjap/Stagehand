#if os(macOS)
import ArgumentParser
import Dependencies
import Foundation
import StagehandCore
import StagehandModel

struct ProjectCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "project",
        abstract: "Make, inspect and check projects.",
        subcommands: [New.self, Show.self, Set.self, Derive.self, Validate.self]
    )
    
    // MARK: - New
    
    struct New: ToolCommand {
        static let configuration = CommandConfiguration(
            abstract: "Make a new project from a template set.",
            discussion: """
            Its templates pin the library's best bezel for each device, and the project keeps copies of them.
            
            Examples:
              stagehand project new Shots.stagehand --name MyApp --device iphone --device ipad
              stagehand project new Shots.stagehand --starter lightClean
              stagehand project new Shots.stagehand --template-set "My Look"
            """
        )
        
        @OptionGroup var output: OutputOptions
        
        @Argument(help: "Where to save it, ending in .stagehand.")
        var path: String
        
        @Option(help: "The project's name. Defaults to the file's.")
        var name: String?
        
        @Option(name: .customLong("device"), help: "A device to include. Repeat it for more. Defaults to iphone.")
        var devices: [DeviceClass] = []
        
        @Option(help: "A built-in template set: \(StarterTemplateSet.allCases.map(\.rawValue).joined(separator: ", ")).")
        var starter: String?
        
        @Option(help: "A template set in the library, by name.")
        var templateSet: String?
        
        @Flag(help: "Start with one blank template.")
        var blank = false
        
        @Option(help: "The app's bundle identifier, for planning uploads.")
        var bundleID: String?
        
        func validate() throws {
            guard [starter != nil, templateSet != nil, blank].filter({ $0 }).count <= 1 else {
                throw ValidationError("Choose one of --starter, --template-set and --blank.")
            }
            
            if let starter, StarterTemplateSet(rawValue: starter) == nil {
                throw ValidationError("There's no starter called \(starter). There's \(StarterTemplateSet.allCases.map(\.rawValue).joined(separator: ", ")).")
            }
        }
        
        func execute() async throws -> CommandResult {
            let url = Paths.url(path)
            
            guard try FileDocumentStore.kind(of: url) == .project else {
                throw CommandError(.usage, "A project's path has to end in .stagehand.")
            }
            
            let library = await LibraryAccess.open()
            var seen = Swift.Set<DeviceClass>()
            let devices = (devices.isEmpty ? [.phone] : devices).filter { seen.insert($0).inserted }
            var contents: ProjectContents
            
            if let templateSet {
                contents = try library.newProject(templateSet: templateSet, devices: devices)
            } else if blank {
                contents = ProjectContents(project: .empty(devices: devices))
            } else {
                let starter = starter.flatMap(StarterTemplateSet.init) ?? .darkGlow
                contents = ProjectContents(project: .empty(devices: devices, style: starter.style()))
            }
            
            contents.project.name = name ?? url.deletingPathExtension().lastPathComponent
            contents.project.bundleID = bundleID
            contents = library.pinningBezels(contents)
            try FileDocumentStore(url: url).create(contents)
            
            var result = CommandResult(
                "Made \(url.plainPath) for \(devices.map(\.displayName).joined(separator: ", ")).",
                data: ["path": .string(url.plainPath), "project": Describe.project(contents.project)]
            )
            result.warnings = library.warnings
            
            for device in devices where !contents.bezels.values.contains(where: { $0.info.deviceClass == device }) {
                result.warnings.append("The library has no bezel for \(device.displayName), so it's drawn as a plain frame. A person can add one with `stagehand bezel install`.")
            }
            
            return result
        }
    }
    
    // MARK: - Show
    
    struct Show: ToolCommand {
        static let configuration = CommandConfiguration(
            abstract: "Show a project's devices, languages, templates and slides.",
            discussion: """
            Examples:
              stagehand project show -p Shots.stagehand
              stagehand project show -p Shots.stagehand --json
              stagehand project show -p Shots.stagehand --raw
            """
        )
        
        @OptionGroup var output: OutputOptions
        @OptionGroup var document: DocumentOptions
        
        @Flag(help: "Print the whole project as it's saved (project.json).")
        var raw = false
        
        func execute() async throws -> CommandResult {
            let session = try await ProjectSession.open(document)
            let project = session.project
            
            if raw {
                let value = try JSONValue(encoding: project)
                return CommandResult(value.formatted(), data: value)
            }
            
            var lines = [
                "\(project.name)\(project.bundleID.map { " (\($0))" } ?? "")",
                "Devices:   \(project.devices.map(\.argument).joined(separator: ", "))",
                "Sizes:     \(project.targets.joined(separator: ", "))",
                "Languages: \(project.listingLocales.joined(separator: ", ")) (source \(project.sourceLocale))",
                "Templates: \(project.style.templates.map(\.name).joined(separator: ", ")) (from \(project.style.name))",
                "Slides:",
            ]
            lines += Describe.slideLines(project)
            
            for page in project.sets.dropFirst() {
                lines.append("Custom product page \(page.name): \(project.slides(in: page).map(\.title).joined(separator: ", "))")
            }
            
            return CommandResult(lines.joined(separator: "\n"), data: Describe.project(project))
        }
    }
    
    // MARK: - Set
    
    struct Set: ToolCommand {
        static let configuration = CommandConfiguration(
            abstract: "Change a project's name or bundle identifier.",
            discussion: """
            Examples:
              stagehand project set -p Shots.stagehand --name "My App"
              stagehand project set -p Shots.stagehand --bundle-id com.example.MyApp
            """
        )
        
        @OptionGroup var output: OutputOptions
        @OptionGroup var edit: EditOptions
        
        @Option(help: "The new name.")
        var name: String?
        
        @Option(help: "The app's bundle identifier, or an empty string for none.")
        var bundleID: String?
        
        func validate() throws {
            if name == nil && bundleID == nil {
                throw ValidationError("Pass --name or --bundle-id.")
            }
        }
        
        func execute() async throws -> CommandResult {
            try await ProjectSession.edit("Change Project", edit) { session in
                if let name {
                    try session.send(.renameProject(name))
                }
                
                if let bundleID {
                    try session.send(.setBundleID(bundleID))
                }
                
                return CommandResult("Changed \(session.project.name).", data: ["name": .string(session.project.name), "bundleID": JSONValue(session.project.bundleID)])
            }
        }
    }
    
    // MARK: - Derive
    
    struct Derive: ToolCommand {
        static let configuration = CommandConfiguration(
            abstract: "Make another app's project from this one.",
            discussion: """
            The new project gets this one's template set, devices, languages, fonts and bezels, but never its captures or linked app.
            
            Examples:
              stagehand project derive Other.stagehand -p Shots.stagehand --slides
              stagehand project derive Other.stagehand -p Shots.stagehand --slides --text --name "Other App"
            """
        )
        
        @OptionGroup var output: OutputOptions
        @OptionGroup var document: DocumentOptions
        
        @Argument(help: "Where to save the new project, ending in .stagehand.")
        var path: String
        
        @Option(help: "The new project's name. Defaults to the file's.")
        var name: String?
        
        @Flag(help: "Bring the slides, in order, with their templates and capture keys.")
        var slides = false
        
        @Flag(help: "Bring the slides' text too.")
        var text = false
        
        func validate() throws {
            if text && !slides {
                throw ValidationError("--text needs --slides.")
            }
        }
        
        func execute() async throws -> CommandResult {
            let session = try await ProjectSession.open(document)
            let url = Paths.url(path)
            
            guard try FileDocumentStore.kind(of: url) == .project else {
                throw CommandError(.usage, "A project's path has to end in .stagehand.")
            }
            
            let contents = session.coordinator.derivedProject(name: name ?? url.deletingPathExtension().lastPathComponent, carrySkeleton: slides, carryText: text)
            try FileDocumentStore(url: url).create(contents)
            return CommandResult("Made \(url.plainPath) from \(session.project.name).", data: ["path": .string(url.plainPath), "project": Describe.project(contents.project)])
        }
    }
    
    // MARK: - Validate
    
    struct Validate: ToolCommand {
        static let configuration = CommandConfiguration(
            abstract: "List what's missing or wrong, like the app's Issues window.",
            discussion: """
            Exits with 4 when there are errors, so it can guard an export.
            
            Examples:
              stagehand project validate -p Shots.stagehand
              stagehand project validate -p Shots.stagehand --strict --json
            """
        )
        
        @OptionGroup var output: OutputOptions
        @OptionGroup var document: DocumentOptions
        
        @Flag(help: "Fail on warnings too.")
        var strict = false
        
        func execute() async throws -> CommandResult {
            let session = try await ProjectSession.open(document)
            let issues = session.coordinator.issues.sorted { $0.severity > $1.severity }
            let failing = issues.filter { $0.severity == .error || (strict && $0.severity == .warning) }
            
            let text = issues.isEmpty ? "No issues." : issues.map { "\($0.severity.label): \($0.message)" }.joined(separator: "\n")
            let data: JSONValue = [
                "valid": .bool(failing.isEmpty),
                "issues": .array(issues.map { ["severity": .string($0.severity.label), "message": .string($0.message)] }),
            ]
            return CommandResult(text, data: data, warnings: session.placeholderWarnings(session.project.slides(in: session.project.mainLineup)), status: failing.isEmpty ? .success : .invalid)
        }
    }
}

extension SceneFlag.Severity {
    var label: String {
        switch self {
        case .info: "info"
        case .warning: "warning"
        case .error: "error"
        }
    }
}
#endif
