import AppKit
import Testing
@testable import FootballScores

/// Pages unload when the window closes, so it would stay empty if reopening ever went unnoticed.
@MainActor
struct WindowWatcherTests {
    @Test func noticesAWindowReopenedBehindOthers() {
        let window = NSWindow(contentRect: NSRect(x: -4000, y: -4000, width: 50, height: 50), styleMask: [.titled, .closable],
                              backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        var states: [WindowWatcher.State] = []
        let watcher = WindowWatcher.Watcher()
        watcher.onChange = { states.append($0) }
        window.contentView?.addSubview(watcher)
        for _ in 1...2 {
            window.orderBack(nil)
            #expect(states.last != nil && states.last != .closed)
            window.close()
            #expect(states.last == .closed)
        }
    }
}
