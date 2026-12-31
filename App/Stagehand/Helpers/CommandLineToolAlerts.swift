#if os(macOS)
import AppKit
import StagehandCLI

/// Install Command Line Tool…: says what it will add, adds it, and says how to use it.
@MainActor
enum CommandLineToolAlerts {
    static func install() {
        let installer = CommandLineInstaller()
        let question = NSAlert()
        question.messageText = "Install the stagehand Command?"
        question.informativeText = "It works on your projects from a terminal, for scripts and coding agents. Stagehand adds a small script at \(installer.displayPath) that runs this copy of the app."
        question.addButton(withTitle: "Install")
        question.addButton(withTitle: "Cancel")
        
        guard question.runModal() == .alertFirstButtonReturn else {
            return
        }
        
        let answer = NSAlert()
        
        do {
            try installer.install()
            answer.messageText = "The stagehand Command Is Installed"
            answer.informativeText = "Try “stagehand docs” in a new terminal window. If it isn't found, add ~/.local/bin to your PATH:\n\nzsh: export PATH=\"$HOME/.local/bin:$PATH\" in ~/.zshrc\nfish: fish_add_path ~/.local/bin"
        } catch {
            answer.alertStyle = .warning
            answer.messageText = "Couldn't Install the stagehand Command"
            answer.informativeText = error.localizedDescription
        }
        
        answer.runModal()
    }
}
#endif
