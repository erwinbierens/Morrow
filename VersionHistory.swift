import CryptoKit
import Foundation

struct HistorySnapshot: Identifiable {
    let url: URL
    let date: Date
    var id: String { url.lastPathComponent }
}

struct VersionHistoryStore {
    let root: URL
    private let fileManager = FileManager.default
    private let maximumSnapshots = 30

    init(root: URL? = nil) {
        let applicationSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        self.root = root ?? applicationSupport.appendingPathComponent("Morrow/History", isDirectory: true)
    }

    private func directory(for fileURL: URL) -> URL {
        let path = fileURL.standardizedFileURL.path
        let digest = SHA256.hash(data: Data(path.utf8)).map { String(format: "%02x", $0) }.joined()
        return root.appendingPathComponent(digest, isDirectory: true)
    }

    func snapshots(for fileURL: URL) throws -> [HistorySnapshot] {
        let folder = directory(for: fileURL)
        guard fileManager.fileExists(atPath: folder.path) else { return [] }
        return try fileManager.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "md" }
            .sorted { $0.lastPathComponent > $1.lastPathComponent }
            .compactMap { url in
                guard let milliseconds = Int64(url.lastPathComponent.prefix(13)) else { return nil }
                return HistorySnapshot(url: url, date: Date(timeIntervalSince1970: Double(milliseconds) / 1000))
            }
    }

    func content(of snapshot: HistorySnapshot) throws -> String {
        try String(contentsOf: snapshot.url, encoding: .utf8)
    }

    func record(_ content: String, for fileURL: URL) throws {
        let folder = directory(for: fileURL)
        try fileManager.createDirectory(at: folder, withIntermediateDirectories: true)
        let existing = try snapshots(for: fileURL)
        if let latest = existing.first, try self.content(of: latest) == content { return }
        let milliseconds = Int64(Date().timeIntervalSince1970 * 1000)
        let name = "\(milliseconds)-\(UUID().uuidString).md"
        try content.write(to: folder.appendingPathComponent(name), atomically: true, encoding: .utf8)
        for old in try snapshots(for: fileURL).dropFirst(maximumSnapshots) {
            try fileManager.removeItem(at: old.url)
        }
    }
}
