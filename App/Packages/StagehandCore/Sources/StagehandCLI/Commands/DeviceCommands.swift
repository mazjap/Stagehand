#if os(macOS)
import ArgumentParser
import Foundation
import StagehandCore
import StagehandModel

struct DeviceCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "device",
        abstract: "Choose the devices a project has screenshots for.",
        subcommands: [List.self, Add.self, Remove.self]
    )
    
    @MainActor
    static func result(_ message: String, in session: ProjectSession, warnings: [String] = []) -> CommandResult {
        CommandResult(message, data: ["devices": .array(session.project.devices.map { .string($0.argument) }), "targets": .array(session.project.targets.map(JSONValue.string))], warnings: warnings)
    }
    
    struct List: ToolCommand {
        static let configuration = CommandConfiguration(
            abstract: "List every device, and which the project includes.",
            discussion: """
            Examples:
              stagehand device list -p Shots.stagehand
            """
        )
        
        @OptionGroup var output: OutputOptions
        @OptionGroup var document: DocumentOptions
        
        func execute() async throws -> CommandResult {
            let project = try await ProjectSession.open(document).project
            let text = DeviceClass.allCases.map { "\(project.devices.contains($0) ? "✓" : " ") \($0.argument) (\($0.displayName))" }.joined(separator: "\n")
            return CommandResult(text, data: ["devices": .array(DeviceClass.allCases.map { ["device": .string($0.argument), "name": .string($0.displayName), "included": .bool(project.devices.contains($0))] })])
        }
    }
    
    struct Add: ToolCommand {
        static let configuration = CommandConfiguration(
            abstract: "Add a device to the project.",
            discussion: """
            Templates need a layout for it: add missing ones with `stagehand template layout add`.
            
            Examples:
              stagehand device add ipad -p Shots.stagehand
              stagehand device add watch --without-slides -p Shots.stagehand
            """
        )
        
        @OptionGroup var output: OutputOptions
        @OptionGroup var edit: EditOptions
        
        @Argument(help: "The device.")
        var device: DeviceClass
        
        @Flag(help: "Leave the slides there are now off for this device.")
        var withoutSlides = false
        
        func execute() async throws -> CommandResult {
            try await ProjectSession.edit("Add \(device.displayName)", edit) { session in
                try session.send(.addDevice(device, includeExistingSlides: !withoutSlides))
                let missing = session.project.style.templates.filter { $0.layouts[device] == nil }.map(\.name)
                return DeviceCommand.result("The project includes \(device.displayName).", in: session, warnings: missing.isEmpty ? [] : ["No \(device.displayName) layout yet in \(missing.joined(separator: ", ")). Add one with `stagehand template layout add`."])
            }
        }
    }
    
    struct Remove: ToolCommand {
        static let configuration = CommandConfiguration(
            abstract: "Remove a device. Slides keep their captures and text for it.",
            discussion: """
            Examples:
              stagehand device remove watch -p Shots.stagehand
            """
        )
        
        @OptionGroup var output: OutputOptions
        @OptionGroup var edit: EditOptions
        
        @Argument(help: "The device.")
        var device: DeviceClass
        
        func execute() async throws -> CommandResult {
            try await ProjectSession.edit("Remove \(device.displayName)", edit) { session in
                guard session.project.devices.contains(device) else {
                    throw CommandError(.notFound, "The project doesn't include \(device.displayName).")
                }
                
                guard session.project.devices.count > 1 else {
                    throw CommandError(.invalid, "A project needs at least one device.")
                }
                
                try session.send(.removeDevice(device))
                return DeviceCommand.result("Removed \(device.displayName).", in: session)
            }
        }
    }
}

struct TargetCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "target",
        abstract: "Choose the sizes a project exports.",
        subcommands: [List.self, Add.self, Remove.self]
    )
    
    struct List: ToolCommand {
        static let configuration = CommandConfiguration(
            abstract: "List App Store Connect's sizes, and which the project exports.",
            discussion: """
            Examples:
              stagehand target list -p Shots.stagehand
            """
        )
        
        @OptionGroup var output: OutputOptions
        @OptionGroup var document: DocumentOptions
        
        func execute() async throws -> CommandResult {
            let project = try await ProjectSession.open(document).project
            let targets = DeviceTable.standard.targets
            let text = targets.map { target in
                "\(project.targets.contains(target.id) ? "✓" : " ") \(target.id)  \(target.exportSize.width) × \(target.exportSize.height)  \(target.name)\(target.isRequired ? " (required)" : "")"
            }
            return CommandResult(text.joined(separator: "\n"), data: ["targets": .array(targets.map { target in
                [
                    "id": .string(target.id),
                    "name": .string(target.name),
                    "device": .string(target.deviceClass.argument),
                    "width": .int(target.exportSize.width),
                    "height": .int(target.exportSize.height),
                    "isRequired": .bool(target.isRequired),
                    "included": .bool(project.targets.contains(target.id)),
                ]
            })])
        }
    }
    
    struct Add: ToolCommand {
        static let configuration = CommandConfiguration(
            abstract: "Export another size, for a device the project includes.",
            discussion: """
            Examples:
              stagehand target add ipad-13 -p Shots.stagehand
            """
        )
        
        @OptionGroup var output: OutputOptions
        @OptionGroup var edit: EditOptions
        
        @Argument(help: "The size's ID, from `stagehand target list`.")
        var target: String
        
        func execute() async throws -> CommandResult {
            try await ProjectSession.edit("Change Sizes", edit) { session in
                let target = try ProjectSession.target(target)
                
                guard session.project.devices.contains(target.deviceClass) else {
                    throw CommandError(.invalid, "The project doesn't include \(target.deviceClass.displayName).", hint: "Add it with `stagehand device add \(target.deviceClass.argument)`.")
                }
                
                if !session.project.targets.contains(target.id) {
                    try session.send(.setTargets(session.project.targets + [target.id]))
                }
                
                return DeviceCommand.result("The project exports \(target.name).", in: session)
            }
        }
    }
    
    struct Remove: ToolCommand {
        static let configuration = CommandConfiguration(
            abstract: "Stop exporting a size.",
            discussion: """
            Examples:
              stagehand target remove ipad-13 -p Shots.stagehand
            """
        )
        
        @OptionGroup var output: OutputOptions
        @OptionGroup var edit: EditOptions
        
        @Argument(help: "The size's ID, from `stagehand target list`.")
        var target: String
        
        func execute() async throws -> CommandResult {
            try await ProjectSession.edit("Change Sizes", edit) { session in
                let target = try ProjectSession.target(target)
                try session.send(.setTargets(session.project.targets.filter { $0 != target.id }))
                return DeviceCommand.result("The project doesn't export \(target.name).", in: session)
            }
        }
    }
}

struct LocaleCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "locale",
        abstract: "Choose the languages a project is in.",
        subcommands: [List.self, Add.self, Remove.self, Source.self, Map.self]
    )
    
    /// Which of a project's two lists of languages.
    enum Purpose: String, ExpressibleByArgument, CaseIterable {
        /// Exported and uploaded.
        case listing
        
        /// Captured.
        case app
        case both
    }
    
    @MainActor
    static func result(_ message: String, in session: ProjectSession) -> CommandResult {
        CommandResult(message, data: describe(session.project))
    }
    
    static func describe(_ project: Project) -> JSONValue {
        [
            "source": .string(project.sourceLocale),
            "listing": .array(project.listingLocales.map(JSONValue.string)),
            "app": .array(project.appLocales.map(JSONValue.string)),
            "map": .object(project.localeMap.mapValues { ["language": .string($0.language), "region": JSONValue($0.region)] }),
        ]
    }
    
    struct List: ToolCommand {
        static let configuration = CommandConfiguration(
            abstract: "List the project's languages.",
            discussion: """
            Examples:
              stagehand locale list -p Shots.stagehand
            """
        )
        
        @OptionGroup var output: OutputOptions
        @OptionGroup var document: DocumentOptions
        
        func execute() async throws -> CommandResult {
            let project = try await ProjectSession.open(document).project
            return CommandResult("""
            Source:   \(project.sourceLocale)
            Exported: \(project.listingLocales.joined(separator: ", "))
            Captured: \(project.appLocales.joined(separator: ", "))
            """, data: LocaleCommand.describe(project))
        }
    }
    
    struct Add: ToolCommand {
        static let configuration = CommandConfiguration(
            abstract: "Add a language, by its App Store Connect code.",
            discussion: """
            By default it's both exported and captured. Capture only the languages your app is translated into.
            
            Examples:
              stagehand locale add de-DE -p Shots.stagehand
              stagehand locale add fr-FR --for listing -p Shots.stagehand
            """
        )
        
        @OptionGroup var output: OutputOptions
        @OptionGroup var edit: EditOptions
        
        @Argument(help: "The language, like de-DE or ja.")
        var locale: String
        
        @Option(name: .customLong("for"), help: "What it's for: listing (exported), app (captured) or both.")
        var purpose: Purpose = .both
        
        func execute() async throws -> CommandResult {
            try await ProjectSession.edit("Change Locales", edit) { session in
                let project = session.project
                var listing = project.listingLocales
                var app = project.appLocales
                
                if purpose != .app && !listing.contains(locale) { listing.append(locale) }
                if purpose != .listing && !app.contains(locale) { app.append(locale) }
                
                try session.send(.setLocales(source: project.sourceLocale, listing: listing, app: app))
                return LocaleCommand.result("Added \(locale).", in: session)
            }
        }
    }
    
    struct Remove: ToolCommand {
        static let configuration = CommandConfiguration(
            abstract: "Remove a language. Its text and captures stay in the project.",
            discussion: """
            Examples:
              stagehand locale remove de-DE -p Shots.stagehand
            """
        )
        
        @OptionGroup var output: OutputOptions
        @OptionGroup var edit: EditOptions
        
        @Argument(help: "The language.")
        var locale: String
        
        @Option(name: .customLong("for"), help: "Which list to take it off: listing (exported), app (captured) or both.")
        var purpose: Purpose = .both
        
        func execute() async throws -> CommandResult {
            try await ProjectSession.edit("Change Locales", edit) { session in
                let project = session.project
                try session.checkLocale(locale)
                let listing = purpose == .app ? project.listingLocales : project.listingLocales.filter { $0 != locale }
                let app = purpose == .listing ? project.appLocales : project.appLocales.filter { $0 != locale }
                
                guard !listing.isEmpty else {
                    throw CommandError(.invalid, "A project needs at least one language to export.")
                }
                
                try session.send(.setLocales(source: project.sourceLocale, listing: listing, app: app))
                return LocaleCommand.result("Removed \(locale).", in: session)
            }
        }
    }
    
    struct Source: ToolCommand {
        static let configuration = CommandConfiguration(
            abstract: "Set the language text falls back to when it isn't translated.",
            discussion: """
            Examples:
              stagehand locale source en-US -p Shots.stagehand
            """
        )
        
        @OptionGroup var output: OutputOptions
        @OptionGroup var edit: EditOptions
        
        @Argument(help: "The language.")
        var locale: String
        
        func execute() async throws -> CommandResult {
            try await ProjectSession.edit("Change Locales", edit) { session in
                try session.send(.setLocales(source: locale, listing: session.project.listingLocales, app: session.project.appLocales))
                return LocaleCommand.result("The source language is \(locale).", in: session)
            }
        }
    }
    
    struct Map: ToolCommand {
        static let configuration = CommandConfiguration(
            abstract: "Set the language and region the app launches in for one of the project's languages.",
            discussion: """
            App Store Connect's codes don't always match an app's.
            
            Examples:
              stagehand locale map es-MX --language es --region MX -p Shots.stagehand
              stagehand locale map es-MX --reset -p Shots.stagehand
            """
        )
        
        @OptionGroup var output: OutputOptions
        @OptionGroup var edit: EditOptions
        
        @Argument(help: "The project's language.")
        var locale: String
        
        @Option(help: "The app's language code.")
        var language: String?
        
        @Option(help: "The app's region code.")
        var region: String?
        
        @Flag(help: "Go back to working it out from the language's own code.")
        var reset = false
        
        func validate() throws {
            if (language == nil) != reset {
                throw ValidationError("Pass --language, or --reset.")
            }
        }
        
        func execute() async throws -> CommandResult {
            try await ProjectSession.edit("Change Locale Map", edit) { session in
                try session.checkLocale(locale)
                try session.send(.setLocaleMapping(locale, language.map { AppLocale(language: $0, region: region) }))
                return LocaleCommand.result("Changed how the app launches for \(locale).", in: session)
            }
        }
    }
}
#endif
