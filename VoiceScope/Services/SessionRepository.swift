import Foundation
import VoiceScopeCore

protocol SessionRepository: Sendable {
    func makeDraft(kind: RecordingKind, goal: PracticeGoal, exercise: String) async throws -> RecordingDraft
    func finalize(_ result: CaptureResult) async throws -> (media: String, archive: String)
    func loadArchive(path: String) async throws -> PitchArchive
    func delete(sessionID: UUID) async throws
    func storageBytes() async throws -> Int64
}

actor LocalSessionRepository: SessionRepository {
    nonisolated let root: URL
    private let manager = FileManager.default
    init(root: URL) { self.root = root }

    private func prepare() throws {
        try manager.createDirectory(at: root, withIntermediateDirectories: true, attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication])
        var localRoot = root
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try localRoot.setResourceValues(values)
    }
    func makeDraft(kind: RecordingKind, goal: PracticeGoal, exercise: String) throws -> RecordingDraft {
        try prepare()
        let capacity = try root.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage ?? 0
        guard capacity > 100_000_000 else { throw StorageError.insufficientSpace }
        let id = UUID()
        let directory = root.appendingPathComponent(id.uuidString, isDirectory: true)
        try manager.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication])
        return RecordingDraft(id: id, kind: kind, temporaryURL: directory.appendingPathComponent(kind == .video ? "capture.partial.mov" : "capture.partial.m4a"), goal: goal, exercise: exercise)
    }
    func finalize(_ result: CaptureResult) throws -> (media: String, archive: String) {
        let directory = root.appendingPathComponent(result.draft.id.uuidString, isDirectory: true)
        let name = result.draft.kind == .video ? "recording.mov" : "recording.m4a"
        let media = directory.appendingPathComponent(name)
        let sidecar = directory.appendingPathComponent("pitch.v1.json")
        _ = try result.archive.validated()
        try JSONEncoder().encode(result.archive).write(to: sidecar, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        try manager.setAttributes([.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication], ofItemAtPath: result.draft.temporaryURL.path)
        try manager.moveItem(at: result.draft.temporaryURL, to: media)
        return ("\(result.draft.id.uuidString)/\(name)", "\(result.draft.id.uuidString)/pitch.v1.json")
    }
    nonisolated func url(for path: String) throws -> URL {
        let candidate = root.appendingPathComponent(path).standardizedFileURL
        guard !path.isEmpty, !path.hasPrefix("/"), candidate.path.hasPrefix(root.standardizedFileURL.path + "/") else { throw StorageError.invalidPath }
        return candidate
    }
    func loadArchive(path: String) throws -> PitchArchive {
        try JSONDecoder().decode(PitchArchive.self, from: Data(contentsOf: url(for: path))).validated()
    }
    func exists(path: String) throws -> Bool { manager.fileExists(atPath: try url(for: path).path) }
    /// Recover the narrow crash window after file finalization but before the metadata save.
    func finalizedFiles(id: UUID, kind: RecordingKind) throws -> (media: String, archive: String, metrics: SessionMetrics)? {
        let media = "\(id.uuidString)/\(kind == .video ? "recording.mov" : "recording.m4a")"
        let sidecar = "\(id.uuidString)/pitch.v1.json"
        guard try exists(path: media), try exists(path: sidecar) else { return nil }
        let archive = try loadArchive(path: sidecar)
        return (media, sidecar, archive.metrics)
    }
    func delete(sessionID: UUID) throws {
        let folder = root.appendingPathComponent(sessionID.uuidString, isDirectory: true)
        if manager.fileExists(atPath: folder.path) { try manager.removeItem(at: folder) }
        for ext in ["json", "csv"] {
            let export = exportFolder.appendingPathComponent("\(sessionID.uuidString)-analysis.\(ext)")
            if manager.fileExists(atPath: export.path) { try manager.removeItem(at: export) }
        }
    }
    func storageBytes() throws -> Int64 {
        try prepare()
        let files = manager.enumerator(at: root, includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey])
        var total: Int64 = 0
        while let url = files?.nextObject() as? URL {
            let values = try url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
            if values.isRegularFile == true { total += Int64(values.fileSize ?? 0) }
        }
        return total
    }
    /// Returns unindexed files for recovery review. Never silently deletes user media.
    func orphanDirectories(knownIDs: Set<UUID>) throws -> [URL] {
        try prepare()
        return try manager.contentsOfDirectory(at: root, includingPropertiesForKeys: nil).filter {
            guard let id = UUID(uuidString: $0.lastPathComponent) else { return false }
            return !knownIDs.contains(id)
        }
    }
    func deleteAll() throws {
        try prepare()
        for folder in try manager.contentsOfDirectory(at: root, includingPropertiesForKeys: nil) {
            guard UUID(uuidString: folder.lastPathComponent) != nil else { continue }
            try manager.removeItem(at: folder)
        }
        if manager.fileExists(atPath: exportFolder.path) { try manager.removeItem(at: exportFolder) }
    }
    private var exportFolder: URL { manager.temporaryDirectory.appendingPathComponent("VoiceScopeExports", isDirectory: true) }
    func export(archive: PitchArchive, sessionID: UUID, csv: Bool) throws -> URL {
        let folder = exportFolder
        try manager.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent("\(sessionID.uuidString)-analysis.\(csv ? "csv" : "json")")
        let data = csv ? Data(AnalysisExport.csv(archive).utf8) : try JSONEncoder().encode(archive)
        try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        return url
    }
    enum StorageError: LocalizedError {
        case invalidPath, insufficientSpace
        var errorDescription: String? {
            switch self {
            case .invalidPath: "The session contains an invalid file path."
            case .insufficientSpace: "Femme Voicifier needs at least 100 MB free to start recording. Free some space and try again."
            }
        }
    }
}
