#if os(macOS)
import Dependencies
import DependenciesTestSupport
import Foundation
@testable import StagehandCore
import Testing
import UniformTypeIdentifiers

/// Choosing the app's Xcode project in the Link App sheet.
@MainActor
@Suite(.dependencies) struct AppLinkCoordinatorTests {
    /// Regression test: Choose… asked for `UTType(filenameExtension: "xcodeproj")`, which assumes a data file and so
    /// made up a dynamic type that a real project (a package folder) never conforms to. Every project was greyed out.
    @Test(arguments: ["TrekPoint.xcodeproj", "TrekPoint.xcworkspace"])
    func theOpenPanelAcceptsARealXcodeProject(name: String) throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "AppLinkCoordinatorTests-\(UUID().uuidString)")
        let project = folder.appending(path: name)
        try FileManager.default.createDirectory(at: project, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        
        let type = try #require(try project.resourceValues(forKeys: [.contentTypeKey]).contentType)
        
        #expect(AppLinkCoordinator.projectTypes.contains { type.conforms(to: $0) && $0 != .folder })
    }
    
    @Test func choosingAFolderFindsTheProjectInIt() {
        let folder = URL(filePath: "/Developer/TrekPoint-iOS")
        let files = InMemoryFileManager(files: [
            folder.appending(path: "README.md"): Data(),
            folder.appending(path: "TrekPoint.xcodeproj/project.pbxproj"): Data(),
        ])
        
        #expect(AppLinkCoordinator.xcodeProject(for: folder, fileManager: files) == folder.appending(path: "TrekPoint.xcodeproj"))
        #expect(AppLinkCoordinator.xcodeProject(for: folder.appending(path: "TrekPoint.xcodeproj"), fileManager: files) == folder.appending(path: "TrekPoint.xcodeproj"))
    }
    
    @Test func aWorkspaceWinsOverAProject() {
        let folder = URL(filePath: "/Developer/App")
        let files = InMemoryFileManager(files: [
            folder.appending(path: "App.xcodeproj/project.pbxproj"): Data(),
            folder.appending(path: "App.xcworkspace/contents.xcworkspacedata"): Data(),
        ])
        
        #expect(AppLinkCoordinator.xcodeProject(for: folder, fileManager: files) == folder.appending(path: "App.xcworkspace"))
    }
    
    @Test func aFolderWithoutAProjectFindsNothing() {
        let folder = URL(filePath: "/Developer/Notes")
        let files = InMemoryFileManager(files: [folder.appending(path: "README.md"): Data()])
        
        #expect(AppLinkCoordinator.xcodeProject(for: folder, fileManager: files) == nil)
    }
    
    // MARK: - Schemes
    
    /// A coordinator that has chosen a project with these schemes.
    private func coordinator(schemes: [String: [String]], linkedTo link: AppLink? = nil) async throws -> AppLinkCoordinator {
        let url = URL(filePath: "/Apps/App.xcodeproj")
        let names = schemes.keys.sorted()
        let targets = Set(schemes.values.joined()).union(["App"]).sorted()
        let list = try String(decoding: JSONEncoder().encode(["project": ["schemes": names, "targets": targets]]), as: UTF8.self)
            .replacingOccurrences(of: #"{"project":{"#, with: #"{"project":{"name":"App","#)
        
        return try await withDependencies {
            $0.fileManager = InMemoryFileManager(files: SchemeFixtures.project(url.path, schemes: schemes))
            $0.processRunner = FakeProcessRunner { $0.arguments.contains("-list") ? ProcessOutput(stdout: list) : ProcessOutput(stdout: "{}") }
        } operation: {
            var project = Project.fixture()
            project.appLink = link
            let coordinator = AppLinkCoordinator(project: ProjectCoordinator(document: ProjectDocument(contents: ProjectContents(project: project))))
            
            if link == nil {
                coordinator.handle(.chooseProject(url))
            }
            
            try await coordinator.loadSchemes(in: url)
            return coordinator
        }
    }
    
    @Test func aSchemeWithOneTestTargetNeedsNoChoice() async throws {
        let link = try await coordinator(schemes: ["App": ["AppTests", "AppUITests"], "AppScreenshots": ["AppScreenshots"]])
        
        #expect(link.draft?.scheme == "AppScreenshots")
        #expect(link.draft?.testTarget == "AppScreenshots")
        #expect(link.isTestTargetSettled(scheme: "AppScreenshots", target: "AppScreenshots"))
        #expect(link.linkProblem == nil)
        #expect(link.canSave)
    }
    
    @Test func aSchemeWithSeveralTestTargetsAsks() async throws {
        let link = try await coordinator(schemes: ["App": ["AppTests", "AppUITests"], "AppScreenshots": ["AppScreenshots"]])
        link.handle(.setScheme("App"))
        
        #expect(link.draft?.testTarget == "")
        #expect(link.testTargets(forScheme: "App") == ["AppTests", "AppUITests"])
        #expect(!link.isTestTargetSettled(scheme: "App", target: ""))
        #expect(!link.canSave)
        
        link.handle(.setTestTarget("AppUITests"))
        #expect(link.canSave)
    }
    
    /// Regression test: choosing a scheme for the Watch or the Mac read the link while changing it, which Swift stops the
    /// app for.
    @Test func aPlatformCanHaveASchemeOfItsOwn() async throws {
        let link = try await coordinator(schemes: ["AppScreenshots": ["AppScreenshots"], "WatchScreenshots": ["WatchShots"]])
        link.handle(.setPlatformScheme(.watchOSSimulator, "WatchScreenshots"))
        
        #expect(link.draft?.platformSchemes == ["watchOS Simulator": "WatchScreenshots"])
        #expect(link.draft?.testTarget(for: .watchOSSimulator) == "WatchShots")
        #expect(link.draft?.testTarget(for: .iOSSimulator) == "AppScreenshots")
        
        link.handle(.setPlatformScheme(.watchOSSimulator, ""))
        #expect(link.draft?.scheme(for: .watchOSSimulator) == "AppScreenshots")
        #expect(link.draft?.platformTestTargets == nil)
    }
    
    @Test func aSavedLinkWithTheWrongSchemeWarns() async throws {
        let saved = AppLink(project: Data(), projectPath: "/Apps/App.xcodeproj", scheme: "App", testTarget: "AppScreenshots")
        let link = try await coordinator(schemes: ["App": ["AppTests"], "AppScreenshots": ["AppScreenshots"]], linkedTo: saved)
        
        #expect(link.linkProblem?.contains("The App scheme doesn't test AppScreenshots") == true)
        #expect(link.draft == saved)
    }
}

/// Xcode projects made of only their scheme files.
enum SchemeFixtures {
    static func project(_ path: String, schemes: [String: [String]]) -> [URL: Data] {
        Dictionary(uniqueKeysWithValues: schemes.map { name, targets in
            (URL(filePath: path).appending(path: "xcshareddata/xcschemes/\(name).xcscheme"), scheme(testables: targets.map { ($0, false) }))
        })
    }
    
    static func scheme(testables: [(name: String, isSkipped: Bool)] = [], attributes: String = "", plans: String = "") -> Data {
        let references = testables.map { name, isSkipped in
            """
            <TestableReference skipped = "\(isSkipped ? "YES" : "NO")">
               <BuildableReference BuildableIdentifier = "primary" BuildableName = "\(name).xctest" BlueprintName = "\(name)" ReferencedContainer = "container:App.xcodeproj"/>
            </TestableReference>
            """
        }.joined(separator: "\n")
        return Data("""
        <?xml version="1.0" encoding="UTF-8"?>
        <Scheme version = "1.7"><TestAction buildConfiguration = "Debug" \(attributes)>\(plans)<Testables>\(references)</Testables></TestAction></Scheme>
        """.utf8)
    }
}

/// What a scheme's file says it tests.
@Suite struct SchemeReaderTests {
    private let project = URL(filePath: "/Apps/App/App.xcodeproj")
    
    private func tests(_ files: [String: Data], scheme: String = "App", in url: URL? = nil) -> SchemeReader.Tests? {
        let files = Dictionary(uniqueKeysWithValues: files.map { (URL(filePath: "/Apps/App").appending(path: $0.key), $0.value) })
        return SchemeReader(fileManager: InMemoryFileManager(files: files)).tests(scheme: scheme, in: url ?? project)
    }
    
    @Test func skippedTargetsAreLeftOut() {
        let scheme = SchemeFixtures.scheme(testables: [("UnitTests", true), ("Shots", false)])
        #expect(tests(["App.xcodeproj/xcshareddata/xcschemes/App.xcscheme": scheme]) == .init(targets: ["Shots"]))
    }
    
    @Test func theDefaultTestPlanDecides() {
        let plans = """
        <TestPlans>
          <TestPlanReference reference = "container:Tests/Speed.xctestplan"/>
          <TestPlanReference reference = "container:Tests/Unit Tests.xctestplan" default = "YES"/>
        </TestPlans>
        """
        let plan = #"{"testTargets":[{"target":{"name":"UnitTests"}},{"enabled":false,"target":{"name":"UITests"}}],"version":1}"#
        let result = tests([
            "App.xcodeproj/xcshareddata/xcschemes/App.xcscheme": SchemeFixtures.scheme(testables: [("Ignored", false)], plans: plans),
            "Tests/Unit Tests.xctestplan": Data(plan.utf8),
        ])
        #expect(result == .init(targets: ["UnitTests"], testPlan: "Unit Tests"))
    }
    
    @Test func aPersonalSchemeIsFound() {
        #expect(tests(["App.xcodeproj/xcuserdata/me.xcuserdatad/xcschemes/App.xcscheme": SchemeFixtures.scheme(testables: [("Shots", false)])])?.targets == ["Shots"])
    }
    
    @Test func aWorkspaceFindsItsProjectsSchemes() {
        let workspace = #"<Workspace version = "1.0"><Group location = "container:Sources"><FileRef location = "group:App/App.xcodeproj"/></Group></Workspace>"#
        let files = [
            "App.xcworkspace/contents.xcworkspacedata": Data(workspace.utf8),
            "Sources/App/App.xcodeproj/xcshareddata/xcschemes/App.xcscheme": SchemeFixtures.scheme(testables: [("Shots", false)]),
        ]
        #expect(tests(files, in: URL(filePath: "/Apps/App/App.xcworkspace"))?.targets == ["Shots"])
    }
    
    /// Xcode makes some schemes and test plans up, so there's nothing to read, which isn't the same as no tests.
    @Test func whatIsNotWrittenDownIsUnknown() {
        #expect(tests([:]) == nil)
        #expect(tests(["App.xcodeproj/xcshareddata/xcschemes/App.xcscheme": SchemeFixtures.scheme(attributes: #"shouldAutocreateTestPlan = "YES""#)]) == nil)
        #expect(tests(["App.xcodeproj/xcshareddata/xcschemes/App.xcscheme": SchemeFixtures.scheme()]) == .init(targets: []))
    }
}
#endif
