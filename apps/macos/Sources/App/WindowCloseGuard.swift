import AppKit
import SwiftUI

/// Asks before the main window closes (⌘W, the close button) while an editor has unsaved changes.
/// SwiftUI has no close hook, so this wraps the window's own delegate and forwards every other call to it.
@MainActor
final class WindowCloseGuard: NSObject, NSWindowDelegate {
    // Read by the Objective-C forwarding overrides below, which AppKit calls on the main thread.
    nonisolated(unsafe) private(set) weak var original: (any NSWindowDelegate)?
    private let shouldClose: () -> Bool

    init(window: NSWindow, shouldClose: @escaping () -> Bool) {
        // Never wrap another guard: when that guard is freed, the chain to the window's real delegate would end at nil.
        let current = window.delegate
        if let inner = current as? WindowCloseGuard { original = inner.original } else { original = current }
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
        private var delegateObservation: NSKeyValueObservation?
        init(shouldClose: @escaping () -> Bool) {
            self.shouldClose = shouldClose
            super.init(frame: .zero)
        }
        required init?(coder: NSCoder) { nil }

        /// Leaving a window (the view is rebuilt, or the window is kept for reuse after a close): hand the window its own
        /// delegate back. `NSWindow.delegate` is weak, so a guard that is freed while installed would leave the window
        /// with no delegate at all, and SwiftUI's would be lost for good.
        override func viewWillMove(toWindow newWindow: NSWindow?) {
            if let old = window, newWindow !== old {
                delegateObservation = nil
                if let installed = closeGuard, old.delegate === installed { old.delegate = installed.original }
                closeGuard = nil
            }
            super.viewWillMove(toWindow: newWindow)
        }
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let window else { return }
            install(on: window)
            // If the window's delegate is set again later (SwiftUI may do so after this view is in place), wrap the new one too.
            // A delegate of nil is left alone: AppKit clears it while a window goes away.
            delegateObservation = window.observe(\.delegate) { [weak self] window, _ in
                MainActor.assumeIsolated { if window.delegate != nil { self?.install(on: window) } }
            }
        }
        private var installing = false
        private func install(on window: NSWindow) {
            // Creating the guard sets the delegate, which reports back here through the observation: `installing` stops that loop.
            guard !installing, closeGuard == nil || window.delegate !== closeGuard else { return }
            installing = true; defer { installing = false }
            closeGuard = WindowCloseGuard(window: window, shouldClose: shouldClose)
        }
    }
}
