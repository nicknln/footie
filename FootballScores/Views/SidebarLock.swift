import AppKit
import SwiftUI

/// Fixes the sidebar's width and stops it being hidden by dragging its edge or narrowing the window.
/// SwiftUI has no setting for this, so it's switched off on the split view underneath.
struct SidebarLock: NSViewRepresentable {
    let width: CGFloat

    func makeNSView(context: Context) -> LockView { LockView(width: width) }
    func updateNSView(_ view: LockView, context: Context) { view.lock() }

    final class LockView: NSView {
        private let width: CGFloat
        private weak var item: NSSplitViewItem?
        private var observations: [NSKeyValueObservation] = []

        init(width: CGFloat) {
            self.width = width
            super.init(frame: .zero)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("Not used") }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            lock()
        }

        override func layout() {
            super.layout()
            lock()
        }

        func lock() {
            if item == nil { findSidebar() }
            guard let item else { return }
            if item.minimumThickness != width { item.minimumThickness = width }
            if item.maximumThickness != width { item.maximumThickness = width }
            if item.canCollapse { item.canCollapse = false }
            if item.canCollapseFromWindowResize { item.canCollapseFromWindowResize = false }
        }

        private func findSidebar() {
            var view = superview
            while let current = view {
                if let split = current as? NSSplitView, let controller = split.delegate as? NSSplitViewController {
                    item = controller.splitViewItems.first
                    guard let item else { return }
                    // SwiftUI resets these whenever it updates the split view, so they're put back at once.
                    observations = [
                        item.observe(\.canCollapse) { [weak self] _, _ in MainActor.assumeIsolated { self?.lock() } },
                        item.observe(\.canCollapseFromWindowResize) { [weak self] _, _ in MainActor.assumeIsolated { self?.lock() } },
                        item.observe(\.minimumThickness) { [weak self] _, _ in MainActor.assumeIsolated { self?.lock() } },
                        item.observe(\.maximumThickness) { [weak self] _, _ in MainActor.assumeIsolated { self?.lock() } },
                    ]
                    return
                }
                view = current.superview
            }
        }
    }
}
