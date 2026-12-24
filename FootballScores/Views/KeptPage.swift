import SwiftUI

/// A page that stays loaded while another one is showing, so returning to it is quick.
/// It leaves the window meanwhile, so it does no work and is out of reach of VoiceOver, the keyboard
/// and the pointer. Anything that has changed is drawn once, when it comes back.
struct KeptPage<Content: View>: NSViewRepresentable {
    @Environment(ScoreStore.self) private var store
    @Environment(Notifier.self) private var notifier
    let isShown: Bool
    @ViewBuilder let content: Content

    /// A hosting view starts a new environment, so what pages rely on is passed along.
    struct Root: View {
        let store: ScoreStore
        let notifier: Notifier
        let content: Content

        var body: some View {
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .font(.z(.body))
                .environment(store)
                .environment(notifier)
        }
    }

    private var root: Root { Root(store: store, notifier: notifier, content: content) }

    func makeNSView(context: Context) -> PageHolder {
        let page = NSHostingView(rootView: root)
        page.sizingOptions = [] // Fills the space it is given.
        page.safeAreaRegions = []
        let holder = PageHolder(page)
        holder.isShowing = isShown
        return holder
    }

    func updateNSView(_ holder: PageHolder, context: Context) {
        (holder.page as? NSHostingView<Root>)?.rootView = root
        holder.isShowing = isShown
    }
}

/// Holds a page only while it is showing, so that resizing the window or following a team
/// doesn't lay out every page.
final class PageHolder: NSView {
    let page: NSView
    var isShowing = false {
        didSet {
            guard isShowing != oldValue else { return }
            if isShowing {
                fitPage()
                addSubview(page)
            } else {
                page.removeFromSuperview()
            }
        }
    }

    init(_ page: NSView) {
        self.page = page
        super.init(frame: .zero)
        autoresizesSubviews = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Not used") }

    override func setFrameSize(_ size: NSSize) {
        super.setFrameSize(size)
        if isShowing { fitPage() }
    }

    /// Pages are stacked, so one that isn't showing must let the mouse through to the one that is.
    override func hitTest(_ point: NSPoint) -> NSView? {
        let hit = super.hitTest(point)
        return hit === self ? nil : hit
    }

    func fitPage() {
        if page.frame != bounds { page.frame = bounds }
    }
}
