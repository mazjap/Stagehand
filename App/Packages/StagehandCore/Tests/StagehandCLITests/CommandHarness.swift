import CoreGraphics
import Dependencies
import Foundation
import ImageIO
@testable import StagehandCLI
@testable import StagehandCore
import StagehandModel
import Testing

// Testing and StagehandCore have types with these names too.
typealias ExitStatus = StagehandCLI.ExitStatus
typealias JSONValue = StagehandCLI.JSONValue

/// Runs commands in process, over an in-memory file system and library.
@MainActor
final class CommandHarness {
    struct Output {
        var status: ExitStatus
        var text: String
        var errors: String
        
        /// The `--json` envelope.
        var json: JSONValue
    }
    
    /// Collects what a command prints, from any thread.
    private final class Capture: @unchecked Sendable {
        private let lock = NSLock()
        private var stored = (text: "", errors: "")
        
        var value: (text: String, errors: String) {
            lock.withLock { stored }
        }
        
        func write(_ text: String) {
            lock.withLock { stored.text += text }
        }
        
        func writeError(_ text: String) {
            lock.withLock { stored.errors += text }
        }
    }
    
    let files: any FileManagerProvider
    let projectURL = URL(filePath: "/work/Shots.stagehand", directoryHint: .isDirectory)
    
    /// What a person types when asked, or `nil` when there's no terminal.
    var answer: String?
    
    /// How commands reach the app. By default, it has nothing open.
    var live: any LiveEditProvider = NoLiveEditing()
    
    /// Answers the tools commands launch, like `xcodebuild`.
    var processes = FakeProcessRunner()
    var downloads = FakeBezelDownloads()
    var keychain = InMemoryKeychain()
    
    /// App Store Connect. Without one, reaching it stops the test.
    var appStoreConnect: (any AppStoreConnectProvider)?
    
    init(files: any FileManagerProvider = InMemoryFileManager()) {
        self.files = files
    }
    
    var path: String {
        projectURL.plainPath
    }
    
    /// Runs a command as typed.
    @discardableResult
    func run(_ arguments: String...) async -> Output {
        await run(arguments)
    }
    
    func run(_ arguments: [String]) async -> Output {
        let capture = Capture()
        let answer = answer
        let io = CommandIO(write: capture.write, writeError: capture.writeError, ask: { _ in answer }, isInteractive: answer != nil)
        
        let status = await withDependencies {
            $0.fileManager = files
            $0.liveEditing = live
            $0.processRunner = processes
            $0.bezelDownloads = downloads
            $0.keychain = keychain
            
            if let appStoreConnect {
                $0.appStoreConnect = AppStoreConnectFactory { _ in appStoreConnect }
            }
            $0.ubiquity = FixedUbiquity(url: URL(filePath: "/library", directoryHint: .isDirectory))
        } operation: {
            // The runner takes its process runner and file system from the dependencies where it's made.
            await withDependencies {
                $0.captureRunner = CaptureRunner()
            } operation: {
                await CommandIO.$current.withValue(io) { await CommandLineTool.run(arguments) }
            }
        }
        
        let output = capture.value
        let json = arguments.contains("--json") ? try? JSONDecoder().decode(JSONValue.self, from: Data(output.text.utf8)) : nil
        return Output(status: status, text: output.text, errors: output.errors, json: json ?? .null)
    }
    
    /// Runs a command on the project with `--json`, and expects it to work.
    @discardableResult
    func edit(_ arguments: String..., sourceLocation: SourceLocation = #_sourceLocation) async -> JSONValue {
        let output = await run(arguments + ["-p", path, "--json"])
        #expect(output.status == .success, "\(output.text)", sourceLocation: sourceLocation)
        return output.json["data"] ?? .null
    }
    
    /// Makes the project from a starter, for iPhone and iPad unless told otherwise.
    func makeProject(_ devices: String...) async {
        let devices = devices.isEmpty ? ["iphone", "ipad"] : devices
        let output = await run(["project", "new", path] + devices.flatMap { ["--device", $0] })
        #expect(output.status == .success, "\(output.errors)")
    }
    
    /// Saves contents as the project.
    func save(_ contents: ProjectContents) throws {
        try withDependencies {
            $0.fileManager = files
        } operation: {
            try FileDocumentStore(url: projectURL).create(contents)
        }
    }
    
    func contents() throws -> ProjectContents {
        try withDependencies {
            $0.fileManager = files
        } operation: {
            try FileDocumentStore(url: projectURL).load().contents
        }
    }
    
    func project() throws -> Project {
        try contents().project
    }
    
    /// The package's bytes, to check nothing touched it.
    func bytes() throws -> [String: Data] {
        try files.packageFiles(in: projectURL)
    }
    
    /// A PNG of one color.
    static func png(width: Int, height: Int) -> Data {
        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        context.setFillColor(CGColor(srgbRed: 0.2, green: 0.5, blue: 0.8, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()!.pngData()!
    }
    
    /// The most any channel of any pixel differs between two images, or `nil` if their sizes do.
    static func largestDifference(_ first: Data, _ second: Data) -> Int? {
        guard first != second else {
            return 0
        }
        
        guard let first = pixels(of: first), let second = pixels(of: second), first.width == second.width, first.bytes.count == second.bytes.count else {
            return nil
        }
        
        // Plain pointers and a loop: these are 15 million bytes, and tests aren't optimized.
        return first.bytes.withUnsafeBufferPointer { a in
            second.bytes.withUnsafeBufferPointer { b in
                var largest = 0
                var index = 0
                
                while index < a.count {
                    let difference = Int(a[index]) - Int(b[index])
                    if difference > largest { largest = difference } else if -difference > largest { largest = -difference }
                    index += 1
                }
                
                return largest
            }
        }
    }
    
    private static func pixels(of data: Data) -> (width: Int, bytes: [UInt8])? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil), let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            return nil
        }
        
        var bytes = [UInt8](repeating: 0, count: image.width * image.height * 4)
        let isDrawn = bytes.withUnsafeMutableBytes { buffer in
            let context = CGContext(data: buffer.baseAddress, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
            context?.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
            return context != nil
        }
        return isDrawn ? (image.width, bytes) : nil
    }
}
