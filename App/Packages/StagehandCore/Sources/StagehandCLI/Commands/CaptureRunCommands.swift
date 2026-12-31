#if os(macOS)
import ArgumentParser
import Dependencies
import Foundation
import StagehandCore
import StagehandModel

/// `<device>=<value>`, like `iphone=iPhone 17 Pro Max`.
struct DeviceSetting: ExpressibleByArgument, Hashable {
    var device: DeviceClass
    var value: String
    
    init?(argument: String) {
        let parts = argument.split(separator: "=", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
        
        guard parts.count == 2, let device = DeviceClass(argument: parts[0]), !parts[1].isEmpty else {
            return nil
        }
        
        self.device = device
        self.value = parts[1]
    }
}

/// A platform that can have a scheme and test target of its own.
enum PlatformArgument: String, ExpressibleByArgument, CaseIterable {
    case watch
    case mac
    
    var platform: RunPlan.Platform {
        switch self {
        case .watch: .watchOSSimulator
        case .mac: .macOS
        }
    }
}

extension CaptureCommand {
    // MARK: - Linking
    
    struct Schemes: ToolCommand {
        static let configuration = CommandConfiguration(
            abstract: "List an Xcode project's schemes, and the test targets each one runs.",
            discussion: """
            Examples:
              stagehand capture schemes ~/Developer/TrekPoint
              stagehand capture schemes ~/Developer/TrekPoint/TrekPoint.xcodeproj --json
            """
        )
        
        @OptionGroup var output: OutputOptions
        
        @Argument(help: "The .xcodeproj or .xcworkspace, or the folder it's in.")
        var path: String
        
        func execute() async throws -> CommandResult {
            @Dependency(\.captureRunner) var runner
            @Dependency(\.fileManager) var fileManager
            let chosen = Paths.url(path)
            
            guard let url = AppLinkCoordinator.xcodeProject(for: chosen, fileManager: fileManager), fileManager.fileExists(at: url) else {
                throw CommandError(.notFound, "There's no Xcode project or workspace at \(chosen.plainPath).")
            }
            
            let schemes = try await runner.list(projectURL: url).schemes.map { ($0, runner.tests(scheme: $0, projectURL: url)?.targets) }
            let lines = schemes.map { name, targets in
                "\(name)  " + (targets.map { $0.isEmpty ? "(no tests)" : $0.joined(separator: ", ") } ?? "(its file doesn't say what it tests)")
            }
            return CommandResult(lines.isEmpty ? "It has no schemes." : lines.joined(separator: "\n"), data: [
                "xcodeProject": .string(url.plainPath),
                "schemes": .array(schemes.map { name, targets in
                    ["name": .string(name), "testTargets": targets.map { .array($0.map(JSONValue.string)) } ?? .null]
                }),
            ])
        }
    }
    
    struct Simulators: ToolCommand {
        static let configuration = CommandConfiguration(
            abstract: "List the simulators a device's captures can run on.",
            discussion: """
            These are Xcode's device types and the systems they run. Stagehand makes its own simulators from them, named "Stagehand …", and never touches yours.
            
            Examples:
              stagehand capture simulators --device iphone
              stagehand capture simulators --device ipad --json
            """
        )
        
        @OptionGroup var output: OutputOptions
        
        @Option(help: "Only this device's.")
        var device: DeviceClass?
        
        @Option(help: ArgumentHelp("Another Xcode's developer directory.", valueName: "path"))
        var developerDir: String?
        
        func execute() async throws -> CommandResult {
            @Dependency(\.captureRunner) var runner
            let options = try await runner.simulatorOptions(developerDir: developerDir.map { Paths.url($0).plainPath })
            let types = (options.devicetypes ?? []).filter { type in
                device.map { SimulatorChoice.productFamily(of: $0) == type.productFamily } ?? (type.productFamily != nil)
            }
            let rows = types.map { ($0, SimulatorChoice.runtimes(options, for: $0.identifier)) }.filter { !$0.1.isEmpty }
            
            return CommandResult(rows.isEmpty ? "There are none. Install a simulator runtime in Xcode › Settings › Components." : rows.map { type, runtimes in
                "\(type.name)  \(runtimes.map(\.version).joined(separator: ", "))"
            }.joined(separator: "\n"), data: ["simulators": .array(rows.map { type, runtimes in
                [
                    "name": .string(type.name),
                    "family": JSONValue(type.productFamily),
                    "deviceType": .string(type.identifier),
                    "runtimes": .array(runtimes.map { ["version": .string($0.version), "name": .string($0.name), "runtime": .string($0.identifier)] }),
                ]
            })])
        }
    }
    
    struct Link: ToolCommand {
        static let configuration = CommandConfiguration(
            abstract: "Link the project to an app's Xcode project, so its screenshot tests can run.",
            discussion: """
            With no options, it shows the link. A scheme with one test target needs no --test-target. Each device needs a simulator: pick one whose screenshots are the size you export, like a Pro Max for the 6.9-inch iPhone.
            
            Examples:
              stagehand capture link --xcode ~/Developer/TrekPoint --scheme TrekPointScreenshots --simulator "iphone=iPhone 17 Pro Max" --simulator "ipad=iPad Pro 13-inch (M5)" -p Shots.stagehand
              stagehand capture link --simulator "iphone=iPhone 17 Pro Max@27.1" -p Shots.stagehand
              stagehand capture link --platform watch --scheme WatchScreenshots -p Shots.stagehand
              stagehand capture link -p Shots.stagehand
            """
        )
        
        @OptionGroup var output: OutputOptions
        @OptionGroup var edit: EditOptions
        
        @Option(help: ArgumentHelp("The app's .xcodeproj or .xcworkspace, or the folder it's in.", valueName: "path"))
        var xcode: String?
        
        @Option(help: "The scheme that builds the screenshot tests.")
        var scheme: String?
        
        @Option(help: "The test target with the screenshot tests. Only these tests run.")
        var testTarget: String?
        
        @Option(help: "Set --scheme and --test-target for this platform only. An empty --scheme goes back to the shared one.")
        var platform: PlatformArgument?
        
        @Option(help: ArgumentHelp("A device's simulator, from `stagehand capture simulators`. The newest system is used unless one follows an @. Repeat it for each device.", valueName: "device=type[@version]"))
        var simulator: [DeviceSetting] = []
        
        @Option(help: ArgumentHelp("Another Xcode for a device's simulator, like a beta's Contents/Developer folder. Repeat it for each device.", valueName: "device=path"))
        var developerDir: [DeviceSetting] = []
        
        @Flag(inversion: .prefixedNo, help: "Show 9:41 and full bars. Turn it off when the app hides the status bar itself.")
        var statusBar: Bool?
        
        @Flag(help: "Remove the link. Captures stay.")
        var unlink = false
        
        private var changesLink: Bool {
            xcode != nil || scheme != nil || testTarget != nil || !simulator.isEmpty || !developerDir.isEmpty || statusBar != nil
        }
        
        func validate() throws {
            if unlink && (changesLink || platform != nil) {
                throw ValidationError("--unlink goes alone.")
            }
            
            if platform != nil && scheme == nil && testTarget == nil {
                throw ValidationError("--platform needs --scheme or --test-target.")
            }
        }
        
        func execute() async throws -> CommandResult {
            if unlink {
                return try await ProjectSession.edit("Unlink App", edit) { session in
                    try session.send(.setAppLink(nil))
                    return CommandResult("The project isn't linked to an app.", data: ["link": .null])
                }
            }
            
            guard changesLink else {
                let session = try await ProjectSession.open(edit.document)
                return Self.describe(session.project)
            }
            
            return try await ProjectSession.edit("Link App", edit) { session in
                let link = AppLinkCoordinator(project: session.coordinator)
                
                if let xcode {
                    do {
                        try link.choose(Paths.url(xcode))
                    } catch {
                        throw CommandError(.notFound, error.localizedDescription)
                    }
                }
                
                guard let url = link.projectURL else {
                    throw CommandError(.invalid, "The project isn't linked to an app yet.", hint: "Start with --xcode <path>.")
                }
                
                if xcode != nil || scheme != nil || testTarget != nil {
                    try await link.loadSchemes(in: url)
                    try setScheme(on: link)
                }
                
                for setting in simulator {
                    let folder = developerDir.last { $0.device == setting.device }.map { Paths.url($0.value).plainPath } ?? link.draft?.simulators[setting.device]?.developerDir
                    try await link.loadSimulatorOptions(developerDir: folder)
                    let choice = try SimulatorChoice.find(setting, in: link)
                    link.handle(.setSimulator(setting.device, SimulatorSpec(deviceType: choice.type.identifier, runtime: choice.runtime.identifier, developerDir: folder)))
                }
                
                for setting in developerDir where !simulator.contains(where: { $0.device == setting.device }) {
                    guard var spec = link.draft?.simulators[setting.device] else {
                        throw CommandError(.invalid, "\(setting.device.displayName) has no simulator yet.", hint: "Pass --simulator \(setting.device.argument)=<type> too.")
                    }
                    
                    spec.developerDir = Paths.url(setting.value).plainPath
                    link.handle(.setSimulator(setting.device, spec))
                }
                
                if let statusBar {
                    link.handle(.setOverridesStatusBar(statusBar))
                }
                
                if let problem = link.linkProblem {
                    throw CommandError(.invalid, problem, hint: "`stagehand capture schemes \"\(url.plainPath)\"` shows what each scheme tests.")
                }
                
                guard link.canSave else {
                    let scheme = link.draft?.scheme ?? ""
                    let isMissingScheme = scheme.isEmpty
                    let choices = isMissingScheme ? link.schemes : link.testTargets(forScheme: scheme)
                    throw CommandError(
                        .invalid,
                        isMissingScheme ? "Choose a scheme with --scheme." : "Choose the screenshot tests' target with --test-target.",
                        hint: choices.isEmpty ? nil : "There's \(choices.joined(separator: ", "))."
                    )
                }
                
                link.handle(.save)
                try session.throwAlert()
                return Self.describe(session.project)
            }
        }
        
        @MainActor
        private func setScheme(on link: AppLinkCoordinator) throws {
            if let scheme {
                let name = scheme.isEmpty && platform != nil ? "" : try Lookup.find(scheme, kind: "scheme", in: link.schemes, id: { $0 }, name: { $0 })
                link.handle(platform.map { .setPlatformScheme($0.platform, name) } ?? .setScheme(name))
            }
            
            if let testTarget {
                link.handle(platform.map { .setPlatformTestTarget($0.platform, testTarget) } ?? .setTestTarget(testTarget))
            }
        }
        
        @MainActor
        static func describe(_ project: Project) -> CommandResult {
            guard let link = project.appLink else {
                return CommandResult("The project isn't linked to an app.", data: ["link": .null])
            }
            
            let missing = CaptureRunSupport.devicesWithoutSimulators(project)
            let simulators = link.simulators.sorted { $0.key.rawValue < $1.key.rawValue }
            let platforms = [RunPlan.Platform.watchOSSimulator, .macOS].filter { link.platformSchemes?[$0.rawValue] != nil || link.platformTestTargets?[$0.rawValue] != nil }
            var lines = [
                "Xcode project: \(link.resolvedProjectURL.plainPath)",
                "Scheme: \(link.scheme)",
                "Test target: \(link.testTarget)",
            ]
            lines += platforms.map { "\($0.rawValue): scheme \(link.scheme(for: $0)), test target \(link.testTarget(for: $0))" }
            lines += simulators.map { device, spec in
                "\(device.displayName): \(SimulatorChoice.shortName(spec.deviceType)), \(SimulatorChoice.shortName(spec.runtime))" + (spec.developerDir.map { " (\($0))" } ?? "")
            }
            lines.append("Status bar: \(link.overridesStatusBar ? "9:41 and full bars" : "left alone")")
            
            return CommandResult(lines.joined(separator: "\n"), data: ["link": [
                "xcodeProject": .string(link.resolvedProjectURL.plainPath),
                "scheme": .string(link.scheme),
                "testTarget": .string(link.testTarget),
                "platforms": .object(Dictionary(uniqueKeysWithValues: platforms.map {
                    ($0 == .macOS ? "mac" : "watch", ["scheme": .string(link.scheme(for: $0)), "testTarget": .string(link.testTarget(for: $0))])
                })),
                "simulators": .object(Dictionary(uniqueKeysWithValues: simulators.map { device, spec in
                    (device.argument, ["deviceType": .string(spec.deviceType), "runtime": .string(spec.runtime), "developerDir": JSONValue(spec.developerDir)])
                })),
                "overridesStatusBar": .bool(link.overridesStatusBar),
            ]], warnings: missing.isEmpty ? [] : ["\(missing.map(\.displayName).joined(separator: ", ")) has no simulator yet. Choose one with --simulator."])
        }
    }
    
    // MARK: - Running
    
    struct Run: ToolCommand {
        static let configuration = CommandConfiguration(
            abstract: "Run the linked app's screenshot tests, and import what they capture.",
            discussion: """
            It builds once, then runs the tests on Stagehand's own simulators, once per device and language, which takes minutes. Each device's captures are saved as soon as they're in, so stopping it (Ctrl-C) keeps what's finished. Progress goes to standard error: as text, or with --json as one JSON object per line.
            
            An iPhone Duo has to be unfolded by a person, so without a terminal its inner display is skipped. Run one at a time, here or in the app.
            
            Examples:
              stagehand capture run -p Shots.stagehand
              stagehand capture run --device iphone --locale de-DE -p Shots.stagehand
              stagehand capture run --slide 2 --device ipad -p Shots.stagehand
            """
        )
        
        @OptionGroup var output: OutputOptions
        @OptionGroup var document: DocumentOptions
        
        @Option(help: "Only this device. Repeat it for more.")
        var device: [DeviceClass] = []
        
        @Option(help: "Only this language. Repeat it for more.")
        var locale: [String] = []
        
        @Option(help: "Only the tests that took this slide's captures before. Repeat it for more.")
        var slide: [String] = []
        
        @Flag(help: "Show xcodebuild's output too, on standard error.")
        var verbose = false
        
        func execute() async throws -> CommandResult {
            @Dependency(\.captureRunner) var runner
            
            guard ProjectSession.shared == nil else {
                throw CommandError(.usage, "A capture run can't be part of a batch.")
            }
            
            let url = try document.url()
            let session = try await ProjectSession.open(document)
            let project = session.project
            
            guard let link = project.appLink else {
                throw CommandError(.invalid, "The project isn't linked to an app yet.", hint: "Link one with `stagehand capture link`.")
            }
            
            for device in device {
                _ = try session.devices(device)
            }
            
            for locale in locale {
                try session.checkLocale(locale)
            }
            
            var (plan, skipped) = try plan(for: session)
            let missing = plan.passes.filter { $0.platform != .macOS && $0.simulator == nil }.map(\.deviceClass)
            
            guard missing.isEmpty else {
                let names = DeviceClass.allCases.filter(missing.contains)
                throw CommandError(.invalid, "\(names.map(\.displayName).joined(separator: ", ")) has no simulator.", hint: "Choose one with `stagehand capture link --simulator \"\(names[0].argument)=<type>\"`; `stagehand capture simulators` lists them.")
            }
            
            // Nobody's there to unfold it, and waiting would stop every device after it.
            if !CommandIO.current.isInteractive {
                let folded = plan.passes.filter { $0.posture == .unfolded }
                plan.passes.removeAll { $0.posture == .unfolded }
                
                if !folded.isEmpty {
                    skipped.append("The iPhone Duo's inner display was skipped: a person has to unfold its simulator. Run this in a terminal, or in the app.")
                }
                
                if plan.passes.isEmpty && !folded.isEmpty {
                    throw CommandError(.needsPerson, "Only a person can unfold the iPhone Duo's simulator.", hint: "Ask them to run this command in a terminal, or to run captures in the app.")
                }
            }
            
            guard !plan.passes.isEmpty else {
                throw CommandError(.invalid, "There's nothing to capture.")
            }
            
            var report = RunReport(project: project)
            let context = RunContext(link: link, runID: RunContext.newRunID())
            let (events, continuation) = AsyncStream<RunEvent>.makeStream()
            let io = CommandIO.current
            
            let running = Task { [plan] in
                defer { continuation.finish() }
                
                try await runner.run(plan, context: context, events: { continuation.yield($0) }) { prompt in
                    Self.answer(prompt, io: io)
                }
            }
            
            let signals = CancelOnSignal { running.cancel() }
            defer { signals.stop() }
            
            do {
                for await event in events {
                    try await handle(event, url: url, report: &report)
                }
            } catch {
                // The run stops when its captures can't be saved.
                running.cancel()
                _ = try? await running.value
                throw error
            }
            
            do {
                try await running.value
            } catch is CancellationError {
                throw CommandError(.failure, "The run was stopped. \(report.captured.count) capture\(report.captured.count == 1 ? " was" : "s were") saved.")
            } catch let error as CaptureRunError {
                throw CommandError(.failure, error.localizedDescription, hint: Self.hint(for: error))
            }
            
            return report.result(warnings: skipped, resultsFolder: context.resultsFolder())
        }
        
        /// The passes to run, and what's left out of them.
        @MainActor
        private func plan(for session: ProjectSession) throws -> (RunPlan, skipped: [String]) {
            let project = session.project
            let devices = device.isEmpty ? nil : DeviceClass.allCases.filter(device.contains)
            let locales = locale.isEmpty ? nil : locale
            var plan = RunPlan.make(project: project, classes: devices, locales: locales)
            
            guard !slide.isEmpty else {
                return (plan, [])
            }
            
            let slides = try slide.map { try session.slide($0) }
            var skipped: [String] = []
            
            plan.passes = plan.passes.compactMap { pass in
                let target = project.appLink?.testTarget(for: pass.platform) ?? ""
                let shown = slides.filter { !$0.excludedDevices.contains(pass.deviceClass) }
                var tests: [String] = []
                
                for slide in shown {
                    let address = CaptureAddress(key: slide.captureKey[pass.deviceClass], deviceClass: pass.deviceClass, locale: pass.locale)
                    
                    if let test = session.coordinator.document.captures.records[address]?.testIdentifier {
                        // `-only-testing:` takes Target/Class/method, without the parentheses Swift Testing adds.
                        tests.append("\(target)/\(test.hasSuffix("()") ? String(test.dropLast(2)) : test)")
                    } else {
                        skipped.append("Nothing says which test takes \(address.key) on \(pass), since no run has captured it.")
                    }
                }
                
                guard !tests.isEmpty else {
                    return nil
                }
                
                var pass = pass
                pass.onlyTesting = Array(Set(tests)).sorted()
                return pass
            }
            
            guard !plan.passes.isEmpty else {
                throw CommandError(.invalid, "No run has captured \(slides.map(\.title).joined(separator: ", ")) yet, so nothing says which test does.", hint: "Run without --slide once.")
            }
            
            return (plan, skipped)
        }
        
        @MainActor
        private func handle(_ event: RunEvent, url: URL, report: inout RunReport) async throws {
            switch event {
            case let .log(text):
                if verbose {
                    CommandIO.current.writeError(output.json ? Self.line(["event": "log", "text": .string(text)]) : text)
                }
            case let .building(build):
                progress("Building for \(build.platform.rawValue)", ["event": "building", "platform": .string(build.platform.rawValue)])
            case let .preparing(name):
                progress("Preparing \(name)", ["event": "preparing", "simulator": .string(name)])
            case let .passStarted(pass):
                progress("Capturing \(pass)", ["event": "capturing", "device": .string(pass.deviceClass.argument), "locale": .string(pass.locale)])
            case let .passFinished(pass, captures, failures, _):
                if !captures.isEmpty {
                    // One edit per device and language, like the app's own runs.
                    var options = EditOptions()
                    options.document = DocumentOptions()
                    options.document.project = url.plainPath
                    options.dryRun = false
                    
                    _ = try await ProjectSession.edit("Run Captures", options) { session in
                        session.coordinator.edit("Run Captures") { RunImporter.add(captures, to: &$0) }
                        return CommandResult("")
                    }
                }
                
                let count = report.finish(pass, captures: captures, failures: failures, isPartial: !slide.isEmpty)
                progress("Saved \(count) from \(pass)", ["event": "saved", "device": .string(pass.deviceClass.argument), "locale": .string(pass.locale), "captures": .int(count)])
            case let .passFailed(pass, message):
                report.fail(pass, message: message)
                progress("\(pass) failed: \(message)", ["event": "failed", "device": .string(pass.deviceClass.argument), "locale": .string(pass.locale), "message": .string(message)])
            }
        }
        
        private func progress(_ text: String, _ data: JSONValue) {
            CommandIO.current.writeError(output.json ? Self.line(data) : text + "\n")
        }
        
        private static func line(_ value: JSONValue) -> String {
            value.compact() + "\n"
        }
        
        private static func answer(_ prompt: RunPrompt, io: CommandIO) -> Bool {
            switch prompt {
            case let .unfoldDuo(name, attempt):
                let again = attempt > 1 ? "It still looks folded. " : ""
                let answer = io.ask("\(again)Unfold “\(name)” in Device Hub, then press Return (or type skip to stop the run here): ")
                return answer.map { $0.trimmingCharacters(in: .whitespaces).isEmpty } ?? false
            }
        }
        
        private static func hint(for error: CaptureRunError) -> String? {
            switch error {
            case .schemeMissesTarget, .noTestRun: "Change the link with `stagehand capture link`."
            case .unresolvableProject: "Link it again with `stagehand capture link --xcode <path>`."
            case .buildFailed: "Build the scheme in Xcode to see the whole error. A package macro has to be trusted there once, by a person."
            default: nil
            }
        }
    }
}

// MARK: - Support

enum CaptureRunSupport {
    /// The devices a run can't capture yet. The Duo's two displays share a simulator, and the Mac needs none.
    static func devicesWithoutSimulators(_ project: Project) -> [DeviceClass] {
        RunPlan.make(project: project, locales: [project.sourceLocale]).passes.filter { $0.platform != .macOS && $0.simulator == nil }.map(\.deviceClass)
    }
}

/// What a run captured, and what it didn't.
struct RunReport {
    private let project: Project
    private(set) var captured: [CaptureAddress] = []
    private var failures: [(address: CaptureAddress, message: String)] = []
    private var failedPasses: [String] = []
    
    init(project: Project) {
        self.project = project
    }
    
    /// Records a pass's captures, and returns how many it has. A run of a few slides' tests only answers for those.
    mutating func finish(_ pass: RunPlan.Pass, captures: [RunnerCapture], failures: [TestFailure], isPartial: Bool) -> Int {
        let addresses = captures.compactMap(RunImporter.address)
        captured += addresses
        let message = RunImporter.failureMessage(failures)
        
        if !isPartial {
            self.failures += RunImporter.addresses(for: pass, in: project).filter { !addresses.contains($0) }.map { ($0, message) }
        } else if !failures.isEmpty {
            failedPasses.append("\(pass): \(message)")
        }
        
        return addresses.count
    }
    
    mutating func fail(_ pass: RunPlan.Pass, message: String) {
        failedPasses.append("\(pass): \(message)")
    }
    
    func result(warnings: [String], resultsFolder: URL) -> CommandResult {
        let used = Set(project.slides.values.flatMap { slide in project.devices.map { "\($0.rawValue)/\(slide.captureKey[$0])" } })
        let unused = Set(captured.filter { !used.contains("\($0.deviceClass.rawValue)/\($0.key)") }.map(\.key)).sorted()
        var lines = ["Captured \(captured.count) screenshot\(captured.count == 1 ? "" : "s")."]
        lines += failedPasses
        lines += failures.map { "\($0.address.key) on \($0.address.deviceClass.displayName) (\($0.address.locale)): \($0.message)" }
        
        if !failures.isEmpty || !failedPasses.isEmpty {
            lines.append("The test results are in \(resultsFolder.plainPath)")
        }
        
        return CommandResult(lines.joined(separator: "\n"), data: [
            "captures": .array(captured.map(Self.address)),
            "failures": .array(failures.map { failure in
                guard case var .object(fields) = Self.address(failure.address) else { return .null }
                fields["message"] = .string(failure.message)
                return .object(fields)
            }),
            "failedPasses": .array(failedPasses.map(JSONValue.string)),
            "results": .string(resultsFolder.plainPath),
        ], warnings: warnings + (unused.isEmpty ? [] : ["No slide shows \(unused.joined(separator: ", ")) yet. Choose one with `stagehand slide capture-key`."]), status: failures.isEmpty && failedPasses.isEmpty ? .success : .failure)
    }
    
    private static func address(_ address: CaptureAddress) -> JSONValue {
        ["key": .string(address.key), "device": .string(address.deviceClass.argument), "locale": .string(address.locale)]
    }
}

/// Finds the simulator a name typed on the command line means.
enum SimulatorChoice {
    static func productFamily(of device: DeviceClass) -> String {
        switch device {
        case .phone, .duoOuter, .duoInner: "iPhone"
        case .pad: "iPad"
        case .watch: "Apple Watch"
        case .mac: "Mac"
        }
    }
    
    /// The installed systems a device type runs, newest first.
    static func runtimes(_ options: SimctlList, for deviceType: String) -> [SimctlList.Runtime] {
        newestFirst(options.runtimes(supporting: deviceType))
    }
    
    private static func newestFirst(_ runtimes: [SimctlList.Runtime]) -> [SimctlList.Runtime] {
        runtimes.sorted { $0.version.compare($1.version, options: .numeric) == .orderedDescending }
    }
    
    @MainActor
    static func find(_ setting: DeviceSetting, in link: AppLinkCoordinator) throws -> (type: SimctlList.DeviceType, runtime: SimctlList.Runtime) {
        guard setting.device != .mac else {
            throw CommandError(.invalid, "The Mac's captures run on this Mac, so it takes no simulator.")
        }
        
        let parts = setting.value.split(separator: "@", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
        let type = try Lookup.find(parts[0], kind: "\(setting.device.displayName) simulator", in: link.deviceTypes(for: setting.device), id: \.identifier, name: \.name)
        let runtimes = newestFirst(link.runtimes(for: type.identifier))
        
        guard let newest = runtimes.first else {
            throw CommandError(.notFound, "No installed system runs \(type.name).", hint: "Install one in Xcode › Settings › Components.")
        }
        
        return (type, parts.count == 2 ? try Lookup.find(parts[1], kind: "system for \(type.name)", in: runtimes, id: \.identifier, name: \.version) : newest)
    }
    
    /// `iPhone 17 Pro Max` from `com.apple.CoreSimulator.SimDeviceType.iPhone-17-Pro-Max`.
    static func shortName(_ identifier: String) -> String {
        (identifier.split(separator: ".").last.map(String.init) ?? identifier).replacingOccurrences(of: "-", with: " ")
    }
}

/// Runs a closure once for Ctrl-C or a request to quit, instead of ending the process, so `xcodebuild` is stopped too.
final class CancelOnSignal {
    private let sources: [any DispatchSourceSignal]
    
    init(_ cancel: @escaping @Sendable () -> Void) {
        sources = [SIGINT, SIGTERM].map { number in
            signal(number, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: number, queue: .global())
            source.setEventHandler(handler: cancel)
            source.resume()
            return source
        }
    }
    
    func stop() {
        sources.forEach { $0.cancel() }
        [SIGINT, SIGTERM].forEach { signal($0, SIG_DFL) }
    }
}
#endif
