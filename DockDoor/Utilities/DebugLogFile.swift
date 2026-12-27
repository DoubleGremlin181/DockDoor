import Foundation

/// An append-only log file capped in size: when it outgrows `maxBytes` it is
/// renamed to `<name>.1` (replacing the previous one) and started afresh, so
/// a log left on for weeks stays small enough to share.
final class DebugLogFile {
    let url: URL
    let maxBytes: Int
    private var handle: FileHandle?
    private var size = 0

    var previousURL: URL {
        url.appendingPathExtension("1")
    }

    init(url: URL, maxBytes: Int) {
        self.url = url
        self.maxBytes = maxBytes
    }

    deinit {
        try? handle?.close()
    }

    func append(_ line: String) {
        let data = Data((line + "\n").utf8)
        if size + data.count > maxBytes, size > 0 {
            rotate()
        }
        guard let handle = openHandle() else { return }
        handle.write(data)
        size += data.count
    }

    /// Closes the file and deletes it along with the rotated one.
    func clear() {
        try? handle?.close()
        handle = nil
        size = 0
        try? FileManager.default.removeItem(at: url)
        try? FileManager.default.removeItem(at: previousURL)
    }

    /// The newest `limit` bytes across the rotated and current files, cut at a line start.
    func tail(limit: Int) -> String {
        try? handle?.synchronize()
        var data = Data()
        for file in [previousURL, url] {
            if let contents = try? Data(contentsOf: file) {
                data.append(contents)
            }
        }
        if data.count > limit {
            data = data.suffix(limit)
            if let newline = data.firstIndex(of: UInt8(ascii: "\n")) {
                data = data.suffix(from: data.index(after: newline))
            }
        }
        return String(decoding: data, as: UTF8.self)
    }

    private func rotate() {
        try? handle?.close()
        handle = nil
        size = 0
        try? FileManager.default.removeItem(at: previousURL)
        try? FileManager.default.moveItem(at: url, to: previousURL)
    }

    private func openHandle() -> FileHandle? {
        if let handle { return handle }
        let manager = FileManager.default
        try? manager.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if !manager.fileExists(atPath: url.path) {
            manager.createFile(atPath: url.path, contents: nil)
        }
        guard let opened = try? FileHandle(forWritingTo: url) else { return nil }
        size = Int(opened.seekToEndOfFile())
        handle = opened
        return opened
    }
}
