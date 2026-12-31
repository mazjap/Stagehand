#if os(macOS)
import AppKit
import Foundation
import os

/// Lets the `stagehand` command edit the documents the app has open, as if the user had: each command is one undo step.
///
/// A command checks out the document's contents (unsaved changes included), edits them on its own, and commits the
/// result. A commit made from contents the document no longer has is refused, so nothing the user did is lost.
@MainActor
public final class LiveEditServer {
    public static let shared = LiveEditServer()
    
    private struct Weak {
        weak var coordinator: ProjectCoordinator?
    }
    
    private struct Checkout {
        var id: UUID
        var path: String
        var contents: ProjectContents
    }
    
    /// How many checkouts are kept to compare commits against. A command holds one for a moment.
    private static let checkoutLimit = 8
    
    private var editors: [Weak] = []
    private var checkouts: [Checkout] = []
    private var isRunning = false
    
    /// The documents that are really open. An editor can outlive its window for a while, and an edit made to one that's
    /// closed would be lost.
    private let openDocuments: () -> [URL]
    
    private let fileURL: (ProjectCoordinator) -> URL?
    
    init(
        openDocuments: @escaping () -> [URL] = { NSDocumentController.shared.documents.compactMap(\.fileURL) },
        fileURL: @escaping (ProjectCoordinator) -> URL? = { $0.document.fileConfiguration?.fileURL }
    ) {
        self.openDocuments = openDocuments
        self.fileURL = fileURL
    }
    
    // MARK: - Functions
    
    /// Makes an editor's document available to commands, and starts listening with the first one.
    public func register(_ coordinator: ProjectCoordinator) {
        add(coordinator)
        start()
    }
    
    /// Registers without listening, for tests.
    func add(_ coordinator: ProjectCoordinator) {
        editors.removeAll { $0.coordinator == nil || $0.coordinator === coordinator }
        editors.append(Weak(coordinator: coordinator))
    }
    
    /// Starts listening. The app does this at launch, so a command can tell that it's running and what it has open.
    public func start() {
        guard !isRunning else {
            return
        }
        
        isRunning = true
        LocalSocket.removeAbandoned(in: LocalSocket.defaultFolder)
        let url = LocalSocket.url(for: getpid(), in: LocalSocket.defaultFolder)
        
        do {
            try Self.listen(at: url) { [weak self] request in
                await self?.reply(to: request) ?? .refused("Stagehand is quitting.")
            }
        } catch {
            Logger.live.error("Couldn't listen for the stagehand command: \(String(describing: error), privacy: .public)")
        }
    }
    
    /// Answers requests at a path on a thread of its own, until the process ends.
    nonisolated static func listen(at url: URL, reply: @escaping @Sendable (LiveEditRequest) async -> LiveEditReply) throws {
        let listener = try LocalSocket.listen(at: url)
        let box = SocketBox(listener)
        
        Thread.detachNewThread {
            box.acceptAll { connection in
                let connection = SocketBox(connection)
                
                // Reading blocks, so it's kept off Swift's own threads.
                DispatchQueue.global(qos: .userInitiated).async {
                    guard let request = connection.receive(LiveEditRequest.self) else {
                        return
                    }
                    
                    Task {
                        let answer = await reply(request)
                        DispatchQueue.global(qos: .userInitiated).async { connection.send(answer) }
                    }
                }
            }
        }
    }
    
    func reply(to request: LiveEditRequest) -> LiveEditReply {
        switch request {
        case let .checkOut(path): checkOut(path)
        case let .commit(path, checkout, name, changed, removed): commit(path, checkout: checkout, name: name, changed: changed, removed: removed)
        }
    }
    
    // MARK: - Helpers
    
    private func checkOut(_ path: String) -> LiveEditReply {
        guard isOpen(path) else {
            return .notOpen
        }
        
        guard let editor = editor(for: path) else {
            return .refused("Stagehand is still opening this document. Try again in a moment.")
        }
        
        if let refusal = refusal(editor) {
            return .refused(refusal)
        }
        
        do {
            let contents = editor.document.contents
            let files = try contents.packageFiles(kind: editor.document.kind)
            let checkout = Checkout(id: UUID(), path: path, contents: contents)
            checkouts = checkouts.suffix(Self.checkoutLimit - 1) + [checkout]
            return .checkedOut(checkout: checkout.id, isStyle: editor.document.kind == .style, files: files)
        } catch {
            return .refused("Stagehand couldn't read the open document: \(error.localizedDescription)")
        }
    }
    
    private func commit(_ path: String, checkout id: UUID, name: String, changed: [String: Data], removed: [String]) -> LiveEditReply {
        guard let checkout = checkouts.first(where: { $0.id == id && $0.path == path }), isOpen(path), let editor = editor(for: path) else {
            return .stale
        }
        
        if let refusal = refusal(editor) {
            return .refused(refusal)
        }
        
        guard editor.document.contents == checkout.contents else {
            return .stale
        }
        
        do {
            let kind = editor.document.kind
            var files = try checkout.contents.packageFiles(kind: kind)
            removed.forEach { files[$0] = nil }
            files.merge(changed) { $1 }
            let contents = try ProjectContents(packageFiles: files, kind: kind)
            Self.asOneUndoStep(editor.undoManager) { editor.apply(contents, name: name) }
            checkouts.removeAll { $0.id == id }
            return .committed
        } catch {
            return .refused("Stagehand couldn't use the change: \(error.localizedDescription)")
        }
    }
    
    /// Runs an edit in an undo group of its own, and closes it.
    ///
    /// Undo managers close a group when the current event ends, and with the app in the background there's no event: the
    /// group stayed open, so the document never noticed the change (and never saved it), and later commands joined the
    /// same step.
    private static func asOneUndoStep(_ manager: UndoManager?, _ edit: () -> Void) {
        guard let manager else {
            edit()
            return
        }
        
        let groupsByEvent = manager.groupsByEvent
        
        // What the user did in this same event is a step of its own.
        while groupsByEvent && manager.groupingLevel > 0 {
            manager.endUndoGrouping()
        }
        
        manager.groupsByEvent = false
        manager.beginUndoGrouping()
        edit()
        manager.endUndoGrouping()
        manager.groupsByEvent = groupsByEvent
    }
    
    private func isOpen(_ path: String) -> Bool {
        openDocuments().contains { $0.canonicalDocumentPath == path }
    }
    
    private func editor(for path: String) -> ProjectCoordinator? {
        editors.lazy.compactMap(\.coordinator).last { fileURL($0)?.canonicalDocumentPath == path }
    }
    
    private func refusal(_ editor: ProjectCoordinator) -> String? {
        if editor.document.loadFailure != nil {
            "Stagehand has this document open, but couldn't read it."
        } else if editor.undoManager == nil {
            "Stagehand is still opening this document. Try again in a moment."
        } else if editor.canUndoGesture {
            "Something is being dragged in Stagehand. Try again in a moment."
        } else {
            nil
        }
    }
}

/// Holds a socket so it can move between threads. Only one uses it at a time.
private final class SocketBox: @unchecked Sendable {
    private let socket: LocalSocket
    
    init(_ socket: consuming LocalSocket) {
        self.socket = socket
    }
    
    func acceptAll(_ handle: (consuming LocalSocket) -> Void) {
        while true {
            do {
                if let connection = try socket.accept(timeout: 30) {
                    handle(connection)
                }
            } catch {
                Logger.live.error("Stopped listening for the stagehand command: \(String(describing: error), privacy: .public)")
                return
            }
        }
    }
    
    func receive<Message: Decodable>(_ type: Message.Type) -> Message? {
        try? socket.receive(type)
    }
    
    func send(_ message: some Encodable) {
        try? socket.send(message)
    }
}
#endif
