import SwiftUI

/// Ask, as floating bubbles and one card over the top right corner of any page.
struct AskOverlay: View {
    @Environment(ScoreStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var contentHeight: CGFloat = 0

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .topTrailing) {
                if store.isAsking {
                    // Fades the page out towards the corner, and still lets clicks through to it.
                    // Solid from just left of the bubbles, so nothing shows between or behind them.
                    let fade = fade(in: geometry.size.width)
                    Palette.window.frame(width: fade.ramp + fade.solid)
                        .mask {
                            HStack(spacing: 0) {
                                LinearGradient(stops: [0, 0.3, 0.6, 0.82, 0.94, 0.99, 1].enumerated().map { .init(color: .black.opacity($1), location: Double($0) / 6) },
                                               startPoint: .leading, endPoint: .trailing).frame(width: fade.ramp)
                                Color.black
                            }
                        }
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .allowsHitTesting(false).transition(.opacity)
                    // What has faded out completely can't be clicked by accident. Clicking it only closes Ask.
                    Color.clear.frame(width: fade.solid).contentShape(.rect).onTapGesture {}.accessibilityHidden(true)
                    VStack(spacing: z(10)) {
                        if store.conversation.isEmpty { Greeting() } else { conversation(maxHeight: geometry.size.height - z(80)) }
                        OverlayField()
                    }
                    .frame(width: min(geometry.size.width - z(24), z(470)))
                    .background { ClickAway { store.isAsking = false } }
                    .padding(z(14))
                    .transition(reduceMotion ? .opacity : .scale(scale: 0.94, anchor: .topTrailing).combined(with: .opacity))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
        }
        .animation(reduceMotion ? .easeOut(duration: 0.12) : .spring(duration: 0.32, bounce: 0.18), value: store.isAsking)
    }

    /// Beside the timeline it covers This Week but stops at the matches. Elsewhere it blends further in.
    private func fade(in width: CGFloat) -> (solid: CGFloat, ramp: CGFloat) {
        let solid = min(width, z(540))
        guard store.openTeam == nil, store.page == .timeline, !store.askCoversTimeline else { return (solid, min(z(420), width - solid)) }
        let week = width - min(width / 2, z(700)), left = week - solid
        // A sliver of This Week would only look like a mistake.
        return left < z(200) ? (week - z(8), z(16)) : (solid, min(left, z(420)))
    }

    private func conversation(maxHeight: CGFloat) -> some View {
        ScrollViewReader { scroll in
            ScrollView {
                VStack(alignment: .leading, spacing: z(10)) {
                    ForEach(store.conversation) { Exchange(asked: $0, isLatest: $0.id == store.asked?.id).id($0.id) }
                }
                .padding(z(4))
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
            }
            .scrollIndicators(.never).scrollClipDisabled(contentHeight <= maxHeight)
            .frame(height: min(max(contentHeight, 40), maxHeight))
            .onChange(of: store.asked) { _, asked in
                guard let asked else { return }
                withAnimation(reduceMotion ? nil : .snappy) { scroll.scrollTo(asked.id, anchor: .top) }
            }
            .onAppear { if let asked = store.asked { scroll.scrollTo(asked.id, anchor: .top) } }
        }
    }
}

private extension View {
    /// The white, softly raised surface that everything in the overlay sits on.
    func floating(_ radius: CGFloat) -> some View {
        background(Palette.card, in: .rect(cornerRadius: radius))
            .overlay { RoundedRectangle(cornerRadius: radius).strokeBorder(.primary.opacity(0.08)) }
            .shadow(color: .black.opacity(0.1), radius: 8, y: 3)
    }
}

/// A small floating button, outlined in a club's colour when it's the one chosen.
private struct FloatingPill<Label: View>: View {
    var colour: Color?
    let action: () -> Void
    @ViewBuilder let label: Label
    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            label.lineLimit(1).padding(.horizontal, z(12)).frame(height: z(34))
                .background(Palette.card, in: .capsule)
                .overlay { Capsule().fill(.primary.opacity(isHovering ? 0.05 : 0)) }
                .overlay { Capsule().strokeBorder(colour ?? .primary.opacity(0.08), lineWidth: colour == nil ? 1 : 1.5) }
                .shadow(color: .black.opacity(0.08), radius: 5, y: 2).contentShape(.capsule)
        }
        .buttonStyle(.plain).onHover { isHovering = $0 }
    }
}

/// Before anything is asked: questions about the page you're on and your teams.
private struct Greeting: View {
    @Environment(ScoreStore.self) private var store

    private var ideas: [(Team, String)] {
        let teams = store.openTeam.map { [$0] } ?? Array(store.followedTeamList.prefix(3))
        guard let first = teams.first else { return [] }
        return [(first, "How did \(first.shortName) get on?")] + (teams.count > 1 ? [(teams[1], "When do \(teams[1].shortName) play next?")] : [(first, "Who do \(first.shortName) play next?")])
            + [(first, "\(first.shortName)’s last win")] + (teams.count > 2 ? [(teams[2], "Where are \(teams[2].shortName) in the table?")] : [(first, "Where are \(first.shortName) in the table?")])
    }

    var body: some View {
        VStack(alignment: .leading, spacing: z(10)) {
            Speaker()
            Text(store.openTeam.map { "What would you like to know about \($0.shortName)?" } ?? "Ask me about any match, team or table.")
                .padding(.horizontal, z(16)).padding(.vertical, z(11)).floating(20)
            Flow(spacing: z(8)) {
                ForEach(ideas, id: \.1) { team, idea in
                    FloatingPill { store.ask(idea) } label: { HStack(spacing: z(7)) { Crest(team: team, size: z(18)); Text(idea) } }
                }
                FloatingPill { store.ask("Premier League fixtures this weekend") } label: {
                    HStack(spacing: z(7)) { Image(systemName: "calendar").foregroundStyle(Palette.link); Text("Premier League fixtures this weekend") }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding(z(4))
    }
}

private struct Speaker: View {
    var body: some View {
        HStack(spacing: z(8)) {
            Image(systemName: "soccerball").font(.system(size: z(12), weight: .semibold)).foregroundStyle(.white)
                .frame(width: z(22), height: z(22)).background(Color(red: 0.05, green: 0.5, blue: 0.26), in: .rect(cornerRadius: 6))
            Text("Football Scores").fontWeight(.semibold)
        }
        .accessibilityHidden(true)
    }
}

private struct Exchange: View {
    @Environment(ScoreStore.self) private var store
    let asked: ScoreStore.Asked
    let isLatest: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: z(10)) {
            Text(asked.question).fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, z(16)).padding(.vertical, z(11)).floating(20)
                .padding(.leading, z(70)).frame(maxWidth: .infinity, alignment: .trailing).accessibilityAddTraits(.isHeader)
            Speaker()
            if let answer = asked.answer {
                Text(answer.words).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                    .padding(.horizontal, z(16)).padding(.vertical, z(11)).floating(20).padding(.trailing, z(24))
                // Only the latest answer keeps its card, so the conversation stays short.
                if isLatest { details(answer) }
            } else {
                HStack(spacing: z(8)) { ProgressView().controlSize(.small); Text("Looking it up…").foregroundStyle(Palette.secondaryText) }
                    .padding(.horizontal, z(16)).padding(.vertical, z(11)).floating(20)
            }
        }
        .transition(.opacity)
    }

    @ViewBuilder private func details(_ answer: Answer) -> some View {
        if answer.matches.count == 1, let match = answer.matches.first, !store.hides(match) {
            MatchCard(match: store.match(match.id) ?? match, asked: answer.context?.topic, team: answer.context?.teams.first)
        } else {
            if !answer.matches.isEmpty || !answer.standings.isEmpty || !answer.leaders.isEmpty || !answer.stats.isEmpty {
                VStack(alignment: .leading, spacing: z(6)) { AnswerContent(asked: asked) }.padding(z(14)).floating(20)
            }
            Flow(spacing: z(8)) {
                ForEach(store.openSuggestions, id: \.self) { idea in FloatingPill { store.ask(idea) } label: { Text(idea) } }
            }
        }
    }
}

/// Everything about one match: pick a team, then open a row for more.
private struct MatchCard: View {
    enum Row: Hashable { case goals, cards, stats, table, next }

    @Environment(ScoreStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let match: Match
    @State private var team: Team
    @State private var opened: Row?

    init(match: Match, asked: Question.Topic?, team: Team?) {
        self.match = match
        _team = State(initialValue: team.map { $0.id == match.away.id ? match.away : match.home } ?? match.home)
        _opened = State(initialValue: asked == .stats ? .stats : asked == .cards ? .cards : asked == .scorers || match.events.count(where: \.isGoal) > 1 ? .goals : match.hasScore ? .stats : .table)
    }

    private var league: League { match.league }
    private var cards: [MatchEvent] { match.events.filter { $0.kind == .yellowCard || $0.kind == .redCard }.sorted { $0.order < $1.order } }
    private var place: Standing? { store.standing(of: team.id, in: league) }
    private var next: Match? { store.nextMatch(of: team.id) }

    var body: some View {
        VStack(alignment: .leading, spacing: z(10)) {
            HStack(spacing: z(8)) { pill(match.home); pill(match.away) }
            VStack(spacing: 0) {
                header
                if match.hasScore {
                    row(.goals, "soccerball", .green, "Goals", goals, match.scorers.count == 1 ? match.scorers[0].minutes.joined(separator: ", ") : "\(match.homeScore + match.awayScore)") { goalList }
                    row(.cards, "rectangle.portrait.fill", .orange, "Cards", cardWords, "\(cards.count)") { cardList }
                    row(.stats, "number", .blue, "Stats", statWords, "") { statList }
                }
                row(.table, "list.number", .purple, "Table", place.map { "\(team.shortName) are \($0.rank.ordinal)" } ?? "Not in a table", place.map { "\($0.points) pts" } ?? "") { tableList }
                if let next, next.id != match.id {
                    row(.next, "calendar", .pink, "Next", "\(next.opponent(of: team.id).shortName) \(next.home.id == team.id ? "at home" : "away")",
                        next.kickoff.formatted(.dateTime.weekday(.abbreviated).hour().minute())) { nextDetails(next) }
                }
            }
            .padding(.horizontal, z(16)).padding(.vertical, z(4)).floating(22)
        }
        .task(id: match.id) { if match.hasScore, store.details[match.id] == nil { await store.loadDetail(of: match) } }
    }

    private func pill(_ shown: Team) -> some View {
        FloatingPill(colour: shown.id == team.id ? Club.color(shown) : nil) { withAnimation(reduceMotion ? nil : .snappy) { team = shown } } label: {
            HStack(spacing: z(7)) {
                Crest(team: shown, size: z(20))
                Text(shown.shortName).fontWeight(.semibold)
                if let place = store.standing(of: shown.id, in: league) { Text(place.rank.ordinal).foregroundStyle(Palette.secondaryText) }
            }
        }
        .accessibilityAddTraits(shown.id == team.id ? .isSelected : [])
    }

    private var header: some View {
        Button { store.expand(match, from: nil); if store.page != .timeline || store.openTeam != nil { store.showTimelineKeepingCard() } } label: {
            HStack(spacing: z(8)) {
                Text(match.home.shortName).fontWeight(.semibold)
                Text(match.hasScore ? "\(match.homeScore)–\(match.awayScore)" : "v").font(match.hasScore ? .score(20) : .z(.body)).monospacedDigit()
                Text(match.away.shortName).fontWeight(.semibold)
                Spacer(minLength: z(8))
                Text(match.isLive ? match.statusText : match.kickoff.formatted(.dateTime.day().month(.abbreviated)) + (match.hasScore ? ", \(match.statusText)" : ", \(match.statusText)"))
                    .foregroundStyle(match.isLive ? Palette.live : Palette.secondaryText)
                Image(systemName: "arrow.up.left.and.arrow.down.right").font(.z(.caption)).foregroundStyle(Palette.secondaryText)
            }
            .lineLimit(1).frame(height: z(44)).contentShape(.rect)
        }
        .buttonStyle(.plain).help("Open the Match").accessibilityLabel(store.spoken(match))
    }

    private func row(_ row: Row, _ symbol: String, _ tint: Color, _ name: String, _ words: String, _ value: String, @ViewBuilder more: () -> some View) -> some View {
        let isOpen = opened == row
        return VStack(spacing: 0) {
            Divider()
            Button { withAnimation(reduceMotion ? nil : .snappy) { opened = isOpen ? nil : row } } label: {
                HStack(spacing: z(10)) {
                    Image(systemName: symbol).font(.system(size: z(12), weight: .semibold)).foregroundStyle(tint)
                        .frame(width: z(28), height: z(28)).background(tint.opacity(0.14), in: .rect(cornerRadius: 8))
                    Text(name).fontWeight(isOpen ? .semibold : .regular).foregroundStyle(isOpen ? .primary : Palette.secondaryText)
                        .frame(width: z(46), alignment: .leading)
                    Text(words).lineLimit(1)
                    Spacer(minLength: z(6))
                    Text(value).foregroundStyle(Palette.secondaryText).monospacedDigit().lineLimit(1).fixedSize()
                    Image(systemName: "chevron.right").font(.z(.caption)).fontWeight(.semibold).foregroundStyle(Palette.secondaryText).rotationEffect(.degrees(isOpen ? 90 : 0))
                }
                .frame(height: z(46)).contentShape(.rect)
            }
            .buttonStyle(.plain).accessibilityValue(isOpen ? "Open" : "Closed")
            if isOpen {
                VStack(alignment: .leading, spacing: z(7)) { more() }
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.leading, z(38)).padding(.bottom, z(12))
                    // The line that ties the details to their row.
                    .background(alignment: .leading) {
                        UnevenRoundedRectangle(bottomLeadingRadius: 8).stroke(.primary.opacity(0.14)).frame(width: z(14)).padding(.leading, z(14)).padding(.bottom, z(20))
                            .mask(alignment: .leading) { Rectangle().padding(.trailing, z(1)).padding(.top, z(2)) }
                    }
                    .transition(.opacity)
            }
        }
    }

    // MARK: What each row says

    private var goals: String { match.scorers.isEmpty ? "No goals" : match.scorers.map(\.name).joined(separator: ", ") }
    private var cardWords: String {
        let red = cards.count { $0.kind == .redCard }, yellow = cards.count - red
        return cards.isEmpty ? "None shown" : [red > 0 ? "\(red) red" : nil, yellow > 0 ? "\(yellow) yellow" : nil].compactMap(\.self).joined(separator: ", ")
    }
    private var stats: [MatchDetail.Stat] { store.details[match.id]?.stats ?? [] }
    private var statWords: String {
        guard let shots = stats.first(where: { $0.label == "Shots" }) else { return stats.isEmpty ? "Loading…" : "Possession, passes and more" }
        return "Shots \(shots.text(shots.home))–\(shots.text(shots.away))"
    }

    private var goalList: some View {
        ForEach(match.scorers) { line(Crest(team: $0.team, size: z(18)), $0.name, $0.minutes.joined(separator: ", ")) }
    }
    private var cardList: some View {
        ForEach(cards) { card in
            line(RoundedRectangle(cornerRadius: 2).fill(card.kind == .redCard ? .red : .yellow).frame(width: z(10), height: z(14)).frame(width: z(18)),
                 "\(card.player ?? "Unnamed player"), \(card.teamID == match.home.id ? match.home.shortName : match.away.shortName)", card.minute)
        }
    }
    @ViewBuilder private var statList: some View {
        HStack { Text(match.home.shortName); Spacer(); Text(match.away.shortName) }.font(.z(.subheadline)).foregroundStyle(Palette.secondaryText)
        ForEach(stats.prefix(5)) { stat in
            HStack {
                Text(stat.text(stat.home)).fontWeight(.semibold).frame(width: z(60), alignment: .leading)
                Text(stat.label).foregroundStyle(Palette.secondaryText).frame(maxWidth: .infinity)
                Text(stat.text(stat.away)).fontWeight(.semibold).frame(width: z(60), alignment: .trailing)
            }
            .monospacedDigit()
        }
    }
    @ViewBuilder private var tableList: some View {
        let table = store.tables[league] ?? []
        if let index = table.firstIndex(where: { $0.id == team.id }) {
            ForEach(table[max(0, min(index - 1, table.count - 3))..<min(table.count, max(index + 2, 3))]) { place in
                Button { store.open(place.team) } label: {
                    HStack(spacing: z(8)) {
                        Text("\(place.rank)").foregroundStyle(Palette.secondaryText).frame(width: z(20), alignment: .trailing)
                        Crest(team: place.team, size: z(18))
                        Text(place.team.shortName).fontWeight(place.id == team.id ? .bold : .regular)
                        Spacer()
                        Text("\(place.points)").fontWeight(.semibold)
                    }
                    .monospacedDigit().contentShape(.rect)
                }
                .buttonStyle(.plain)
            }
        }
    }
    @ViewBuilder private func nextDetails(_ next: Match) -> some View {
        Text(next.kickoff.formatted(.dateTime.weekday(.wide).day().month(.wide).hour().minute()) + (next.venue.map { ", \($0)" } ?? "")).foregroundStyle(Palette.secondaryText)
        HStack(spacing: z(8)) {
            ForEach([next.home, next.away]) { side in
                Button { store.open(side) } label: {
                    HStack(spacing: z(6)) { Crest(team: side, size: z(18)); Text(side.shortName) }
                        .padding(.horizontal, z(10)).frame(height: z(30)).background(Palette.raised.opacity(0.7), in: .rect(cornerRadius: 9)).contentShape(.rect)
                }
                .buttonStyle(.plain)
            }
        }
    }
    private func line(_ icon: some View, _ name: String, _ value: String) -> some View {
        HStack(spacing: z(8)) { icon; Text(name).lineLimit(1); Spacer(minLength: z(8)); Text(value).foregroundStyle(Palette.secondaryText).monospacedDigit() }
    }
}

/// Where you type. Teams that match appear above it, one click from their page.
private struct OverlayField: View {
    @Environment(ScoreStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var text = ""
    @FocusState private var isTyping: Bool
    private var voice: VoiceInput { store.voice }

    private var found: [Team] {
        let typed = text.trimmingCharacters(in: .whitespaces)
        guard typed.count > 1 else { return [] }
        var seen: Set<Team.ID> = []
        return Array(League.allCases.flatMap { store.tables[$0] ?? [] }.map(\.team)
            .filter { ($0.shortName + " " + $0.name).split(separator: " ").contains { $0.lowercased().hasPrefix(typed.lowercased()) } && seen.insert($0.id).inserted }.prefix(3))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: z(10)) {
            if !found.isEmpty {
                Flow(spacing: z(8)) {
                    ForEach(found) { team in
                        FloatingPill { store.open(team); store.isAsking = false } label: {
                            HStack(spacing: z(7)) { Crest(team: team, size: z(18)); Text(team.shortName); Image(systemName: "arrow.up.right").font(.z(.caption)).foregroundStyle(Palette.secondaryText) }
                        }
                        .accessibilityLabel("Open \(team.name)")
                    }
                }
            }
            if let problem = voice.problem { trouble(problem) }
            HStack(spacing: z(8)) {
                if voice.isOn {
                    Image(systemName: "waveform").font(.system(size: z(14), weight: .semibold)).foregroundStyle(.red)
                        .symbolEffect(.variableColor.iterative, isActive: voice.state == .listening && !reduceMotion)
                        .frame(width: z(26), height: z(26)).accessibilityHidden(true)
                } else if !store.conversation.isEmpty {
                    Button { store.closeAnswer() } label: { Image(systemName: "square.and.pencil").frame(width: z(26), height: z(26)).contentShape(.rect) }
                        .buttonStyle(.plain).foregroundStyle(Palette.secondaryText).help("Start Again").accessibilityLabel("Start Again")
                }
                if voice.isOn {
                    Text(voice.words.isEmpty ? voice.state == .listening ? "Listening…" : "Getting ready…" : voice.words)
                        .foregroundStyle(voice.words.isEmpty ? Palette.secondaryText : .primary).lineLimit(1).truncationMode(.head)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Button("Cancel") { voice.cancel() }.buttonStyle(.plain).foregroundStyle(Palette.secondaryText)
                } else {
                TextField("Ask", text: $text, prompt: Text(store.conversation.isEmpty ? "Ask about a match or team" : "Ask a follow-up"))
                    .textFieldStyle(.plain).focused($isTyping).onSubmit(send)
                }
                Button { store.askByVoice() } label: {
                    Image(systemName: voice.isOn ? "stop.fill" : "mic.fill").font(.system(size: z(voice.isOn ? 10 : 13), weight: .semibold))
                        .foregroundStyle(voice.isOn ? .white : Palette.secondaryText)
                        .frame(width: z(26), height: z(26)).background(voice.isOn ? .red : .clear, in: .circle).contentShape(.circle)
                }
                .buttonStyle(.plain).help(voice.isOn ? "Ask Now (Return)" : "Ask by Voice (⇧⌘F)").accessibilityLabel(voice.isOn ? "Stop listening and ask" : "Ask by Voice")
                if !voice.isOn {
                Button(action: send) {
                    Image(systemName: "arrow.up").font(.system(size: z(12), weight: .bold)).foregroundStyle(.white)
                        .frame(width: z(26), height: z(26)).background(text.isEmpty ? Color.gray.opacity(0.45) : Palette.accent, in: .circle)
                }
                .buttonStyle(.plain).disabled(text.isEmpty).accessibilityLabel("Ask")
                }
            }
            .padding(.leading, z(14)).padding(.trailing, z(8)).frame(height: z(44)).floating(22)
        }
        .padding(.horizontal, z(4))
        .onAppear { isTyping = true }
        .onChange(of: voice.isOn) { _, isOn in if !isOn { isTyping = true } }
        .background {
            // Return asks what has been heard so far, without waiting for a pause.
            if voice.isOn, store.expansion == nil {
                Button("Ask Now") { if !voice.words.isEmpty { voice.finish() } }.keyboardShortcut(.defaultAction).opacity(0).accessibilityHidden(true)
            }
            // Escape stops listening first, then closes Ask. An open match card gets it before either.
            if store.expansion == nil {
                Button("Close") { if voice.isOn { voice.cancel() } else { store.isAsking = false } }.keyboardShortcut(.cancelAction).opacity(0).accessibilityHidden(true)
            }
        }
        .onDisappear { voice.cancel() }
    }

    private func trouble(_ problem: VoiceInput.Problem) -> some View {
        HStack(spacing: z(10)) {
            Label(problem.words, systemImage: "mic.slash").fixedSize(horizontal: false, vertical: true)
            if problem == .denied {
                Button("Open Settings") { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone")!) }.controlSize(.small)
            }
        }
        .padding(.horizontal, z(16)).padding(.vertical, z(10)).floating(20)
    }

    private func send() {
        store.ask(text)
        text = ""
        isTyping = true
    }
}

private extension VoiceInput.Problem {
    var words: String {
        switch self {
        case .denied: "Football Scores isn't allowed to use the microphone."
        case .noMicrophone: "No microphone was found."
        case .unsupported: "Voice isn't available in this Mac's language."
        case .nothingHeard: "I didn't hear a question. Try again."
        case .failed: "Voice stopped working. Try again, or type your question."
        }
    }
}
