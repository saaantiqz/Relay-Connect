// Reusable building blocks for library / catalog screens:
// artwork, cards, song rows, shelves, menus and loading / error states.

import SwiftUI

// MARK: - Artwork

struct ArtworkView: View {
    let url: URL?
    var cornerRadius: CGFloat = 10
    var isCircle: Bool = false
    var symbol: String = "music.note"

    var body: some View {
        ZStack {
            Rectangle()
                .fill(Color.white.opacity(0.07))
                .overlay {
                    Image(systemName: symbol)
                        .font(.title2)
                        .foregroundStyle(.tertiary)
                }

            if let url {
                AsyncImage(url: url, transaction: Transaction(animation: .easeIn(duration: 0.25))) { phase in
                    if case .success(let image) = phase {
                        image
                            .resizable()
                            .scaledToFill()
                            .transition(.opacity)
                    }
                }
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .clipShape(artworkShape)
        .overlay {
            artworkShape.stroke(Color.white.opacity(0.08), lineWidth: 0.5)
        }
    }

    private var artworkShape: AnyShape {
        isCircle ? AnyShape(Circle()) : AnyShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }
}

/// Dominant colours of a piece of artwork, for gradient backgrounds.
enum ArtworkPalette {
    @MainActor
    static func colors(for item: MediaItem?) async -> [Color] {
        guard let url = item?.artworkURL(120),
              let image = await PlaybackController.shared.loadImage(url.absoluteString) else { return [] }
        return image.dominantColors(count: 16)
    }
}

// MARK: - Card (albums, playlists, artists, stations)

struct MediaCard: View {
    let item: MediaItem
    var width: CGFloat? = nil

    var body: some View {
        Button {
            openMedia(item)
        } label: {
            VStack(alignment: item.kind == .artist ? .center : .leading, spacing: 6) {
                ArtworkView(
                    url: item.artworkURL(400),
                    cornerRadius: 12,
                    isCircle: item.kind == .artist,
                    symbol: placeholderSymbol
                )
                .shadow(color: .black.opacity(0.25), radius: 8, y: 4)

                Text(item.title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                    .foregroundStyle(.primary)

                if item.kind != .artist {
                    Text(item.subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .frame(width: width)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .contextMenu {
            MediaMenuItems(item: item)
        } preview: {
            MediaPreview(item: item)
        }
    }

    private var placeholderSymbol: String {
        switch item.kind {
            case .artist: "music.microphone"
            case .playlist: "music.note.list"
            case .station: "dot.radiowaves.left.and.right"
            default: "square.stack"
        }
    }
}

/// Tap behaviour shared by cards and rows: open albums / playlists / artists, play everything else.
@MainActor
func openMedia(_ item: MediaItem) {
    Haptics.light()
    if let route = Route.destination(for: item) {
        AppRouter.shared.push(route)
    } else {
        MediaActions.play(item)
    }
}

private struct MediaPreview: View {
    let item: MediaItem

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ArtworkView(url: item.artworkURL(600), cornerRadius: 14, isCircle: item.kind == .artist)
                .frame(width: 260)
            Text(item.title).font(.headline).lineLimit(2)
            Text(item.subtitle).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
        }
        .padding()
        .frame(width: 292)
    }
}

struct PressableStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(.spring(duration: 0.25), value: configuration.isPressed)
    }
}

// MARK: - Song row

struct TrackRow: View {
    let item: MediaItem
    /// Track number to show instead of artwork (albums).
    var number: Int? = nil
    var showArtwork: Bool = true
    var showAlbum: Bool = false
    /// Hide the artist line when it just repeats this (e.g. album artist on an album page).
    var hiddenSubtitle: String? = nil
    var action: (() -> Void)? = nil

    @ObservedObject private var playback = PlaybackController.shared

    private var isCurrent: Bool { MediaActions.isNowPlaying(item) }

    var body: some View {
        HStack(spacing: 12) {
            Button {
                Haptics.light()
                if let action { action() } else { openMedia(item) }
            } label: {
                HStack(spacing: 12) {
                    leading

                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 4) {
                            Text(item.title)
                                .font(.body)
                                .foregroundStyle(isCurrent ? Color.cider : .primary)
                                .lineLimit(1)
                            if item.isExplicit {
                                ExplicitBadge()
                            }
                        }
                        let secondary = showAlbum && !item.albumName.isEmpty ? "\(item.subtitle) · \(item.albumName)" : item.subtitle
                        if !secondary.isEmpty && secondary != hiddenSubtitle {
                            Text(secondary)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }

                    Spacer(minLength: 8)

                    if let duration = item.durationText {
                        Text(duration)
                            .font(.footnote.monospacedDigit())
                            .foregroundStyle(.tertiary)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!item.isPlayable && item.kind == .song)

            Menu {
                MediaMenuItems(item: item)
            } label: {
                Image(systemName: "ellipsis")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 32, height: 32)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(.vertical, 6)
        .contextMenu {
            MediaMenuItems(item: item)
        }
    }

    @ViewBuilder
    private var leading: some View {
        if let number {
            ZStack {
                if isCurrent {
                    Image(systemName: playback.isPlaying ? "speaker.wave.2.fill" : "speaker.fill")
                        .foregroundStyle(Color.cider)
                        .symbolEffect(.variableColor.iterative, isActive: playback.isPlaying)
                } else {
                    Text("\(number)")
                        .font(.callout.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
            .frame(width: 28)
        } else if showArtwork {
            ArtworkView(url: item.artworkURL(120), cornerRadius: 6)
                .frame(width: 46, height: 46)
                .overlay {
                    if isCurrent {
                        RoundedRectangle(cornerRadius: 6).fill(.black.opacity(0.45))
                        Image(systemName: "speaker.wave.2.fill")
                            .foregroundStyle(Color.white)
                            .symbolEffect(.variableColor.iterative, isActive: playback.isPlaying)
                    }
                }
        }
    }
}

struct ExplicitBadge: View {
    var body: some View {
        Text("E")
            .font(.system(size: 9, weight: .bold))
            .foregroundStyle(.black)
            .frame(width: 13, height: 13)
            .background(Color.secondary, in: RoundedRectangle(cornerRadius: 2.5))
    }
}

// MARK: - Shelf

struct ShelfView: View {
    let title: String
    let items: [MediaItem]
    var cardWidth: CGFloat = 160

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button {
                Haptics.light()
                AppRouter.shared.push(.shelf(title: title, items: items))
            } label: {
                HStack(spacing: 4) {
                    Text(title)
                        .font(.title2.bold())
                        .lineLimit(1)
                    Image(systemName: "chevron.right")
                        .font(.headline)
                        .foregroundStyle(.secondary)
                }
                .foregroundStyle(.primary)
            }
            .buttonStyle(.plain)
            .padding(.horizontal)

            if items.allSatisfy({ $0.kind == .song }) {
                // Songs: rows in pages of 4, swiped horizontally.
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: 16) {
                        ForEach(Array(stride(from: 0, to: items.count, by: 4)), id: \.self) { start in
                            VStack(spacing: 0) {
                                ForEach(items[start..<min(start + 4, items.count)]) { song in
                                    TrackRow(item: song)
                                    Divider()
                                }
                            }
                            .frame(width: 320)
                        }
                    }
                    .scrollTargetLayout()
                    .padding(.horizontal)
                }
                .scrollTargetBehavior(.viewAligned)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: 16) {
                        ForEach(items) { item in
                            MediaCard(item: item, width: cardWidth)
                        }
                    }
                    .scrollTargetLayout()
                    .padding(.horizontal)
                }
                .scrollTargetBehavior(.viewAligned)
                .scrollClipDisabled()
            }
        }
    }
}

/// "See all" for a shelf.
struct ShelfGridView: View {
    let title: String
    let items: [MediaItem]

    var body: some View {
        ScrollView {
            if items.allSatisfy({ $0.kind == .song }) {
                LazyVStack(spacing: 0) {
                    ForEach(items) { item in
                        TrackRow(item: item, showAlbum: true)
                        Divider()
                    }
                }
                .padding(.horizontal)
            } else {
                MediaGrid(items: items)
            }
        }
        .navigationTitle(title)
    }
}

struct MediaGrid: View {
    let items: [MediaItem]
    var onAppearItem: ((MediaItem) -> Void)? = nil

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 150, maximum: 220), spacing: 16)], spacing: 22) {
            ForEach(items) { item in
                MediaCard(item: item)
                    .onAppear { onAppearItem?(item) }
            }
        }
        .padding(.horizontal)
        .padding(.bottom, 24)
    }
}

// MARK: - Context menu

struct MediaMenuItems: View {
    let item: MediaItem
    @ObservedObject private var cache = LibraryCache.shared

    private var isRateable: Bool { [.song, .album, .playlist].contains(item.kind) }

    var body: some View {
        if item.isPlayable || item.kind == .album || item.kind == .playlist || item.kind == .station {
            Button {
                MediaActions.play(item)
            } label: {
                Label("Play", systemImage: "play.fill")
            }

            if item.kind == .album || item.kind == .playlist {
                Button {
                    MediaActions.shuffle(item)
                } label: {
                    Label("Shuffle", systemImage: "shuffle")
                }
            }

            if item.kind != .station && item.kind != .artist {
                Button {
                    MediaActions.playNext(item)
                } label: {
                    Label("Play Next", systemImage: "text.line.first.and.arrowtriangle.forward")
                }

                Button {
                    MediaActions.playLater(item)
                } label: {
                    Label("Play Later", systemImage: "text.line.last.and.arrowtriangle.forward")
                }
            }
        }

        if isRateable {
            Divider()

            if item.isLibrary {
                Button(role: .destructive) {
                    MediaActions.removeFromLibrary(item)
                } label: {
                    Label("Remove from Library", systemImage: "minus.circle")
                }
            } else {
                Button {
                    MediaActions.addToLibrary(item)
                } label: {
                    Label("Add to Library", systemImage: "plus")
                }
            }

            if item.kind == .song {
                Menu {
                    if cache.playlists.isEmpty {
                        Text(cache.isLoading ? "Loading playlists…" : "No editable playlists")
                    } else {
                        ForEach(cache.playlists) { playlist in
                            Button(playlist.title) {
                                MediaActions.add(item, to: playlist)
                            }
                        }
                    }
                } label: {
                    Label("Add to Playlist", systemImage: "text.badge.plus")
                }
            }

            Button {
                MediaActions.love(item)
            } label: {
                Label("Love", systemImage: "heart")
            }

            Button {
                MediaActions.dislike(item)
            } label: {
                Label("Suggest Less", systemImage: "hand.thumbsdown")
            }
        }

        if item.kind == .song || item.kind == .album {
            Divider()

            if item.kind == .song {
                Button {
                    MediaActions.goToAlbum(of: item)
                } label: {
                    Label("Go to Album", systemImage: "square.stack")
                }
            }

            Button {
                MediaActions.goToArtist(of: item)
            } label: {
                Label("Go to Artist", systemImage: "music.microphone")
            }
        }

        if let url = item.url {
            Divider()
            ShareLink(item: url) {
                Label("Share", systemImage: "square.and.arrow.up")
            }
        }
    }
}

/// Library playlists for "Add to Playlist", loaded once per connected PC.
@MainActor
final class LibraryCache: ObservableObject {
    static let shared = LibraryCache()

    @Published private(set) var playlists: [MediaItem] = []
    @Published private(set) var isLoading = false
    private var loadedFor: UUID?

    private init() {}

    func refresh(force: Bool = false) async {
        guard let device = PlaybackController.shared.device else {
            playlists = []
            loadedFor = nil
            return
        }
        guard force || loadedFor != device.id, !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        if let api = await AppleMusicAPI.current(), let list = try? await api.editablePlaylists() {
            playlists = list
            loadedFor = device.id
        }
    }
}

// MARK: - States

/// Simple load state for screens.
enum LoadPhase: Equatable {
    case loading
    case loaded
    case empty
    case failed(String)
}

struct LoadingStateView: View {
    var body: some View {
        ProgressView()
            .controlSize(.large)
            .frame(maxWidth: .infinity)
            .padding(.top, 100)
    }
}

struct ErrorStateView: View {
    let message: String
    let retry: () -> Void

    @ObservedObject private var playback = PlaybackController.shared

    var body: some View {
        ContentUnavailableView {
            Label(playback.connection == .connected ? "Something went wrong" : "Can't reach your PC", systemImage: playback.connection == .connected ? "exclamationmark.triangle" : "wifi.exclamationmark")
        } description: {
            Text(playback.connection == .connected ? message : "Make sure Cider is open on \(playback.device?.friendlyName ?? "your PC").")
        } actions: {
            Button("Try Again") {
                Haptics.light()
                retry()
            }
            .buttonStyle(.glassProminent)
            .tint(Color.cider)
        }
        .padding(.top, 40)
    }
}

extension LoadPhase {
    static func from(_ error: Error) -> LoadPhase {
        .failed((error as? LocalizedError)?.errorDescription ?? error.localizedDescription)
    }
}
