#if os(macOS)
import Foundation

/// What a command's exit status means. They're documented, so scripts can rely on them: never renumber one.
enum ExitStatus: Int32, CaseIterable, Sendable {
    case success = 0
    case failure = 1
    case notFound = 3
    case invalid = 4
    case conflict = 5
    case needsPerson = 6
    
    /// `EX_USAGE`, which ArgumentParser uses for bad arguments.
    case usage = 64
    
    /// The error's `code` in JSON output.
    var code: String {
        switch self {
        case .success: "ok"
        case .failure: "failed"
        case .notFound: "not_found"
        case .invalid: "invalid"
        case .conflict: "conflict"
        case .needsPerson: "needs_person"
        case .usage: "usage"
        }
    }
    
    var summary: String {
        switch self {
        case .success: "The command worked."
        case .failure: "Something went wrong. The message says what."
        case .notFound: "A file, slide, template or other name wasn't found, or matches more than one."
        case .invalid: "Validation found errors, or a value isn't allowed."
        case .conflict: "The document changed while the command ran, or is open in an app that didn't answer. Nothing was saved."
        case .needsPerson: "A person has to do this step in a terminal, like agreeing to a license. Ask them; don't work around it."
        case .usage: "The arguments aren't valid."
        }
    }
}

/// An error with the exit status and hint an agent needs to recover from it.
struct CommandError: Error, Equatable, LocalizedError {
    var status: ExitStatus
    var message: String
    var hint: String?
    
    init(_ status: ExitStatus = .failure, _ message: String, hint: String? = nil) {
        self.status = status
        self.message = message
        self.hint = hint
    }
    
    var errorDescription: String? {
        message
    }
}

/// What a command prints: lines for people, or `data` with `--json`.
struct CommandResult: Sendable {
    var text: String
    var data: JSONValue
    var warnings: [String] = []
    
    /// Anything but `success` still prints the data, like the issues that made validation fail.
    var status: ExitStatus = .success
    
    init(_ text: String, data: JSONValue = [:], warnings: [String] = [], status: ExitStatus = .success) {
        self.text = text
        self.data = data
        self.warnings = warnings
        self.status = status
    }
}

/// Where a command reads and writes, so tests can run commands in process.
struct CommandIO: Sendable {
    var write: @Sendable (String) -> Void
    var writeError: @Sendable (String) -> Void
    
    /// Asks a question in a terminal, or returns `nil` when no person is there to answer it.
    var ask: @Sendable (String) -> String?
    var isInteractive: Bool
    
    @TaskLocal static var current = CommandIO.standard
    
    static let standard: CommandIO = {
        // Both ends have to be a terminal: a person sees the question and types the answer.
        let isInteractive = isatty(STDIN_FILENO) == 1 && isatty(STDERR_FILENO) == 1
        
        return CommandIO(
            write: { FileHandle.standardOutput.write(Data($0.utf8)) },
            writeError: { FileHandle.standardError.write(Data($0.utf8)) },
            ask: { question in
                guard isInteractive else {
                    return nil
                }
                
                FileHandle.standardError.write(Data(question.utf8))
                return readLine()
            },
            isInteractive: isInteractive
        )
    }()
    
    /// A line of progress, on standard error so it never mixes with a command's output.
    static func progress(_ message: String) {
        current.writeError(message + "\n")
    }
}
#endif
