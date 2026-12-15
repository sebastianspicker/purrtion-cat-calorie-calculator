import SwiftUI

extension View {
    /// Put this on a view's `body` for every state that only a sheet, a confirmation dialog or an alert reads.
    ///
    /// A presentation in the detail column did not come up when its state changed unless `body` itself read that state:
    /// "Add food", "Edit" on a food, "Reset to sample plan" and "Remove cat" did nothing (seen on macOS 27.2 on 2026-12-15
    /// by driving the built app; the presentations of the window's root view and those inside a sheet were not affected).
    /// The call reads the state in `body` and hands it to a modifier, so `body` is evaluated again when it changes.
    /// No unit test can catch a missing call: open a new sheet or dialog once in the running app.
    func presentationTrigger<Value: Equatable>(_ value: Value) -> some View {
        onChange(of: value) { _, _ in }
    }
}
