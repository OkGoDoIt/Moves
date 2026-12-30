import SwiftUI

struct DistanceBoardView: View {
    let link: BoardLink
    let library: BoardLibrary
    let store: InsightsStore
    let metric: Bool

    @Environment(\.dismiss) private var dismiss
    @State private var board: DistanceBoard?
    @State private var nickname = ""
    @State private var busy = false
    @State private var message: String?
    @State private var closed = false
    @State private var confirmingClose = false
    @FocusState private var naming: Bool

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                if let board, !closed {
                    DistanceStandings(board: board, metric: metric)
                    if board.canPost { posting(board) }
                    controls(board)
                } else if busy {
                    ProgressView()
                }
                if let message {
                    Text(message).foregroundStyle(.secondary)
                    if closed {
                        Button("Done") {
                            try? library.forget(link.id)
                            dismiss()
                        }
                    } else {
                        Button("Refresh") { Task { await perform(.view) } }
                    }
                }
            }
            .disabled(busy)
            .padding().frame(maxWidth: 500)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle("Leaderboard")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Refresh", systemImage: "arrow.clockwise") { Task { await perform(.view) } }
                    .disabled(busy || closed)
            }
        }
        .background(MovesPalette.backgroundTop)
        .task { await perform(.view) }
        .refreshable { await perform(.view) }
        .confirmationDialog("Close this leaderboard and remove everyone’s scores?",
                            isPresented: $confirmingClose, titleVisibility: .visible) {
            Button("Close leaderboard", role: .destructive) { Task { await perform(.close) } }
        }
    }

    private func posting(_ board: DistanceBoard) -> some View {
        let score = store.distanceTotals.score(for: board.activity, month: board.month)
        let trimmed = nickname.trimmingCharacters(in: .whitespacesAndNewlines)
        return VStack(alignment: .leading, spacing: 12) {
            Text("Your distance").font(.system(.headline, design: .rounded))
            TextField("Nickname", text: $nickname).textFieldStyle(.roundedBorder)
                .focused($naming).submitLabel(.done).autocorrectionDisabled()
            if trimmed.utf16.count > 24 {
                Text("Choose a nickname up to 24 characters.").foregroundStyle(.red).font(.footnote)
            }
            Text("Anyone with the link can see and forward your nickname and \(board.monthTitle) total. Updates are manual.")
                .foregroundStyle(.secondary).font(.footnote)
            if store.hasLoaded {
                Button {
                    naming = false
                    Task { await perform(.post, name: trimmed, score: score) }
                } label: {
                    Text(board.mine == nil ? "Post \(distance(score))" : "Update to \(distance(score))")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent).tint(DistanceArtwork.action).controlSize(.large)
                .disabled(trimmed.isEmpty || trimmed.utf16.count > 24 ||
                          (board.mine?.name == trimmed && board.mine?.tenthsKm == score))
            } else { ProgressView() }
            if board.mine != nil {
                Button("Remove my score", role: .destructive) { Task { await perform(.remove) } }
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
        }
        .padding(18)
        .background(.background, in: .rect(cornerRadius: 22))
    }

    private func controls(_ board: DistanceBoard) -> some View {
        let access = BoardLink(id: board.id, invite: board.invite)
        return VStack(spacing: 12) {
            if board.invite != nil {
                ShareLink(item: access.url(base: library.base, inviting: true)) {
                    Label("Invite friends", systemImage: "person.badge.plus").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent).tint(DistanceArtwork.action)
                Text("Anyone with an invite can join.").font(.footnote).foregroundStyle(.secondary)
            }
            ShareLink(item: access.url(base: library.base, inviting: false)) {
                Label("Share standings", systemImage: "link").frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            Text("Anyone with this link can view the board.").font(.footnote).foregroundStyle(.secondary)
            if board.invite != nil {
                Button("Close leaderboard", role: .destructive) { confirmingClose = true }
            } else if board.mine == nil, library.member(link.id) != nil {
                Button("Forget leaderboard") {
                    do { try library.forget(link.id); dismiss() }
                    catch { message = error.localizedDescription }
                }
            }
        }.controlSize(.large)
    }

    private func distance(_ tenths: Int) -> String { DistanceCard.distance(tenths, metric: metric) }

    private func perform(_ action: BoardAPI.Action, name: String? = nil, score: Int? = nil) async {
        guard !busy else { return }
        busy = true
        message = nil
        defer { busy = false }
        do {
            var member = library.member(link.id)
            var payload = BoardPayload(board: link.id, invite: member?.link.invite ?? link.invite)
            if action == .post, let board {
                member = try library.remember(link, activity: board.activity, owner: false)
                payload.name = name
                payload.activity = board.activity
                payload.month = board.month
                payload.tenthsKm = score
            }
            let result = try await BoardAPI.send(action, base: library.base, key: member?.key, payload: payload)
            if action == .close {
                closed = true
                try library.forget(link.id)
                dismiss()
                return
            }
            if nickname.isEmpty || action != .view { nickname = result?.mine?.name ?? "" }
            board = result
        } catch {
            if Task.isCancelled { return }
            let issue = error as? BoardError ?? .offline
            closed = issue == .gone
            message = issue.localizedDescription
        }
    }
}


private struct DistanceStandings: View {
    let board: DistanceBoard
    let metric: Bool
    var snapshot = false
    @Environment(\.dynamicTypeSize) private var textSize
    private func distance(_ tenths: Int) -> String { DistanceCard.distance(tenths, metric: metric) }

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 5) {
                Text(board.monthTitle).font(.headline).foregroundStyle(DistanceArtwork.mint)
                Text(board.activity.rawValue).font(.system(.largeTitle, design: .rounded, weight: .bold))
                Text("\(distance(board.rows.reduce(0) { $0 + $1.tenthsKm })) together")
                    .font(.system(.headline, design: .rounded)).padding(.top, 6)
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(22)
            .background(alignment: .bottomTrailing) {
                Image("DistanceEarth").resizable().frame(width: 190, height: 190)
                    .clipShape(Circle()).overlay { Circle().stroke(DistanceArtwork.mint).padding(-8) }
                    .opacity(0.5).offset(x: 62, y: 70).accessibilityHidden(true)
            }
            .background { Rectangle().fill(DistanceArtwork.sky) }.clipped()
            if board.rows.isEmpty {
                Text("No scores yet this month.").foregroundStyle(.secondary).padding()
            }
            ForEach(Array(board.rows.enumerated()), id: \.offset) { index, row in
                let rank = (board.rows.firstIndex { $0.tenthsKm == row.tenthsKm } ?? index) + 1
                HStack(spacing: 10) {
                    Text(String(rank)).font(.subheadline.bold())
                        .frame(minWidth: 24, minHeight: 24)
                        .background(rank == 1 ? Color.yellow.opacity(0.5) : Color.clear, in: .rect(cornerRadius: 6))
                    if !textSize.isAccessibilitySize {
                        Text(String(row.name.prefix(1)).uppercased())
                            .font(.headline).frame(width: 36, height: 36)
                            .background([Color.mint, .blue, .orange][index % 3].opacity(0.18), in: Circle())
                    }
                    let layout = textSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout())
                    layout {
                        VStack(alignment: .leading) {
                            Text(row.name)
                            if row.mine { Text("You").font(.caption).foregroundStyle(.secondary) }
                        }.frame(maxWidth: .infinity, alignment: .leading)
                        Text(distance(row.tenthsKm)).monospacedDigit().layoutPriority(1)
                    }
                    .font(.system(.body, design: .rounded, weight: .semibold))
                }
                .padding(.horizontal, 14).padding(.vertical, 11)
                .background { Rectangle().fill(row.mine ? Color.mint.opacity(0.14) : Color.clear) }
                .accessibilityElement(children: .combine)
            }
            Divider()
            Text(snapshot ? "Monthly snapshot" : "Resets on the 1st at midnight UTC").font(.footnote).foregroundStyle(.secondary).padding(14)
        }
        .background(.background, in: .rect(cornerRadius: 22))
        .clipShape(.rect(cornerRadius: 22))
    }

}

struct MonthlyCopyView: View {
    let copy: MonthlyCopy
    let store: InsightsStore
    let metric: Bool
    @State private var name = ""
    @State private var id = UUID()

    var body: some View {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let score = store.distanceTotals.score(for: copy.activity, month: copy.month)
        let valid = MonthlyCopy.valid(trimmed) && store.hasLoaded && score <= 1_000_000
        let updated = valid ? copy.adding(name: trimmed, score: score) : copy
        let rows = updated.entries.map {
            DistanceBoard.Row(name: $0.name, tenthsKm: $0.tenthsKm, mine: valid && $0.name == trimmed)
        }
        let board = DistanceBoard(id: id, activity: copy.activity, month: copy.month, invite: nil,
                                  canPost: false, rows: rows)
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                DistanceStandings(board: board, metric: metric, snapshot: true)
                if copy.month == MonthlyCopy.currentMonth() {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Your \(board.monthTitle) total").font(.headline)
                        Text(DistanceCard.distance(score, metric: metric))
                            .font(.system(.title, design: .rounded, weight: .bold))
                        TextField("Nickname", text: $name)
                            .textFieldStyle(.roundedBorder).autocorrectionDisabled().submitLabel(.done)
                        if !valid && !trimmed.isEmpty {
                            Text("Use up to 24 characters.").foregroundStyle(.red)
                        } else if copy.entries.contains(where: { $0.name.lowercased() == trimmed.lowercased() }) {
                            Text("This replaces the score for \(trimmed) in your copy.").font(.footnote)
                        }
                        Text("Anyone with the link can see these names and totals, add their own, and send a new copy. Earlier copies won’t change.")
                            .font(.subheadline).foregroundStyle(.secondary)
                        if let base = DistanceHost.cards, let url = updated.url(base: base) {
                            ShareLink(item: url, preview: SharePreview("Monthly leaderboard", image: Image("DistanceEarth"))) {
                                Label("Share leaderboard", systemImage: "square.and.arrow.up")
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.borderedProminent).tint(DistanceArtwork.action).controlSize(.large).disabled(!valid)
                        } else {
                            Text("This group is too large for one link. Start a new board.")
                        }
                    }
                    .padding(18).background(.background, in: .rect(cornerRadius: 22))
                } else {
                    NavigationLink("Start this month’s board", value: MonthlyCopy(activity: copy.activity))
                        .buttonStyle(.borderedProminent).tint(DistanceArtwork.action)
                }
            }
            .padding().frame(maxWidth: 500).frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(MovesPalette.backgroundTop)
        .navigationTitle("Monthly leaderboard")
        .navigationBarTitleDisplayMode(.inline)
    }
}
