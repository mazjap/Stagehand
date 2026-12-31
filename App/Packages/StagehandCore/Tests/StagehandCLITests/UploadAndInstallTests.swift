import Dependencies
import DependenciesTestSupport
import Foundation
@testable import StagehandCLI
@testable import StagehandCore
import Testing

/// App Store Connect for reading only: any write fails the test.
private struct ReadOnlyAppStoreConnect: AppStoreConnectProvider {
    struct Written: Error {}
    
    private func write(_ name: String) -> Written {
        Issue.record("The plan called \(name)")
        return Written()
    }
    
    func appID(bundleID: String) async throws -> String { "app" }
    func editableVersionID(appID: String, platform: String) async throws -> String { "version" }
    func localizations(versionID: String) async throws -> [String: String] { ["en-US": "loc"] }
    func customProductPageLocalizations(pageID: String) async throws -> [String: String] { [:] }
    func screenshotSets(localization: ASCLocalization) async throws -> [String: String] { [:] }
    func screenshots(setID: String) async throws -> [ASCScreenshot] { [] }
    func createScreenshotSet(localization: ASCLocalization, displayType: String) async throws -> String { throw write("createScreenshotSet") }
    func reserveScreenshot(setID: String, fileName: String, fileSize: Int) async throws -> (id: String, operations: [ASCUploadOperation]) { throw write("reserveScreenshot") }
    func uploadParts(_ data: Data, operations: [ASCUploadOperation]) async throws { throw write("uploadParts") }
    func commitScreenshot(id: String, checksum: String) async throws { throw write("commitScreenshot") }
    func deleteScreenshot(id: String) async throws { throw write("deleteScreenshot") }
    func reorderScreenshots(setID: String, ids: [String]) async throws { throw write("reorderScreenshots") }
}

@MainActor
@Suite(.dependencies)
struct UploadPlanTests {
    private let harness = CommandHarness()
    
    @Test func thePlanOnlyReads() async throws {
        let credentials = AppStoreConnectCredentials(issuerID: "i", keyID: "k", privateKey: "")
        try harness.keychain.write(JSONEncoder().encode(credentials), account: AppStoreConnectCredentials.keychainAccount)
        harness.appStoreConnect = ReadOnlyAppStoreConnect()
        await harness.makeProject("iphone")
        await harness.edit("slide", "add", "--title", "Land")
        #expect(await harness.run("upload", "plan", "-p", harness.path).status == .invalid)
        
        await harness.edit("project", "set", "--bundle-id", "com.example.app")
        let output = await harness.run("upload", "plan", "-p", harness.path, "--json")
        #expect(output.status == .success, "\(output.text)")
        #expect(output.json["data"]?["sets"]?[0]?["upload"]?[0]?.stringValue == "01-land.png")
    }
    
    @Test func aMissingKeyNeedsAPerson() async {
        await harness.makeProject("iphone")
        await harness.edit("project", "set", "--bundle-id", "com.example.app")
        #expect(await harness.run("upload", "plan", "-p", harness.path).status == .needsPerson)
    }
}

@MainActor
@Suite(.dependencies)
struct CommandLineInstallerTests {
    private let folder = FileManager.default.temporaryDirectory.appending(path: "CommandLineInstallerTests-\(UUID().uuidString)", directoryHint: .isDirectory)
    
    private func install(executable: URL) throws {
        try withDependencies {
            $0.fileManager = LiveFileManager()
        } operation: {
            try CommandLineInstaller(home: folder, executable: executable).install()
        }
    }
    
    private func run(_ arguments: [String]) throws -> (status: Int32, output: String) {
        let process = Process()
        let pipe = Pipe()
        process.executableURL = folder.appending(path: ".local/bin/stagehand")
        process.arguments = arguments
        process.standardOutput = pipe
        process.standardError = pipe
        try process.run()
        let output = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return (process.terminationStatus, String(decoding: output, as: UTF8.self))
    }
    
    /// Runs the real script, with an app whose path a shell could trip on.
    @Test func theScriptRunsTheAppWithItsArguments() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let app = folder.appending(path: "Jo's $HOME App")
        try LiveFileManager().write(Data("#!/bin/sh\nfor a in \"$@\"; do echo \"<$a>\"; done\n".utf8), to: app)
        try LiveFileManager().makeExecutable(app)
        
        try install(executable: app)
        let result = try run(["slide", "add", "two words", ""])
        #expect(result.output == "<--stagehand-cli>\n<slide>\n<add>\n<two words>\n<>\n")
        
        // Installing again replaces its own script.
        try install(executable: folder.appending(path: "Gone"))
        let gone = try run([])
        #expect(gone.status == 1)
        #expect(gone.output.contains("isn't at"))
    }
    
    @Test func someoneElsesFileIsLeftAlone() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appending(path: ".local/bin/stagehand")
        try LiveFileManager().write(Data("mine".utf8), to: url)
        
        #expect(throws: CommandLineInstallError.self) { try install(executable: folder.appending(path: "App")) }
        #expect(try Data(contentsOf: url) == Data("mine".utf8))
    }
    
    @Test func aTranslocatedAppIsRefused() {
        #expect(throws: CommandLineInstallError.temporaryLocation) {
            try install(executable: URL(filePath: "/private/var/folders/x/AppTranslocation/1/d/Stagehand.app/Contents/MacOS/Stagehand"))
        }
    }
}
