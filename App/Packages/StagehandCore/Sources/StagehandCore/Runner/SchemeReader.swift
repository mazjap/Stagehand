#if os(macOS)
import Foundation

/// Reads an Xcode scheme's test targets from its file, since `xcodebuild -list` only names schemes.
///
/// It reads what `xcodebuild` would test: the default test plan's targets when the scheme has test plans, or else the
/// targets in its test action. Targets that are turned off are left out.
public struct SchemeReader: Sendable {
    public struct Tests: Hashable, Sendable {
        public var targets: [String]
        
        /// The scheme's default test plan, whose name is part of the `.xctestrun`'s.
        public var testPlan: String?
        
        public init(targets: [String], testPlan: String? = nil) {
            self.targets = targets
            self.testPlan = testPlan
        }
    }
    
    private let fileManager: any FileManagerProvider
    
    public init(fileManager: any FileManagerProvider) {
        self.fileManager = fileManager
    }
    
    // MARK: - Functions
    
    /// What a scheme tests, or `nil` when it can't be told: Xcode makes some schemes up without saving a file.
    public func tests(scheme: String, in projectURL: URL) -> Tests? {
        for container in containers(of: projectURL) {
            for folder in schemeFolders(in: container) {
                let file = folder.appending(path: "\(scheme).xcscheme")
                
                if fileManager.fileExists(at: file), let data = try? fileManager.read(file) {
                    return tests(in: data, relativeTo: container.deletingLastPathComponent())
                }
            }
        }
        
        return nil
    }
    
    private func tests(in data: Data, relativeTo folder: URL) -> Tests? {
        guard let action = try? XMLDocument(data: data).rootElement()?.elements(forName: "TestAction").first else {
            return nil
        }
        
        let plans = action.elements(forName: "TestPlans").flatMap { $0.elements(forName: "TestPlanReference") }
        
        if let plan = plans.first(where: { $0.attribute(forName: "default")?.stringValue == "YES" }) ?? plans.first {
            guard let reference = plan.attribute(forName: "reference")?.stringValue else {
                return nil
            }
            
            let file = Self.resolve(reference, group: folder, container: folder)
            return targets(inPlan: file).map { Tests(targets: $0, testPlan: file.deletingPathExtension().lastPathComponent) }
        }
        
        let targets = action.elements(forName: "Testables").flatMap { $0.elements(forName: "TestableReference") }
            .filter { $0.attribute(forName: "skipped")?.stringValue != "YES" }
            .compactMap { $0.elements(forName: "BuildableReference").first?.attribute(forName: "BlueprintName")?.stringValue }
        
        // Xcode fills in a test plan of its own for these, so an empty list doesn't mean there are no tests.
        if targets.isEmpty, action.attribute(forName: "shouldAutocreateTestPlan")?.stringValue == "YES" {
            return nil
        }
        
        return Tests(targets: targets)
    }
    
    private func targets(inPlan file: URL) -> [String]? {
        struct Plan: Decodable {
            struct Entry: Decodable {
                struct Target: Decodable {
                    var name: String
                }
                
                var enabled: Bool?
                var target: Target
            }
            
            var testTargets: [Entry]
        }
        
        guard let data = try? fileManager.read(file), let plan = try? JSONDecoder().decode(Plan.self, from: data) else {
            return nil
        }
        
        return plan.testTargets.filter { $0.enabled != false }.map(\.target.name)
    }
    
    // MARK: - Finding Files
    
    /// A project, or a workspace and the projects in it.
    private func containers(of url: URL) -> [URL] {
        guard url.pathExtension == "xcworkspace",
              let data = try? fileManager.read(url.appending(path: "contents.xcworkspacedata")),
              let root = try? XMLDocument(data: data).rootElement() else {
            return [url]
        }
        
        let folder = url.deletingLastPathComponent()
        return [url] + projects(in: root, group: folder, container: folder)
    }
    
    private func projects(in element: XMLElement, group: URL, container: URL) -> [URL] {
        (element.children ?? []).compactMap { $0 as? XMLElement }.flatMap { child in
            let url = Self.resolve(child.attribute(forName: "location")?.stringValue ?? "group:", group: group, container: container)
            
            return switch child.name {
            case "Group": projects(in: child, group: url, container: container)
            case "FileRef" where url.pathExtension == "xcodeproj": [url]
            default: [URL]()
            }
        }
    }
    
    /// Shared schemes, then each user's own.
    private func schemeFolders(in container: URL) -> [URL] {
        let users = ((try? fileManager.contentsOfDirectory(at: container.appending(path: "xcuserdata", directoryHint: .isDirectory))) ?? [])
            .filter { $0.pathExtension == "xcuserdatad" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        return ([container.appending(path: "xcshareddata", directoryHint: .isDirectory)] + users).map {
            $0.appending(path: "xcschemes", directoryHint: .isDirectory)
        }
    }
    
    /// A location like `container:Tests/Unit.xctestplan`, `group:App.xcodeproj` or `absolute:/…`.
    private static func resolve(_ location: String, group: URL, container: URL) -> URL {
        let parts = location.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
        let path = parts.last ?? ""
        
        return switch parts.first {
        case "absolute": URL(filePath: path)
        case "container": path.isEmpty ? container : container.appending(path: path)
        default: path.isEmpty ? group : group.appending(path: path)
        }
    }
}
#endif
