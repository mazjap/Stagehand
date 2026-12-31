#if os(macOS)
import Dependencies
import Foundation
import StagehandCore

public enum CommandLineInstallError: Error, Equatable, LocalizedError {
    case occupied(String)
    case temporaryLocation
    case failed(String)
    
    public var errorDescription: String? {
        switch self {
        case let .occupied(path): "There's already something at \(path) that Stagehand didn't make, so it was left alone. Move it, then try again."
        case .temporaryLocation: "macOS is running this copy of Stagehand from a temporary place. Move Stagehand to the Applications folder, open it from there, and try again."
        case let .failed(reason): reason
        }
    }
}

/// Installs the `stagehand` command: a script that runs the app's own executable.
///
/// It's a script rather than a symbolic link so the process still knows it's the app, with its resources, iCloud library
/// and Keychain access.
@MainActor
public struct CommandLineInstaller {
    /// A line that marks the script as Stagehand's, which is the only file it ever replaces.
    static let marker = "# Installed by Stagehand (Install Command Line Tool…)."
    
    @Dependency(\.fileManager) private var fileManager
    private let destination: URL
    private let executable: URL?
    
    public init(home: URL = .homeDirectory, executable: URL? = Bundle.main.executableURL) {
        self.destination = home.appending(path: ".local/bin/stagehand", directoryHint: .notDirectory)
        self.executable = executable
    }
    
    public var displayPath: String {
        (destination.plainPath as NSString).abbreviatingWithTildeInPath
    }
    
    // MARK: - Functions
    
    public func install() throws(CommandLineInstallError) {
        guard let executable else {
            throw .failed("Stagehand couldn't find its own executable.")
        }
        
        // Gatekeeper runs a downloaded app from a random read-only path until it's moved.
        guard !executable.plainPath.contains("/AppTranslocation/") else {
            throw .temporaryLocation
        }
        
        if fileManager.fileExists(at: destination) {
            let existing = (try? fileManager.read(destination)).map { String(decoding: $0, as: UTF8.self) } ?? ""
            
            guard existing.contains(Self.marker) else {
                throw .occupied(displayPath)
            }
        }
        
        do {
            try fileManager.write(Data(Self.script(executable: executable.plainPath).utf8), to: destination)
            try fileManager.makeExecutable(destination)
        } catch {
            throw .failed(error.localizedDescription)
        }
    }
    
    static func script(executable: String) -> String {
        // In single quotes, only a single quote is special to the shell.
        let quoted = "'" + executable.replacingOccurrences(of: "'", with: #"'\''"#) + "'"
        
        return """
        #!/bin/sh
        \(marker)
        app=\(quoted)
        
        if [ ! -x "$app" ]; then
            echo "error: Stagehand isn't at $app anymore. Open it and choose Stagehand > Install Command Line Tool… again." >&2
            exit 1
        fi
        
        exec "$app" \(CommandLineTool.marker) "$@"
        
        """
    }
}
#endif
