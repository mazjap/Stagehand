#if os(macOS)
import Foundation

/// What the `stagehand` command asks the running app. One request and one reply per connection, each a binary
/// property list, whose end is the end of the stream.
enum LiveEditRequest: Codable, Sendable {
    /// The document's contents, if the app has it open.
    case checkOut(path: String)
    
    /// New contents for a document, made from a checkout: the files that changed since, and the ones that are gone.
    case commit(path: String, checkout: UUID, name: String, changed: [String: Data], removed: [String])
}

enum LiveEditReply: Codable, Sendable {
    case notOpen
    case checkedOut(checkout: UUID, isStyle: Bool, files: [String: Data])
    case committed
    
    /// The document changed since the checkout.
    case stale
    
    /// The document is open, but can't be edited now.
    case refused(String)
}

public enum LiveEditError: Error, Equatable, LocalizedError {
    /// The app is running, but can't be asked what it has open.
    case notAnswering
    case stale
    case refused(String)
    
    public var errorDescription: String? {
        switch self {
        case .notAnswering: "Stagehand is open, but didn't answer, so this document may have unsaved changes in it."
        case .stale: "The document changed in Stagehand."
        case let .refused(reason): reason
        }
    }
}

extension ProjectContents {
    /// The document's files as they'd be saved, by relative path.
    func packageFiles(kind: DocumentKind) throws -> [String: Data] {
        switch kind {
        case .project: try ProjectPackage.write(self, previous: nil).packageFiles
        case .style: try StylePackage.files(self)
        }
    }
    
    init(packageFiles files: [String: Data], kind: DocumentKind) throws(DocumentError) {
        self = switch kind {
        case .project: try ProjectPackage.read(FileWrapper(packageFiles: files))
        case .style: try StylePackage.read(files: files)
        }
    }
}

extension URL {
    /// The same path however the file was reached: through links, in another case, or relative.
    var canonicalDocumentPath: String {
        let path = (try? resourceValues(forKeys: [.canonicalPathKey]))?.canonicalPath ?? standardizedFileURL.resolvingSymlinksInPath().path(percentEncoded: false)
        return path.count > 1 && path.hasSuffix("/") ? String(path.dropLast()) : path
    }
}
#endif
