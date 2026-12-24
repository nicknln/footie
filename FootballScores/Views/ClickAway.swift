import SwiftUI

/// Calls `action` when the page or sidebar is clicked anywhere outside this view, and lets the click
/// carry on to whatever it landed on. The toolbar is left out: its Ask button closes Ask by itself.
struct ClickAway: NSViewRepresentable {
    let action: () -> Void

    func makeNSView(context: Context) -> Watcher { Watcher() }
    func updateNSView(_ view: Watcher, context: Context) { view.action = action }
    static func dismantleNSView(_ view: Watcher, coordinator: ()) { view.stop() }

    final class Watcher: NSView {
        var action: () -> Void = {}
        private var monitor: Any?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            stop()
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
                self?.clicked(event)
                return event
            }
        }

        func stop() {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
        }

        private func clicked(_ event: NSEvent) {
            guard let window, event.window === window, window.contentLayoutRect.contains(event.locationInWindow),
                  !convert(bounds, to: nil).contains(event.locationInWindow) else { return }
            // After the click has been delivered, so what it landed on is still there to receive it.
            RunLoop.main.perform { [weak self] in MainActor.assumeIsolated { self?.action() } }
        }

        // Only watches. Clicks on the bubbles go to the bubbles.
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
}
