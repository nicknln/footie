import AppKit
import Testing
@testable import FootballScores

/// Pages are stacked, so a hidden one must never catch clicks meant for the page below it, or do any work.
@MainActor
struct KeptPageTests {
    private func hit(hidden: Bool) -> NSView? {
        let page = NSView()
        let holder = PageHolder(page)
        holder.isShowing = !hidden
        holder.frame = NSRect(x: 0, y: 0, width: 100, height: 100)
        return holder.hitTest(NSPoint(x: 50, y: 50))
    }

    @Test func hiddenPagesLetClicksThrough() { #expect(hit(hidden: true) == nil) }
    @Test func shownPagesTakeClicks() { #expect(hit(hidden: false) != nil) }

    @Test func aPageComesBackAtTheWindowsNewSize() {
        let page = NSView(), holder = PageHolder(page)
        holder.isShowing = true
        holder.isShowing = false
        #expect(page.superview == nil)
        holder.frame = NSRect(x: 0, y: 0, width: 300, height: 200)
        holder.isShowing = true
        #expect(page.superview === holder && page.frame == holder.bounds)
    }
}
