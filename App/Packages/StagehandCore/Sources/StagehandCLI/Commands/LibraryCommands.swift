#if os(macOS)
import ArgumentParser
import Dependencies
import Foundation
import StagehandCore
import StagehandModel

struct LibraryCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "library",
        abstract: "Look at the library's template sets, which new projects start from.",
        subcommands: [List.self]
    )
    
    struct List: ToolCommand {
        static let configuration = CommandConfiguration(
            abstract: "List the library's template sets, and where the library is.",
            discussion: """
            Save a project's template set to it with `stagehand style save`, and start from one with `stagehand project new --template-set`.
            
            Examples:
              stagehand library list
            """
        )
        
        @OptionGroup var output: OutputOptions
        
        func execute() async throws -> CommandResult {
            let library = await LibraryAccess.open()
            let styles = library.styles.list()
            let lines = styles.map { "\($0.name)  version \($0.version)  \($0.styleID.uuidString)" }
            return CommandResult(
                (["Library: \(library.url.plainPath)"] + (lines.isEmpty ? ["No template sets yet."] : lines)).joined(separator: "\n"),
                data: [
                    "library": .string(library.url.plainPath),
                    "usesICloud": .bool(library.isUsingICloud),
                    "templateSets": .array(styles.map { ["id": .string($0.styleID.uuidString), "name": .string($0.name), "version": .int($0.version), "path": .string($0.url.plainPath)] }),
                ],
                warnings: library.warnings
            )
        }
    }
}

struct BezelCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "bezel",
        abstract: "Manage the library's device bezels.",
        subcommands: [List.self, Import.self, Remove.self, Default.self, Available.self, Install.self]
    )
    
    static func describe(_ bezel: BezelInfo, isDefault: Bool) -> JSONValue {
        [
            "id": .string(bezel.id),
            "name": .string(bezel.displayName),
            "device": .string(bezel.deviceClass.argument),
            "model": .string(bezel.model),
            "color": .string(bezel.color),
            "screenWidth": .int(bezel.screenRect.width),
            "screenHeight": .int(bezel.screenRect.height),
            "isDefault": .bool(isDefault),
        ]
    }
    
    static func find(_ query: String, in catalog: BezelCatalog) throws -> BezelInfo {
        try Lookup.find(query, kind: "bezel in the library", in: catalog.bezels.values.sorted { $0.id < $1.id }, id: \.id, name: \.displayName)
    }
    
    struct List: ToolCommand {
        static let configuration = CommandConfiguration(
            abstract: "List the library's bezels.",
            discussion: """
            Examples:
              stagehand bezel list
              stagehand bezel list --device iphone --json
            """
        )
        
        @OptionGroup var output: OutputOptions
        
        @Option(help: "Only this device's.")
        var device: DeviceClass?
        
        func execute() async throws -> CommandResult {
            let library = await LibraryAccess.open()
            let catalog = library.bezels.load()
            let bezels = catalog.bezels.values.filter { device == nil || $0.deviceClass == device }.sorted { $0.id < $1.id }
            let isDefault = { (bezel: BezelInfo) in catalog.defaults[bezel.deviceClass] == bezel.id }
            return CommandResult(bezels.isEmpty ? "No bezels yet. `stagehand bezel available` lists Apple's." : bezels.map {
                "\($0.id)  \($0.displayName)  \($0.deviceClass.displayName)" + (isDefault($0) ? "  (default)" : "")
            }.joined(separator: "\n"), data: ["bezels": .array(bezels.map { BezelCommand.describe($0, isDefault: isDefault($0)) })], warnings: library.warnings)
        }
    }
    
    struct Import: ToolCommand {
        static let configuration = CommandConfiguration(
            abstract: "Import a bezel from a PNG with a transparent screen.",
            discussion: """
            Stagehand finds the screen in the image. The same image again changes nothing.
            
            Examples:
              stagehand bezel import "iPhone 17 Pro - Silver.png" --device iphone --model "iPhone 17 Pro" --color Silver
            """
        )
        
        @OptionGroup var output: OutputOptions
        
        @Argument(help: "The PNG.")
        var file: String
        
        @Option(help: "The device it's for.")
        var device: DeviceClass
        
        @Option(help: "The model's name. Defaults to the file's.")
        var model: String?
        
        @Option(help: "The color's name.")
        var color = ""
        
        func execute() async throws -> CommandResult {
            @Dependency(\.fileManager) var fileManager
            @Dependency(\.clock) var clock
            let url = Paths.url(file)
            
            guard let data = try? fileManager.read(url) else {
                throw CommandError(.notFound, "\(url.plainPath) couldn't be read.")
            }
            
            let library = await LibraryAccess.open()
            let name = url.deletingPathExtension().lastPathComponent
            
            do {
                let bezel = try library.bezels.importBezel(data: data, name: name, deviceClass: device, model: model ?? name, color: color, importedAt: clock.now)
                return CommandResult("Imported \(bezel.displayName) as \(bezel.id).", data: ["bezel": BezelCommand.describe(bezel, isDefault: library.bezels.load().defaults[device] == bezel.id)], warnings: library.warnings)
            } catch {
                throw CommandError(.invalid, error.localizedDescription)
            }
        }
    }
    
    struct Remove: ToolCommand {
        static let configuration = CommandConfiguration(
            abstract: "Remove a bezel from the library.",
            discussion: """
            Projects keep the bezels they've pinned, since they hold copies of their own.
            
            Examples:
              stagehand bezel remove phone-iphone-17-pro-silver --yes
            """
        )
        
        @OptionGroup var output: OutputOptions
        @OptionGroup var confirmation: ConfirmOptions
        
        @Argument(help: "The bezel's ID or name.")
        var bezel: String
        
        func execute() async throws -> CommandResult {
            let library = await LibraryAccess.open()
            let found = try BezelCommand.find(bezel, in: library.bezels.load())
            try confirmation.confirm("Remove \(found.displayName) from the library?")
            try library.bezels.remove(found.id)
            return CommandResult("Removed \(found.displayName).", data: ["removed": .string(found.id)], warnings: library.warnings)
        }
    }
    
    struct Default: ToolCommand {
        static let configuration = CommandConfiguration(
            commandName: "default",
            abstract: "Choose the bezel templates on Library Default use for a device.",
            discussion: """
            Examples:
              stagehand bezel default iphone "iPhone 17 Pro Silver"
              stagehand bezel default iphone --clear
            """
        )
        
        @OptionGroup var output: OutputOptions
        
        @Argument(help: "The device.")
        var device: DeviceClass
        
        @Argument(help: "The bezel's ID or name.")
        var bezel: String?
        
        @Flag(help: "Have no default, so the closest screen shape is used.")
        var clear = false
        
        func validate() throws {
            if clear == (bezel != nil) {
                throw ValidationError("Pass a bezel, or --clear.")
            }
        }
        
        func execute() async throws -> CommandResult {
            let library = await LibraryAccess.open()
            let found = try bezel.map { try BezelCommand.find($0, in: library.bezels.load()) }
            
            if let found, found.deviceClass != device {
                throw CommandError(.invalid, "\(found.displayName) is a bezel for \(found.deviceClass.displayName).")
            }
            
            try library.bezels.setDefault(found?.id, for: device)
            return CommandResult(
                found.map { "\($0.displayName) is the default for \(device.displayName)." } ?? "\(device.displayName) has no default bezel.",
                data: ["device": .string(device.argument), "default": JSONValue(found?.id)],
                warnings: library.warnings
            )
        }
    }
    
    // MARK: - Apple's
    
    private static func products() async throws -> [AppleBezelProduct] {
        @Dependency(\.bezelDownloads) var downloads
        let products = BezelSource.products(fromPage: try await downloads.page())
        
        guard !products.isEmpty else {
            throw CommandError(.failure, "No bezels were found on Apple's page. It may have changed.", hint: BezelSource.pageURL.absoluteString)
        }
        
        return products
    }
    
    struct Available: ToolCommand {
        static let configuration = CommandConfiguration(
            abstract: "List the bezels Apple offers, and which are installed.",
            discussion: """
            They come from Apple Design Resources, so this needs the internet.
            
            Examples:
              stagehand bezel available
              stagehand bezel available --device ipad
            """
        )
        
        @OptionGroup var output: OutputOptions
        
        @Option(help: "Only this device's.")
        var device: DeviceClass?
        
        func execute() async throws -> CommandResult {
            let library = await LibraryAccess.open()
            let installed = library.bezels.installedVersions()
            let products = try await BezelCommand.products().filter { product in device.map(product.deviceClasses.contains) ?? true }
            return CommandResult(products.map { "\($0.name)" + (installed[$0.url] == nil ? "" : "  (installed)") }.joined(separator: "\n"), data: ["products": .array(products.map { product in
                [
                    "name": .string(product.name),
                    "devices": .array(product.deviceClasses.map { .string($0.argument) }),
                    "url": .string(product.url.absoluteString),
                    "isInstalled": .bool(installed[product.url] != nil),
                ]
            })], warnings: library.warnings)
        }
    }
    
    struct Install: ToolCommand {
        static let configuration = CommandConfiguration(
            abstract: "Download one of Apple's bezel sets, and install it once a person agrees to its license.",
            discussion: """
            Only a person can agree to Apple's license, so this needs a terminal: it shows the license and waits for them to type agree. There's no option to skip that. Downloads are 7 MB to 450 MB.
            
            Examples:
              stagehand bezel install "iPhone 17"
            """
        )
        
        @OptionGroup var output: OutputOptions
        
        @Argument(help: "The product, from `stagehand bezel available`.")
        var product: String
        
        func execute() async throws -> CommandResult {
            @Dependency(\.bezelDownloads) var downloads
            @Dependency(\.processRunner) var processes
            @Dependency(\.fileManager) var fileManager
            @Dependency(\.clock) var clock
            let io = CommandIO.current
            
            guard io.isInteractive else {
                throw CommandError(.needsPerson, "Apple's bezels come with a license that a person has to agree to.", hint: "Ask them to run `stagehand bezel install \"\(product)\"` in a terminal, or to install it from the Library window in Stagehand.")
            }
            
            let library = await LibraryAccess.open()
            let found = try Lookup.find(product, kind: "bezel set from Apple", in: try await BezelCommand.products(), id: \.url.absoluteString, name: \.name)
            let folder = URL.cachesDirectory.appending(path: "Stagehand/Bezel Downloads/\(UUID().uuidString)", directoryHint: .isDirectory)
            let downloader = BezelDownloader(library: library.bezels, downloads: downloads, processes: processes, fileManager: fileManager, workFolder: folder)
            defer { try? fileManager.removeItem(at: folder) }
            
            CommandIO.progress("Downloading \(found.name)…")
            let steps = ProgressSteps { io.writeError("  \($0)%\n") }
            let downloaded = try await downloader.download(found) { steps.report($0) }
            io.writeError("\n" + (downloaded.license ?? "Its license couldn't be read. It's on \(BezelSource.pageURL.absoluteString).") + "\n\n")
            
            guard io.ask("Type agree to accept Apple's license for \(found.name), or anything else to stop: ")?.trimmingCharacters(in: .whitespaces).lowercased() == "agree" else {
                throw CommandError(.failure, "The license wasn't agreed to, so nothing was installed.")
            }
            
            let bezels = try await downloader.install(downloaded, now: clock.now)
            return CommandResult(
                "Installed \(bezels.count) bezel\(bezels.count == 1 ? "" : "s"):\n" + bezels.map { "  \($0.id)" }.joined(separator: "\n"),
                data: ["bezels": .array(bezels.map { BezelCommand.describe($0, isDefault: false) })],
                warnings: library.warnings
            )
        }
    }
}

/// Reports a download every 10%, from any thread.
private final class ProgressSteps: @unchecked Sendable {
    private let lock = NSLock()
    private var last = 0
    private let write: @Sendable (Int) -> Void
    
    init(_ write: @escaping @Sendable (Int) -> Void) {
        self.write = write
    }
    
    func report(_ fraction: Double) {
        let step = Int(fraction * 10) * 10
        
        let isNew = lock.withLock {
            guard step > last else { return false }
            last = step
            return true
        }
        
        if isNew {
            write(step)
        }
    }
}
#endif
