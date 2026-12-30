import SwiftUI

struct DistanceView: View {
    let store: InsightsStore
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dismiss) private var dismiss
    @State private var activity = DistanceActivity.walking
    @State private var metric = MovesStatisticsFormatting.roadUnitMeters == 1_000
    @State private var path: NavigationPath
    @State private var library: BoardLibrary?
    @State private var failure: String?
    @State private var busy = false
    @State private var picture: Image?

    init(store: InsightsStore, initial: DistanceRequest) {
        self.store = store
        var path = NavigationPath()
        if let link = initial.board { path.append(link) }
        if let copy = initial.copy { path.append(copy) }
        _path = State(initialValue: path)
    }

    private var card: DistanceCard { store.distanceTotals.card(for: activity) }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(spacing: 16) {
                    Picker("Activity", selection: $activity) {
                        ForEach(DistanceActivity.allCases, id: \.self) { Text($0.rawValue) }
                    }.pickerStyle(.segmented)
                    if store.hasLoaded {
                        DistanceArtwork(card: card, metric: metric)
                            .aspectRatio(0.8, contentMode: .fit)
                            .clipShape(.rect(cornerRadius: 25))
                            .frame(maxWidth: 370)
                        if card.tenthsKm > 0 {
                            shareOptions
                        } else {
                            Text("Record a little more \(activity.rawValue.lowercased()) to share your first card.")
                                .font(.subheadline).foregroundStyle(.secondary)
                        }
                    } else { ProgressView().padding() }
                    if let library {
                        groups(library)
                    } else if DistanceHost.boards == nil {
                        NavigationLink(value: MonthlyCopy(activity: activity)) {
                            Label("Compare with friends", systemImage: "person.2.fill")
                                .frame(maxWidth: .infinity)
                        }.buttonStyle(.bordered).controlSize(.large)
                    }
                }
                .frame(maxWidth: 460)
                .padding(.horizontal, 18).padding(.vertical, 12)
                .frame(maxWidth: .infinity)
            }
            .background(MovesPalette.backgroundTop)
            .navigationTitle("Around Earth")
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
            .task(id: [card.activity.rawValue, String(card.tenthsKm), card.years, String(metric)]) {
                picture = nil
                guard card.tenthsKm > 0 else { return }
                let renderer = ImageRenderer(content: DistanceArtwork(card: card, metric: metric)
                    .frame(width: 400, height: 500))
                renderer.scale = 3
                if let image = renderer.uiImage { picture = Image(uiImage: image) }
            }
        }
        .tint(scheme == .dark ? DistanceArtwork.mint : DistanceArtwork.action)
        .task {
            if let base = DistanceHost.boards, library == nil { library = BoardLibrary(base: base) }
        }
    }

    private var shareOptions: some View {
        VStack(spacing: 10) {
            ViewThatFits(in: .horizontal) {
                HStack { shareButtons.fixedSize() }
                VStack { shareButtons }
            }
            .controlSize(.large)
            Text("Anyone with this image or link can save and forward it.")
                .multilineTextAlignment(.center)
                .font(.footnote).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private var shareButtons: some View {
        if let picture {
            ShareLink(item: picture, preview: SharePreview("Around Earth", image: picture)) {
                Label("Share image", systemImage: "square.and.arrow.up")
            }.buttonStyle(.borderedProminent).tint(DistanceArtwork.action)
        }
        if let base = DistanceHost.cards {
            ShareLink(item: card.link(base: base, metric: metric), preview: SharePreview("Around Earth", image: picture ?? Image("DistanceEarth"), icon: Image("DistanceEarth"))) {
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
    private var left: String { DistanceCard.distance(card.remaining, compact: true, metric: metric) }

    var body: some View {
        GeometryReader { geometry in
            let scale = min(geometry.size.width / 400, geometry.size.height / 500)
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
                    stat(left, label: card.goal, trailing: true)
                }.padding(.horizontal, 24).position(x: 200, y: 454)
            }
            .lineLimit(1).minimumScaleFactor(0.65).foregroundStyle(.white)
            .frame(width: 400, height: 500)
            .scaleEffect(scale, anchor: .topLeading)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(card.activity.rawValue), \(card.years), \(total), \(card.percent) \(card.caption), \(left) \(card.goal.lowercased())")
    }

    private func stat(_ value: String, label: String, trailing: Bool) -> some View {
        VStack(alignment: trailing ? .trailing : .leading, spacing: 4) {
            Text(value).font(.system(size: 22, weight: .bold, design: .rounded))
            Text(label).font(.system(size: 15, weight: .medium, design: .rounded)).foregroundStyle(.white.opacity(0.76))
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
