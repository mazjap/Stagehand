#if os(macOS)
import ArgumentParser
import Foundation

/// Runs the `stagehand` command, from the app's executable or the package's own.
public enum CommandLineTool {
    /// The first argument the installed script passes, which makes the app's executable run the command instead of
    /// opening the app.
    public static let marker = "--stagehand-cli"
    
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
            await StagehandCommand.main(arguments)
            Foundation.exit(0)
        }
        
        // Rendering and the coordinators need the main actor, so the main run loop has to keep turning.
        while true {
            RunLoop.main.run()
        }
    }
}

struct StagehandCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "stagehand",
        abstract: "Make App Store screenshots with Stagehand.",
        subcommands: [DoctorCommand.self]
    )
}
#else
/// The command is Mac-only. This keeps the module importable on iPadOS.
public enum CommandLineTool {}
#endif
