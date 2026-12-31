#if os(macOS)
import AppKit
import Dependencies
import Foundation

/// A document's contents from the app that has it open.
public struct LiveCheckout: Sendable {
    public var contents: ProjectContents
    public var kind: DocumentKind
    
    var id: UUID
    var path: String
    var socket: URL
    
    /// The files as they were sent, so a commit only sends back what changed.
    var files: [String: Data]
}

/// Edits documents through the running app. See ``LiveEditServer``.
public protocol LiveEditProvider: Sendable {
    /// The document as the app has it, or `nil` when it isn't open. Throws `notAnswering` when that can't be known.
    func checkOut(_ url: URL) async throws -> LiveCheckout?
    
    /// Replaces the open document's contents, as one undo step. Throws `stale` when it changed since the checkout.
    func commit(_ contents: ProjectContents, to checkout: LiveCheckout, name: String) async throws
}

public struct LiveEditClient: LiveEditProvider {
    private let folder: URL
    
    /// The processes that are the app, whether or not they listen.
    private let runningApps: @Sendable () async -> [pid_t]
    
    /// How long to wait for the app, which may be busy drawing.
    private let timeout: Int
    
    public init() {
        self.init(folder: LocalSocket.defaultFolder, timeout: 20) {
            await MainActor.run {
                NSRunningApplication.runningApplications(withBundleIdentifier: "com.mazjap.Stagehand")
                    // This command runs in the app's executable too, but never as a regular app.
                    .filter { $0.activationPolicy == .regular && $0.processIdentifier != getpid() && !$0.isTerminated }
                    .map(\.processIdentifier)
            }
        }
    }
    
    init(folder: URL, timeout: Int, runningApps: @escaping @Sendable () async -> [pid_t]) {
        self.folder = folder
        self.timeout = timeout
        self.runningApps = runningApps
    }
    
    // MARK: - Functions
    
    public func checkOut(_ url: URL) async throws -> LiveCheckout? {
        let path = url.canonicalDocumentPath
        
        for process in await runningApps() {
            let socket = LocalSocket.url(for: process, in: folder)
            
            switch try await send(.checkOut(path: path), to: socket) {
            case .notOpen:
                continue
            case let .checkedOut(id, isStyle, files):
                let kind = isStyle ? DocumentKind.style : .project
                return LiveCheckout(contents: try ProjectContents(packageFiles: files, kind: kind), kind: kind, id: id, path: path, socket: socket, files: files)
            case let .refused(reason):
                throw LiveEditError.refused(reason)
            case .committed, .stale:
                throw LiveEditError.notAnswering
            }
        }
        
        return nil
    }
    
    public func commit(_ contents: ProjectContents, to checkout: LiveCheckout, name: String) async throws {
        let files = try contents.packageFiles(kind: checkout.kind)
        let changed = files.filter { checkout.files[$0.key] != $0.value }
        let removed = checkout.files.keys.filter { files[$0] == nil }
        
        switch try await send(.commit(path: checkout.path, checkout: checkout.id, name: name, changed: changed, removed: removed), to: checkout.socket) {
        case .committed: return
        case .stale, .notOpen: throw LiveEditError.stale
        case let .refused(reason): throw LiveEditError.refused(reason)
        case .checkedOut: throw LiveEditError.notAnswering
        }
    }
    
    // MARK: - Helpers
    
    private func send(_ request: LiveEditRequest, to url: URL) async throws -> LiveEditReply {
        let timeout = timeout
        
        return try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                do {
                    let socket = try LocalSocket.connect(to: url, timeout: timeout)
                    try socket.send(request)
                    continuation.resume(returning: try socket.receive(LiveEditReply.self))
                } catch {
                    continuation.resume(throwing: LiveEditError.notAnswering)
                }
            }
        }
    }
}

/// For tests, and wherever no app can have a document open.
public struct NoLiveEditing: LiveEditProvider {
    public init() {}
    
    public func checkOut(_ url: URL) async throws -> LiveCheckout? {
        nil
    }
    
    public func commit(_ contents: ProjectContents, to checkout: LiveCheckout, name: String) async throws {
        throw LiveEditError.stale
    }
}

enum LiveEditProviderKey: DependencyKey {
    static let liveValue: any LiveEditProvider = LiveEditClient()
    static var testValue: any LiveEditProvider { NoLiveEditing() }
}

extension DependencyValues {
    public var liveEditing: any LiveEditProvider {
        get { self[LiveEditProviderKey.self] }
        set { self[LiveEditProviderKey.self] = newValue }
    }
}
#endif
