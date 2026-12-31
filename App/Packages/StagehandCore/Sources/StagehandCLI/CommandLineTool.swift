#if os(macOS)
import ArgumentParser
import Dependencies
import Foundation
import StagehandCore

/// Runs the `stagehand` command, from the app's executable or the package's own.
public enum CommandLineTool {
    /// The first argument the installed script passes, which makes the app's executable run the command instead of
    /// opening the app.
    public static let marker = "--stagehand-cli"
    
    /// The version of the JSON output's shape. Adding keys doesn't change it; renaming or removing one does.
    static let schemaVersion = 1
    
    /// The command's arguments, or `nil` when the process was launched as the app.
    public static func arguments(from processArguments: [String]) -> [String]? {
        guard processArguments.dropFirst().first == marker else {
            return nil
        }
        
        return Array(processArguments.dropFirst(2))
    }
    
    /// Runs the command and exits with its status.
    public static func runAndExit(_ arguments: [String]) -> Never {
        Task { @MainActor in
            let status = await run(arguments)
            Foundation.exit(status.rawValue)
        }
        
        // Rendering and the coordinators need the main actor, so the main run loop has to keep turning.
        while true {
            RunLoop.main.run()
        }
    }
    
    /// Parses and runs a command, printing its result.
    @MainActor
    static func run(_ arguments: [String]) async -> ExitStatus {
        let io = CommandIO.current
        var wantsJSON = arguments.contains("--json")
        
        do {
            let command = try StagehandCommand.parseAsRoot(arguments)
            
            guard let command = command as? any ToolCommand else {
                // A group without a subcommand: show its help.
                throw CleanExit.helpRequest(type(of: command))
            }
            
            wantsJSON = command.output.json
            let result = try await perform(command)
            printResult(result, json: wantsJSON, io: io)
            return result.status
        } catch let error as CommandError {
            printError(error, json: wantsJSON, io: io)
            return error.status
        } catch where error is CleanExit || StagehandCommand.exitCode(for: error) == .success {
            io.write(StagehandCommand.fullMessage(for: error, columns: nil) + "\n")
            return .success
        } catch where StagehandCommand.exitCode(for: error) == .validationFailure {
            printError(CommandError(.usage, StagehandCommand.message(for: error), hint: "Add --help to the command to see what it takes."), json: wantsJSON, io: io)
            return .usage
        } catch {
            printError(CommandError(.failure, (error as? any LocalizedError)?.errorDescription ?? String(describing: error)), json: wantsJSON, io: io)
            return .failure
        }
    }
    
    /// Runs a parsed command with the library it asked for.
    @MainActor
    static func perform(_ command: any ToolCommand) async throws -> CommandResult {
        guard let library = command.output.library else {
            return try await command.execute()
        }
        
        return try await withDependencies {
            $0.ubiquity = FixedUbiquity(url: Paths.url(library))
        } operation: {
            try await command.execute()
        }
    }
    
    // MARK: - Printing
    
    private static func printResult(_ result: CommandResult, json: Bool, io: CommandIO) {
        if json {
            io.write(envelope(ok: result.status == .success, data: result.data, warnings: result.warnings, error: nil))
        } else {
            if !result.text.isEmpty {
                io.write(result.text + "\n")
            }
            
            for warning in result.warnings {
                io.writeError("warning: \(warning)\n")
            }
        }
    }
    
    private static func printError(_ error: CommandError, json: Bool, io: CommandIO) {
        if json {
            let details: JSONValue = ["code": .string(error.status.code), "message": .string(error.message), "hint": JSONValue(error.hint)]
            io.write(envelope(ok: false, data: nil, warnings: [], error: details))
        } else {
            io.writeError("error: \(error.message)\n" + (error.hint.map { "hint: \($0)\n" } ?? ""))
        }
    }
    
    private static func envelope(ok: Bool, data: JSONValue, warnings: [String], error: JSONValue?) -> String {
        let value: JSONValue = [
            "schemaVersion": .int(schemaVersion),
            "ok": .bool(ok),
            "data": data,
            "warnings": .array(warnings.map(JSONValue.string)),
            "error": error ?? .null,
        ]
        return value.formatted() + "\n"
    }
}

/// A command that does something (rather than a group of them).
protocol ToolCommand: ParsableCommand {
    var output: OutputOptions { get }
    
    @MainActor func execute() async throws -> CommandResult
}

/// What every command takes.
struct OutputOptions: ParsableArguments {
    @Flag(help: "Print JSON: {schemaVersion, ok, data, warnings, error}.")
    var json = false
    
    @Option(help: ArgumentHelp("Use the library in this folder instead of Stagehand's.", valueName: "folder"))
    var library: String?
}

struct StagehandCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "stagehand",
        abstract: "Make App Store screenshots with Stagehand.",
        discussion: """
        Design templates, make slides from them, fill the slides with captures, and export every size App Store Connect asks for.
        
        New here? Run `stagehand docs agent` (one page, for agents) or `stagehand docs getting-started`.
        """,
        subcommands: [
            ProjectCommand.self,
            DeviceCommand.self,
            TargetCommand.self,
            LocaleCommand.self,
            SlideCommand.self,
            PageCommand.self,
            TemplateCommand.self,
            StyleCommand.self,
            CaptureCommand.self,
            StringsCommand.self,
            LibraryCommand.self,
            BezelCommand.self,
            BatchCommand.self,
            RenderCommand.self,
            ExportCommand.self,
            UploadCommand.self,
            DocsCommand.self,
            DoctorCommand.self,
        ]
    )
}
#else
/// The command is Mac-only. This keeps the module importable on iPadOS.
public enum CommandLineTool {}
#endif
