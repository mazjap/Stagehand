import StagehandCLI
import SwiftUI

/// Starts the app, or the `stagehand` command when the installed script launches this executable.
///
/// The command runs in the app's own binary so it has the app's iCloud container, Keychain access and resources.
///
/// > Warning: Keep `main()` synchronous. SwiftUI's `App.main()` can't run inside an async `main`, whose task would
/// > hold the main queue for as long as the app is open.
@main
enum Main {
    static func main() {
        #if os(macOS)
        if let arguments = CommandLineTool.arguments(from: CommandLine.arguments) {
            CommandLineTool.runAndExit(arguments)
        }
        #endif
        
        StagehandApp.main()
    }
}
