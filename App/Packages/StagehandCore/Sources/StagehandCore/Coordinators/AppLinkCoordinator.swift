#if os(macOS)
import Dependencies
import Foundation
import Observation
import StagehandModel
import UniformTypeIdentifiers

public enum AppLinkError: Error, Equatable, LocalizedError {
    case noXcodeProject(String)
    
    public var errorDescription: String? {
        switch self {
        case let .noXcodeProject(name): "\(name) has no Xcode project or workspace in it."
        }
    }
}

/// The Link App sheet's coordinator: choosing an Xcode project, its scheme and test target, and each class's simulator.
@Observable
@MainActor
public final class AppLinkCoordinator {
    public enum Intent {
        case load
        case chooseProject(URL)
        case setScheme(String)
        case setTestTarget(String)
        case setSimulator(DeviceClass, SimulatorSpec?)
        case setOverridesStatusBar(Bool)
        case setPlatformScheme(RunPlan.Platform, String)
        case setPlatformTestTarget(RunPlan.Platform, String)
        case save
    }
    
    public private(set) var projectURL: URL?
    public private(set) var schemes: [String] = []
    public private(set) var targets: [String] = []
    
    /// What each scheme tests, for the schemes whose files say.
    public private(set) var schemeTests: [String: SchemeReader.Tests] = [:]
    public private(set) var deviceTypes: [SimctlList.DeviceType] = []
    public private(set) var runtimes: [SimctlList.Runtime] = []
    public private(set) var isLoading = false
    public private(set) var draft: AppLink?
    public var errorMessage: String?
    
    /// The device classes the project's sets use.
    public let deviceClasses: [DeviceClass]
    
    private let project: ProjectCoordinator
    @ObservationIgnored @Dependency(\.captureRunner) private var runner
    @ObservationIgnored @Dependency(\.fileManager) private var fileManager
    
    public init(project: ProjectCoordinator) {
        self.project = project
        self.draft = project.project.appLink
        self.deviceClasses = DeviceClass.allCases.filter { project.project.devices.contains($0) && $0 != .mac }

        if let link = draft {
            projectURL = link.resolvedProjectURL
        }
    }
    
    // MARK: - Choosing a Project
    
    /// What Choose… accepts: Xcode projects, workspaces, and the folder holding one.
    ///
    /// `UTType(filenameExtension:)` alone assumes the file is data, so for `xcodeproj` it makes up a dynamic type
    /// that no project (a package) conforms to, and the open panel greyed every project out.
    public static let projectTypes: [UTType] = [
        UTType(filenameExtension: "xcodeproj", conformingTo: .package) ?? .package,
        UTType(filenameExtension: "xcworkspace", conformingTo: .package) ?? .package,
        .folder,
    ]
    
    /// The Xcode project a chosen URL means: itself when it's a project or workspace, or else the one in the folder,
    /// a workspace before a project (since a workspace includes its projects' packages).
    public static func xcodeProject(for url: URL, fileManager: any FileManagerProvider) -> URL? {
        if isXcodeProject(url) {
            return url
        }
        
        let contents = ((try? fileManager.contentsOfDirectory(at: url)) ?? []).sorted { $0.lastPathComponent < $1.lastPathComponent }
        return contents.first { $0.pathExtension == "xcworkspace" } ?? contents.first { $0.pathExtension == "xcodeproj" }
    }
    
    private static func isXcodeProject(_ url: URL) -> Bool {
        ["xcodeproj", "xcworkspace"].contains(url.pathExtension)
    }
    
    // MARK: - Computed Properties
    
    /// Platforms other than iOS that the project's devices capture, which can have schemes of their own.
    public var otherPlatforms: [RunPlan.Platform] {
        let platforms = Set(project.project.devices.map(RunPlan.Platform.init))
        return [.watchOSSimulator, .macOS].filter(platforms.contains)
    }
    
    /// The test targets to choose from for a scheme: its own, or all of the project's when its file doesn't say.
    public func testTargets(forScheme scheme: String) -> [String] {
        schemeTests[scheme]?.targets ?? targets
    }
    
    /// Whether the scheme leaves no choice of test target.
    public func isTestTargetSettled(scheme: String, target: String) -> Bool {
        schemeTests[scheme]?.targets == [target]
    }
    
    /// Why the link can't run: a scheme that doesn't include its test target.
    public var linkProblem: String? {
        guard let draft, !draft.scheme.isEmpty else {
            return nil
        }
        
        for platform in Set(project.project.devices.map(RunPlan.Platform.init)).sorted(by: { $0.rawValue < $1.rawValue }) {
            let scheme = draft.scheme(for: platform)
            let target = draft.testTarget(for: platform)
            
            if let tests = schemeTests[scheme], !tests.targets.contains(target), !target.isEmpty || tests.targets.isEmpty {
                return CaptureRunError.schemeMissesTarget(scheme: scheme, target: target.isEmpty ? "screenshot tests" : target, schemeTargets: tests.targets).errorDescription
            }
        }
        
        return nil
    }
    
    public var canSave: Bool {
        guard let draft else { return false }
        return !draft.scheme.isEmpty && !draft.testTarget.isEmpty && linkProblem == nil
    }
    
    /// Device types suited to a class, by product family.
    public func deviceTypes(for device: DeviceClass) -> [SimctlList.DeviceType] {
        let family = switch device {
        case .phone, .duoOuter, .duoInner: "iPhone"
        case .pad: "iPad"
        case .watch: "Apple Watch"
        case .mac: "Mac"
        }
        
        return deviceTypes.filter { $0.productFamily == family }
    }
    
    public func runtimes(for deviceType: String) -> [SimctlList.Runtime] {
        SimctlList(devicetypes: deviceTypes, runtimes: runtimes, devices: nil).runtimes(supporting: deviceType)
    }
    
    // MARK: - Intents
    
    public func handle(_ intent: Intent) {
        switch intent {
        case .load:
            loadSimulators()
            
            if let projectURL {
                loadSchemes(projectURL)
            }
        case let .chooseProject(chosen):
            do {
                errorMessage = nil
                loadSchemes(try choose(chosen))
            } catch {
                errorMessage = error.errorDescription
            }
        case let .setScheme(scheme):
            let target = suggestedTestTarget(for: scheme, current: draft?.testTarget ?? "")
            draft?.scheme = scheme
            draft?.testTarget = target
        case let .setTestTarget(target):
            draft?.testTarget = target
        case let .setSimulator(device, spec):
            draft?.simulators[device] = spec
        case let .setOverridesStatusBar(value):
            draft?.overridesStatusBar = value
        case let .setPlatformScheme(platform, scheme):
            let current = draft?.platformTestTargets?[platform.rawValue] ?? ""
            let target = scheme.isEmpty ? "" : suggestedTestTarget(for: scheme, current: current)
            draft?.setPlatformScheme(scheme, for: platform)
            draft?.setPlatformTestTarget(target, for: platform)
        case let .setPlatformTestTarget(platform, target):
            draft?.setPlatformTestTarget(target, for: platform)
        case .save:
            project.handle(.setAppLink(draft))
        }
    }
    
    /// Starts a link to the Xcode project a URL means, without listing its schemes yet (``loadSchemes(in:)``).
    @discardableResult
    public func choose(_ chosen: URL) throws(AppLinkError) -> URL {
        guard let url = Self.xcodeProject(for: chosen, fileManager: fileManager) else {
            throw .noXcodeProject(chosen.lastPathComponent)
        }
        
        projectURL = url
        let bookmark = (try? url.bookmarkData()) ?? Data()
        
        // Another app's schemes, targets and platforms don't carry over, but the simulators do.
        if var link = draft, link.projectPath == url.path(percentEncoded: false) {
            link.project = bookmark
            draft = link
        } else {
            draft = AppLink(
                project: bookmark,
                projectPath: url.path(percentEncoded: false),
                scheme: "",
                testTarget: "",
                simulators: draft?.simulators ?? [:],
                overridesStatusBar: draft?.overridesStatusBar ?? true
            )
        }
        
        return url
    }
    
    /// The test target a scheme leaves no choice about: its only one, or the current one while the scheme has it. With
    /// several to choose from, one that's named for screenshots, or else none, so the user picks.
    private func suggestedTestTarget(for scheme: String, current: String) -> String {
        guard !scheme.isEmpty, let targets = schemeTests[scheme]?.targets else {
            return current
        }
        
        if targets.contains(current) || targets.count == 1 {
            return targets.contains(current) ? current : targets[0]
        }
        
        let named = targets.filter { $0.localizedCaseInsensitiveContains("screenshot") }
        return named.count == 1 ? named[0] : ""
    }
    
    private func loadSchemes(_ url: URL) {
        Task { [weak self] in
            await self?.showingErrors { try await self?.loadSchemes(in: url) }
        }
    }
    
    private func loadSimulators() {
        Task { [weak self] in
            await self?.showingErrors { try await self?.loadSimulatorOptions() }
        }
    }
    
    private func showingErrors(_ body: () async throws -> Void) async {
        do {
            try await body()
        } catch {
            errorMessage = (error as? LocalizedError)?.errorDescription ?? String(describing: error)
        }
    }
    
    /// Lists a project's schemes and what each one tests, and fills in a link that has none yet.
    public func loadSchemes(in url: URL) async throws {
        isLoading = true
        defer { isLoading = false }
        let list = try await runner.list(projectURL: url)
        
        // Another project was chosen while this one's list loaded.
        guard url == projectURL else {
            return
        }
        
        schemes = list.schemes
        targets = list.targets
        schemeTests = Dictionary(list.schemes.compactMap { scheme in runner.tests(scheme: scheme, projectURL: url).map { (scheme, $0) } }) { first, _ in first }
        
        guard let link = draft else {
            return
        }
        
        if link.scheme.isEmpty, let scheme = list.schemes.first(where: { $0.localizedCaseInsensitiveContains("screenshot") }) {
            handle(.setScheme(scheme))
        }
        
        if draft?.testTarget.isEmpty == true, let scheme = draft?.scheme {
            let target = suggestedTestTarget(for: scheme, current: "")
            draft?.testTarget = target
            
            // The scheme's file doesn't say, so guess from the project's targets.
            if schemeTests[scheme] == nil, let target = list.targets.first(where: { $0.localizedCaseInsensitiveContains("screenshot") || $0.hasSuffix("UITests") }) {
                draft?.testTarget = target
            }
        }
    }
    
    /// Lists the device types and runtimes a class's simulator can use.
    public func loadSimulatorOptions(developerDir: String? = nil) async throws {
        let options = try await runner.simulatorOptions(developerDir: developerDir)
        deviceTypes = options.devicetypes ?? []
        runtimes = options.runtimes ?? []
    }
}
#endif
