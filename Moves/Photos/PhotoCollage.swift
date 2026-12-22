import SwiftUI
import UIKit

/// A stay's photos on its timeline row, unless Settings turns them off.
struct VisitPhotos: View {
    let place: VisitPlace
    @AppStorage(PhotoLibrarySettings.showOnVisitsKey) private var showsPhotos = true
    /// The clock the row's own times are read on.
    @Environment(\.timeZone) private var timeZone

    var body: some View {
        if showsPhotos, case let attachments = place.photoAttachments, !attachments.isEmpty {
            PhotoCollage(
                photos: PhotoItem.items(from: attachments, timeZone: timeZone),
                title: place.timelineTitle
            )
            .padding(.top, 6)
        }
    }
}

/// The photos of a stay or a trip as one rounded block: a few that stand for all of them,
/// the best one largest. A tile opens its photo; the count opens the gallery.
struct PhotoCollage: View {
    /// Oldest first.
    let photos: [PhotoItem]
    /// Names the gallery.
    let title: String
    /// At 96 the small tiles are 46 points, just above the smallest comfortable target.
    var height: CGFloat = 96

    private static let mostTiles = 5
    private static let gap: CGFloat = 3

    /// The photos still in the library, and the ones picked from them.
    private struct Arrangement {
        let photos: [PhotoItem]
        let picks: [PhotoItem]
    }

    private struct Key: Hashable {
        let first: String?
        let last: String?
        let count: Int
    }

    /// Rows scrolling back in start from what they last showed.
    @MainActor private static var known: [Key: Arrangement] = [:]

    @Environment(\.scenePhase) private var scenePhase
    @State private var fresh: Arrangement?
    @State private var opened: PhotoItem?
    @State private var isShowingGallery = false
    @Namespace private var zoom

    private var key: Key { Key(first: photos.first?.id, last: photos.last?.id, count: photos.count) }

    var body: some View {
        let arrangement = fresh ?? Self.known[key]
        VStack(spacing: 0) {
            if let arrangement {
                if !arrangement.picks.isEmpty {
                    block(arrangement)
                        .frame(height: height)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
            } else if !photos.isEmpty, PhotoLibraryService.shared.hasReadAccess {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color.secondary.opacity(0.12))
                    .frame(width: photos.count == 1 ? height * 0.75 : height * 2, height: height)
            }
        }
        // Looked at again on return: a photo may have been made a favorite, or deleted.
        .task(id: Look(photos: photos, isActive: scenePhase == .active)) {
            guard scenePhase == .active || fresh == nil else { return }
            let found = await PhotoStills.shared.resolved(photos)
            guard !Task.isCancelled else { return }
            let arrangement = Arrangement(photos: found, picks: PhotoPicks.choose(Self.mostTiles, from: found))
            if Self.known.count > 300 { Self.known.removeAll() }
            Self.known[key] = arrangement
            fresh = arrangement
        }
        .sheet(isPresented: $isShowingGallery) {
            PhotoGalleryView(title: title, photos: arrangement?.photos ?? [])
        }
        .fullScreenCover(item: $opened) { photo in
            PhotoViewer(photos: arrangement?.photos ?? [photo], first: photo, zoom: zoom)
        }
    }

    private struct Look: Equatable {
        let photos: [PhotoItem]
        let isActive: Bool
    }

    @ViewBuilder
    private func block(_ arrangement: Arrangement) -> some View {
        let picks = arrangement.picks
        let small = (height - Self.gap) / 2
        HStack(spacing: Self.gap) {
            switch picks.count {
            case 1:
                tile(picks[0], width: width(picks[0], 0.6...1.78), height: height)
            case 2:
                ForEach(picks) { tile($0, width: width($0, 0.7...1.33), height: height) }
            default:
                tile(picks[0], width: width(picks[0], 0.75...1.33), height: height)
                if picks.count == 3 {
                    VStack(spacing: Self.gap) {
                        ForEach(picks.dropFirst()) { tile($0, width: small * 1.3, height: small) }
                    }
                    .fixedSize()
                } else {
                    VStack(spacing: Self.gap) {
                        HStack(spacing: Self.gap) {
                            if picks.count == 4 {
                                tile(picks[1], width: height, height: small)
                            } else {
                                ForEach(picks[1...2]) { tile($0, width: small, height: small) }
                            }
                        }
                        HStack(spacing: Self.gap) {
                            tile(picks[picks.count - 2], width: small, height: small)
                            if arrangement.photos.count > picks.count {
                                countTile(picks[picks.count - 1], of: arrangement.photos.count, side: small)
                            } else {
                                tile(picks[picks.count - 1], width: small, height: small)
                            }
                        }
                    }
                    .fixedSize()
                }
            }
        }
    }

    /// The photo's own shape, within reason.
    private func width(_ photo: PhotoItem, _ shapes: ClosedRange<Double>) -> CGFloat {
        height * min(max(photo.aspect, shapes.lowerBound), shapes.upperBound)
    }

    private func tile(_ photo: PhotoItem, width: CGFloat, height: CGFloat) -> some View {
        Button {
            opened = photo
        } label: {
            PhotoTile(id: photo.id, size: CGSize(width: width, height: height))
                .frame(minWidth: 0, idealWidth: width, maxWidth: width)
                .frame(height: height)
        }
        .buttonStyle(.plain)
        .matchedTransitionSource(id: photo.id, in: zoom)
        .accessibilityLabel(photo.spokenLabel)
    }

    private func countTile(_ photo: PhotoItem, of count: Int, side: CGFloat) -> some View {
        Button {
            isShowingGallery = true
        } label: {
            PhotoTile(id: photo.id, size: CGSize(width: side, height: side))
                .overlay {
                    Color.black.opacity(0.5)
                    Text("+\(count - Self.mostTiles)")
                        .font(.system(size: 15, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .padding(.horizontal, 3)
                }
                .frame(width: side, height: side)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(String(localized: "All \(count) photos"))
    }
}

private extension PhotoItem {
    var timeText: String {
        PlaceClock.format(capturedAt, .dateTime.hour().minute(), in: timeZone)
    }

    var spokenLabel: String { String(localized: "Photo, \(timeText)") }
}

/// Shows the day a photo was taken in the Photos app.
private struct OpenInPhotosButton: View {
    let photo: PhotoItem
    @Environment(\.openURL) private var openURL

    var body: some View {
        Button(String(localized: "Open in Photos")) {
            guard let app = URL(string: "photos-redirect://") else { return }
            openURL(photo.photosSearchURL ?? app) { accepted in
                if !accepted { openURL(app) }
            }
        }
    }
}

/// A photo filling whatever frame it is given. The picture is an overlay, so its own shape
/// never pushes the frame out over its neighbors.
struct PhotoTile: View {
    /// `PHAsset.localIdentifier`.
    let id: String
    /// The size on screen, for asking the library for enough detail.
    let size: CGSize

    @Environment(\.displayScale) private var displayScale
    @State private var image: UIImage?

    var body: some View {
        Color.secondary.opacity(0.12)
            .overlay {
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .allowsHitTesting(false)
                }
            }
            .clipped()
            .contentShape(Rectangle())
            .task(id: id) {
                let pixels = CGSize(width: size.width * displayScale, height: size.height * displayScale)
                for await still in await PhotoStills.shared.images(for: id,pixels: pixels, mode: .aspectFill) {
                    image = still
                }
            }
    }
}

/// Every photo of a stay or a trip, under the time or day it was taken.
struct PhotoGalleryView: View {
    let title: String
    let photos: [PhotoItem]

    private static let gap: CGFloat = 2

    @Environment(\.dismiss) private var dismiss
    @State private var opened: PhotoItem?
    @Namespace private var zoom

    var body: some View {
        NavigationStack {
            GeometryReader { geometry in
                let columns = max(4, Int(geometry.size.width / 120))
                let side = max((geometry.size.width - Self.gap * CGFloat(columns - 1)) / CGFloat(columns), 1)
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: Self.gap) {
                        ForEach(PhotoGallerySection.sections(of: photos)) { section in
                            Text(section.title)
                                .font(.system(.subheadline, design: .rounded).weight(.semibold))
                                .padding(.horizontal, 16)
                                .padding(.top, 14)
                                .padding(.bottom, 4)
                                .accessibilityAddTraits(.isHeader)
                            ForEach(section.rows(columns: columns)) { row in
                                self.row(row, side: side)
                            }
                        }
                    }
                    .padding(.bottom, 16)
                }
            }
            .background(MovesPalette.backgroundTop)
            .navigationTitle(title)
            .navigationSubtitle(String(localized: "\(photos.count) photos"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
                // A trip has many days; its photos each open their own.
                if let first = photos.first, PhotoGallerySection.sections(of: photos).first?.isDay == false {
                    ToolbarItem(placement: .bottomBar) {
                        OpenInPhotosButton(photo: first)
                    }
                }
            }
            .fullScreenCover(item: $opened) { photo in
                PhotoViewer(photos: photos, first: photo, zoom: zoom)
            }
        }
    }

    @ViewBuilder
    private func row(_ row: PhotoGallerySection.Row, side: CGFloat) -> some View {
        switch row {
        case .lead(let lead, let others):
            HStack(spacing: Self.gap) {
                tile(lead, side: side * 2 + Self.gap)
                VStack(spacing: Self.gap) {
                    smallRow(others.prefix(others.count / 2), side: side)
                    smallRow(others.suffix(others.count / 2), side: side)
                }
            }
        case .small(let photos):
            smallRow(photos[...], side: side)
        }
    }

    private func smallRow(_ photos: ArraySlice<PhotoItem>, side: CGFloat) -> some View {
        HStack(spacing: Self.gap) {
            ForEach(photos) { tile($0, side: side) }
        }
    }

    private func tile(_ photo: PhotoItem, side: CGFloat) -> some View {
        Button {
            opened = photo
        } label: {
            PhotoTile(id: photo.id, size: CGSize(width: side, height: side))
                .frame(width: side, height: side)
        }
        .buttonStyle(.plain)
        .matchedTransitionSource(id: photo.id, in: zoom)
        .accessibilityLabel(photo.spokenLabel)
    }
}

/// Full screen, one photo at a time, swiped sideways. Read-only.
private struct PhotoViewer: View {
    let photos: [PhotoItem]
    let zoom: Namespace.ID

    @Environment(\.dismiss) private var dismiss
    @State private var current: String?

    init(photos: [PhotoItem], first: PhotoItem, zoom: Namespace.ID) {
        self.photos = photos
        self.zoom = zoom
        _current = State(initialValue: first.id)
    }

    private var index: Int? { photos.firstIndex { $0.id == current } }

    var body: some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: 0) {
                ForEach(photos) { photo in
                    PhotoPage(photo: photo)
                        .containerRelativeFrame([.horizontal, .vertical])
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.paging)
        .scrollIndicators(.hidden)
        .scrollPosition(id: $current)
        .ignoresSafeArea()
        .background(Color.black.ignoresSafeArea())
        .overlay(alignment: .top) { bar }
        .overlay(alignment: .bottom) {
            if let index {
                OpenInPhotosButton(photo: photos[index])
                    .buttonStyle(.plain)
                    .font(.system(size: 15, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 18)
                    .frame(height: 44)
                    .contentShape(Capsule())
                    .glassEffect(.regular.interactive(), in: .capsule)
                    .environment(\.colorScheme, .dark)
                    .padding(.bottom, 12)
            }
        }
        .statusBarHidden(true)
        .navigationTransition(.zoom(sourceID: current ?? "", in: zoom))
    }

    private var bar: some View {
        HStack {
            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 16, weight: .semibold))
                    .frame(width: 44, height: 44)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .glassEffect(.regular.interactive(), in: .circle)
            .accessibilityLabel(String(localized: "Close"))

            Spacer()

            if let index {
                Text(caption(at: index))
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .padding(.horizontal, 14)
                    .frame(height: 36)
                    .glassEffect(.regular, in: .capsule)
            }
        }
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
        .padding(.horizontal, 16)
        .padding(.top, 8)
    }

    private func caption(at index: Int) -> String {
        let photo = photos[index]
        guard photos.count > 1, let first = photos.first, let last = photos.last else { return photo.timeText }
        let when = last.capturedAt.timeIntervalSince(first.capturedAt) > 24 * 60 * 60
            ? PlaceClock.format(photo.capturedAt, .dateTime.month().day().hour().minute(), in: photo.timeZone)
            : photo.timeText
        return "\(when) · " + String(localized: "\(index + 1) of \(photos.count)")
    }
}

private struct PhotoPage: View {
    let photo: PhotoItem

    @Environment(\.displayScale) private var displayScale
    @State private var image: UIImage?

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                } else {
                    ProgressView().tint(.white)
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
            .task(id: geometry.size) {
                let pixels = CGSize(
                    width: geometry.size.width * displayScale,
                    height: geometry.size.height * displayScale
                )
                for await still in await PhotoStills.shared.images(for: photo.id, pixels: pixels, mode: .aspectFit) {
                    image = still
                }
            }
        }
        .accessibilityElement()
        .accessibilityLabel(photo.spokenLabel)
        .accessibilityAddTraits(.isImage)
    }
}
