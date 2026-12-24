import AppKit
import SwiftUI

/// Reports when its window opens, closes, or is completely covered. A closed window keeps its views
/// in memory, so the pages use this to unload themselves.
struct WindowWatcher: NSViewRepresentable {
    enum State: Equatable { case visible, covered, closed }
    let onChange: (State) -> Void

    func makeNSView(context: Context) -> Watcher { Watcher() }
    func updateNSView(_ view: Watcher, context: Context) { view.onChange = onChange }

    final class Watcher: NSView {
        var onChange: (State) -> Void = { _ in }
        private var state: State?
        private var visibility: NSKeyValueObservation?

        override func viewWillMove(toWindow new: NSWindow?) {
            let center = NotificationCenter.default
            center.removeObserver(self)
            visibility = nil
            guard let new else { return }
            center.addObserver(self, selector: #selector(closing), name: NSWindow.willCloseNotification, object: new)
            // A window reopened behind another app is neither active nor in view, but it is open.
            visibility = new.observe(\.isVisible) { [weak self] _, _ in
                MainActor.assumeIsolated { self?.shown() }
            }
            center.addObserver(self, selector: #selector(shown), name: NSWindow.didChangeOcclusionStateNotification, object: new)
            center.addObserver(self, selector: #selector(shown), name: NSWindow.didBecomeKeyNotification, object: new)
        }

        @objc private func closing() { report(.closed) }

        @objc private func shown() {
            guard let window else { return }
            if window.isKeyWindow || window.occlusionState.contains(.visible) {
                report(.visible)
            } else if window.isVisible || state != .closed {
                report(.covered)
            }
        }

        private func report(_ new: State) {
            guard new != state else { return }
            state = new
            onChange(new)
        }
    }
}
