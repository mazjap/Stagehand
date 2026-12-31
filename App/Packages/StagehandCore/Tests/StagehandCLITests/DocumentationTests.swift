import DependenciesTestSupport
import Foundation
@testable import StagehandCLI
@testable import StagehandCore
import StagehandModel
import Testing

@MainActor
@Suite(.dependencies)
struct DocumentationTests {
    private static let folder = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../Sources/StagehandCLI/Documentation").standardizedFileURL
    
    /// `reference.md` is written from the commands. After changing one, run this with `STAGEHAND_RECORD_DOCS=1`.
    @Test func theReferenceIsUpToDate() throws {
        let url = Self.folder.appending(path: "reference.md")
        let markdown = try CommandReference.markdown()
        
        if ProcessInfo.processInfo.environment["STAGEHAND_RECORD_DOCS"] == "1" {
            try Data(markdown.utf8).write(to: url)
        }
        
        let isCurrent = (try? String(contentsOf: url, encoding: .utf8)) == markdown
        #expect(isCurrent, "reference.md is out of date. Run this test with STAGEHAND_RECORD_DOCS=1, and check the difference.")
    }
    
    @Test func everyCommandIsDocumented() throws {
        for command in try CommandReference.root().leaves {
            let name = command.path.joined(separator: " ")
            #expect(!command.abstract.isEmpty, "\(name) has no description")
            #expect(!command.examples.isEmpty, "\(name) has no example")
            
            for argument in command.arguments {
                #expect(!argument.help.isEmpty, "\(name) \(argument.usage) has no help")
            }
        }
    }
    
    /// Examples that don't parse are worse than none.
    @Test func everyExampleParses() throws {
        for command in try CommandReference.root().leaves {
            for example in command.examples {
                check(example, in: command.path.joined(separator: " "))
                #expect(example.hasPrefix(command.path.joined(separator: " ")), "\(example) is on the wrong command")
            }
        }
    }
    
    /// Every `stagehand` line in the guides' code blocks, and in the skill and README.
    @Test func everyCommandInTheGuidesParses() throws {
        let repository = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../../../..").standardizedFileURL
        let others = ["README.md", "skills/stagehand/SKILL.md", "skills/stagehand/references/cli.md"].map { repository.appending(path: $0) }
        var files = try FileManager.default.contentsOfDirectory(at: Self.folder, includingPropertiesForKeys: nil).filter { $0.pathExtension == "md" && $0.lastPathComponent != "reference.md" }
        files += others.filter { FileManager.default.fileExists(atPath: $0.path(percentEncoded: false)) }
        
        for file in files {
            for line in try String(contentsOf: file, encoding: .utf8).split(separator: "\n") where line.hasPrefix("stagehand ") {
                check(String(line), in: file.lastPathComponent)
            }
        }
    }
    
    private func check(_ line: String, in place: String) {
        do {
            let words = try ShellWords.split(line)
            #expect(try StagehandCommand.parseAsRoot(Array(words.dropFirst())) is any ToolCommand, "\(place): \(line)")
        } catch {
            Issue.record("\(place): \(line)\n\(StagehandCommand.message(for: error))")
        }
    }
    
    @Test func theGuidesAreBundled() async throws {
        let harness = CommandHarness()
        #expect(await harness.run("docs").text.contains("agent"))
        #expect(await harness.run("docs", "agent").text.hasPrefix("# "))
        #expect(await harness.run("docs", "nope").status == .notFound)
    }
    
    // MARK: - Coverage of the app
    
    /// The command that does what each of the editor's intents does, or why there's none. The switch has no default, so
    /// a new intent doesn't compile until it's decided here.
    private func coverage(_ intent: ProjectCoordinator.Intent) -> Coverage {
        switch intent {
        case .addSlide: .command("slide add")
        case .duplicateSlide: .command("slide duplicate")
        case .removeSlideFromSet: .command("slide remove")
        case .deleteDraft: .command("slide delete")
        case .addDraftToSet: .command("slide restore")
        case .moveSlides: .command("slide move")
        case .renameSlide: .command("slide rename")
        case .makeIndependentCopy: .command("slide split")
        case .setText, .overrideText, .revertText: .command("slide text")
        case .editSlide: .command("slide capture-key")
        case .setSlideTemplate: .command("slide template")
        case .setSlideOn: .command("slide on")
        case .setExtraText, .setExtraCapture, .setExtraImage: .command("slide content")
        case .detach: .command("slide detach")
        case .reattach: .command("slide reattach")
        case .addTemplate: .command("template add")
        case .renameTemplate: .command("template rename")
        case .deleteTemplate: .command("template delete")
        case .moveTemplates: .command("template move")
        case .addTemplateLayout: .command("template layout add")
        case .removeTemplateLayout: .command("template layout remove")
        case .editTemplate: .command("template place")
        case .setPlaceholder: .command("template placeholder")
        case .addElement: .command("template element add")
        case .removeElement: .command("template element remove")
        case .setElementShown: .command("template element show")
        case .setBezel: .command("template bezel")
        case .editStyle: .command("style text")
        case .renameProject, .setBundleID: .command("project set")
        case .addDevice: .command("device add")
        case .removeDevice: .command("device remove")
        case .setTargets: .command("target add")
        case .addProductPage: .command("page add")
        case .renameSet: .command("page rename")
        case .deleteSet: .command("page remove")
        case .setCustomProductPage: .command("page set-id")
        case .setLocales: .command("locale add")
        case .setLocaleMapping: .command("locale map")
        case .importStrings: .command("strings import")
        case .importCaptures, .importCapturesToCanvas, .importScreenshotsFolder: .command("capture import")
        case .removeCapture: .command("capture remove")
        case .undoQuirk: .command("capture undo-quirk")
        case .addFonts: .command("style font add")
        case .removeFont: .command("style font remove")
        case .useFont: .command("style text")
        case .saveStyleToLibrary: .command("style save")
        case .checkForBaseUpdate: .command("style check")
        case .prepareMerge, .applyMerge: .command("style merge")
        case .setAppLink: .none("`capture link` comes with capture runs (TASKS 13.5).")
        case .present, .selectSet, .selectCell, .selectTarget, .selectLocale, .selectTemplate, .showContactSheet, .showCanvas:
            .none("Only changes what the window shows.")
        case .requestDetach, .cancelDetach, .cancelMerge, .dismissImportIssues, .dismissAlert: .none("Answers a question the window asked.")
        case .beginGesture, .endGesture: .none("Groups a drag into one undo step.")
        case .reloadBezels, .documentReloaded: .none("Every command starts from what's saved.")
        }
    }
    
    private enum Coverage {
        case command(String)
        case none(String)
    }
    
    @Test func everyIntentHasACommandThatExists() throws {
        let names = Set(try CommandReference.root().leaves.map { $0.path.dropFirst().joined(separator: " ") })
        let id = UUID()
        let file = DroppedFile(name: "", data: Data())
        let address = CaptureAddress(key: "", deviceClass: .phone, locale: "")
        let intents: [ProjectCoordinator.Intent] = [
            .addSlide(), .duplicateSlide, .removeSlideFromSet(id), .deleteDraft(id), .addDraftToSet(id), .moveSlides([], to: 0),
            .renameSlide(id, ""), .makeIndependentCopy(id), .setText(.primary, ""), .editSlide("") { _, _ in }, .setSlideTemplate("x"),
            .setSlideOn(id, .phone, true), .setExtraText("", ""), .detach(.device), .reattach(nil), .addTemplate(duplicating: nil),
            .renameTemplate("x", ""), .deleteTemplate("x"), .moveTemplates([], to: 0), .addTemplateLayout(.phone, from: nil),
            .removeTemplateLayout(.phone), .editTemplate("") { _, _ in }, .setPlaceholder("x", .primary, ""), .addElement(.text),
            .removeElement(""), .setElementShown(.device, true), .setBezel(.device, .none), .editStyle("") { _, _ in }, .renameProject(""),
            .addDevice(.phone, includeExistingSlides: true), .removeDevice(.phone), .setTargets([]), .addProductPage(name: ""),
            .renameSet(id, ""), .deleteSet(id), .setCustomProductPage(id, ""), .setLocales(source: "", listing: [], app: []),
            .setLocaleMapping("", nil), .importStrings(file), .importCaptures([], .folder), .removeCapture(address),
            .undoQuirk(address, quirkID: ""), .addFonts([]), .removeFont(""), .useFont(.primary, .systemBold),
            .saveStyleToLibrary(asNewVersion: true), .checkForBaseUpdate, .prepareMerge, .setAppLink(nil),
        ]
        
        for intent in intents {
            if case let .command(name) = coverage(intent) {
                #expect(names.contains(name), "There's no `stagehand \(name)`")
            }
        }
    }
}
