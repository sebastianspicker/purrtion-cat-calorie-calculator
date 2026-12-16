import Foundation

/// Problems with the local file; the app localises them.
public enum StorageIssue: Equatable, Sendable {
    /// The saved file could not be read and has not been overwritten.
    case recovery
    /// Changes are in memory but could not be written.
    case saveFailed(String)
    /// The one-time copy of the v1 file failed, so the v1 file was not overwritten.
    case v1BackupFailed(String)
}

/// The plan file on disk, without UI state, so its data-protecting rules can be tested against a temporary directory:
/// damaged data is never overwritten implicitly, a v1 file is copied once before the first v2 write,
/// and an explicit replacement keeps a backup of the previous bytes.
public final class PlanFileStore {
    public static let maximumBackups = 5
    /// Size limit for the app's own `plan.json`. Above the import limit, because this app writes the same plan with more
    /// bytes than the website does ("key" : value): the largest plan that can be imported must still be readable after a save.
    public static let maximumStoredBytes = 16 * 1_048_576
    public private(set) var plan: Plan
    public private(set) var recoveryMode = false
    public private(set) var storageIssue: StorageIssue?
    /// A plan was saved in recovery mode: it is in memory only, so quitting would lose it.
    public private(set) var editedInRecovery = false
    /// The app's own storage directory (named `Purrtion`). Backups are pruned only inside it.
    public let directory: URL
    public let storageURL: URL
    /// The file on disk is schema v1 and has not yet been copied to `plan-v1-backup.json`.
    private var needsV1Backup = false
    /// The modification date of `plan.json` when this store last read or wrote it (nil: there was no file).
    /// A different date at save time means something else wrote the file meanwhile: a restored backup, or a second copy of the app.
    private var knownModificationDate: Date?

    /// Reads `plan.json` in `directory`. No file gives `sample`; an unreadable file enters recovery mode and keeps `sample` in memory.
    public init(directory: URL, sample: Plan) {
        self.directory = directory
        storageURL = directory.appendingPathComponent("plan.json")
        plan = sample
        if FileManager.default.fileExists(atPath: storageURL.path) {
            needsV1Backup = Self.schemaVersion(at: storageURL) == 1
            knownModificationDate = modificationDateOnDisk()
            do { plan = try Self.readPlan(at: storageURL, maximumBytes: Self.maximumStoredBytes) }
            catch { recoveryMode = true; storageIssue = .recovery }
        }
    }
    /// The modification date of `plan.json`, or nil when there is no regular file there (nothing that could be backed up).
    private func modificationDateOnDisk() -> Date? {
        // A fresh URL: resource values are cached per URL instance.
        let values = try? URL(fileURLWithPath: storageURL.path).resourceValues(forKeys: [.contentModificationDateKey, .isRegularFileKey])
        return values?.isRegularFile == true ? values?.contentModificationDate : nil
    }

    /// Reads a plan file. `maximumBytes` is the import limit unless the caller reads the app's own file.
    public static func readPlan(at url: URL, maximumBytes: Int = PlanCodec.maximumImportBytes) throws -> Plan {
        let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        guard size <= maximumBytes else {
            let mib = maximumBytes / 1_048_576
            throw PlanError(path: "file", detail: "Maximum import size is \(mib) MiB", code: "tooLarge", params: ["mib": Double(mib)])
        }
        // Older or hand-edited files may hold more decimals than the fields accept; the result is validated again.
        let plan = try PlanCodec.decode(Data(contentsOf: url), maximumBytes: maximumBytes).roundedToEditorPrecision()
        try PlanValidator.validate(plan)
        return plan
    }
    /// The `schemaVersion` of a JSON file, read independently of full decoding (also works for damaged plans).
    private static func schemaVersion(at url: URL) -> Int? {
        struct Header: Decodable { let schemaVersion: Int }
        guard let data = try? Data(contentsOf: url), data.count <= maximumStoredBytes else { return nil }
        return (try? JSONDecoder().decode(Header.self, from: data))?.schemaVersion
    }

    /// Validates and keeps `candidate`, then writes it unless in recovery mode. A failed write does not throw:
    /// it sets `storageIssue`, and the plan stays in memory. If `plan.json` was changed by something else since this store
    /// last read or wrote it, those bytes are first copied to `plan-backup-*-external.json`; if that copy fails, nothing is written.
    public func save(_ candidate: Plan) throws {
        try PlanValidator.validate(candidate)
        plan = candidate
        guard !recoveryMode else { editedInRecovery = true; return } // Never overwrite damaged data implicitly.
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            if needsV1Backup {
                do { try backUpV1File() }
                catch { storageIssue = .v1BackupFailed(error.localizedDescription); return }
                needsV1Backup = false
            }
            // The file changed since this store last read or wrote it: keep those bytes before they are replaced.
            if let onDisk = modificationDateOnDisk(), onDisk != knownModificationDate {
                let stamp = "\(Int(Date().timeIntervalSince1970))-\(UUID().uuidString.prefix(8))"
                let backup = directory.appendingPathComponent("plan-backup-\(stamp)-external.json")
                try FileManager.default.copyItem(at: storageURL, to: backup)
                Self.markAsNew(backup)
                knownModificationDate = onDisk // kept once: if the write below fails, a later save must not copy the same file again
                pruneBackups(keeping: [backup])
            }
            try PlanCodec.encode(plan).write(to: storageURL, options: .atomic)
            knownModificationDate = modificationDateOnDisk()
            storageIssue = nil
        } catch {
            storageIssue = .saveFailed(error.localizedDescription)
        }
    }
    /// An explicit replacement (import, reset): backs up the current file, including unreadable data, then leaves recovery mode and saves.
    /// Unreadable data goes to `plan-recovery-*.json`, which is never pruned: it may be the only copy of the user's plan.
    /// A plan that never reached the disk (failed write, edits in recovery mode) is backed up from memory as well.
    public func replace(_ candidate: Plan) throws {
        try PlanValidator.validate(candidate)
        let stamp = "\(Int(Date().timeIntervalSince1970))-\(UUID().uuidString.prefix(8))"
        var made: [URL] = []
        // Replacing the file with the plan it already holds (the same import or reset once more) makes no copy:
        // it would only push an older backup, perhaps the one of the user's real plan, out of the five that are kept.
        var unchanged = false
        if !recoveryMode, let current = try? Data(contentsOf: storageURL), let next = try? PlanCodec.encode(candidate) { unchanged = current == next }
        if !unchanged, FileManager.default.fileExists(atPath: storageURL.path) {
            let backup = directory.appendingPathComponent("plan-\(recoveryMode ? "recovery" : "backup")-\(stamp).json")
            try FileManager.default.copyItem(at: storageURL, to: backup)
            if !recoveryMode { Self.markAsNew(backup); made.append(backup) }
        }
        if editedInRecovery || (storageIssue != nil && storageIssue != .recovery) {
            let backup = directory.appendingPathComponent("plan-backup-\(stamp)-unsaved.json")
            try PlanCodec.encode(plan).write(to: backup, options: .atomic)
            made.append(backup)
        }
        if !made.isEmpty { pruneBackups(keeping: made) }
        knownModificationDate = modificationDateOnDisk() // the file as it is now has just been backed up
        recoveryMode = false; editedInRecovery = false
        if storageIssue == .recovery { storageIssue = nil }
        try save(candidate)
    }

    /// Copies the v1 file to `plan-v1-backup.json` before the first v2 write (ENGINE.md §9). Never overwrites an existing backup.
    private func backUpV1File() throws {
        guard FileManager.default.fileExists(atPath: storageURL.path) else { return }
        var target = directory.appendingPathComponent("plan-v1-backup.json")
        if FileManager.default.fileExists(atPath: target.path) {
            target = directory.appendingPathComponent("plan-v1-backup-\(Int(Date().timeIntervalSince1970)).json")
        }
        try FileManager.default.copyItem(at: storageURL, to: target)
    }

    /// A copy carries the copied file's modification date, which for a restored `plan.json` (Time Machine, `cp -p`) is older than
    /// every other backup: pruning by date would then delete the newest backup first. The copy is dated when it was made.
    private static func markAsNew(_ backup: URL) {
        try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: backup.path)
    }
    /// Keeps the `maximumBackups` newest backups. Deletes individual files only; never directories, never recursively.
    /// `keep` (the backups just made) always stays, whatever their date.
    private func pruneBackups(keeping keep: [URL]) {
        let keys: [URLResourceKey] = [.isRegularFileKey, .isSymbolicLinkKey, .contentModificationDateKey]
        guard let urls = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: keys,
                                                                      options: [.skipsHiddenFiles, .skipsSubdirectoryDescendants]) else { return }
        var backups: [(url: URL, date: Date)] = []
        for url in urls {
            guard let values = try? url.resourceValues(forKeys: Set(keys)),
                  BackupFiles.isPrunable(url, isRegularFile: values.isRegularFile ?? false, isSymbolicLink: values.isSymbolicLink ?? true,
                                         directory: directory), !keep.contains(where: { $0.lastPathComponent == url.lastPathComponent }) else { continue }
            backups.append((url, values.contentModificationDate ?? .distantPast))
        }
        backups.sort { $0.date != $1.date ? $0.date > $1.date : $0.url.lastPathComponent > $1.url.lastPathComponent }
        for old in backups.dropFirst(max(0, Self.maximumBackups - keep.count)) {
            try? FileManager.default.removeItem(at: old.url)
        }
    }
}
