#if os(macOS)
import ArgumentParser
import Dependencies
import Foundation
import StagehandCore
import StagehandModel

struct CaptureCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "capture",
        abstract: "Bring in the raw screenshots slides show: import them, or run an app's screenshot tests.",
        subcommands: [List.self, Import.self, Remove.self, UndoQuirk.self, Schemes.self, Simulators.self, Link.self, Run.self]
    )
    
    struct List: ToolCommand {
        static let configuration = CommandConfiguration(
            abstract: "List the project's captures, and the slides that show them.",
            discussion: """
            Examples:
              stagehand capture list -p Shots.stagehand
            """
        )
        
        @OptionGroup var output: OutputOptions
        @OptionGroup var document: DocumentOptions
        
        func execute() async throws -> CommandResult {
            let session = try await ProjectSession.open(document)
            let records = session.coordinator.document.captures.records.values.sorted { $0.address < $1.address }
            let slides = { (address: CaptureAddress) in
                session.project.slides.values.filter { $0.captureKey[address.deviceClass] == address.key }.map(\.title).sorted()
            }
            let lines = records.map { record in
                let used = slides(record.address)
                return "\(record.address.key)  \(record.address.deviceClass.argument)  \(record.address.locale)  \(record.pixelWidth) × \(record.pixelHeight)  \(used.isEmpty ? "(no slide)" : used.joined(separator: ", "))"
            }
            return CommandResult(lines.isEmpty ? "No captures yet." : lines.joined(separator: "\n"), data: ["captures": .array(records.map { record in
                [
                    "key": .string(record.address.key),
                    "device": .string(record.address.deviceClass.argument),
                    "locale": .string(record.address.locale),
                    "width": .int(record.pixelWidth),
                    "height": .int(record.pixelHeight),
                    "source": .string(record.source.rawValue),
                    "slides": .array(slides(record.address).map(JSONValue.string)),
                    "quirksToReview": .array(record.quirksToReview.map { .string($0.id) }),
                ]
            })])
        }
    }
    
    struct Import: ToolCommand {
        static let configuration = CommandConfiguration(
            abstract: "Import screenshots, from files or folders.",
            discussion: """
            The device comes from each image's size. The capture key comes from its file name ("Read the Land.png" is read-the-land), or from --slide. If any file can't be used, nothing is imported.
            
            Examples:
              stagehand capture import Screenshots/ -p Shots.stagehand
              stagehand capture import iphone.png ipad.png --slide 1 -p Shots.stagehand
              stagehand capture import Screenshots/de/ --locale de-DE -p Shots.stagehand
            """
        )
        
        @OptionGroup var output: OutputOptions
        @OptionGroup var edit: EditOptions
        
        @Argument(help: "Image files, or folders of them.")
        var paths: [String]
        
        @Option(help: "Import them as this slide's captures, one per device.")
        var slide: String?
        
        @Option(help: "The language they're in. Defaults to the source language.")
        var locale: String?
        
        func execute() async throws -> CommandResult {
            @Dependency(\.fileManager) var fileManager
            
            let urls = try paths.flatMap { path in
                let url = Paths.url(path)
                
                guard fileManager.fileExists(at: url) else {
                    throw CommandError(.notFound, "There's nothing at \(url.plainPath).")
                }
                
                return fileManager.isDirectory(at: url) ? CaptureImporter.imageFiles(in: url, fileManager: fileManager) : [url]
            }
            
            guard !urls.isEmpty else {
                throw CommandError(.notFound, "There are no images there.")
            }
            
            let files = try urls.map { DroppedFile(name: $0.lastPathComponent, data: try fileManager.read($0)) }
            
            return try await ProjectSession.edit("Add Captures", edit) { session in
                let locale = locale ?? session.project.sourceLocale
                try session.checkLocale(locale)
                let slide = try slide.map { try session.slide($0) }
                session.coordinator.handle(.selectLocale(locale))
                session.coordinator.handle(.dismissImportIssues)
                var addresses: [CaptureAddress] = []
                
                for file in files {
                    // The same checks the import makes, to know where each file goes before anything's imported.
                    let checked = CaptureImporter.importImage(file.data, fileName: file.name, destination: .folder, locale: locale, existing: CaptureIndex(), now: Date())
                    var destination = CaptureImporter.Destination.folder
                    
                    if case let .success(imported) = checked {
                        var address = imported.record.address
                        
                        if let slide {
                            address.key = slide.captureKey[address.deviceClass]
                            destination = .cell(key: address.key, deviceClass: address.deviceClass)
                        }
                        
                        guard !addresses.contains(address) else {
                            throw CommandError(.invalid, "More than one file is the \(address.deviceClass.displayName) capture for \(address.key) (the last is \(file.name)).", hint: "Import each language on its own with --locale, and give files different names.")
                        }
                        
                        addresses.append(address)
                    }
                    
                    try session.send(.importCaptures([file], destination))
                }
                
                let refused = session.coordinator.importIssues.compactMap(\.errorDescription)
                
                guard refused.isEmpty else {
                    throw CommandError(.invalid, "Nothing was imported:\n" + refused.map { "  " + $0 }.joined(separator: "\n"))
                }
                
                let unused = Set(addresses.filter { address in !session.project.slides.values.contains { $0.captureKey[address.deviceClass] == address.key } }.map(\.key)).sorted()
                let missing = Set(addresses.map(\.deviceClass)).filter { !session.project.devices.contains($0) }.map(\.displayName).sorted()
                var warnings: [String] = []
                
                if !unused.isEmpty {
                    warnings.append("No slide shows \(unused.joined(separator: ", ")) yet. Choose one with `stagehand slide capture-key`.")
                }
                
                if !missing.isEmpty {
                    warnings.append("The project doesn't include \(missing.joined(separator: ", ")).")
                }
                
                return CommandResult(
                    "Imported \(addresses.count) capture\(addresses.count == 1 ? "" : "s").",
                    data: ["captures": .array(addresses.map { ["key": .string($0.key), "device": .string($0.deviceClass.argument), "locale": .string($0.locale)] })],
                    warnings: warnings
                )
            }
        }
    }
    
    /// One capture.
    struct AddressOptions: ParsableArguments {
        @Argument(help: "The capture key, from `stagehand capture list`.")
        var key: String
        
        @Option(help: "The device. Defaults to the project's first.")
        var device: DeviceClass?
        
        @Option(help: "The language. Defaults to the source language.")
        var locale: String?
        
        @MainActor
        func record(in session: ProjectSession) throws -> CaptureRecord {
            guard let device = device ?? session.project.devices.first else {
                throw CommandError(.invalid, "The document has no devices.")
            }
            
            let address = CaptureAddress(key: key, deviceClass: device, locale: locale ?? session.project.sourceLocale)
            
            guard let record = session.coordinator.document.captures.records[address] else {
                throw CommandError(.notFound, "There's no \(device.displayName) capture for \(key) in \(address.locale).", hint: "`stagehand capture list` shows them.")
            }
            
            return record
        }
    }
    
    struct Remove: ToolCommand {
        static let configuration = CommandConfiguration(
            abstract: "Remove a capture.",
            discussion: """
            Examples:
              stagehand capture remove read-the-land --device ipad --yes -p Shots.stagehand
            """
        )
        
        @OptionGroup var output: OutputOptions
        @OptionGroup var edit: EditOptions
        @OptionGroup var address: AddressOptions
        @OptionGroup var confirmation: ConfirmOptions
        
        func execute() async throws -> CommandResult {
            try await ProjectSession.edit("Remove Capture", edit) { session in
                let record = try address.record(in: session)
                
                if !edit.dryRun {
                    try confirmation.confirm("Remove the capture \(record.address)?")
                }
                
                try session.send(.removeCapture(record.address))
                return CommandResult("Removed \(record.address).", data: ["path": .string(record.address.relativePath)])
            }
        }
    }
    
    struct UndoQuirk: ToolCommand {
        static let configuration = CommandConfiguration(
            abstract: "Undo a fix for a simulator bug that the capture's runtime doesn't have anymore.",
            discussion: """
            The capture kit corrects known bugs, like the iPhone Duo's upside-down inner display. `stagehand capture list --json` lists the fixes to check on each capture. Draw the slide, and undo the fix if the capture is wrong.
            
            Examples:
              stagehand capture undo-quirk map duo-inner-rotated-180 --device duo-inner -p Shots.stagehand
            """
        )
        
        @OptionGroup var output: OutputOptions
        @OptionGroup var edit: EditOptions
        @OptionGroup var address: AddressOptions
        
        @Argument(help: "The fix's ID.")
        var quirk: String
        
        func execute() async throws -> CommandResult {
            try await ProjectSession.edit("Undo Quirk", edit) { session in
                let record = try address.record(in: session)
                
                guard record.shot?.quirksApplied.contains(quirk) == true, !record.quirksUndone.contains(quirk) else {
                    throw CommandError(.invalid, "\(quirk) wasn't applied to \(record.address), or was already undone.")
                }
                
                try session.send(.undoQuirk(record.address, quirkID: quirk))
                return CommandResult("Undid \(quirk) on \(record.address).", data: ["path": .string(record.address.relativePath)])
            }
        }
    }
}

struct StringsCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "strings",
        abstract: "Translate slides' text through a String Catalog.",
        subcommands: [Export.self, Import.self]
    )
    
    struct Export: ToolCommand {
        static let configuration = CommandConfiguration(
            abstract: "Write every slide's text as a String Catalog (.xcstrings).",
            discussion: """
            Examples:
              stagehand strings export -p Shots.stagehand -o Marketing.xcstrings
            """
        )
        
        @OptionGroup var output: OutputOptions
        @OptionGroup var document: DocumentOptions
        
        @Option(name: [.customShort("o"), .customLong("output")], help: ArgumentHelp("The file to write, ending in .xcstrings.", valueName: "file"))
        var file: String
        
        func execute() async throws -> CommandResult {
            @Dependency(\.fileManager) var fileManager
            let session = try await ProjectSession.open(document)
            let url = Paths.url(file)
            try fileManager.write(try StringCatalog.export(session.project), to: url)
            return CommandResult("Wrote \(url.plainPath).", data: ["path": .string(url.plainPath)])
        }
    }
    
    struct Import: ToolCommand {
        static let configuration = CommandConfiguration(
            abstract: "Read slides' text from a String Catalog.",
            discussion: """
            Text is matched to slides by title, so don't rename slides between exporting and importing.
            
            Examples:
              stagehand strings import Marketing.xcstrings -p Shots.stagehand
            """
        )
        
        @OptionGroup var output: OutputOptions
        @OptionGroup var edit: EditOptions
        
        @Argument(help: "The String Catalog.")
        var file: String
        
        func execute() async throws -> CommandResult {
            @Dependency(\.fileManager) var fileManager
            let url = Paths.url(file)
            
            guard let data = try? fileManager.read(url) else {
                throw CommandError(.notFound, "\(url.plainPath) couldn't be read.")
            }
            
            return try await ProjectSession.edit("Import Strings", edit) { session in
                try session.send(.importStrings(DroppedFile(name: url.lastPathComponent, data: data)))
                return CommandResult("Imported \(url.lastPathComponent).", data: ["path": .string(url.plainPath)])
            }
        }
    }
}
#endif
