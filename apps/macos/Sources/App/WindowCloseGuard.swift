import AppKit
import SwiftUI

/// Asks before the main window closes (⌘W, the close button) while an editor has unsaved changes.
/// SwiftUI has no close hook, so this wraps the window's own delegate and forwards every other call to it.
@MainActor
final class WindowCloseGuard: NSObject, NSWindowDelegate {
    // Read by the Objective-C forwarding overrides below, which AppKit calls on the main thread.
    nonisolated(unsafe) private weak var original: (any NSWindowDelegate)?
    private let shouldClose: () -> Bool

    init(window: NSWindow, shouldClose: @escaping () -> Bool) {
        original = window.delegate
        self.shouldClose = shouldClose
        super.init()
        window.delegate = self
    }
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        shouldClose() && (original?.windowShouldClose?(sender) ?? true)
    }
    nonisolated override func responds(to aSelector: Selector!) -> Bool {
        super.responds(to: aSelector) || (original?.responds(to: aSelector) ?? false)
    }
    nonisolated override func forwardingTarget(for aSelector: Selector!) -> Any? {
        original?.responds(to: aSelector) == true ? original : super.forwardingTarget(for: aSelector)
    }
}

/// Installs a `WindowCloseGuard` on the window that shows this view; the view keeps the guard alive.
struct WindowCloseGuardInstaller: NSViewRepresentable {
    let shouldClose: () -> Bool
    func makeNSView(context: Context) -> GuardView { GuardView(shouldClose: shouldClose) }
    func updateNSView(_ view: GuardView, context: Context) {}

    final class GuardView: NSView {
        private let shouldClose: () -> Bool
        private var closeGuard: WindowCloseGuard?
        init(shouldClose: @escaping () -> Bool) {
            self.shouldClose = shouldClose
            super.init(frame: .zero)
        }
        required init?(coder: NSCoder) { nil }
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            // Install once, and again if SwiftUI replaced the delegate (with no delegate at all, nil !== nil alone would skip it).
            guard let window, closeGuard == nil || window.delegate !== closeGuard else { return }
            closeGuard = WindowCloseGuard(window: window, shouldClose: shouldClose)
        }
    }
}
