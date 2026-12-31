import Dependencies
import DependenciesTestSupport
import Foundation
@testable import StagehandCLI
@testable import StagehandCore
import StagehandModel
import Testing

/// Commands on a document the app has open, over a real socket.
@MainActor
@Suite(.dependencies)
struct LiveEditingTests {
    private let harness = CommandHarness()
    private let undoManager = UndoManager()
    private let coordinator: ProjectCoordinator
    private let server: LiveEditServer
    private let folder: URL
    
    /// What the app says is open. A class, so tests can close the document.
    private final class OpenDocuments {
        var urls: [URL] = []
    }
    
    private let open = OpenDocuments()
    
    init() async throws {
        // A short path: a socket's can't be longer than 103 bytes.
        folder = URL(filePath: "/tmp/stagehand-\(UUID().uuidString.prefix(8))", directoryHint: .isDirectory)
        undoManager.groupsByEvent = false
        await harness.makeProject()
        await harness.edit("slide", "add", "--title", "A", "--primary", "Saved")
        
        let url = harness.projectURL
        coordinator = ProjectCoordinator(document: ProjectDocument(contents: try harness.contents()))
        coordinator.undoManager = undoManager
        let open = open
        open.urls = [url]
        server = LiveEditServer(openDocuments: { open.urls }, fileURL: { _ in url })
        server.add(coordinator)
        
        let server = server
        try LiveEditServer.listen(at: LocalSocket.url(for: 1, in: folder)) { await server.reply(to: $0) }
        harness.live = LiveEditClient(folder: folder, timeout: 5) { [1] }
    }
    
    private func removeFolder() {
        try? FileManager.default.removeItem(at: folder)
    }
    
    private func edit(_ name: String) {
        undoManager.beginUndoGrouping()
        coordinator.handle(.renameProject(name))
        undoManager.endUndoGrouping()
    }
    
    // MARK: - Tests
    
    @Test func aCommandIsOneUndoStepInTheApp() async throws {
        defer { removeFolder() }
        let saved = try harness.bytes()
        let selection = coordinator.selection
        let before = coordinator.document.contents
        undoManager.groupsByEvent = true
        
        try harness.files.write(Data("slide text 1 --primary Live\nstyle color accent \"#010203\"".utf8), to: URL(filePath: "/work/edits.txt"))
        let data = await harness.edit("batch", "/work/edits.txt")
        #expect(data["openInApp"] == true)
        #expect(coordinator.project.slides.values.first?.primary.base["en-US"] == "Live")
        #expect(coordinator.project.style.colors["accent"]?.hex == "#010203")
        #expect(coordinator.selection == selection)
        #expect(try harness.bytes() == saved, "The app saves the file, not the command")
        
        undoManager.undo()
        #expect(coordinator.document.contents == before)
        #expect(!undoManager.canUndo)
    }
    
    /// Regression test: with the app in the background, no event ended the undo group a commit opened. The document
    /// didn't notice it had changed, so it was never saved, and every later command joined the same undo step.
    @Test func eachCommandClosesItsUndoStep() async throws {
        defer { removeFolder() }
        undoManager.groupsByEvent = true
        await harness.edit("project", "set", "--name", "One")
        #expect(undoManager.groupingLevel == 0)
        await harness.edit("project", "set", "--name", "Two")
        #expect(undoManager.groupingLevel == 0)
        undoManager.undo()
        #expect(coordinator.project.name == "One")
        #expect(undoManager.groupsByEvent)
    }
    
    @Test func commandsSeeUnsavedChanges() async throws {
        defer { removeFolder() }
        edit("Unsaved")
        #expect(await harness.edit("project", "show")["name"] == "Unsaved")
    }
    
    /// The user changes something between a command's read and its commit.
    @Test func aCommandNeverUndoesWhatTheUserDid() async throws {
        defer { removeFolder() }
        undoManager.groupsByEvent = true
        let client = try #require(harness.live as? LiveEditClient)
        let checkout = try #require(try await client.checkOut(harness.projectURL))
        coordinator.handle(.renameProject("Mine"))
        var contents = checkout.contents
        contents.project.bundleID = "com.example.theirs"
        
        await #expect(throws: LiveEditError.stale) {
            try await client.commit(contents, to: checkout, name: "Test")
        }
        #expect(coordinator.project.name == "Mine")
        #expect(coordinator.project.bundleID == nil)
        
        await harness.edit("project", "set", "--bundle-id", "com.example.theirs")
        #expect(coordinator.project.name == "Mine")
        #expect(coordinator.project.bundleID == "com.example.theirs")
    }
    
    @Test func nothingIsWrittenUnderAnAppThatDoesNotAnswer() async throws {
        removeFolder()
        let before = try harness.bytes()
        let output = await harness.run("project", "set", "--name", "X", "-p", harness.path)
        #expect(output.status == .conflict)
        #expect(try harness.bytes() == before)
        #expect(await harness.run("project", "show", "-p", harness.path).status == .success)
    }
    
    @Test func aClosedDocumentIsEditedOnDisk() async throws {
        defer { removeFolder() }
        open.urls = []
        let data = await harness.edit("project", "set", "--name", "On Disk")
        #expect(data["openInApp"] == false)
        #expect(try harness.project().name == "On Disk")
        #expect(coordinator.project.name != "On Disk")
    }
    
    @Test func aDragInProgressIsLeftAlone() async throws {
        defer { removeFolder() }
        coordinator.handle(.beginGesture("Move"))
        #expect(await harness.run("project", "set", "--name", "X", "-p", harness.path).status == .conflict)
        coordinator.handle(.endGesture)
    }
    
    @Test func onlyTheUserCanReachTheSocket() throws {
        defer { removeFolder() }
        let attributes = try FileManager.default.attributesOfItem(atPath: folder.plainPath)
        #expect(attributes[.posixPermissions] as? Int == 0o700)
        let socket = try FileManager.default.attributesOfItem(atPath: LocalSocket.url(for: 1, in: folder).plainPath)
        #expect(socket[.posixPermissions] as? Int == 0o600)
    }
}
