import CoreGraphics
import Dependencies
import DependenciesTestSupport
import Foundation
@testable import StagehandCLI
@testable import StagehandCore
import StagehandModel
import Testing

/// Linking an app and running its screenshot tests, over a fake Xcode.
@MainActor
@Suite(.dependencies)
struct CaptureRunTests {
    private let harness = CommandHarness()
    private let xcodeProject = "/Apps/App/App.xcodeproj"
    
    /// What the fake test run attaches: a plain screenshot, the way apps without the kit do.
    private nonisolated static let manifest = """
    [{"testIdentifier": "Shots/testLand()", "attachments": [{"exportedFileName": "land.png", "suggestedHumanReadableName": "land_0_11111111-1111-1111-1111-111111111111.png", "isAssociatedWithFailure": false}]}]
    """
    
    /// Answers `xcodebuild`, `simctl` and `xcresulttool`.
    private func installTools(attaching image: Data? = CommandHarness.png(width: 1320, height: 2868), buildSucceeds: Bool = true) throws {
        let files = harness.files
        
        for (scheme, target) in [("App", "AppTests"), ("AppScreenshots", "AppScreenshots")] {
            let xml = """
            <Scheme><TestAction><Testables><TestableReference skipped = "NO"><BuildableReference BlueprintName = "\(target)"/></TestableReference></Testables></TestAction></Scheme>
            """
            try files.write(Data(xml.utf8), to: URL(filePath: "\(xcodeProject)/xcshareddata/xcschemes/\(scheme).xcscheme"))
        }
        
        harness.processes = FakeProcessRunner { command in
            let args = command.arguments
            
            func value(after flag: String) -> URL {
                URL(filePath: args[args.firstIndex(of: flag)! + 1])
            }
            
            switch (args.first, args.dropFirst().first) {
            case ("xcodebuild", "-list"):
                return ProcessOutput(stdout: #"{"project":{"name":"App","schemes":["App","AppScreenshots"],"targets":["App","AppTests","AppScreenshots"]}}"#)
            case ("xcodebuild", "build-for-testing"):
                guard buildSucceeds else {
                    return ProcessOutput(exitCode: 65, stderr: "App.swift:1:1: error: no such module 'Maps'")
                }
                
                try files.write(Data(), to: value(after: "-derivedDataPath").appending(path: "Build/Products/AppScreenshots_iphonesimulator27.1-arm64.xctestrun"))
                return ProcessOutput()
            case ("xcodebuild", "test-without-building"):
                try files.createDirectory(at: value(after: "-resultBundlePath"))
                return ProcessOutput()
            case ("simctl", "list") where args.contains("devicetypes"):
                return ProcessOutput(stdout: """
                {"devicetypes":[{"identifier":"type.iPhone-17-Pro-Max","name":"iPhone 17 Pro Max","productFamily":"iPhone"},{"identifier":"type.iPad-Pro","name":"iPad Pro 13-inch (M5)","productFamily":"iPad"}],
                "runtimes":[{"identifier":"runtime.iOS-27-0","name":"iOS 27.0","version":"27.0","isAvailable":true},{"identifier":"runtime.iOS-27-10","name":"iOS 27.10","version":"27.10","isAvailable":true},{"identifier":"runtime.iOS-27-2","name":"iOS 27.2","version":"27.2","isAvailable":true}]}
                """)
            case ("simctl", "list"):
                return ProcessOutput(stdout: #"{"devices":{}}"#)
            case ("simctl", "create"):
                return ProcessOutput(stdout: "NEW-UDID\n")
            case ("xcresulttool", "export"):
                let folder = value(after: "--output-path")
                try files.write(Data((image == nil ? "[]" : Self.manifest).utf8), to: folder.appending(path: "manifest.json"))
                
                if let image {
                    try files.write(image, to: folder.appending(path: "land.png"))
                }
                
                return ProcessOutput()
            default:
                return ProcessOutput(stdout: "{}")
            }
        }
    }
    
    private func link(_ more: String...) async -> CommandHarness.Output {
        await harness.run(["capture", "link", "--xcode", "/Apps/App", "-p", harness.path] + more)
    }
    
    private func makeLinkedProject(_ devices: String...) async throws {
        try installTools()
        await harness.run(["project", "new", harness.path] + devices.flatMap { ["--device", $0] })
        await harness.edit("slide", "add", "--title", "Land")
        await harness.edit("slide", "capture-key", "1", "land")
        #expect(await link("--simulator", "iphone=iPhone 17 Pro Max").status == .success)
    }
    
    // MARK: - Linking
    
    @Test func schemesShowWhatTheyTest() async throws {
        try installTools()
        let output = await harness.run("capture", "schemes", "/Apps/App", "--json")
        #expect(output.json["data"]?["schemes"]?[1]?["testTargets"]?[0]?.stringValue == "AppScreenshots")
        #expect(await harness.run("capture", "schemes", "/Apps/Nothing").status == .notFound)
    }
    
    @Test func linkingNeedsOnlyTheProjectWhenTheSchemeIsClear() async throws {
        try await makeLinkedProject("iphone")
        let link = try #require(try harness.project().appLink)
        
        #expect(link.scheme == "AppScreenshots")
        #expect(link.testTarget == "AppScreenshots")
        // The newest system, counting 27.10 as newer than 27.2.
        #expect(link.simulators[.phone] == SimulatorSpec(deviceType: "type.iPhone-17-Pro-Max", runtime: "runtime.iOS-27-10"))
        
        await harness.edit("capture", "link", "--simulator", "iphone=iPhone 17 Pro Max@27.2", "--no-status-bar")
        #expect(try harness.project().appLink?.simulators[.phone]?.runtime == "runtime.iOS-27-2")
        #expect(try harness.project().appLink?.overridesStatusBar == false)
        
        await harness.edit("capture", "link", "--unlink")
        #expect(try harness.project().appLink == nil)
    }
    
    @Test func aMismatchedLinkIsRefused() async throws {
        try installTools()
        await harness.makeProject("iphone")
        let output = await link("--scheme", "App", "--test-target", "AppScreenshots")
        
        #expect(output.status == .invalid)
        #expect(output.errors.contains("The App scheme doesn't test AppScreenshots"))
        #expect(try harness.project().appLink == nil)
        #expect(await link("--scheme", "Nope").status == .notFound)
        #expect(await link("--simulator", "iphone=iPad Pro 13-inch (M5)").status == .notFound)
    }
    
    // MARK: - Running
    
    @Test func aRunImportsItsCaptures() async throws {
        try await makeLinkedProject("iphone")
        let output = await harness.run("capture", "run", "-p", harness.path, "--json")
        
        #expect(output.status == .success, "\(output.text)")
        #expect(output.json["data"]?["captures"]?[0]?["key"]?.stringValue == "land")
        
        let record = try #require(try harness.contents().captures.records.values.first)
        #expect(record.source == .runner)
        #expect(record.testIdentifier == "Shots/testLand()")
        
        // Progress is a JSON object on every line of standard error.
        let events = output.errors.split(separator: "\n").map { try? JSONDecoder().decode(JSONValue.self, from: Data($0.utf8)) }
        #expect(events.map { $0?["event"]?.stringValue } == ["building", "preparing", "capturing", "saved"])
        
        let test = try #require(harness.processes.commands.first { $0.arguments.contains("test-without-building") })
        #expect(test.arguments.contains("-only-testing:AppScreenshots"))
    }
    
    @Test func oneSlideRunsOnlyItsTest() async throws {
        try await makeLinkedProject("iphone")
        #expect(await harness.run("capture", "run", "--slide", "1", "-p", harness.path).status == .invalid)
        
        await harness.run("capture", "run", "-p", harness.path)
        let output = await harness.run("capture", "run", "--slide", "1", "-p", harness.path)
        #expect(output.status == .success, "\(output.text)")
        #expect(harness.processes.commands.last { $0.arguments.contains("test-without-building") }?.arguments.last == "-only-testing:AppScreenshots/Shots/testLand")
    }
    
    @Test func missingCapturesFailTheRun() async throws {
        try await makeLinkedProject("iphone")
        try installTools(attaching: nil)
        let output = await harness.run("capture", "run", "-p", harness.path, "--json")
        
        #expect(output.status == .failure)
        #expect(output.json["data"]?["failures"]?[0]?["key"]?.stringValue == "land")
    }
    
    @Test func aFailedBuildSaysWhy() async throws {
        try await makeLinkedProject("iphone")
        try installTools(buildSucceeds: false)
        let output = await harness.run("capture", "run", "-p", harness.path)
        
        #expect(output.status == .failure)
        #expect(output.errors.contains("no such module 'Maps'"))
    }
    
    @Test func everyDeviceNeedsASimulator() async throws {
        try await makeLinkedProject("iphone", "ipad")
        let output = await harness.run("capture", "run", "-p", harness.path)
        
        #expect(output.status == .invalid)
        #expect(output.errors.contains("iPad"))
        #expect(!harness.processes.commands.contains { $0.arguments.contains("build-for-testing") })
        #expect(await harness.run("capture", "run", "--device", "iphone", "-p", harness.path).status == .success)
    }
    
    @Test func theDuosInnerDisplayNeedsAPerson() async throws {
        try installTools()
        await harness.makeProject("iphone", "duo-inner")
        await harness.edit("slide", "add", "--title", "Land")
        await harness.edit("slide", "capture-key", "1", "land")
        #expect(await link("--simulator", "iphone=iPhone 17 Pro Max", "--simulator", "duo-inner=iPhone 17 Pro Max").status == .success)
        
        #expect(await harness.run("capture", "run", "--device", "duo-inner", "-p", harness.path).status == .needsPerson)
        
        let output = await harness.run("capture", "run", "-p", harness.path)
        #expect(output.status == .success, "\(output.text)")
        #expect(output.errors.contains("inner display was skipped"))
    }
}

/// The library's template sets and bezels.
@MainActor
@Suite(.dependencies)
struct LibraryCommandTests {
    private let harness = CommandHarness()
    private let page = #"<a href="https://devimages-cdn.apple.com/design/resources/download/Bezel-iPhone-17.dmg">iPhone 17</a>"#
    private let license = """
    <?xml version="1.0" encoding="UTF-8"?><plist version="1.0"><dict><key>TEXT</key><array><dict><key>Name</key><string>English</string><key>Data</key><data>QmUgbmljZS4=</data></dict></array></dict></plist>
    """
    
    /// A frame with a transparent screen in it.
    private func bezel() -> Data {
        let context = CGContext(data: nil, width: 120, height: 240, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(CGColor(gray: 0.1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 120, height: 240))
        context.clear(CGRect(x: 10, y: 10, width: 100, height: 220))
        return context.makeImage()!.pngData()!
    }
    
    @Test func savedTemplateSetsAreListed() async throws {
        await harness.makeProject()
        #expect(await harness.run("library", "list").text.contains("No template sets yet."))
        await harness.edit("style", "save")
        let sets = await harness.run("library", "list", "--json").json["data"]?["templateSets"]
        #expect(try sets?[0]?["name"]?.stringValue == harness.project().style.name)
    }
    
    @Test func bezelsAreImportedChosenAndRemoved() async throws {
        try harness.files.write(bezel(), to: URL(filePath: "/work/Silver.png"))
        let imported = await harness.run("bezel", "import", "/work/Silver.png", "--device", "iphone", "--model", "iPhone 17", "--color", "Silver", "--json")
        let id = try #require(imported.json["data"]?["bezel"]?["id"]?.stringValue, "\(imported.text)")
        
        #expect(await harness.run("bezel", "default", "iphone", id).status == .success)
        #expect(await harness.run("bezel", "default", "ipad", id).status == .invalid)
        #expect(await harness.run("bezel", "list", "--device", "iphone").text.contains("(default)"))
        
        #expect(await harness.run("bezel", "remove", id).status == .usage)
        #expect(await harness.run("bezel", "remove", id, "--yes").status == .success)
        #expect(await harness.run("bezel", "list", "--json").json["data"]?["bezels"]?[0] == nil)
    }
    
    @Test func applesBezelsAreListed() async {
        harness.downloads = FakeBezelDownloads(html: page)
        let output = await harness.run("bezel", "available")
        #expect(output.text.contains("iPhone 17"), "\(output.errors)")
    }
    
    /// Nothing but a person's typed answer ever agrees to Apple's license.
    @Test(arguments: [nil, "", "y", "yes", "no"])
    func theLicenseIsNeverAgreedToForAPerson(answer: String?) async {
        let license = license
        harness.downloads = FakeBezelDownloads(html: page)
        harness.processes = FakeProcessRunner { $0.arguments.contains("udifderez") ? ProcessOutput(stdout: license) : ProcessOutput() }
        harness.answer = answer
        let output = await harness.run("bezel", "install", "iPhone 17")
        
        #expect(output.status == (answer == nil ? .needsPerson : .failure))
        #expect(!harness.processes.commands.contains { $0.arguments.joined(separator: " ").contains("attach") })
        
        if answer == nil {
            #expect(harness.downloads.downloaded.isEmpty)
        } else {
            #expect(output.errors.contains("Be nice."))
        }
    }
    
    @Test func agreeingMountsTheImage() async {
        let license = license
        harness.downloads = FakeBezelDownloads(html: page)
        harness.processes = FakeProcessRunner { $0.arguments.contains("udifderez") ? ProcessOutput(stdout: license) : ProcessOutput(exitCode: 1, stderr: "not a disk image") }
        harness.answer = "agree"
        let output = await harness.run("bezel", "install", "iPhone 17")
        
        #expect(output.errors.contains("not a disk image"))
        #expect(harness.processes.commands.contains { $0.arguments.joined(separator: " ").contains("attach") })
    }
}
