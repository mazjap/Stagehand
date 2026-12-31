#if os(macOS)
import Foundation

/// A Unix socket that carries one message each way. Every call blocks, so none runs on the main actor.
///
/// The sockets are in a folder only the user can open, one per running app, named by its process ID.
struct LocalSocket: ~Copyable {
    struct Failure: Error {
        var code: Int32
    }
    
    private let descriptor: Int32
    
    private init(descriptor: Int32) {
        self.descriptor = descriptor
    }
    
    private init() throws {
        descriptor = socket(AF_UNIX, SOCK_STREAM, 0)
        
        guard descriptor >= 0 else {
            throw Failure(code: errno)
        }
        
        // A peer that goes away is an error to handle, not a signal that ends the process.
        var isOn: Int32 = 1
        setsockopt(descriptor, SOL_SOCKET, SO_NOSIGPIPE, &isOn, socklen_t(MemoryLayout<Int32>.size))
    }
    
    deinit {
        close(descriptor)
    }
    
    // MARK: - Folder
    
    static var defaultFolder: URL {
        URL.cachesDirectory.appending(path: "com.mazjap.Stagehand/live", directoryHint: .isDirectory)
    }
    
    static func url(for process: pid_t, in folder: URL) -> URL {
        folder.appending(path: "\(process).sock")
    }
    
    /// Removes the sockets of apps that quit, which the system leaves behind.
    static func removeAbandoned(in folder: URL) {
        for url in (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [] where url.pathExtension == "sock" {
            if let process = pid_t(url.deletingPathExtension().lastPathComponent), process > 0, kill(process, 0) != 0, errno == ESRCH {
                try? FileManager.default.removeItem(at: url)
            }
        }
    }
    
    // MARK: - Connecting
    
    /// Listens at a path, which only the current user can connect to.
    static func listen(at url: URL) throws -> LocalSocket {
        let folder = url.deletingLastPathComponent().path(percentEncoded: false)
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        
        // The folder may be from before, so its permissions are set again.
        guard chmod(folder, 0o700) == 0 else {
            throw Failure(code: errno)
        }
        
        let path = url.path(percentEncoded: false)
        unlink(path)
        
        let socket = try LocalSocket()
        try check(try withAddress(path) { bind(socket.descriptor, $0, $1) })
        try check(chmod(path, 0o600))
        try check(Darwin.listen(socket.descriptor, 8))
        return socket
    }
    
    static func connect(to url: URL, timeout: Int) throws -> LocalSocket {
        let socket = try LocalSocket()
        socket.setTimeout(timeout)
        try check(try withAddress(url.path(percentEncoded: false)) { Darwin.connect(socket.descriptor, $0, $1) })
        return socket
    }
    
    /// Waits for a connection from the same user. It throws once the listening socket is shut down.
    func accept(timeout: Int) throws -> LocalSocket? {
        let accepted = Darwin.accept(descriptor, nil, nil)
        
        guard accepted >= 0 else {
            if errno == EINTR || errno == ECONNABORTED {
                return nil
            }
            
            throw Failure(code: errno)
        }
        
        let connection = LocalSocket(descriptor: accepted)
        var isOn: Int32 = 1
        setsockopt(accepted, SOL_SOCKET, SO_NOSIGPIPE, &isOn, socklen_t(MemoryLayout<Int32>.size))
        connection.setTimeout(timeout)
        
        var user = uid_t()
        var group = gid_t()
        
        guard getpeereid(accepted, &user, &group) == 0, user == getuid() else {
            return nil
        }
        
        return connection
    }
    
    private func setTimeout(_ seconds: Int) {
        var time = timeval(tv_sec: seconds, tv_usec: 0)
        setsockopt(descriptor, SOL_SOCKET, SO_RCVTIMEO, &time, socklen_t(MemoryLayout<timeval>.size))
        setsockopt(descriptor, SOL_SOCKET, SO_SNDTIMEO, &time, socklen_t(MemoryLayout<timeval>.size))
    }
    
    // MARK: - Messages
    
    /// Sends a message and says it's complete.
    func send(_ message: some Encodable) throws {
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        let data = try encoder.encode(message)
        
        try data.withUnsafeBytes { buffer in
            var sent = 0
            
            while sent < buffer.count {
                let count = write(descriptor, buffer.baseAddress! + sent, buffer.count - sent)
                
                if count < 0 && errno == EINTR { continue }
                guard count > 0 else { throw Failure(code: errno) }
                sent += count
            }
        }
        
        shutdown(descriptor, SHUT_WR)
    }
    
    /// Reads a message, up to the end of what the other side sends.
    func receive<Message: Decodable>(_ type: Message.Type) throws -> Message {
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 1 << 16)
        
        while true {
            let count = read(descriptor, &buffer, buffer.count)
            
            if count < 0 && errno == EINTR { continue }
            guard count >= 0 else { throw Failure(code: errno) }
            guard count > 0 else { break }
            data.append(contentsOf: buffer[0..<count])
        }
        
        return try PropertyListDecoder().decode(type, from: data)
    }
    
    // MARK: - Helpers
    
    private static func check(_ result: Int32) throws {
        guard result == 0 else {
            throw Failure(code: errno)
        }
    }
    
    private static func withAddress(_ path: String, _ body: (UnsafePointer<sockaddr>, socklen_t) -> Int32) throws -> Int32 {
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(path.utf8)
        
        // The system allows 104 bytes, with the zero at the end.
        guard bytes.count < MemoryLayout.size(ofValue: address.sun_path) else {
            throw Failure(code: ENAMETOOLONG)
        }
        
        withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: bytes) }
        
        return withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { body($0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
    }
}
#endif
