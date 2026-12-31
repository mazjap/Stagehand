#if os(macOS)
import Foundation

enum Paths {
    /// A path typed in a shell: `~` is the home folder, and anything relative is from the working directory.
    static func url(_ path: String) -> URL {
        URL(filePath: (path as NSString).expandingTildeInPath).standardizedFileURL
    }
}

extension URL {
    var plainPath: String {
        path(percentEncoded: false)
    }
}
#endif
