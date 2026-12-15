import Foundation
import XCTest
@testable import PurrtionCore

/// The data-protecting file rules (audit B-4). Every test works in its own temporary `…/<UUID>/Purrtion` folder, never a real path.
final class PlanFileStoreTests: XCTestCase {
    private var root: URL!
    private var directory: URL!
    /// `$TMPDIR` when set (it is what sandboxed runs may write to), otherwise the system temporary directory.
    private let base = ProcessInfo.processInfo.environment["TMPDIR"].map { URL(fileURLWithPath: $0, isDirectory: true) }
        ?? FileManager.default.temporaryDirectory

    override func setUpWithError() throws {
        root = base.appendingPathComponent("purrtion-tests-\(UUID().uuidString)", isDirectory: true)
        // The name must be "Purrtion": the backup-pruning guard only works inside the app's own folder.
        directory = root.appendingPathComponent("Purrtion", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }
    override func tearDownWithError() throws {
        // Removes only this test's own temporary folder (created above under the system temp directory).
        guard let root, root.deletingLastPathComponent().standardizedFileURL.path == base.standardizedFileURL.path, root.lastPathComponent.hasPrefix("purrtion-tests-") else { return }
        try? FileManager.default.removeItem(at: root)
    }
    private var plan: URL { directory.appendingPathComponent("plan.json") }
    private func files() throws -> [String] { try FileManager.default.contentsOfDirectory(atPath: directory.path).sorted() }

    func testNoFileStartsFromTheSampleAndSaves() throws {
        let sample = try PlanCodec.sample()
        let store = PlanFileStore(directory: directory, sample: sample)
        XCTAssertFalse(store.recoveryMode); XCTAssertNil(store.storageIssue); XCTAssertEqual(store.plan, sample)
        try store.save(sample)
        XCTAssertEqual(try PlanFileStore.readPlan(at: plan), sample)
    }
    func testSaveKeepsAFileThatSomethingElseWroteMeanwhile() throws {
        let sample = try PlanCodec.sample()
        let store = PlanFileStore(directory: directory, sample: sample)
        var mine = sample; mine.name = "Mine"
        try store.save(mine); try store.save(mine)
        XCTAssertEqual(try files(), ["plan.json"], "the store's own writes are not backed up")
        // A restored backup, or a second copy of the app, replaces the file while this store holds the old plan.
        var theirs = sample; theirs.name = "Restored backup"
        try PlanCodec.encode(theirs).write(to: plan, options: .atomic)
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: 5)], ofItemAtPath: plan.path)
        mine.name = "Mine, edited"
        try store.save(mine)
        XCTAssertNil(store.storageIssue)
        XCTAssertEqual(try PlanFileStore.readPlan(at: plan).name, "Mine, edited")
        let backups = try files().filter { $0.hasSuffix("-external.json") }
        XCTAssertEqual(backups.count, 1)
        XCTAssertTrue(BackupFiles.isBackupName(backups[0]))
        XCTAssertEqual(try PlanFileStore.readPlan(at: directory.appendingPathComponent(backups[0])).name, "Restored backup")
        try store.save(mine)
        XCTAssertEqual(try files().filter { $0.hasSuffix("-external.json") }.count, 1, "no second copy once the store has written again")
    }
    func testSaveKeepsAFileThatAppearedWhereThereWasNone() throws {
        let sample = try PlanCodec.sample()
        let store = PlanFileStore(directory: directory, sample: sample) // no file yet
        var theirs = sample; theirs.name = "Second app copy"
        try PlanCodec.encode(theirs).write(to: plan, options: .atomic)
        try store.save(sample)
        let backups = try files().filter { $0.hasSuffix("-external.json") }
        XCTAssertEqual(backups.count, 1)
        XCTAssertEqual(try PlanFileStore.readPlan(at: directory.appendingPathComponent(backups[0])).name, "Second app copy")
    }
    func testReplaceBacksUpAnExternallyChangedFileOnlyOnce() throws {
        let sample = try PlanCodec.sample()
        let store = PlanFileStore(directory: directory, sample: sample)
        try store.save(sample)
        var theirs = sample; theirs.name = "Restored backup"
        try PlanCodec.encode(theirs).write(to: plan, options: .atomic)
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: 5)], ofItemAtPath: plan.path)
        try store.replace(sample)
        XCTAssertEqual(try files().filter { $0.hasPrefix("plan-backup-") }.count, 1, "replace's own backup is enough")
    }
    func testTheAppsOwnFileMayBeLargerThanAnImport() throws {
        try PlanCodec.encode(PlanCodec.sample()).write(to: plan)
        let size = try Data(contentsOf: plan).count
        XCTAssertThrowsError(try PlanFileStore.readPlan(at: plan, maximumBytes: size - 1)) { error in
            // The apps translate this through its code; the English detail stays for callers that do not.
            XCTAssertEqual((error as? PlanError)?.code, "tooLarge")
            XCTAssertEqual((error as? PlanError)?.params, ["mib": Double((size - 1) / 1_048_576)])
        }
        XCTAssertNoThrow(try PlanFileStore.readPlan(at: plan, maximumBytes: size))
        XCTAssertGreaterThan(PlanFileStore.maximumStoredBytes, PlanCodec.maximumImportBytes)
    }
    func testReadPlanRoundsValuesToWhatTheFieldsAccept() throws {
        var saved = try PlanCodec.sample(); saved.cats[0].extraKcal = 12.3456; saved.cats[0].weightKg = 4.12345
        try PlanCodec.encode(saved).write(to: plan)
        let cat = try PlanFileStore.readPlan(at: plan).cats[0]
        XCTAssertEqual([cat.extraKcal, cat.weightKg], [12.35, 4.123])
    }
    func testDamagedFileIsNeverOverwrittenBySave() throws {
        try Data("{".utf8).write(to: plan)
        let store = PlanFileStore(directory: directory, sample: try PlanCodec.sample())
        XCTAssertTrue(store.recoveryMode); XCTAssertEqual(store.storageIssue, .recovery)
        var edited = store.plan; edited.name = "Edited"
        try store.save(edited)
        XCTAssertEqual(store.plan.name, "Edited", "kept in memory")
        XCTAssertEqual(try Data(contentsOf: plan), Data("{".utf8), "damaged bytes untouched")
        XCTAssertEqual(store.storageIssue, .recovery)
    }
    func testEditsInRecoveryModeAreReportedAsUnwrittenUntilReplaced() throws {
        try Data("{".utf8).write(to: plan)
        let store = PlanFileStore(directory: directory, sample: try PlanCodec.sample())
        XCTAssertFalse(store.editedInRecovery, "nothing edited yet")
        var edited = store.plan; edited.name = "Edited"
        try store.save(edited)
        XCTAssertTrue(store.editedInRecovery, "the quit guard must ask before these edits are lost")
        try store.replace(edited)
        XCTAssertFalse(store.editedInRecovery, "written after an explicit replace")
    }
    func testReplaceBacksUpDamagedDataThenWrites() throws {
        try Data("{".utf8).write(to: plan)
        let store = PlanFileStore(directory: directory, sample: try PlanCodec.sample())
        let sample = try PlanCodec.sample()
        try store.replace(sample)
        XCTAssertFalse(store.recoveryMode); XCTAssertNil(store.storageIssue)
        XCTAssertEqual(try PlanFileStore.readPlan(at: plan), sample)
        let backups = try files().filter { $0.hasPrefix("plan-recovery-") }
        XCTAssertEqual(backups.count, 1)
        XCTAssertEqual(try Data(contentsOf: directory.appendingPathComponent(backups[0])), Data("{".utf8))
    }
    func testV1FileIsCopiedOnceBeforeTheFirstWrite() throws {
        let v1 = Data("""
        {"schemaVersion":1,"name":"Old","foods":[{"id":"dry","name":"Dry","type":"dry","energyPerUnit":380,"energyUnit":"kcal/100g",
        "energySource":"label","completeness":"complete","note":""}],"cats":[{"id":"c","name":"Cat","weightKg":4,"goal":"maintain",
        "targetKcal":200,"targetSource":"owner","extraKcal":0,"dryFoodId":"dry","meals":[]}],"activities":[{"id":"a","label":"All","sharePercent":100}]}
        """.utf8)
        try v1.write(to: plan)
        let store = PlanFileStore(directory: directory, sample: try PlanCodec.sample())
        XCTAssertFalse(store.recoveryMode); XCTAssertEqual(store.plan.schemaVersion, 2); XCTAssertEqual(store.plan.name, "Old")
        try store.save(store.plan)
        XCTAssertEqual(try Data(contentsOf: directory.appendingPathComponent("plan-v1-backup.json")), v1)
        try store.save(store.plan)
        XCTAssertEqual(try files().filter { $0.hasPrefix("plan-v1-backup") }, ["plan-v1-backup.json"], "only one copy")
        XCTAssertEqual(try PlanFileStore.readPlan(at: plan).name, "Old")
    }
    func testReplaceKeepsOnlyTheNewestBackups() throws {
        let store = PlanFileStore(directory: directory, sample: try PlanCodec.sample())
        try store.save(store.plan)
        for n in 0..<7 { var next = store.plan; next.name = "Plan \(n)"; try store.replace(next) }
        let backups = try files().filter { $0.hasPrefix("plan-backup-") }
        XCTAssertEqual(backups.count, PlanFileStore.maximumBackups)
        XCTAssertEqual(store.plan.name, "Plan 6")
        // The oldest backups (the sample and "Plan 0") go; the five newest replaced plans stay.
        let kept = try backups.map { try PlanFileStore.readPlan(at: directory.appendingPathComponent($0)).name }.sorted()
        XCTAssertEqual(kept, (1...5).map { "Plan \($0)" })
    }
    func testReplaceNeverPrunesTheBackupItJustMade() throws {
        let store = PlanFileStore(directory: directory, sample: try PlanCodec.sample())
        for n in 0..<6 { var next = store.plan; next.name = "Plan \(n)"; try store.replace(next) }
        // A plan.json restored with an old modification date (Time Machine, cp -p): its copy keeps that date.
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: 0)], ofItemAtPath: plan.path)
        var next = store.plan; next.name = "New"; try store.replace(next)
        let names = try files().filter { $0.hasPrefix("plan-backup-") }.map { try PlanFileStore.readPlan(at: directory.appendingPathComponent($0)).name }
        XCTAssertTrue(names.contains("Plan 5"), "the replaced file must survive pruning: \(names)")
    }
    func testFailedV1CopyKeepsTheV1FileAndReportsIt() throws {
        let v1 = Data("""
        {"schemaVersion":1,"name":"Old","foods":[{"id":"dry","name":"Dry","type":"dry","energyPerUnit":380,"energyUnit":"kcal/100g",
        "energySource":"label","completeness":"complete","note":""}],"cats":[{"id":"c","name":"Cat","weightKg":4,"goal":"maintain",
        "targetKcal":200,"targetSource":"owner","extraKcal":0,"dryFoodId":"dry","meals":[]}],"activities":[{"id":"a","label":"All","sharePercent":100}]}
        """.utf8)
        try v1.write(to: plan)
        let store = PlanFileStore(directory: directory, sample: try PlanCodec.sample())
        // A read-only folder makes the copy fail (this test's own temporary folder).
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: directory.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: directory.path) }
        try store.save(store.plan)
        guard case .v1BackupFailed = store.storageIssue else { return XCTFail("expected v1BackupFailed, got \(String(describing: store.storageIssue))") }
        XCTAssertEqual(try Data(contentsOf: plan), v1, "the v1 file is not overwritten without its copy")
    }
    func testFailedWriteKeepsThePlanAndReportsIt() throws {
        let store = PlanFileStore(directory: directory, sample: try PlanCodec.sample())
        // A directory where plan.json should be makes the atomic write fail.
        try FileManager.default.createDirectory(at: plan, withIntermediateDirectories: false)
        var edited = store.plan; edited.name = "Edited"
        try store.save(edited)
        XCTAssertEqual(store.plan.name, "Edited")
        guard case .saveFailed = store.storageIssue else { return XCTFail("expected saveFailed, got \(String(describing: store.storageIssue))") }
    }
    func testReplaceBacksUpDamagedDataOutsideThePrunedBackups() throws {
        try Data("{".utf8).write(to: plan)
        let store = PlanFileStore(directory: directory, sample: try PlanCodec.sample())
        for n in 0..<7 { var next = store.plan; next.name = "Plan \(n)"; try store.replace(next) }
        // The copy of the unreadable file may be the only copy of the user's data: later imports must not prune it.
        let recovery = try files().filter { $0.hasPrefix("plan-recovery-") }
        XCTAssertEqual(recovery.count, 1)
        XCTAssertEqual(try Data(contentsOf: directory.appendingPathComponent(recovery[0])), Data("{".utf8))
    }
    func testReplaceAfterAFailedWriteAlsoKeepsThePlanThatOnlyLivedInMemory() throws {
        let store = PlanFileStore(directory: directory, sample: try PlanCodec.sample())
        try store.save(store.plan)
        // A directory in place of plan.json makes the write fail: "Edited" lives only in memory.
        try FileManager.default.removeItem(at: plan)
        try FileManager.default.createDirectory(at: plan, withIntermediateDirectories: false)
        var edited = store.plan; edited.name = "Edited"
        try store.save(edited)
        guard case .saveFailed = store.storageIssue else { return XCTFail("expected saveFailed") }
        try FileManager.default.removeItem(at: plan)
        var other = edited; other.name = "Imported"
        try store.replace(other)
        let names = try files().filter { $0.hasPrefix("plan-backup-") }.map { try PlanFileStore.readPlan(at: directory.appendingPathComponent($0)).name }
        XCTAssertEqual(names, ["Edited"])
        XCTAssertEqual(try PlanFileStore.readPlan(at: plan).name, "Imported"); XCTAssertNil(store.storageIssue)
    }
    func testFailedReplaceBackupWritesNothing() throws {
        try Data("{".utf8).write(to: plan)
        let store = PlanFileStore(directory: directory, sample: try PlanCodec.sample())
        // A read-only folder makes the backup copy fail (this test's own temporary folder).
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: directory.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: directory.path) }
        XCTAssertThrowsError(try store.replace(try PlanCodec.sample()))
        XCTAssertEqual(try Data(contentsOf: plan), Data("{".utf8), "damaged bytes untouched")
        XCTAssertTrue(store.recoveryMode); XCTAssertEqual(store.storageIssue, .recovery)
    }
    func testAnExistingV1BackupGetsATimestampedSibling() throws {
        let v1 = Data("""
        {"schemaVersion":1,"name":"Old","foods":[{"id":"dry","name":"Dry","type":"dry","energyPerUnit":380,"energyUnit":"kcal/100g",
        "energySource":"label","completeness":"complete","note":""}],"cats":[{"id":"c","name":"Cat","weightKg":4,"goal":"maintain",
        "targetKcal":200,"targetSource":"owner","extraKcal":0,"dryFoodId":"dry","meals":[]}],"activities":[{"id":"a","label":"All","sharePercent":100}]}
        """.utf8)
        try v1.write(to: plan)
        try Data("older copy".utf8).write(to: directory.appendingPathComponent("plan-v1-backup.json"))
        let store = PlanFileStore(directory: directory, sample: try PlanCodec.sample())
        try store.save(store.plan)
        XCTAssertNil(store.storageIssue, "a v1 backup from an earlier install must not block every save")
        XCTAssertEqual(try Data(contentsOf: directory.appendingPathComponent("plan-v1-backup.json")), Data("older copy".utf8))
        let copies = try files().filter { $0.hasPrefix("plan-v1-backup-") }
        XCTAssertEqual(copies.count, 1)
        XCTAssertEqual(try Data(contentsOf: directory.appendingPathComponent(copies[0])), v1)
        XCTAssertEqual(try PlanFileStore.readPlan(at: plan).schemaVersion, 2)
    }
    func testBothBackupsOfOneReplaceSurvivePruning() throws {
        let store = PlanFileStore(directory: directory, sample: try PlanCodec.sample())
        for n in 0..<6 { var next = store.plan; next.name = "Plan \(n)"; try store.replace(next) }
        // The saved file is old (restored from a backup), then a write fails: replace must keep both the file and the memory copy.
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: 0)], ofItemAtPath: plan.path)
        let saved = try Data(contentsOf: plan)
        try FileManager.default.setAttributes([.posixPermissions: 0o444], ofItemAtPath: plan.path)
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: directory.path)
        var edited = store.plan; edited.name = "Edited"; try store.save(edited)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: directory.path)
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: plan.path)
        guard case .saveFailed = store.storageIssue else { return XCTFail("expected saveFailed") }
        var other = edited; other.name = "Imported"; try store.replace(other)
        let backups = try files().filter { $0.hasPrefix("plan-backup-") }.map { try Data(contentsOf: directory.appendingPathComponent($0)) }
        XCTAssertTrue(backups.contains(saved), "the copy of the old file was pruned")
        XCTAssertTrue(try backups.contains { try PlanCodec.decode($0).name == "Edited" })
    }
}
