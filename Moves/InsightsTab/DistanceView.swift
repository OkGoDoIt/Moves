import SwiftUI

struct DistanceView: View {
    let store: InsightsStore
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dismiss) private var dismiss
    @AppStorage("distanceCardLook") private var look = CardLook.orbit
    @State private var period = 0
    @State private var highlight = CardHighlight.none
    @State private var activity = DistanceActivity.walking
    @State private var metric = MovesStatisticsFormatting.roadUnitMeters == 1_000
    @State private var path: NavigationPath
    @State private var library: BoardLibrary?
    @State private var failure: String?
    @State private var busy = false
    @State private var rendered: (RenderKey, Image)?
    private var renderKey: RenderKey { RenderKey(card: card, metric: metric) }
    private var picture: Image? { rendered?.0 == renderKey ? rendered?.1 : nil }

    init(store: InsightsStore, initial: DistanceRequest) {
        self.store = store
        var path = NavigationPath()
        if let link = initial.board { path.append(link) }
        if let copy = initial.copy { path.append(copy) }
        _path = State(initialValue: path)
    }

    private var card: DistanceCard {
        store.distanceTotals.card(for: activity, period: period, look: look, highlight: highlight)
    }

    private var controls: some View {
        VStack(spacing: 10) {
            Picker("Activity", selection: $activity) {
                ForEach(DistanceActivity.allCases, id: \.self) { Text($0.rawValue) }
            }.pickerStyle(.segmented)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { options.fixedSize() }
                HStack(spacing: 8) { options.fixedSize() }.labelStyle(.titleOnly)
                VStack(spacing: 6) { options }
            }
            .font(.system(.subheadline, design: .rounded, weight: .semibold))
            .buttonStyle(.bordered)
            .controlSize(.regular)
        }
    }

    private var periodLabel: String {
        if period == 0 { return "All time" }
        if period == store.distanceTotals.month { return "Month" }
        return String(period)
    }

    private var statLabel: String {
        switch highlight {
        case .none: "Stat"
        case .days: "Days"
        case .streak: "Streak"
        case .time: "Time"
        case .best: "Best day"
        }
    }

    @ViewBuilder private var options: some View {
        Menu {
            Picker("Period", selection: $period) {
                Text("All time").tag(0)
                Text("This month").tag(store.distanceTotals.month)
                ForEach(store.snapshot.availableYears.sorted(by: >), id: \.self) { year in
                    Text(String(year)).tag(year)
                }
            }
        } label: { Label(periodLabel, systemImage: "calendar") }
        Menu {
            Picker("Card style", selection: $look) {
                Label("Orbit · Earth laps", systemImage: "globe.americas").tag(CardLook.orbit)
                Label("Atlas · Distance", systemImage: "map").tag(CardLook.atlas)
                Label("Track · Marathons", systemImage: "figure.run").tag(CardLook.track)
            }
        } label: { Label(look.rawValue, systemImage: "paintpalette") }
        Menu {
            Picker("Highlight", selection: $highlight) {
                ForEach(CardHighlight.allCases, id: \.self) { Text($0.title).tag($0) }
            }
        } label: {
            Label(statLabel,
                  systemImage: highlight == .none ? "plus" : "chart.bar")
        }
    }

    @ViewBuilder private var preview: some View {
        if store.hasLoaded {
            DistanceArtwork(card: card, metric: metric)
                .aspectRatio(0.8, contentMode: .fit)
                .clipShape(.rect(cornerRadius: 25))
        } else { ProgressView().padding() }
    }

    @ViewBuilder private var actions: some View {
        if store.hasLoaded {
            if card.tenthsKm > 0 { shareOptions }
            else {
                Text("No distance for this activity yet.")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
        }
        if let library {
            groups(library)
        } else if DistanceHost.boards == nil {
            NavigationLink(value: MonthlyCopy(activity: activity)) {
                Label("Compare with friends", systemImage: "person.2.fill")
                    .frame(maxWidth: .infinity)
            }.buttonStyle(.bordered).controlSize(.large)
        }
    }

    var body: some View {
        NavigationStack(path: $path) {
            GeometryReader { size in
                ScrollView {
                    if size.size.width > 640 && size.size.height < 500 {
                        HStack(alignment: .top, spacing: 20) {
                            preview.frame(width: max(190, min(280, (size.size.height - 24) * 0.8)))
                            VStack(spacing: 14) { controls; actions }.frame(maxWidth: 420)
                        }
                        .padding(.horizontal, 14).padding(.vertical, 12)
                        .frame(maxWidth: .infinity)
                    } else {
                        VStack(spacing: 12) {
                            controls
                            preview.frame(maxWidth: 350)
                            actions
                        }
                        .frame(maxWidth: 460)
                        .padding(.horizontal, 16).padding(.vertical, 10)
                        .frame(maxWidth: .infinity)
                    }
                }
            }
            .background(MovesPalette.backgroundTop)
            .navigationTitle("Distance cards")
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: MonthlyCopy.self) { copy in
                MonthlyCopyView(copy: copy, store: store, metric: metric)
            }
            .navigationDestination(for: BoardLink.self) { link in
                if let library {
                    DistanceBoardView(link: link, library: library, store: store, metric: metric)
                } else if DistanceHost.boards == nil {
                    ContentUnavailableView("Leaderboard unavailable", systemImage: "person.2.slash",
                                           description: Text("Open the link in your browser to see the standings."))
                } else { ProgressView() }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    Menu(metric ? "km" : "mi") {
                        Picker("Units", selection: $metric) {
                            Text("Kilometers").tag(true)
                            Text("Miles").tag(false)
                        }
                    }
                }
            }
            .task(id: renderKey) {
                rendered = nil
                guard card.tenthsKm > 0 else { return }
                let renderer = ImageRenderer(content: DistanceArtwork(card: card, metric: metric)
                    .frame(width: 400, height: 500))
                renderer.scale = 3
                if let image = renderer.uiImage { rendered = (renderKey, Image(uiImage: image)) }
            }
        }
        .tint(scheme == .dark ? DistanceArtwork.mint : DistanceArtwork.action)
        .task {
            if let base = DistanceHost.boards, library == nil { library = BoardLibrary(base: base) }
        }
    }

    private struct RenderKey: Equatable {
        var card: DistanceCard
        var metric: Bool
    }

    private var shareOptions: some View {
        VStack(spacing: 10) {
            ViewThatFits(in: .horizontal) {
                HStack { shareButtons.fixedSize() }
                VStack { shareButtons }
            }
            .controlSize(.large)
            if highlight == .days || highlight == .streak {
                Text("Active days include at least 500 m of this activity.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            Text("Anyone with this image or link can save and forward it.")
                .multilineTextAlignment(.center)
                .font(.footnote).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private var shareButtons: some View {
        if let picture {
            ShareLink(item: picture, preview: SharePreview("Moves · " + card.activity.rawValue, image: picture)) {
                Label("Share image", systemImage: "square.and.arrow.up")
            }.buttonStyle(.borderedProminent).tint(DistanceArtwork.action)
        }
        if let base = DistanceHost.cards {
            ShareLink(item: card.link(base: base, metric: metric), preview: SharePreview("Moves · " + card.activity.rawValue, image: picture ?? Image("DistanceEarth"), icon: Image("DistanceEarth"))) {
                Label("Share link", systemImage: "link")
            }.buttonStyle(.bordered)
        }
    }

    private func groups(_ library: BoardLibrary) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("Monthly leaderboards", systemImage: "person.2.fill")
                .font(.system(.headline, design: .rounded))
            if library.unavailable {
                Text(BoardError.storage.localizedDescription)
            } else {
                ForEach(library.saved) { member in
                    Button { path.append(member.link) } label: {
                        HStack {
                            Text(member.activity.rawValue)
                            Spacer()
                            Text(member.owner ? "Organizer" : "Member").foregroundStyle(.secondary)
                            Image(systemName: "chevron.right")
                        }.frame(minHeight: 44).contentShape(Rectangle())
                    }.buttonStyle(.plain)
                    Divider()
                }
                Text("Start an empty board for friends. You decide when to post your distance.")
                    .font(.subheadline).foregroundStyle(.secondary)
                Button {
                    Task { await create(library) }
                } label: {
                    Label("Create \(activity.rawValue.lowercased()) board", systemImage: "plus.circle")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered).controlSize(.large).disabled(busy)
                if let failure { Text(failure).font(.footnote).foregroundStyle(.red) }
            }
        }
        .padding(18)
        .background(.background, in: .rect(cornerRadius: 22))
    }

    private func create(_ library: BoardLibrary) async {
        guard !busy else { return }
        busy = true
        failure = nil
        defer { busy = false }
        do {
            let link = BoardLink(id: UUID())
            let member = try library.remember(link, activity: activity, owner: true)
            _ = try await BoardAPI.send(.create, base: library.base, key: member.key,
                                        payload: BoardPayload(board: link.id, activity: activity))
            path.append(link)
        } catch {
            failure = (error as? BoardError ?? .offline).localizedDescription
        }
    }
}

struct DistanceArtwork: View {
    let card: DistanceCard
    let metric: Bool
    static let action = Color(red: 0.02, green: 0.40, blue: 0.31)
    static let mint = Color(red: 0.58, green: 1, blue: 0.82)
    static let sky = RadialGradient(colors: [Color(red: 0.08, green: 0.32, blue: 0.46),
                                             Color(red: 0.027, green: 0.075, blue: 0.153)],
                                   center: UnitPoint(x: 0.45, y: 0.25), startRadius: 8, endRadius: 282)
    private var total: String { DistanceCard.distance(card.tenthsKm, compact: true, metric: metric) }
    private var right: (value: String, label: String) { card.detail(metric: metric) }
    private static let ink = Color(red: 0.06, green: 0.18, blue: 0.21)
    private static let paper = Color(red: 1, green: 0.984, blue: 0.92)
    private static let gold = Color(red: 1, green: 0.82, blue: 0.29)

    var body: some View {
        GeometryReader { geometry in
            let scale = min(geometry.size.width / 400, geometry.size.height / 500)
            ZStack {
                switch card.look {
                case .orbit: orbit
                case .atlas: atlas
                case .track: track
                }
            }
            .lineLimit(1).minimumScaleFactor(0.58)
            .frame(width: 400, height: 500)
            .clipped()
            .scaleEffect(scale, anchor: .topLeading)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(card.activity.rawValue), \(card.years), \(total), \(card.look == .track ? card.marathonText + " marathon distances" : card.percent + " " + card.caption), \(right.value) \(right.label.lowercased())")
    }

    private var atlas: some View {
        ZStack {
            Self.paper
            ForEach(0..<5, id: \.self) { i in
                Circle().stroke(Self.action.opacity(0.16), lineWidth: 1)
                    .frame(width: CGFloat(332 + 28 * i)).position(x: 351, y: 345)
            }
            Image("DistanceEarth").resizable().frame(width: 306, height: 306)
                .clipShape(Circle()).position(x: 351, y: 345)
            HStack {
                Text("Moves").font(.system(size: 20, weight: .heavy, design: .rounded))
                Spacer()
                Text(card.years).font(.system(size: 16, weight: .semibold, design: .rounded))
            }.padding(.horizontal, 25).position(x: 200, y: 32)
            VStack(alignment: .leading, spacing: 4) {
                Text(card.activity.rawValue.uppercased())
                    .font(.system(size: 15, weight: .bold)).tracking(2).foregroundStyle(Self.action)
                Text(total).font(.system(size: 56, weight: .heavy, design: .rounded)).tracking(-1.8)
            }.frame(width: 350, alignment: .leading).position(x: 200, y: 120)
            VStack(alignment: .leading, spacing: 5) {
                Text(card.percent).font(.system(size: 40, weight: .heavy, design: .rounded)).foregroundStyle(Self.action)
                Text(card.caption).font(.system(size: 16, weight: .semibold, design: .rounded))
                    .lineLimit(2).fixedSize(horizontal: false, vertical: true)
            }.frame(width: 163, alignment: .leading).position(x: 106, y: 271)
            stat(right.value, label: right.label, trailing: false)
                .frame(width: 164).position(x: 107, y: 444)
        }.foregroundStyle(Self.ink)
    }

    private var track: some View {
        ZStack {
            Self.gold
            HStack {
                Text("MOVES").font(.system(size: 19, weight: .black, design: .rounded))
                Spacer()
                Text(card.activity.rawValue.uppercased()).font(.system(size: 15, weight: .bold))
            }.padding(.horizontal, 25).position(x: 200, y: 32)
            VStack(alignment: .leading, spacing: 0) {
                Text(card.marathonText).font(.system(size: 83, weight: .black, design: .rounded).italic())
                    .tracking(-3)
                Text("marathon distances").font(.system(size: 24, weight: .bold, design: .rounded))
            }.frame(width: 350, alignment: .leading).position(x: 200, y: 125)
            ZStack {
                ForEach(0..<5, id: \.self) { i in
                    Capsule().stroke(Self.ink, lineWidth: 5)
                        .frame(width: CGFloat(448 - i * 21), height: CGFloat(175 - i * 21))
                }
                Image("DistanceEarth").resizable().frame(width: 77, height: 77).clipShape(Circle()).offset(x: 136)
                ForEach(0..<3, id: \.self) { i in
                    Rectangle().fill(Self.ink).frame(width: 5, height: 42)
                        .offset(x: CGFloat(44 + i * 14), y: 66)
                }
            }.rotationEffect(.degrees(-9)).position(x: 153, y: 303)
            HStack(spacing: 8) {
                stat(total, label: card.years, trailing: false)
                stat(right.value, label: right.label, trailing: true)
            }.padding(.horizontal, 24).position(x: 200, y: 455)
        }.foregroundStyle(Self.ink)
    }

    private var orbit: some View {
        ZStack {
            Self.sky
            stars
            HStack {
                Text("Moves").font(.system(size: 20, weight: .heavy, design: .rounded))
                Spacer()
                Text(card.activity.rawValue).font(.system(size: 16, weight: .semibold, design: .rounded))
                    .foregroundStyle(Self.mint)
            }.padding(.horizontal, 25).position(x: 200, y: 32)
            dial.position(x: 200, y: 180)
            Text(card.percent).font(.system(size: 54, weight: .heavy, design: .rounded))
                .foregroundStyle(Self.mint).position(x: 200, y: 341)
            Text(card.caption).font(.system(size: 18, weight: .semibold, design: .rounded))
                .position(x: 200, y: 383)
            Rectangle().fill(.white.opacity(0.18)).frame(width: 352, height: 1).position(x: 200, y: 412)
            HStack(spacing: 8) {
                stat(total, label: card.years, trailing: false)
                stat(right.value, label: right.label, trailing: true)
            }.padding(.horizontal, 24).position(x: 200, y: 454)
        }.foregroundStyle(.white)
    }

    private func stat(_ value: String, label: String, trailing: Bool) -> some View {
        VStack(alignment: trailing ? .trailing : .leading, spacing: 4) {
            Text(value).font(.system(size: 22, weight: .bold, design: .rounded))
            Text(label).font(.system(size: 15, weight: .medium, design: .rounded)).opacity(0.8)
        }.frame(maxWidth: .infinity, alignment: trailing ? .trailing : .leading)
    }

    private var stars: some View {
        Canvas { context, _ in
            for i in 1...64 {
                let x = (Double(i) * 137.7).truncatingRemainder(dividingBy: 400)
                let y = 52 + (Double(i*i) * 17.9).truncatingRemainder(dividingBy: 250)
                let width = 0.9 + Double(i % 3) * 0.34
                context.fill(Path(ellipseIn: CGRect(x: x, y: y, width: width, height: width)),
                             with: .color(.white.opacity(0.12 + Double(i % 5) * 0.07)))
            }
        }
    }

    private var dial: some View {
        ZStack {
            ForEach(0..<60, id: \.self) { i in
                let major = i.isMultiple(of: 5)
                Capsule().fill(.white.opacity(major ? 0.68 : 0.34))
                    .frame(width: major ? 1.5 : 1, height: major ? 5 : 2)
                    .offset(y: major ? -122.5 : -121)
                    .rotationEffect(.degrees(Double(i) * 6))
            }
            Image("DistanceEarth").resizable().frame(width: 188, height: 188).clipShape(Circle())
            Circle().stroke(.white.opacity(0.18), lineWidth: 7)
            if card.tenthsKm > 0 {
                Circle().trim(from: 0, to: card.progress)
                    .stroke(Self.mint, style: StrokeStyle(lineWidth: 7, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Circle().fill(.white).frame(width: 12, height: 12)
                    .shadow(color: Self.mint, radius: 6).offset(y: -110)
                    .rotationEffect(.degrees(card.progress * 360))
            }
        }.frame(width: 220, height: 220)
    }
}
