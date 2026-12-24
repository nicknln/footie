import SwiftUI

/// Results, live matches and fixtures in one list starting at "now", beside the league's latest week.
struct TimelineView: View {
    @Environment(ScoreStore.self) private var store
    @State private var isWide = true
    /// Room for both. In a smaller window, a switch at the top chooses one.
    private static let wideWidth: CGFloat = 900

    var body: some View {
        @Bindable var store = store
        let wideWidth = z(Self.wideWidth)
        let showsWeek = store.showsWeek
        VStack(spacing: 0) {
            if store.hasMatches {
                if !isWide {
                    Picker("Show", selection: $store.showsWeek) {
                        Text("Matches").tag(false)
                        Text("This Week").tag(true)
                    }
                    .pickerStyle(.segmented).labelsHidden().fixedSize().padding(.top, z(12))
                }
                // Both stay ready, because rebuilding hundreds of rows on each switch lags.
                SideBySide(isSplit: isWide, firstMaxWidth: z(700)) {
                    KeptPage(isShown: isWide || !showsWeek) { TimelinePanes() }
                    KeptPage(isShown: isWide || showsWeek) {
                        WeekPage().accessibilityHidden(store.isAsking)
                    }
                }
            } else {
                placeholder.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(Palette.window)
        .onGeometryChange(for: Bool.self) { $0.size.width >= wideWidth } action: {
            isWide = $0
            store.askCoversTimeline = !$0
        }
    }

    @ViewBuilder private var placeholder: some View {
        if store.isLoading {
            ProgressView("Loading matches…")
        } else {
            ContentUnavailableView {
                Label("Scores unavailable", systemImage: "wifi.exclamationmark")
            } description: {
                Text(store.errorMessage ?? "No matches were found.")
            } actions: {
                Button("Try Again") { Task { await store.refreshAll() } }
            }
        }
    }
}

/// Two views next to each other, or in the same place when there's only room for one.
private struct SideBySide: Layout {
    let isSplit: Bool
    let firstMaxWidth: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions()
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let first = isSplit ? min(bounds.width / 2, firstMaxWidth) : bounds.width
        let x = isSplit ? bounds.minX + first : bounds.minX
        subviews[0].place(at: bounds.origin, proposal: .init(width: first, height: bounds.height))
        subviews[1].place(at: .init(x: x, y: bounds.minY), proposal: .init(width: bounds.maxX - x, height: bounds.height))
    }
}

/// The timeline of every match and the one of followed teams, with the answers to questions on top if there isn't room beside them.
private struct TimelinePanes: View {
    @Environment(ScoreStore.self) private var store
    /// Whether each list, by its `followingOnly`, has been opened.
    @State private var opened: Set<Bool> = []

    var body: some View {
        // Lists stay ready once opened, because rebuilding hundreds of rows on each switch lags.
        ZStack {
            pane(followingOnly: false)
            pane(followingOnly: true)
        }
        .onChange(of: store.showsFollowingOnly, initial: true) { opened.insert($1) }
        .accessibilityHidden(store.expansion != nil)
        .overlay { ExpandedMatchLayer() }
    }

    private func pane(followingOnly: Bool) -> some View {
        let isShown = store.showsFollowingOnly == followingOnly
        return KeptPage(isShown: isShown) {
            if isShown || opened.contains(followingOnly) { TimelinePane(followingOnly: followingOnly) }
        }
    }
}

/// One scrolling list: every match, or only those of followed teams.
private struct TimelinePane: View {
    // Reading `showsFollowingOnly` here would redraw every row on each switch. PaneScroller does it instead.
    @Environment(ScoreStore.self) private var store
    let followingOnly: Bool
    fileprivate static let nowID = "now"

    var body: some View {
        let timeline = store.timeline(followingOnly: followingOnly)
        if timeline.isEmpty {
            noFollowedMatches
        } else {
            ScrollViewReader { proxy in
                list(timeline, proxy)
                    .modifier(PaneScroller(followingOnly: followingOnly, proxy: proxy))
            }
        }
    }

    private var noFollowedMatches: some View {
        ContentUnavailableView {
            Label("No matches for your teams", systemImage: "star")
        } description: {
            Text("Click any match, then follow a team to see it here.")
        } actions: {
            Button("Show All Matches") { store.showsFollowingOnly = false }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func list(_ timeline: ScoreStore.Timeline, _ proxy: ScrollViewProxy) -> some View {
        DraggableScrollView {
            // Deliberately not a lazy stack, which guesses the height of rows it hasn't drawn, so the
            // list drifts away from "now" when it corrects them. NearbyMatches knows them exactly.
            VStack(alignment: .leading, spacing: 0) {
                if timeline.hasEarlier {
                    Button("Show Earlier Results", systemImage: "chevron.up") { showEarlier(timeline, proxy) }
                        .buttonStyle(.borderless)
                        .frame(maxWidth: .infinity)
                        .padding(z(12))
                }
                ForEach(timeline.past) { day in
                    DaySection(date: day.date) { NearbyMatches(matches: day.matches) }
                }
                DaySection(date: store.today, showsDot: !timeline.finishedToday.isEmpty) {
                    MatchGroups(matches: timeline.finishedToday)
                    NowMarker(text: nowText(timeline)).id(Self.nowID)
                    MatchGroups(matches: timeline.live)
                    MatchGroups(matches: timeline.laterToday)
                }
                ForEach(timeline.future) { day in
                    DaySection(date: day.date) { NearbyMatches(matches: day.matches) }
                }
            }
            .overlay(alignment: .leading) { DragStrip().frame(width: Rail.contentX) }
            .frame(maxWidth: z(680))
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.bottom, z(24))
        }
    }

    /// Adds older days above, keeping the day being read in place.
    private func showEarlier(_ timeline: ScoreStore.Timeline, _ proxy: ScrollViewProxy) {
        let firstDay = timeline.past.first?.date ?? store.today
        store.showEarlier()
        Task {
            try? await Task.sleep(for: .milliseconds(50))
            proxy.scrollTo(firstDay, anchor: .top)
        }
    }

    private func nowText(_ timeline: ScoreStore.Timeline) -> String {
        if !timeline.live.isEmpty { return "Now, \(timeline.live.count) live" }
        if let next = timeline.laterToday.first(where: { $0.phase == .scheduled }) {
            return "Now, next kick-off at \(next.statusText)"
        }
        guard let next = timeline.future.first else { return "Now, no matches coming up" }
        return "Now, next matches \(DateMarker.relative(next.date))"
    }
}

/// Keeps a list at "now" when it first appears or is switched to, and follows scroll requests.
private struct PaneScroller: ViewModifier {
    @Environment(ScoreStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isLaidOut = false
    let followingOnly: Bool
    let proxy: ScrollViewProxy

    private var isShown: Bool { store.showsFollowingOnly == followingOnly }

    func body(content: Content) -> some View {
        content
            // Scrolling before the scroll view knows its content's size is ignored.
            .onScrollGeometryChange(for: Bool.self) {
                $0.contentSize.height > 0 && $0.containerSize.height > 0
            } action: { _, isReady in
                guard isReady, !isLaidOut else { return }
                isLaidOut = true
                scrollSoon(animated: false)
            }
            .onChange(of: isShown) {
                // Waits a frame, because a list that has just come back into the window ignores scrolling.
                if isShown, store.scrollRequest == nil { scrollSoon(after: .milliseconds(16), animated: false) }
            }
            .onChange(of: store.scrollRequest) { _, request in
                if isShown, request != nil { scrollSoon(animated: true) }
            }
    }

    /// Lets a newly opened match be laid out first.
    private func scrollSoon(after wait: Duration = .milliseconds(50), animated: Bool) {
        Task {
            try? await Task.sleep(for: wait)
            withAnimation(animated && !reduceMotion ? .default : nil) { scroll() }
        }
    }

    private func scroll() {
        let anchor = UnitPoint(x: 0.5, y: 0.2)
        if isShown, let match = store.scrollRequest?.matchID {
            proxy.scrollTo(match, anchor: anchor)
        } else {
            proxy.scrollTo(TimelinePane.nowID, anchor: anchor)
        }
    }
}

/// A scroll view whose content can also be dragged by a `DragStrip`. It holds the scroll position
/// itself, so that scrolling doesn't redraw the rows.
private struct DraggableScrollView<Content: View>: View {
    @ViewBuilder let content: Content
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var position = ScrollPosition()
    @State private var drag = TimelineDrag()

    var body: some View {
        ScrollView { content.environment(drag) }
            // Opening a match should push later rows down, not move the ones above it.
            .defaultScrollAnchor(.top, for: .sizeChanges)
            // The dates already show where you are.
            .scrollIndicators(.never)
            .scrollPosition($position)
            .onScrollGeometryChange(for: [CGFloat].self) {
                let insets = $0.contentInsets
                return [$0.contentOffset.y + insets.top,
                        $0.contentSize.height + insets.top + insets.bottom - $0.containerSize.height]
            } action: { _, new in
                drag.top = new[0]
                drag.maxTop = max(0, new[1])
            }
            .onAppear {
                drag.scroll = { top, animation in withAnimation(reduceMotion ? nil : animation) { position.scrollTo(y: top) } }
            }
    }
}

@MainActor
@Observable
private final class TimelineDrag {
    private(set) var isDragging = false
    @ObservationIgnored var top: CGFloat = 0
    @ObservationIgnored var maxTop: CGFloat = 0
    @ObservationIgnored var scroll: (CGFloat, Animation?) -> Void = { _, _ in }
    @ObservationIgnored private var start: CGFloat = 0

    func move(by distance: CGFloat) {
        if !isDragging {
            isDragging = true
            start = top
        }
        scroll(clamped(start - distance), nil)
    }

    /// Carries on a little after a flick, like scrolling does.
    func end(predicted distance: CGFloat) {
        guard isDragging else { return }
        isDragging = false
        let target = clamped(start - distance)
        if abs(target - top) > 1 { scroll(target, .easeOut(duration: 0.5)) }
    }

    private func clamped(_ value: CGFloat) -> CGFloat { min(max(0, value), maxTop) }
}

/// Covers the dates and their line, which can be grabbed to scroll the timeline.
private struct DragStrip: View {
    @Environment(TimelineDrag.self) private var drag

    var body: some View {
        Color.clear
            .contentShape(.rect)
            .pointerStyle(drag.isDragging ? .grabActive : .grabIdle)
            .gesture(DragGesture(minimumDistance: 2, coordinateSpace: .global)
                .onChanged { drag.move(by: $0.translation.height) }
                .onEnded { drag.end(predicted: $0.predictedEndTranslation.height) })
    }
}

/// Positions shared by everything drawn along the timeline's line.
@MainActor
private enum Rail {
    static var dateWidth: CGFloat { z(96) }
    /// The centre of the line.
    static var lineX: CGFloat { z(114) }
    /// Where the matches start.
    static var contentX: CGFloat { z(128) }
    /// The centre of a day's dot, level with its number.
    static var dotY: CGFloat { z(44) }
    /// The centre of the "now" dot, measured from the top of its line.
    static var nowY: CGFloat { z(20) }
}

/// A day's matches, with its date beside them on the line. The date stays in view while the day does.
private struct DaySection<Content: View>: View {
    let date: Date
    var showsDot = true
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) { content }
            .frame(maxWidth: .infinity, minHeight: z(92), alignment: .topLeading)
            .padding(.leading, Rail.contentX)
            .padding(.bottom, z(16))
            .background(alignment: .topLeading) {
                Rectangle().fill(.quaternary).frame(width: z(1)).offset(x: Rail.lineX - 0.5)
            }
            .overlay(alignment: .topLeading) {
                DateMarker(date: date, showsDot: showsDot)
                    .accessibilitySortPriority(1)
                    .visualEffect { marker, geometry in
                        let hidden = -geometry.frame(in: .scrollView).minY
                        let room = (geometry.bounds(of: .named("day"))?.maxY ?? 0) - geometry.size.height
                        return marker.offset(y: min(max(0, hidden), max(0, room)))
                    }
            }
            .coordinateSpace(.named("day"))
            // The date is drawn last but belongs first when read aloud.
            .accessibilityElement(children: .contain)
            .id(date)
    }
}

private struct DateMarker: View {
    let date: Date
    let showsDot: Bool

    static func relative(_ date: Date) -> String {
        let calendar = Calendar.current
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: .now), to: date).day ?? 0
        return switch days {
        case 0: "today"
        case 1: "tomorrow"
        case -1: "yesterday"
        case 2...: "in \(days) days"
        default: "\(-days) days ago"
        }
    }

    var body: some View {
        let relative = Self.relative(date)
        VStack(alignment: .trailing, spacing: z(1)) {
            Text(date.formatted(.dateTime.weekday(.wide))).font(.z(.callout)).foregroundStyle(Palette.secondaryText)
            Text(date.formatted(.dateTime.day())).font(.score(32)).frame(height: z(30))
            Text("\(date.formatted(.dateTime.month(.abbreviated))), \(relative)").font(.z(.caption)).foregroundStyle(Palette.secondaryText)
        }
        .lineLimit(1)
        .frame(width: Rail.dateWidth, alignment: .trailing)
        .padding(.top, z(12))
        .padding(.bottom, z(8))
        .overlay(alignment: .topLeading) {
            if showsDot {
                Circle().fill(.gray).frame(width: z(9), height: z(9))
                    .offset(x: Rail.lineX - z(4.5), y: Rail.dotY - z(4.5))
            }
        }
        .accessibilityElement()
        .accessibilityLabel("\(date.formatted(.dateTime.weekday(.wide).day().month(.wide))), \(relative)")
        .accessibilityAddTraits(.isHeader)
    }
}

/// Marks the present, with a green dot on the line.
private struct NowMarker: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var arrivals = 0
    let text: String

    var body: some View {
        Text(text)
            .fontWeight(.semibold)
            .padding(.leading, z(16))
            .frame(height: Rail.nowY * 2)
            .overlay(alignment: .leading) {
                // It breathes a few times when it comes into view. Forever would keep the Mac busy.
                Image(systemName: "circle.fill").resizable()
                    .symbolEffect(.breathe, options: .repeat(3), value: reduceMotion ? 0 : arrivals)
                    .frame(width: z(13), height: z(13)).offset(x: Rail.lineX - Rail.contentX - z(6.5))
                    .accessibilityHidden(true)
            }
            .onScrollVisibilityChange { if $0 { arrivals += 1 } }
            .foregroundStyle(.live)
            .accessibilityAddTraits(.isHeader)
    }
}

/// A day's matches, drawn only while they are within a screen of being seen. Other times an empty
/// space of exactly the same height stands in, which saves a lot of memory and layout work.
struct NearbyMatches: View {
    /// Everything that can change the height.
    private struct Contents: Equatable {
        let matches: [Match.ID]
        let previews: [Match.ID]
        let open: [Match.ID]
        let zoom: Double
    }

    @Environment(ScoreStore.self) private var store
    @Environment(\.accessibilityVoiceOverEnabled) private var isVoiceOverOn
    @Environment(\.accessibilitySwitchControlEnabled) private var isSwitchControlOn
    @State private var isNear = false
    @State private var measured: (contents: Contents, height: CGFloat)?
    let matches: [Match]

    var body: some View {
        let contents = Contents(matches: matches.map(\.id), previews: matches.filter(store.hasPreview).map(\.id),
                                open: matches.filter(store.isOpen).map(\.id), zoom: Zoom.shared.scale)
        // A match about to be scrolled to has to exist first.
        // VoiceOver and Switch Control move through matches that aren't on screen yet.
        let isWanted = isVoiceOverOn || isSwitchControlOn || matches.contains { $0.id == store.scrollRequest?.matchID }
        Group {
            if !isNear, !isWanted, let height = height(of: contents) {
                Color.clear.frame(height: height)
            } else {
                VStack(alignment: .leading, spacing: 0) { MatchGroups(matches: matches) }
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { measured = (contents, $0) }
            }
        }
        .onGeometryChange(for: Bool.self) { geometry in
            let screen = geometry.bounds(of: .scrollView)?.height ?? 0
            let frame = geometry.frame(in: .scrollView)
            return frame.maxY > -screen && frame.minY < screen * 2
        } action: { isNear = $0 }
    }

    /// Known without drawing when every match is closed. Otherwise it has to have been drawn once.
    private func height(of contents: Contents) -> CGFloat? {
        if contents.previews.isEmpty, contents.open.isEmpty { return MatchGroups.closedHeight(of: matches) }
        return measured?.contents == contents ? measured?.height : nil
    }
}

/// Matches under a heading for each competition.
struct MatchGroups: View {
    @Environment(ScoreStore.self) private var store
    let matches: [Match]

    private struct Group: Identifiable {
        let id: String
        let name: String
        let matches: [Match]
    }

    private static let titleHeight: CGFloat = 14
    private static let titleTop: CGFloat = 12, titleBottom: CGFloat = 5

    /// The exact height of these matches with none open, which lets a day hold its place before it is drawn.
    static func closedHeight(of matches: [Match]) -> CGFloat {
        let headings = CGFloat(Set(matches.map(\.league)).count) * z(titleTop + titleHeight + titleBottom)
        return headings + CGFloat(matches.count) * z(TimelineRow.closedHeight)
    }

    /// IDs must be unique across the whole timeline, or repeated competition names disappear.
    private var groups: [Group] {
        League.allCases.compactMap { league in
            let own = matches.filter { $0.league == league }
            return own.first.map { Group(id: "\(league.id)-\($0.id)", name: league.name, matches: own) }
        }
    }

    var body: some View {
        ForEach(groups) { group in
            let title = Text(group.name)
                .font(.z(.subheadline))
                .foregroundStyle(Palette.secondaryText)
                .frame(height: z(Self.titleHeight))
                .padding(.horizontal, z(16))
                .padding(.top, z(Self.titleTop))
                .padding(.bottom, z(Self.titleBottom))
                .id("title-\(group.id)")
                .accessibilityAddTraits(.isHeader)
            let rows = ForEach(group.matches) { match in
                if store.hasPreview(match) {
                    MatchPreview(match: match).padding(.horizontal, z(8)).padding(.vertical, z(6))
                } else {
                    TimelineRow(match: match)
                }
            }
            VStack(alignment: .leading, spacing: 0) { title; rows }
        }
    }
}
