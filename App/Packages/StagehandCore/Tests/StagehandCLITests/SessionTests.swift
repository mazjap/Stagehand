import Dependencies
import DependenciesTestSupport
import Foundation
@testable import StagehandCLI
@testable import StagehandCore
import StagehandModel
import Testing

@MainActor
@Suite(.dependencies)
struct SessionTests {
    private let harness = CommandHarness()
    
    @Test func aDryRunSavesNothing() async throws {
        await harness.makeProject()
        let before = try harness.bytes()
        let data = await harness.edit("project", "set", "--name", "Other", "--dry-run")
        #expect(data["changes"] == ["name"])
        #expect(data["saved"] == false)
        #expect(try harness.bytes() == before)
    }
    
    @Test func aBatchSavesEverythingOrNothing() async throws {
        await harness.makeProject()
        let file = URL(filePath: "/work/edits.txt")
        try harness.files.write(Data("""
        # a comment
        slide add --title "Read the \\"Land\\""
        ["slide", "text", "1", "--primary", "It's here"]
        """.utf8), to: file)
        await harness.edit("batch", file.plainPath)
        let slide = try #require(try harness.project().slides.values.first)
        #expect(slide.title == "Read the \"Land\"")
        #expect(slide.primary.base["en-US"] == "It's here")
        
        let before = try harness.bytes()
        try harness.files.write(Data("project set --name X\nslide text 9 --primary no".utf8), to: file)
        let failed = await harness.run("batch", file.plainPath, "-p", harness.path)
        #expect(failed.status == .notFound)
        #expect(failed.errors.contains("Line 2"))
        #expect(try harness.bytes() == before)
    }
    
    @Test(arguments: ["slide list -p /other.stagehand", "slide text 1 --dry-run --primary x", "bogus", "slide add --title \"open", "batch x"])
    func aBatchRefusesLinesItCannotRun(line: String) async throws {
        await harness.makeProject()
        try harness.files.write(Data(line.utf8), to: URL(filePath: "/work/edits.txt"))
        #expect(await harness.run("batch", "/work/edits.txt", "-p", harness.path).status == .usage)
    }
    
    @Test func aNewerDocumentIsNeverTouched() async throws {
        await harness.makeProject()
        let file = harness.projectURL.appending(path: "project.json")
        let json = String(decoding: try harness.files.read(file), as: UTF8.self)
        let newer = json.replacing(#/"formatVersion" : \d+/#, with: "\"formatVersion\" : 999")
        #expect(newer != json)
        try harness.files.write(Data(newer.utf8), to: file)
        let before = try harness.bytes()
        #expect(await harness.run("project", "set", "--name", "X", "-p", harness.path).status != .success)
        #expect(try harness.bytes() == before)
    }
    
    /// A document that changes between a command's read and its save.
    @Test func anEditIsMadeAgainWhenTheDocumentChanged() async throws {
        await harness.makeProject()
        var runs = 0
        let options = try StagehandCommand.parseAsRoot(["project", "set", "--name", "Mine", "-p", harness.path]) as? ProjectCommand.Set
        let edit = try #require(options).edit
        
        try await withDependencies {
            $0.fileManager = harness.files
        } operation: {
            _ = try await ProjectSession.edit("Test", edit) { session in
                runs += 1
                
                if runs == 1 {
                    await harness.edit("project", "set", "--bundle-id", "com.example.theirs")
                }
                
                try session.send(.renameProject("Mine"))
                return CommandResult("")
            }
        }
        
        #expect(runs == 2)
        #expect(try harness.project().name == "Mine")
        #expect(try harness.project().bundleID == "com.example.theirs")
    }
    
    @Test func anEditGivesUpWhenTheDocumentKeepsChanging() async throws {
        await harness.makeProject()
        var runs = 0
        let options = try StagehandCommand.parseAsRoot(["project", "set", "--name", "Mine", "-p", harness.path]) as? ProjectCommand.Set
        let edit = try #require(options).edit
        
        await withDependencies {
            $0.fileManager = harness.files
        } operation: {
            await #expect(throws: CommandError.self) {
                _ = try await ProjectSession.edit("Test", edit) { session in
                    runs += 1
                    await harness.edit("project", "set", "--bundle-id", "theirs.\(runs)")
                    try session.send(.renameProject("Mine"))
                    return CommandResult("")
                }
            }
        }
        
        #expect(runs == 3)
        #expect(try harness.project().bundleID == "theirs.3")
    }
    
    @Test func errorsInJSON() async throws {
        let output = await harness.run("project", "show", "-p", "/nope.stagehand", "--json")
        #expect(output.status == .notFound)
        #expect(output.json["ok"] == false)
        #expect(output.json["error"]?["code"] == "not_found")
        #expect(output.json["schemaVersion"] == 1)
        #expect(output.errors.isEmpty)
    }
    
    /// The documented numbers, which scripts rely on.
    @Test func exitStatusesNeverChange() {
        #expect(Dictionary(uniqueKeysWithValues: ExitStatus.allCases.map { ($0.code, $0.rawValue) }) == ["ok": 0, "failed": 1, "not_found": 3, "invalid": 4, "conflict": 5, "needs_person": 6, "usage": 64])
    }
    
    // MARK: - Rendering
    
    @Test func exportMatchesTheApp() async throws {
        var contents = ProjectContents(project: .fixture())
        contents.project.targets = ["iphone-dynamic-island-large"]
        contents.project.listingLocales = [contents.project.sourceLocale]
        try harness.save(contents)
        let output = await harness.run("export", "-p", harness.path, "-o", "/out", "--allow-errors", "--json")
        #expect(output.status == .success, "\(output.text)")
        
        let files = InMemoryFileManager()
        let coordinator = withDependencies {
            $0.fileManager = files
        } operation: {
            ProjectCoordinator(document: ProjectDocument(contents: contents))
        }
        await coordinator.start()
        coordinator.export(to: URL(filePath: "/out"))
        let app = try files.packageFiles(in: URL(filePath: "/out"))
        #expect(!app.isEmpty)
        
        let exported = try harness.files.packageFiles(in: URL(filePath: "/out"))
        #expect(exported.keys.sorted() == app.keys.sorted())
        
        // Not the same bytes: a glow's blur is drawn on the GPU, whose rounding varies by up to 2 levels in 255 between
        // runs, even between two exports from the app.
        for (path, data) in app {
            let difference = try #require(CommandHarness.largestDifference(data, exported[path] ?? Data()))
            #expect(difference <= 3, "\(path) differs")
        }
    }
    
    @Test func exportRefusesUnfinishedSlidesAndFilters() async throws {
        await harness.makeProject()
        await harness.edit("slide", "add", "--title", "A")
        await harness.edit("slide", "add", "--title", "B")
        #expect(await harness.run("export", "-p", harness.path, "-o", "/out").status == .invalid)
        #expect(!harness.files.fileExists(at: URL(filePath: "/out")))
        let data = await harness.edit("export", "-o", "/out", "--allow-errors", "--slide", "2", "--device", "iphone")
        #expect(data["files"] == ["en-US/iphone-dynamic-island-large/02-b.png"])
    }
    
    @Test func resolvedLayoutReportsLinesAndOverlaps() async throws {
        await harness.makeProject("iphone")
        await harness.edit("slide", "add", "--title", "A", "--primary", "Hi")
        var scene = await harness.edit("slide", "show", "1", "--resolved")["resolved"]?["iphone"]
        #expect(scene?["canvas"] == ["width": 1320, "height": 2868])
        #expect(scene?["overlaps"] == [])
        await harness.edit("slide", "text", "1", "--primary", String(repeating: "A long headline ", count: 12))
        scene = await harness.edit("slide", "show", "1", "--resolved")["resolved"]?["iphone"]
        #expect(scene?["overlaps"] != [])
        
        await harness.edit("render", "slide", "1", "-o", "/a.png", "--width", "132")
        #expect(try harness.files.read(URL(filePath: "/a.png")).isEmpty == false)
    }
    
    @Test func wordsSplitLikeAShell() throws {
        #expect(try ShellWords.split(#"a "b c" 'd "e"' f\ g "h\"i\n" """#) == ["a", "b c", "d \"e\"", "f g", "h\"i\\n", ""])
    }
}
