import Foundation

public enum LoadResult: Equatable, Sendable {
    case loaded([SavedLayout])
    /// The file couldn't be read (damaged, or written by a newer version). It was moved to
    /// `backup` untouched, and the app starts with no saved layouts.
    case recovered(backup: URL)
}

/// Reads and writes `saved-layouts.json`: human-readable, versioned, written atomically.
/// A file it can't read is never overwritten: it is moved aside first.
public struct SavedLayoutStore: Sendable {
    public static let schemaVersion = 1
    public static let fileName = "saved-layouts.json"

    private let directory: URL

    public init(directory: URL) {
        self.directory = directory
    }

    private var fileURL: URL { directory.appendingPathComponent(Self.fileName) }

    private struct Contents: Codable {
        let schemaVersion: Int
        let layouts: [SavedLayout]
    }

    public func load() throws -> LoadResult {
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            return .loaded([])
        }
        let data = try Data(contentsOf: fileURL)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let contents = try? decoder.decode(Contents.self, from: data),
           contents.schemaVersion <= Self.schemaVersion {
            return .loaded(contents.layouts)
        }
        return .recovered(backup: try moveAside())
    }

    public func save(_ layouts: [SavedLayout]) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(Contents(schemaVersion: Self.schemaVersion, layouts: layouts))
        try data.write(to: fileURL, options: .atomic)
    }

    /// Moves the unreadable file to `saved-layouts.unreadable-<unix seconds>[-n].json`.
    private func moveAside() throws -> URL {
        let stamp = Int(Date().timeIntervalSince1970)
        var backup = directory.appendingPathComponent("saved-layouts.unreadable-\(stamp).json")
        var suffix = 1
        while FileManager.default.fileExists(atPath: backup.path) {
            backup = directory.appendingPathComponent("saved-layouts.unreadable-\(stamp)-\(suffix).json")
            suffix += 1
        }
        try FileManager.default.moveItem(at: fileURL, to: backup)
        return backup
    }
}
