import SwiftUI
import AppKit
import UniformTypeIdentifiers
import PurrtionCore

@main
@MainActor
struct PurrtionApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var store = PlanStore()
    @AppStorage(L10n.storageKey) private var language = AppLanguage.system.rawValue

    private var l: L10n { L10n.resolve(language) }

    var body: some Scene {
        // One main window: a second window would share the single unsaved-edits slot (`PlanStore.unsaved`).
        Window("Purrtion", id: "main") {
            ContentView(store: store)
                .onAppear { delegate.store = store }
                .background(WindowCloseGuardInstaller { delegate.shouldCloseMainWindow() })
                .frame(minWidth: 1000, minHeight: 680)
                .environment(\.l10n, l)
                .environment(\.locale, l.locale)
        }
        .defaultSize(width: 1260, height: 840)
        .commands {
            CommandGroup(after: .newItem) {
                FileCommands(store: store, l: l)
                Divider()
            }
            CommandGroup(replacing: .help) {
                Link(l.t("menu.reportProblem"), destination: BuildInfo.reportURL)
            }
        }
        Settings {
            SettingsView(store: store, language: $language)
                .environment(\.l10n, l)
                .environment(\.locale, l.locale)
        }
    }
}

@MainActor
struct SettingsView: View {
    let store: PlanStore
    @Binding var language: String
    @Environment(\.l10n) private var l
    var body: some View {
        Form {
            Picker(l.t("settings.language"), selection: $language) {
                Text(l.t("settings.language.system")).tag(AppLanguage.system.rawValue)
                Text("English").tag(AppLanguage.en.rawValue)
                Text("Deutsch").tag(AppLanguage.de.rawValue)
            }
            Section(l.t("settings.local")) {
                Text(l.t("settings.localText"))
                Text(l.t("settings.dataPath", ["path": store.storageURL.path]))
                    .font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
            }
            Section(l.t("settings.about")) {
                if let version = BuildInfo.version, let build = BuildInfo.build {
                    Text(l.t("settings.version", ["version": version, "build": build])).textSelection(.enabled)
                } else {
                    Text(l.t("settings.devBuild"))
                }
                Link(l.t("settings.report"), destination: BuildInfo.reportURL)
            }
        }
        .formStyle(.grouped)
        .frame(width: 480)
        .padding(8)
    }
}

/// What quitting must ask before the plan in memory is lost; kept apart from the dialogs so it is tested (PurrtionAppTests).
enum QuitPrompt: Equatable {
    case none
    /// Recovery mode never writes over the damaged file: offer an export instead of Save.
    case recovery
    /// The open editor has edits; `retryWrite` when the plan in memory also never reached the disk.
    case unsavedEdits(retryWrite: Bool)
    /// No open edits, but the plan in memory never reached the disk.
    case unwrittenPlan(detail: String)

    init(hasChanges: Bool, storageIssue: StorageIssue?, editedInRecovery: Bool, recoveryMode: Bool) {
        // A plan that failed to reach the disk counts as unsaved too.
        let failure: String? = switch storageIssue { case .saveFailed(let detail), .v1BackupFailed(let detail): detail; default: nil }
        // Edits saved in recovery mode are in memory only too (the damaged file is never overwritten).
        let unwritten = failure != nil || editedInRecovery
        if !hasChanges && !unwritten { self = .none }
        else if recoveryMode { self = .recovery }
        else if hasChanges { self = .unsavedEdits(retryWrite: unwritten) }
        else { self = .unwrittenPlan(detail: failure ?? "") }
    }
    /// The alert's title and quit-without-saving button (L10n keys): a pending write concerns the whole plan, not one cat.
    var alertKeys: (title: String, discard: String) {
        self == .unsavedEdits(retryWrite: false) ? ("unsaved.title", "unsaved.discard") : ("unsaved.planTitle", "unsaved.quitWithoutSaving")
    }
}

/// Import and export open their dialogs from the main window, so these commands bring the window back first;
/// with the window closed the dialog would otherwise appear only when the window is reopened.
/// While any sheet is attached to a window (an editor, the guided setup, a confirmation, an open or save panel) they only
/// beep: a panel cannot open beneath a sheet, the request would stay pending, and an export would leave out what an editor
/// sheet holds. The sheet is finished or cancelled first. The menu itself stays enabled under a window sheet.
private struct FileCommands: View {
    let store: PlanStore
    let l: L10n
    @Environment(\.openWindow) private var openWindow
    var body: some View {
        Button(l.t("menu.import")) { run { store.showImport = true } }
            .keyboardShortcut("o", modifiers: .command)
        Button(l.t("menu.exportJSONLong")) { run { store.prepareExport(.json) } }
            .keyboardShortcut("s", modifiers: [.command, .shift])
        Button(l.t("menu.exportCSVLong")) { run { store.prepareExport(.csv) } }
    }
    private func run(_ action: () -> Void) {
        guard !NSApp.windows.contains(where: { $0.attachedSheet != nil }) else { NSSound.beep(); return }
        openWindow(id: "main"); action()
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    weak var store: PlanStore?
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }

    /// Closing the window drops the open editor's draft, so unsaved edits get the same choice as on quit.
    func shouldCloseMainWindow() -> Bool {
        guard let store, store.unsaved.hasChanges else { return true }
        let l = L10n.resolve(UserDefaults.standard.string(forKey: L10n.storageKey) ?? AppLanguage.system.rawValue)
        let alert = NSAlert()
        alert.messageText = l.t("unsaved.title"); alert.informativeText = l.t(store.unsaved.hasUnfinishedSheet ? "unsaved.sheetMessage" : "unsaved.message")
        alert.addButton(withTitle: l.t("unsaved.save")); alert.addButton(withTitle: l.t("unsaved.discard")); alert.addButton(withTitle: l.t("common.cancel"))
        switch alert.runModal() {
        case .alertFirstButtonReturn: return store.unsaved.save()
        case .alertSecondButtonReturn: store.unsaved.discard(); return true
        default: return false
        }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let store else { return .terminateNow }
        let prompt = QuitPrompt(hasChanges: store.unsaved.hasChanges, storageIssue: store.storageIssue,
                                editedInRecovery: store.editedInRecovery, recoveryMode: store.recoveryMode)
        let retryWrite: Bool
        let l = L10n.resolve(UserDefaults.standard.string(forKey: L10n.storageKey) ?? AppLanguage.system.rawValue)
        let alert = NSAlert()
        switch prompt {
        case .none: return .terminateNow
        case .recovery: return askInRecoveryMode(store, l)
        case .unsavedEdits(let retry):
            retryWrite = retry; alert.informativeText = l.t(store.unsaved.hasUnfinishedSheet ? "unsaved.sheetMessage" : "unsaved.message")
        case .unwrittenPlan(let detail):
            retryWrite = true; alert.informativeText = l.t("storage.saveFailed", ["detail": detail])
        }
        alert.messageText = l.t(prompt.alertKeys.title)
        alert.addButton(withTitle: l.t("unsaved.save")); alert.addButton(withTitle: l.t(prompt.alertKeys.discard)); alert.addButton(withTitle: l.t("common.cancel"))
        switch alert.runModal() {
        case .alertFirstButtonReturn:
            guard store.unsaved.saveEditors() else { return .terminateCancel }
            if retryWrite { try? store.save(store.plan) } // retry the failed write once
            // Quit only when the plan really reached the disk, and not past a sheet whose answers are not a cat yet.
            return store.storageIssue == nil && !store.unsaved.hasUnfinishedSheet ? .terminateNow : .terminateCancel
        case .alertSecondButtonReturn: return .terminateNow
        default: return .terminateCancel
        }
    }
    /// Recovery mode never writes over the damaged file, so "Save" cannot work: offer an export of the edited plan instead.
    private func askInRecoveryMode(_ store: PlanStore, _ l: L10n) -> NSApplication.TerminateReply {
        let alert = NSAlert()
        // With an Add cat sheet open the export does not quit (see below): say so before the button is pressed.
        alert.messageText = l.t("unsaved.planTitle")
        alert.informativeText = l.t("storage.recovery") + (store.unsaved.hasUnfinishedSheet ? "\n\n" + l.t("unsaved.sheetRecovery") : "")
        alert.addButton(withTitle: l.t("menu.exportJSONLong")); alert.addButton(withTitle: l.t("unsaved.quitWithoutSaving"))
        alert.addButton(withTitle: l.t("common.cancel"))
        switch alert.runModal() {
        case .alertFirstButtonReturn:
            // The open editor's draft goes into the in-memory plan first, so the export contains it. A save panel of its own,
            // because the main window (and its file exporter) may already be closed. Quits only once the export is written.
            // An open Add cat sheet does not stand in the way of the export; it only keeps the app open afterwards.
            guard store.unsaved.saveEditors() else { return .terminateCancel }
            let panel = NSSavePanel()
            panel.allowedContentTypes = [.json]; panel.nameFieldStringValue = "purrtion-plan.json"
            guard panel.runModal() == .OK, let url = panel.url else { return .terminateCancel }
            do { try PlanCodec.encode(store.plan).write(to: url, options: .atomic); return store.unsaved.hasUnfinishedSheet ? .terminateCancel : .terminateNow }
            catch { NSAlert(error: error).runModal(); return .terminateCancel }
        case .alertSecondButtonReturn: return .terminateNow
        default: return .terminateCancel
        }
    }
}
