import Foundation
import Observation
import PurrtionCore

enum ExportKind { case json, csv }

/// Lets the sidebar, window close and quit ask the open editors whether they have unsaved edits and have them save them:
/// the selected cat's editor and, above it, a Food or Activities sheet.
/// Deliberately not observable: it is read only at the moment the selection changes or the app quits.
@MainActor
final class UnsavedChanges {
    private struct Editor { let owner: String; var hasChanges: Bool; var createsOnly = false; var save: () -> Bool }
    private var editors: [Editor] = []
    var hasChanges: Bool { editors.contains { $0.hasChanges } }
    /// A creation sheet (the Add cat wizard, Quick add) holds answers that are not a cat yet.
    var hasUnfinishedSheet: Bool { editors.contains { $0.createsOnly && $0.hasChanges } }
    func register(owner: String, hasChanges: Bool, save: @escaping () -> Bool) { put(Editor(owner: owner, hasChanges: hasChanges, save: save)) }
    /// For a sheet that only creates something (the Add cat wizard and Quick add): quitting or closing the window with answers
    /// in it asks first. Nothing may be created behind the user's back, so `save()` never completes while such a sheet has
    /// answers: the quit is cancelled and the sheet stays open, where the user presses Create.
    func registerCreationSheet(owner: String, hasChanges: Bool) { put(Editor(owner: owner, hasChanges: hasChanges, createsOnly: true) { false }) }
    private func put(_ editor: Editor) {
        if let i = editors.firstIndex(where: { $0.owner == editor.owner }) { editors[i] = editor } else { editors.append(editor) }
    }
    /// Called when an editor goes away; leaves the other editors' edits alone.
    func release(_ owner: String) { editors.removeAll { $0.owner == owner } }
    func discard() { for i in editors.indices { editors[i].hasChanges = false } }
    /// Saves the open editors' drafts, the topmost (a sheet) first; true when they are all saved. An editor without
    /// changes is not asked (its save would refuse over an invalid field whose text never reached the draft).
    /// Creation sheets are left out: their answers are not part of the plan, and they must not stand in the way of getting
    /// the plan itself to disk or into an export (a failed write, recovery mode).
    func saveEditors() -> Bool { editors.reversed().allSatisfy { $0.createsOnly || !$0.hasChanges || $0.save() } }
    /// As `saveEditors`, and true only when nothing at all is left unsaved, so a creation sheet with answers keeps the app open.
    func save() -> Bool { saveEditors() && !hasUnfinishedSheet }
}

@MainActor
@Observable
final class PlanStore {
    let unsaved = UnsavedChanges()
    /// The file rules (recovery mode, v1 copy, backups) live in `PurrtionCore.PlanFileStore`, where they are tested.
    /// Its state is copied into the observed properties below after every call.
    private let files: PlanFileStore
    private(set) var plan: Plan
    /// Increments when the whole plan is replaced (import, reset), so open editors reload their drafts.
    private(set) var loadToken = 0
    private(set) var recoveryMode: Bool
    private(set) var storageIssue: StorageIssue?
    var editedInRecovery: Bool { files.editedInRecovery }
    var errorMessage: String?
    var showImport = false
    var showExport = false
    var exportKind: ExportKind = .json
    var exportText = ""
    var storageURL: URL { files.storageURL }

    init() {
        // A bad bundled seed is a developer/build error; it is covered by unit tests.
        let sample: Plan
        do { sample = try PlanCodec.sample(asOf: Dates.todayLocal()) }
        catch { preconditionFailure("Invalid bundled sample: \(error.localizedDescription)") }
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        files = PlanFileStore(directory: support.appendingPathComponent("Purrtion", isDirectory: true), sample: sample)
        plan = files.plan; recoveryMode = files.recoveryMode; storageIssue = files.storageIssue
    }
    private func sync() { plan = files.plan; recoveryMode = files.recoveryMode; storageIssue = files.storageIssue }

    /// Today's local date; every calculation uses it as `asOf`.
    var asOf: String { Dates.todayLocal() }

    func calculate(_ candidate: Plan) -> PlanResult? { try? CalorieCalculator.calculate(candidate, asOf: asOf) }
    var result: PlanResult? { calculate(plan) }

    /// Keeps the plan; a failed write sets `storageIssue` instead of throwing (see `PlanFileStore.save`).
    func save(_ candidate: Plan) throws { defer { sync() }; try files.save(candidate) }
    func replace(_ candidate: Plan) throws {
        defer { sync() }
        try files.replace(candidate)
        loadToken += 1
    }
    func reset() throws { try replace(PlanCodec.sample(asOf: asOf)) }

    func prepareExport(_ kind: ExportKind) {
        do {
            switch kind {
            case .json: exportText = String(decoding: try PlanCodec.encode(plan), as: UTF8.self)
            case .csv: exportText = try PlanCodec.csv(plan, asOf: asOf)
            }
            exportKind = kind; showExport = true
        } catch { errorMessage = error.localizedDescription }
    }
}
