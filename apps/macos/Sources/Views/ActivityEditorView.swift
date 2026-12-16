import SwiftUI
import PurrtionCore

@MainActor
struct ActivityEditorView: View {
    let store: PlanStore
    @State private var activities: [Activity]
    @State private var invalidFields = Set<String>()
    @State private var error = ""
    @Environment(\.dismiss) private var dismiss
    @Environment(\.l10n) private var l
    init(store: PlanStore) { self.store = store; _activities = State(initialValue: store.plan.activities) }
    private var total: Double { activities.reduce(0) { $0 + $1.sharePercent } }
    private var canSave: Bool { invalidFields.isEmpty && abs(total - 100) <= 1e-6 }
    /// As a cat editor: Quit and window close ask before this sheet's edits are lost.
    private static let owner = "sheet.activities"
    var body: some View {
        Form {
            Section(l.t("activities.title")) {
                Text(l.t("activities.help")).font(.caption).foregroundStyle(Theme.muted)
                ForEach(activities) { row in
                    let activity = elementBinding($activities, id: row.id, fallback: row)
                    VStack(alignment: .leading, spacing: 8) {
                        TextField(l.t("activities.label"), text: activity.label)
                        NumberEntry(label: l.t("activities.share"), key: row.id, value: activity.sharePercent, invalidFields: $invalidFields)
                        Button(l.t("common.remove"), role: .destructive) { activities.removeAll { $0.id == row.id } }.font(.caption)
                            .accessibilityLabel("\(l.t("common.remove")) \(row.label)")
                    }.padding(.vertical, 6)
                }
                Button(l.t("activities.add"), systemImage: "plus") {
                    activities.append(Activity(id: newId("activity"), label: l.t("activities.new"), sharePercent: 0))
                }.disabled(activities.count >= EnergyModel.Limits.activities)
                Text(l.t("activities.total", ["percent": l.percent(total, digits: 2)])).monospacedDigit()
            }
            Section {
                if !error.isEmpty { Text(error).font(.caption).foregroundStyle(Theme.alert) }
                HStack {
                    Button(l.t("activities.save")) { if save() { dismiss() } }
                        .buttonStyle(.borderedProminent).tint(Theme.accentFill).keyboardShortcut(.defaultAction).disabled(!canSave)
                    Button(l.t("common.cancel")) { dismiss() }.keyboardShortcut(.cancelAction)
                }
            }
        }.formStyle(.grouped).frame(width: 540, height: 560)
        .onChange(of: activities, initial: true) { error = ""; syncUnsaved() } // a fixed row clears the old error, as in the other editors
        .onChange(of: invalidFields) { syncUnsaved() }
        .onDisappear { store.unsaved.release(Self.owner) }
    }

    private func save() -> Bool {
        guard invalidFields.isEmpty else { error = l.t("entry.invalidNumber"); return false } // the validator rejects shares that miss 100 %
        var plan = store.plan; plan.activities = activities.map { var a = $0; a.label = a.label.trimmed; return a }
        do { try store.save(plan); return true } catch { self.error = l.error(error); return false }
    }
    private func syncUnsaved() {
        // Text in a share field that never parsed is an edit too, although the list is unchanged (as in the cat editor).
        store.unsaved.register(owner: Self.owner, hasChanges: activities != store.plan.activities || !invalidFields.isEmpty) { save() }
    }
}
