import DependenciesTestSupport
import Foundation
@testable import StagehandCore
import Testing

@MainActor
@Suite(.dependencies)
struct LibraryDownloadTests {
    /// Records the order of downloads and reads, over an in-memory file system.
    private final class RecordingFileManager: FileManagerProvider, @unchecked Sendable {
        private let files = InMemoryFileManager()
        private let lock = NSLock()
        private var recorded: [String] = []
        
        var events: [String] {
            lock.withLock { recorded }
        }
        
        private func record(_ event: String) {
            lock.withLock { recorded.append(event) }
        }
        
        func fileExists(at url: URL) -> Bool { files.fileExists(at: url) }
        func isDirectory(at url: URL) -> Bool { files.isDirectory(at: url) }
        func contentsOfDirectory(at url: URL) throws -> [URL] { try files.contentsOfDirectory(at: url) }
        func createDirectory(at url: URL) throws { try files.createDirectory(at: url) }
        func write(_ data: Data, to url: URL) throws { try files.write(data, to: url) }
        func copyItem(at source: URL, to destination: URL) throws { try files.copyItem(at: source, to: destination) }
        func removeItem(at url: URL) throws { try files.removeItem(at: url) }
        
        func read(_ url: URL) throws -> Data {
            record("read")
            return try files.read(url)
        }
        
        func startDownloading(_ urls: [URL]) {
            record("download " + urls.map(\.lastPathComponent).sorted().joined(separator: " "))
        }
    }
    
    private let library = URL(filePath: "/Library", directoryHint: .isDirectory)
    
    /// Regression test: with the library's files removed from the Mac by iCloud, each bezel's JSON was downloaded only
    /// when its turn to be read came, so loading over a hundred took minutes. They're all asked for before the first
    /// read, and the images (which are large) aren't.
    @Test
    func bezelMetadataDownloadsTogetherBeforeItsRead() throws {
        let files = RecordingFileManager()
        
        for name in ["a.json", "a.png", "b.json", "b.png"] {
            try files.write(Data("{}".utf8), to: library.appending(path: "Bezels/\(name)"))
        }
        
        _ = BezelLibrary(libraryURL: library, fileManager: files).load()
        
        #expect(files.events.first == "download a.json b.json")
        #expect(files.events.filter { $0.hasPrefix("download") }.count == 1)
        #expect(files.events.contains("read"))
    }
    
    /// Regression test: the same for the library's template sets.
    @Test
    func templateSetsDownloadTogetherBeforeTheyreRead() throws {
        let files = RecordingFileManager()
        
        for name in ["One", "Two"] {
            try files.write(Data("{}".utf8), to: library.appending(path: "Styles/\(name).stagehandstyle/style.json"))
        }
        
        _ = StyleLibrary(libraryURL: library, fileManager: files).list()
        
        #expect(files.events.first == "download style.json style.json")
    }
}
