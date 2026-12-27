import SwiftData
import SwiftUI
import UIKit

/// The flight video: a live preview that is drawn exactly like the file, the styles under
/// it, everything else behind Customize, and Save or share.
///
/// Privacy: airports, cities, countries, and dates only (see `FlightFilmPlan`). Nothing
/// leaves the phone until the person picks a destination in the share sheet.
struct FlightFilmView: View {
    /// Years to switch to from the title; empty when the screen belongs to one year.
    private let years: [Int]
    private let pickYear: (Int) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var textSize
    @AppStorage(YearReviewUnitsChoice.defaultsKey) private var unitsChoice = YearReviewUnitsChoice.phone
    @State private var model: FlightFilmModel
    @State private var isCustomizing = false
    @State private var shared: YearReviewSharedItems?

    init(stats: YearReviewStats, years: [Int] = [], pickYear: @escaping (Int) -> Void = { _ in }) {
        self.years = years
        self.pickYear = pickYear
        _model = State(initialValue: FlightFilmModel(stats: stats, isPlaying: !UIAccessibility.isReduceMotionEnabled))
    }

    private var isExporting: Bool { model.export == .running }

    var body: some View {
        NavigationStack {
            GeometryReader { area in
                if area.size.width > area.size.height, area.size.width > 640 {
                    HStack(spacing: 0) {
                        stage
                            .padding(16)
                        FlightFilmSettingsForm(model: model, unitsChoice: $unitsChoice, showsLooks: true)
                            .frame(width: min(area.size.width * 0.44, 400))
                    }
                    // The settings are beside the preview now; the sheet would cover both.
                    .onAppear { isCustomizing = false }
                } else {
                    VStack(spacing: 14) {
                        stage
                        if !isCustomizing {
                            FlightFilmLookPicker(options: $model.options)
                            customizeButton
                        }
                    }
                    .padding(.top, 8)
                    // The preview moves up to stay whole above the settings.
                    .padding(.bottom, isCustomizing ? coveredBySheet(in: area) : 8)
                    .animation(.snappy, value: isCustomizing)
                }
            }
            .background(Color.black.ignoresSafeArea())
            .overlay { exportNote }
            .navigationTitle(FlightFilmCopyKey.screenTitle.text())
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbar }
        }
        .preferredColorScheme(.dark)
        .onAppear { model.setVisible(scenePhase == .active) }
        .onDisappear {
            model.close()
            UIApplication.shared.isIdleTimerDisabled = false
        }
        .onChange(of: scenePhase) { _, phase in
            // An export goes on under a passing banner; only leaving the app stops it.
            model.setVisible(phase == .active || (phase == .inactive && isExporting))
        }
        .onChange(of: unitsChoice) { _, choice in model.units = choice.units }
        .onChange(of: isExporting) { _, exporting in UIApplication.shared.isIdleTimerDisabled = exporting }
        .onChange(of: model.finishedVideo) { _, video in
            if let video { shared = YearReviewSharedItems(items: [video]) }
        }
        .onReceive(NotificationCenter.default.publisher(for: .movesReleaseRebuildableMemory)) { _ in
            model.releaseRebuildableMemory()
        }
        .sheet(isPresented: $isCustomizing) {
            NavigationStack {
                FlightFilmSettingsForm(model: model, unitsChoice: $unitsChoice, showsLooks: true)
                    .navigationTitle(FlightFilmCopyKey.customize.text())
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button(FlightFilmCopyKey.close.text()) { isCustomizing = false }
                        }
                    }
            }
            // Half the screen only: a taller sheet grows as it is scrolled and covers the
            // preview the settings change. The largest text needs the room more.
            .presentationDetents(textSize.isAccessibilitySize ? [.medium, .large] : [.medium])
            .presentationBackgroundInteraction(.enabled(upThrough: .medium))
            .preferredColorScheme(.dark)
        }
        .sheet(item: $shared, onDismiss: model.removeFinishedVideo) { item in
            YearReviewActivityView(items: item.items)
                .ignoresSafeArea()
        }
        .alert(FlightFilmCopyKey.failedTitle.text(), isPresented: Binding(
            get: { model.export == .failed }, set: { if !$0 { model.dismissExportFailure() } })
        ) {
            Button(FlightFilmCopyKey.failedRetry.text()) {
                model.dismissExportFailure()
                model.startExport()
            }
            Button(FlightFilmCopyKey.cancel.text(), role: .cancel) {}
        }
    }

    // MARK: The preview

    /// What the medium sheet, a little over half the screen, hides of the area, with a gap.
    private func coveredBySheet(in area: GeometryProxy) -> Double {
        let screen = area.size.height + area.safeAreaInsets.top + area.safeAreaInsets.bottom
        return max(screen * 0.53 - area.safeAreaInsets.bottom + 10, 8)
    }

    private var stage: some View {
        VStack(spacing: 10) {
            picture
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            // Under the settings it would only show through; a tap on the picture still pauses.
            if !isCustomizing { transport }
        }
    }

    private var picture: some View {
        let layout = FlightFilmLayout.make(model.options.shape)
        return FlightFilmPreview(model: model)
            .aspectRatio(layout.width / layout.height, contentMode: .fit)
            .overlay { note }
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.12))
            }
            .contentShape(Rectangle())
            .onTapGesture { model.togglePlay() }
            .accessibilityElement(children: .combine)
            .accessibilityLabel(FlightFilmCopyKey.previewLabel.text())
            .accessibilityAddTraits(.startsMediaSession)
            .padding(.horizontal, 12)
    }

    @ViewBuilder private var note: some View {
        switch model.state {
        case .ready:
            EmptyView()
        case .preparing:
            ProgressView(FlightFilmCopyKey.preparing.text())
        case .empty where isCustomizing:
            // The settings below are the way back, and the picture is too small for more.
            Label(FlightFilmCopyKey.noneLeftTitle.text(), systemImage: "airplane")
                .font(.footnote.weight(.semibold))
                .minimumScaleFactor(0.7)
                .padding(8)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.black)
        case .empty:
            ContentUnavailableView {
                Label(FlightFilmCopyKey.noneLeftTitle.text(), systemImage: "airplane")
            } description: {
                Text(FlightFilmCopyKey.noneLeftBody.text())
            }
            .background(Color.black)
        case .failed:
            ContentUnavailableView {
                Label(FlightFilmCopyKey.failedTitle.text(), systemImage: "exclamationmark.triangle")
            } description: {
                Text(FlightFilmCopyKey.failedGraphics.text())
            }
            .background(Color.black)
        }
    }

    private var transport: some View {
        HStack(spacing: 14) {
            Button {
                model.togglePlay()
            } label: {
                Image(systemName: model.isPlaying ? "pause.fill" : "play.fill")
                    .font(.title3)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel((model.isPlaying ? FlightFilmCopyKey.pause : .play).text())
            Slider(value: Binding(get: { min(model.time, model.duration) }, set: { model.seek(to: $0) }), in: 0...max(model.duration, 0.1))
                .accessibilityLabel(FlightFilmCopyKey.scrubber.text())
                .accessibilityValue(FlightFilmView.clock(model.time))
            Text(FlightFilmView.clock(model.duration))
                .font(.footnote.monospacedDigit())
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
        }
        .tint(.white)
        .padding(.horizontal, 20)
        .disabled(model.state != .ready || isExporting)
    }

    /// "0:41".
    static func clock(_ seconds: Double) -> String {
        Duration.seconds(max(seconds, 0).rounded()).formatted(.time(pattern: .minuteSecond))
    }

    // MARK: Buttons

    private var customizeButton: some View {
        Button {
            isCustomizing = true
        } label: {
            Label(FlightFilmCopyKey.customize.text(), systemImage: "slider.horizontal.3")
                .font(.headline)
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.bordered)
        .controlSize(.large)
        .tint(.white)
        .padding(.horizontal, 20)
        .disabled(isExporting)
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button(FlightFilmCopyKey.close.text()) { dismiss() }
        }
        if years.count > 1 {
            ToolbarItem(placement: .principal) {
                FlightFilmYearMenu(year: model.year, years: years, pick: pickYear)
                    .disabled(isExporting)
            }
        }
        ToolbarItem(placement: .primaryAction) {
            Button {
                isCustomizing = false
                model.startExport()
            } label: {
                Label(FlightFilmCopyKey.share.text(), systemImage: "square.and.arrow.up")
            }
            .disabled(model.state != .ready || isExporting)
        }
    }

    @ViewBuilder private var exportNote: some View {
        if isExporting {
            ZStack {
                Color.black.opacity(0.5).ignoresSafeArea()
                VStack(spacing: 14) {
                    Text(FlightFilmCopyKey.rendering.text())
                        .font(.headline)
                    ProgressView(value: model.exportProgress)
                        .tint(.white)
                        .animation(.linear(duration: 0.25), value: model.exportProgress)
                    Text(FlightFilmCopyKey.renderingHint.text())
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                    Button(FlightFilmCopyKey.cancel.text(), role: .cancel) { model.cancelExport() }
                        .buttonStyle(.bordered)
                }
                .padding(22)
                .frame(maxWidth: 300)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            }
            .transition(.opacity)
        }
    }
}

/// The year in the title, as a menu of the others.
struct FlightFilmYearMenu: View {
    let year: Int
    let years: [Int]
    let pick: (Int) -> Void

    var body: some View {
        Menu {
            Picker(FlightFilmCopyKey.year.text(), selection: Binding(get: { year }, set: { pick($0) })) {
                ForEach(years, id: \.self) { year in
                    Text(verbatim: String(year)).tag(year)
                }
            }
        } label: {
            HStack(spacing: 4) {
                Text(verbatim: String(year))
                    .font(.headline)
                Image(systemName: "chevron.down")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(.secondary)
            }
            .foregroundStyle(.primary)
        }
        .accessibilityLabel(FlightFilmCopyKey.year.text())
        .accessibilityValue(String(year))
    }
}

/// The five styles as round swatches; one tap restyles the preview.
struct FlightFilmLookPicker: View {
    @Binding var options: FlightFilmOptions
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: textSize.isAccessibilitySize ? 18 : 6) {
                ForEach(FlightFilmOptions.Look.allCases) { look in
                    let isChosen = options.look == look
                    Button {
                        options.look = look
                    } label: {
                        VStack(spacing: 6) {
                            FlightFilmLookSwatch(look: look)
                                .frame(width: 46, height: 46)
                                .padding(3)
                                .overlay { Circle().strokeBorder(isChosen ? Color.white : .clear, lineWidth: 2) }
                            Text(look.title)
                                .font(.caption.weight(isChosen ? .semibold : .regular))
                                .foregroundStyle(isChosen ? .primary : .secondary)
                        }
                        .frame(minWidth: 66)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(isChosen ? .isSelected : [])
                }
            }
            .padding(.horizontal, 12)
        }
        .scrollIndicators(.hidden)
        .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
        .frame(maxWidth: .infinity)
    }
}

/// A small globe in the look's colors with its route across it.
private struct FlightFilmLookSwatch: View {
    let look: FlightFilmOptions.Look

    var body: some View {
        let style = FlightFilmStyle.base(look)
        let isDay = style.ground == .day
        let sea = isDay ? Color(red: 0.13, green: 0.33, blue: 0.62) : Color(style.ocean)
        let land = isDay ? Color(red: 0.38, green: 0.52, blue: 0.3) : style.ground == .paper ? Color(style.land) : Color(style.land.mixed(with: style.relief, 0.25))
        GeometryReader { area in
            let size = area.size.width
            ZStack {
                Circle().fill(sea)
                Ellipse().fill(land)
                    .frame(width: size * 0.5, height: size * 0.62)
                    .rotationEffect(.degrees(-24))
                    .offset(x: -size * 0.2, y: size * 0.08)
                Ellipse().fill(land)
                    .frame(width: size * 0.36, height: size * 0.3)
                    .offset(x: size * 0.32, y: -size * 0.18)
                Path { path in
                    path.move(to: CGPoint(x: size * 0.2, y: size * 0.66))
                    path.addQuadCurve(to: CGPoint(x: size * 0.82, y: size * 0.42), control: CGPoint(x: size * 0.46, y: size * 0.12))
                }
                .stroke(LinearGradient(colors: style.routes.count > 1 ? style.routes.map { Color($0) } : [Color(style.routes[0]), Color(style.routes[0])],
                                       startPoint: .leading, endPoint: .trailing),
                        style: StrokeStyle(lineWidth: 2.5, lineCap: .round, dash: style.isDashed ? [4, 4] : []))
            }
            .clipShape(Circle())
            .overlay { Circle().strokeBorder(Color(style.atmosphere).opacity(0.7), lineWidth: 1) }
        }
        .accessibilityHidden(true)
    }
}

private extension Color {
    init(_ color: FlightFilmColor) {
        self.init(.sRGB, red: color.red, green: color.green, blue: color.blue, opacity: color.alpha)
    }
}

/// The Metal layer the model's stage draws on.
private struct FlightFilmPreview: UIViewRepresentable {
    let model: FlightFilmModel

    func makeUIView(context: Context) -> LayerView {
        let view = LayerView()
        view.model = model
        view.metalLayer.isOpaque = true
        view.metalLayer.contentsGravity = .resizeAspect
        view.metalLayer.backgroundColor = UIColor.black.cgColor
        model.attach(view.metalLayer)
        return view
    }

    func updateUIView(_ view: LayerView, context: Context) {}

    final class LayerView: UIView {
        weak var model: FlightFilmModel?
        override static var layerClass: AnyClass { CAMetalLayer.self }
        // The layer is what `layerClass` says.
        var metalLayer: CAMetalLayer { layer as! CAMetalLayer }

        override func layoutSubviews() {
            super.layoutSubviews()
            guard bounds.width > 0 else { return }
            model?.setPreviewSize(width: bounds.width * traitCollection.displayScale)
        }
    }
}

// MARK: - Opening it for a year

/// The screen's identity, so Insights presents it with `.fullScreenCover(item:)`.
struct FlightFilmPresentation: Identifiable, Equatable, Sendable {
    let year: Int
    var id: Int { year }
}

/// `moves://flight-video` and `moves://flight-video/<year>`.
enum FlightFilmDeepLink {
    static let host = "flight-video"
}

/// Reads a year the way the year in review does, then shows its flight video.
struct FlightFilmLauncher: View {
    @State private var year: Int
    @State private var years: [Int] = []
    @Environment(\.modelContext) private var modelContext

    init(year: Int) {
        _year = State(initialValue: year)
    }

    var body: some View {
        FlightFilmYearView(year: year, years: years) { year = $0 }
            .id(year)
            .onAppear { if years.isEmpty { years = availableYears() } }
    }

    /// From the first recorded day to this year, newest first.
    private func availableYears() -> [Int] {
        var descriptor = FetchDescriptor<DayTimeline>(sortBy: [SortDescriptor(\.dayStart)])
        descriptor.fetchLimit = 1
        let calendar = Calendar(identifier: .gregorian)
        let current = calendar.component(.year, from: .now)
        let first = (try? modelContext.fetch(descriptor))?.first.map { calendar.component(.year, from: $0.dayStart) } ?? current
        return Array((min(first, year, current)...max(current, year)).reversed())
    }
}

private struct FlightFilmYearView: View {
    let year: Int
    let years: [Int]
    let pickYear: (Int) -> Void

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State private var session: YearReviewSession

    init(year: Int, years: [Int], pickYear: @escaping (Int) -> Void) {
        self.year = year
        self.years = years
        self.pickYear = pickYear
        _session = State(initialValue: YearReviewSession(year: year))
    }

    private var stats: YearReviewStats? {
        #if DEBUG
        // Screenshot agents: the simulator's demo days have no flights.
        switch ProcessInfo.processInfo.environment["MOVES_FLIGHT_VIDEO_SAMPLE"] {
        case "1": return .sample
        case "layovers": return .sampleLayovers
        case "busy": return .sampleBusy
        default: break
        }
        #endif
        return session.stats
    }

    var body: some View {
        content
            .onReceive(NotificationCenter.default.publisher(for: .movesReleaseRebuildableMemory)) { _ in
                session.releaseRebuildableMemory()
            }
    }

    @ViewBuilder private var content: some View {
        if let stats, !stats.air.flights.isEmpty {
            FlightFilmView(stats: stats, years: years, pickYear: pickYear)
        } else {
            NavigationStack {
                waiting
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .navigationTitle(FlightFilmCopyKey.screenTitle.text())
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button(FlightFilmCopyKey.close.text()) { dismiss() }
                        }
                        if years.count > 1 {
                            ToolbarItem(placement: .principal) {
                                FlightFilmYearMenu(year: year, years: years, pick: pickYear)
                            }
                        }
                    }
            }
            .preferredColorScheme(.dark)
            // The same container Insights reads; the session only ever reads from it.
            .onAppear { session.start(container: modelContext.container) }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { session.sceneBecameActive() }
            }
        }
    }

    @ViewBuilder private var waiting: some View {
        if case .failed(let message) = session.phase {
            ContentUnavailableView {
                Label(YearReviewFlowKey.failedTitle.text(), systemImage: "exclamationmark.triangle")
            } description: {
                Text(message)
            } actions: {
                Button(FlightFilmCopyKey.failedRetry.text()) { session.retry() }
                    .buttonStyle(.borderedProminent)
            }
        } else if session.phase == .empty || session.stats != nil {
            ContentUnavailableView {
                Label(FlightFilmCopyKey.emptyTitle.text(["year": String(year)]), systemImage: "airplane")
            } description: {
                Text(FlightFilmCopyKey.emptyBody.text())
            }
        } else {
            ProgressView(FlightFilmCopyKey.loading.text())
        }
    }
}
