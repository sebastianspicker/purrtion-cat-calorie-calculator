import XCTest
import PurrtionCore
@testable import Purrtion

final class QuitPromptTests: XCTestCase {
    private func prompt(changes: Bool = false, issue: StorageIssue? = nil, editedInRecovery: Bool = false, recovery: Bool = false) -> QuitPrompt {
        QuitPrompt(hasChanges: changes, storageIssue: issue, editedInRecovery: editedInRecovery, recoveryMode: recovery)
    }

    func testQuitsAtOnceWhenEverythingReachedTheDisk() {
        XCTAssertEqual(prompt(), .none)
        // Damaged file, nothing edited: there is nothing to lose.
        XCTAssertEqual(prompt(issue: .recovery, recovery: true), .none)
    }

    func testEditsMadeInRecoveryModeAreNotLostSilently() {
        XCTAssertEqual(prompt(issue: .recovery, editedInRecovery: true, recovery: true), .recovery)
        XCTAssertEqual(prompt(changes: true, issue: .recovery, recovery: true), .recovery)
    }

    func testAPlanThatFailedToReachTheDiskAsksAndRetries() {
        XCTAssertEqual(prompt(issue: .saveFailed("disk full")), .unwrittenPlan(detail: "disk full"))
        XCTAssertEqual(prompt(issue: .v1BackupFailed("denied")), .unwrittenPlan(detail: "denied"))
        XCTAssertEqual(prompt(changes: true, issue: .saveFailed("disk full")), .unsavedEdits(retryWrite: true))
        XCTAssertEqual(prompt(changes: true), .unsavedEdits(retryWrite: false))
    }

    @MainActor
    func testAnEditorThatGoesAwayDoesNotReleaseTheNextOnesEdits() {
        let unsaved = UnsavedChanges()
        unsaved.register(owner: "cat-2", hasChanges: true) { false }
        unsaved.release("cat-1") // the previous cat's editor disappears after the next one registered
        XCTAssertTrue(unsaved.hasChanges)
        XCTAssertFalse(unsaved.save())
        unsaved.release("cat-2")
        XCTAssertFalse(unsaved.hasChanges)
        XCTAssertTrue(unsaved.save())
    }

    func testAPendingWriteIsAboutThePlanNotOneCat() {
        // Discard on these quits and loses the plan in memory, so the alert must not read like a per-cat question.
        XCTAssertEqual(QuitPrompt.unsavedEdits(retryWrite: false).alertKeys.title, "unsaved.title")
        XCTAssertEqual(QuitPrompt.unsavedEdits(retryWrite: false).alertKeys.discard, "unsaved.discard")
        for prompt in [QuitPrompt.unsavedEdits(retryWrite: true), .unwrittenPlan(detail: "disk full")] {
            XCTAssertEqual(prompt.alertKeys.title, "unsaved.planTitle")
            XCTAssertEqual(prompt.alertKeys.discard, "unsaved.quitWithoutSaving")
        }
    }

    @MainActor
    func testASheetAboveTheCatEditorKeepsBothEditsAndSavesBoth() {
        // The Activities sheet opens over an edited cat: neither may hide the other's unsaved edits.
        let unsaved = UnsavedChanges()
        var saved: [String] = []
        unsaved.register(owner: "cat-1", hasChanges: true) { saved.append("cat-1"); return true }
        unsaved.register(owner: "sheet.activities", hasChanges: false) { saved.append("sheet"); return true }
        XCTAssertTrue(unsaved.hasChanges)
        unsaved.register(owner: "sheet.activities", hasChanges: true) { saved.append("sheet"); return true }
        XCTAssertTrue(unsaved.save())
        XCTAssertEqual(saved, ["sheet", "cat-1"])
        unsaved.release("sheet.activities") // the sheet closes; the cat's edits are still there
        unsaved.register(owner: "cat-1", hasChanges: true) { false }
        XCTAssertTrue(unsaved.hasChanges)
        XCTAssertFalse(unsaved.save())
        unsaved.discard()
        XCTAssertFalse(unsaved.hasChanges)
    }

    @MainActor
    func testACreationSheetWithAnswersAsksOnQuitAndNeverCreatesBehindTheUsersBack() {
        let unsaved = UnsavedChanges()
        unsaved.registerCreationSheet(owner: "sheet.wizard", hasChanges: false)
        XCTAssertFalse(unsaved.hasChanges, "an untouched wizard quits at once")
        unsaved.registerCreationSheet(owner: "sheet.wizard", hasChanges: true)
        XCTAssertTrue(unsaved.hasChanges)
        XCTAssertEqual(QuitPrompt(hasChanges: unsaved.hasChanges, storageIssue: nil, editedInRecovery: false, recoveryMode: false), .unsavedEdits(retryWrite: false))
        XCTAssertFalse(unsaved.save(), "Save cancels the quit; the sheet stays open")
        unsaved.discard() // Discard: the answers are given up and the app quits
        XCTAssertFalse(unsaved.hasChanges)
        unsaved.registerCreationSheet(owner: "sheet.wizard", hasChanges: true)
        unsaved.release("sheet.wizard") // Create or Cancel: the sheet is gone
        XCTAssertFalse(unsaved.hasChanges)
    }

    @MainActor
    func testACreationSheetNeverStandsInTheWayOfSavingTheEditorsBeneathIt() {
        // Recovery-mode export and the retry of a failed write need the editors' drafts in the plan; the sheet's answers are not part of it.
        let unsaved = UnsavedChanges()
        var saved: [String] = []
        unsaved.register(owner: "cat", hasChanges: true) { saved.append("cat"); return true }
        unsaved.registerCreationSheet(owner: "sheet.wizard", hasChanges: true)
        XCTAssertTrue(unsaved.hasUnfinishedSheet)
        XCTAssertTrue(unsaved.saveEditors(), "the cat editor is saved although the wizard is open")
        XCTAssertEqual(saved, ["cat"])
        XCTAssertFalse(unsaved.save(), "but the app stays open: the wizard's answers are not a cat yet")
        XCTAssertEqual(saved, ["cat", "cat"], "Save in the prompt still saves the editor beneath the sheet")
        unsaved.release("sheet.wizard")
        XCTAssertFalse(unsaved.hasUnfinishedSheet); XCTAssertTrue(unsaved.save())
        // An editor that cannot save still stops both.
        unsaved.register(owner: "cat", hasChanges: true) { false }
        unsaved.registerCreationSheet(owner: "sheet.quickAdd", hasChanges: false)
        XCTAssertFalse(unsaved.saveEditors()); XCTAssertFalse(unsaved.save()); XCTAssertFalse(unsaved.hasUnfinishedSheet)
    }

    @MainActor
    func testAnEditorWithoutChangesDoesNotBlockSaving() {
        // An invalid field with no changes (its text never reached the draft) must not stop the retry of a failed write.
        let unsaved = UnsavedChanges()
        unsaved.register(owner: "cat-1", hasChanges: false) { false }
        XCTAssertTrue(unsaved.save())
    }
}
