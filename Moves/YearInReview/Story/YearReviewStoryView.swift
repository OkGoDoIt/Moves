import SwiftUI
import UIKit

/// The story: pages through the frames full screen, with a switch between the two looks
/// and a Share button for the current frame or all of them.
///
/// Privacy: the frames show the country, city, and airport names in `stats`, counts, and
/// the photos `stats` lists; no recorded route or heat map (see `YearReviewStoryContext`).
/// Nothing leaves the phone until the person picks a destination in the share sheet.
struct YearReviewStoryView: View {
    private let stats: YearReviewStats
    /// Set by previews; otherwise the person's choice below.
    private let fixedUnits: YearReviewUnits?
    /// City id → the photo the person chose for its polaroid.
    private let photoChoices: [String: String]

    @AppStorage(YearReviewUnitsChoice.defaultsKey) private var unitsChoice = YearReviewUnitsChoice.phone

    private var units: YearReviewUnits { fixedUnits ?? unitsChoice.units }

    @State private var style: YearReviewStyle
    @State private var page = 0
    @State private var world: YearReviewWorld?
    @State private var photos: [String: UIImage] = [:]
    @State private var rendering: Rendering?
    @State private var shared: YearReviewSharedItems?
    @State private var sharedFiles: [URL] = []
    @State private var videoProgress: Double = 0

    /// What is being made for the share sheet, for the note on screen meanwhile.
    private enum Rendering {
        case pictures
        case video
    }

    private var isRendering: Bool { rendering != nil }

    init(stats: YearReviewStats, photoChoices: [String: String] = [:], initialStyle: YearReviewStyle = .scrapbook) {
        YearReviewFonts.registerIfNeeded()
        self.stats = stats
        self.fixedUnits = nil
        self.photoChoices = photoChoices
        _style = State(initialValue: initialStyle)
    }

    /// For previews: the same story in a chosen unit.
    init(stats: YearReviewStats, initialStyle: YearReviewStyle, units: YearReviewUnits) {
        YearReviewFonts.registerIfNeeded()
        self.stats = stats
        self.fixedUnits = units
        self.photoChoices = [:]
        _style = State(initialValue: initialStyle)
    }

    private var frames: [YearReviewFrame] { YearReviewFrame.frames(for: style) }

    private var context: YearReviewStoryContext {
        YearReviewStoryContext(stats: stats, units: units, world: world, photos: photos)
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            VStack(spacing: 10) {
                controls
                pager
            }
            if isRendering {
                renderingNote
            }
        }
        .task(id: photoChoices) {
            world = await YearReviewWorld.load()
            photos = await YearReviewAssets.loadPhotos(for: stats, chosen: photoChoices)
            #if DEBUG
            await dumpFramesIfAsked()
            #endif
        }
        .onChange(of: style) {
            page = 0
        }
        .sheet(item: $shared, onDismiss: removeSharedFiles) { item in
            YearReviewActivityView(items: item.items)
                .ignoresSafeArea()
        }
    }

    // MARK: Pieces

    private var pager: some View {
        TabView(selection: $page) {
            ForEach(Array(frames.enumerated()), id: \.element.id) { index, frame in
                YearReviewFrameCanvas {
                    YearReviewFrameView(frame: frame, context: context)
                }
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .padding(.horizontal, 10)
                .padding(.bottom, frames.count > 1 ? 36 : 8)
                .tag(index)
                .accessibilityLabel(YearReviewCopyKey.storyPage.text(
                    ["number": String(index + 1), "count": String(frames.count)]))
            }
        }
        .tabViewStyle(.page(indexDisplayMode: frames.count > 1 ? .always : .never))
        .id(style)
    }

    private var controls: some View {
        HStack(spacing: 12) {
            Picker(YearReviewCopyKey.storyStyleLabel.text(), selection: $style) {
                ForEach(YearReviewStyle.allCases) { style in
                    Text(style.title).tag(style)
                }
            }
            .pickerStyle(.segmented)
            .frame(maxWidth: 260)
            Spacer(minLength: 8)
            if fixedUnits == nil {
                unitsMenu
            }
            shareMenu
        }
        .padding(.horizontal, 16)
        .padding(.top, 6)
        .environment(\.colorScheme, .dark)
    }

    /// Miles, kilometers, or both, for this phone's stories from now on.
    private var unitsMenu: some View {
        Menu {
            Picker(YearReviewCopyKey.storyUnitsLabel.text(), selection: $unitsChoice) {
                ForEach(YearReviewUnitsChoice.allCases) { choice in
                    Text(choice.title).tag(choice)
                }
            }
        } label: {
            Text(unitsLabel)
                .font(.body.weight(.semibold))
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(Color.white.opacity(0.16), in: Capsule())
                .foregroundStyle(Color.white)
        }
        .accessibilityLabel(YearReviewCopyKey.storyUnitsLabel.text())
        .disabled(isRendering)
    }

    /// "mi", "km", or "mi + km" on the button.
    private var unitsLabel: String {
        units.parts.map(\.ownShort).joined(separator: " + ")
    }

    private var shareMenu: some View {
        Menu {
            Button {
                share(frames: frames)
            } label: {
                Label(YearReviewCopyKey.storyShareAll.text(), systemImage: "square.stack")
            }
            Button {
                share(frames: [frames[min(page, frames.count - 1)]])
            } label: {
                Label(YearReviewCopyKey.storyShareCurrent.text(), systemImage: "rectangle.portrait")
            }
            Button {
                shareVideo()
            } label: {
                Label(YearReviewCopyKey.storyShareVideo.text(), systemImage: "play.rectangle")
            }
        } label: {
            Label(YearReviewCopyKey.storyShare.text(), systemImage: "square.and.arrow.up")
                .font(.body.weight(.semibold))
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(Color.white.opacity(0.16), in: Capsule())
                .foregroundStyle(Color.white)
        }
        .disabled(isRendering)
    }

    @ViewBuilder private var renderingNote: some View {
        if rendering == .video {
            // A video takes long enough to deserve a bar.
            VStack(alignment: .leading, spacing: 10) {
                Text(YearReviewCopyKey.storyRenderingVideo.text())
                    .font(.callout.weight(.medium))
                ProgressView(value: videoProgress)
                    .tint(.white)
                    .frame(width: 220)
                    .animation(.linear(duration: 0.25), value: videoProgress)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 16)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .environment(\.colorScheme, .dark)
        } else {
            HStack(spacing: 10) {
                ProgressView()
                Text(YearReviewCopyKey.storyRendering.text())
                    .font(.callout.weight(.medium))
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
            .background(.regularMaterial, in: Capsule())
            .environment(\.colorScheme, .dark)
        }
    }

    #if DEBUG
    /// Screenshot agents: launch with `MOVES_YEAR_REVIEW_DUMP=<folder>` (in the simulator,
    /// `SIMCTL_CHILD_MOVES_YEAR_REVIEW_DUMP`) and every frame of both looks is written
    /// there as the PNG the share sheet would get.
    private func dumpFramesIfAsked() async {
        guard let folder = ProcessInfo.processInfo.environment["MOVES_YEAR_REVIEW_DUMP"], !folder.isEmpty else { return }
        let directory = URL(fileURLWithPath: folder, isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        for frame in YearReviewFrame.allCases {
            if let image = YearReviewRenderer.image(of: frame, context: context), let data = image.pngData() {
                try? data.write(to: directory.appendingPathComponent("\(frame.rawValue).png"))
            }
            await Task.yield()
        }
    }
    #endif

    // MARK: Sharing

    private func share(frames: [YearReviewFrame]) {
        guard !isRendering, !frames.isEmpty else { return }
        rendering = .pictures
        let context = self.context
        Task { @MainActor in
            // A beat for the note to appear: drawing a frame keeps the main actor busy.
            try? await Task.sleep(for: .milliseconds(60))
            let images = await YearReviewRenderer.images(frames: frames, context: context)
            rendering = nil
            if !images.isEmpty {
                shared = YearReviewSharedItems(items: images)
            }
        }
    }

    /// Every frame of the look on screen, as one video.
    private func shareVideo() {
        guard !isRendering else { return }
        rendering = .video
        let context = self.context
        let frames = self.frames
        let name = YearReviewCopyKey.storyVideoName.text(["year": String(stats.year)])
        videoProgress = 0
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(60))
            // Drawing the stills is the first fifth of the bar; writing the video the rest.
            var images: [UIImage] = []
            for (index, frame) in frames.enumerated() {
                if let image = YearReviewRenderer.image(of: frame, context: context) { images.append(image) }
                videoProgress = 0.2 * Double(index + 1) / Double(frames.count)
                await Task.yield()
            }
            let url = try? await YearReviewVideoRenderer.makeVideo(from: images, name: name) { fraction in
                Task { @MainActor in videoProgress = max(videoProgress, 0.2 + 0.8 * fraction) }
            }
            rendering = nil
            if let url {
                sharedFiles = [url]
                shared = YearReviewSharedItems(items: [url])
            }
        }
    }

    /// A video is a file in the temporary folder; it goes when the sheet does.
    private func removeSharedFiles() {
        for file in sharedFiles {
            try? FileManager.default.removeItem(at: file)
        }
        sharedFiles = []
    }
}

/// What the share sheet is showing; dropped, and its bitmaps with it, when the sheet closes.
struct YearReviewSharedItems: Identifiable {
    let id = UUID()
    var items: [Any]
}

/// The system share sheet for the pictures or the video.
struct YearReviewActivityView: UIViewControllerRepresentable {
    var items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
