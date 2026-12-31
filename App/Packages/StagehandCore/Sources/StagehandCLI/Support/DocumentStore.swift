#if os(macOS)
import CryptoKit
import Dependencies
import Foundation
import StagehandCore

/// A document's contents, with what's needed to notice that it changed since.
struct LoadedDocument: Sendable {
    var contents: ProjectContents
    var kind: DocumentKind
    var revision: String
}

/// Where a command reads a document from and saves it to.
@MainActor
protocol DocumentStore {
    func load() async throws -> LoadedDocument
    
    /// Saves the contents, or throws a `conflict` when the document isn't at `revision` anymore.
    func save(_ contents: ProjectContents, kind: DocumentKind, replacing revision: String, name: String) async throws
}

/// A document on disk. It's replaced whole, in one step, and only if nothing else changed it in the meantime.
@MainActor
struct FileDocumentStore: DocumentStore {
    let url: URL
    @Dependency(\.fileManager) private var fileManager
    
    init(url: URL) {
        self.url = url
    }
    
    // MARK: - Functions
    
    func load() throws -> LoadedDocument {
        let kind = try Self.kind(of: url)
        
        guard fileManager.isDirectory(at: url) else {
            throw CommandError(.notFound, "There's no Stagehand document at \(url.plainPath).", hint: "Make one with `stagehand project new <path>`.")
        }
        
        let files = try fileManager.packageFiles(in: url)
        let contents = switch kind {
        case .project: try ProjectPackage.read(FileWrapper(packageFiles: files))
        case .style: try StylePackage.read(files: files)
        }
        
        return LoadedDocument(contents: contents, kind: kind, revision: Self.revision(of: files))
    }
    
    func save(_ contents: ProjectContents, kind: DocumentKind, replacing revision: String, name: String) throws {
        try write(contents, kind: kind) {
            guard fileManager.isDirectory(at: url), try Self.revision(of: fileManager.packageFiles(in: url)) == revision else {
                throw CommandError(.conflict, "\(url.lastPathComponent) changed while this command was running, so nothing was saved.", hint: "Run the command again.")
            }
        }
    }
    
    /// Saves a new document, which can't already exist.
    func create(_ contents: ProjectContents) throws {
        let kind = try Self.kind(of: url)
        
        try write(contents, kind: kind) {
            if fileManager.fileExists(at: url) {
                throw CommandError(.invalid, "\(url.plainPath) already exists.", hint: "Choose another path. Stagehand never overwrites a document with a new one.")
            }
        }
    }
    
    // MARK: - Helpers
    
    static func kind(of url: URL) throws -> DocumentKind {
        switch url.pathExtension {
        case "stagehand": .project
        case "stagehandstyle": .style
        default: throw CommandError(.usage, "\(url.lastPathComponent) isn't a Stagehand document.", hint: "Projects end in .stagehand, and template sets in .stagehandstyle.")
        }
    }
    
    private func write(_ contents: ProjectContents, kind: DocumentKind, validating validate: () throws -> Void) throws {
        try validate()
        
        let files = switch kind {
        case .project: try ProjectPackage.write(contents, previous: nil).packageFiles
        case .style: try StylePackage.files(contents)
        }
        
        // Written beside the document (the same volume), so the last step is a rename.
        let temporary = url.deletingLastPathComponent().appending(path: ".\(url.lastPathComponent).\(UUID().uuidString)", directoryHint: .isDirectory)
        
        do {
            for (path, data) in files {
                try fileManager.write(data, to: temporary.appending(path: path))
            }
            
            try fileManager.replaceItem(at: url, with: temporary, validating: validate)
        } catch {
            try? fileManager.removeItem(at: temporary)
            throw error
        }
    }
    
    static func revision(of files: [String: Data]) -> String {
        var hash = SHA256()
        
        for (path, data) in files.sorted(by: { $0.key < $1.key }) {
            hash.update(data: Data("\(path)\0\(data.count)\0".utf8))
            hash.update(data: data)
        }
        
        return hash.finalize().map { String(format: "%02x", $0) }.joined()
    }
}

extension FileManagerProvider {
    /// Every file in a package, by relative path.
    func packageFiles(in folder: URL, prefix: String = "") throws -> [String: Data] {
        var files: [String: Data] = [:]
        
        for child in try contentsOfDirectory(at: folder) {
            let path = prefix + child.lastPathComponent
            
            if isDirectory(at: child) {
                files.merge(try packageFiles(in: child, prefix: path + "/")) { $1 }
            } else {
                files[path] = try read(child)
            }
        }
        
        return files
    }
}
#endif
