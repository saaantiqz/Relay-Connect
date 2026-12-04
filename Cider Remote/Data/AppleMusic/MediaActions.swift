// What happens when you tap or long-press an item: play it on the PC,
// queue it, change the library, rate it. Every action reports back with a toast.

import SwiftUI

@MainActor
enum MediaActions {
    private static var playback: PlaybackController { .shared }
    private static var toast: ToastCenter { .shared }

    // MARK: - Playback

    static func play(_ item: MediaItem) {
        Task {
            guard let href = await resolveHref(for: item) else {
                toast.error("Can't play this item")
                return
            }
            if await playback.play(href: href) {
                if item.kind != .song {
                    toast.show("Playing \(item.title)", symbol: "play.fill")
                }
            } else {
                toast.error("Couldn't reach \(playback.device?.friendlyName ?? "your PC")")
            }
        }
    }

    /// Shuffle an album / playlist: the phone picks a random order, starts on a
    /// random song right away (never on track 1 first), and queues the rest in that order.
    static func shuffle(_ item: MediaItem, tracks known: [MediaItem]? = nil) {
        Task {
            var tracks = known ?? []
            if tracks.isEmpty, let api = await AppleMusicAPI.current() {
                switch item.kind {
                    case .album: tracks = (try? await api.album(item).tracks) ?? []
                    case .playlist: tracks = (try? await api.playlist(item).tracks) ?? []
                    default: break
                }
            }

            let order = tracks.filter(\.isPlayable).shuffled()
            guard !order.isEmpty else {
                toast.error("Nothing to shuffle")
                return
            }

            if await playSequence(order, queueLimit: 100) {
                toast.show("Shuffling \(item.title)", symbol: "shuffle")
            }
        }
    }

    /// Plays the first song now and queues the following ones after it, in order.
    @discardableResult
    private static func playSequence(_ list: [MediaItem], queueLimit: Int) async -> Bool {
        guard let first = list.first, let href = await resolveHref(for: first), await playback.play(href: href) else {
            toast.error("Couldn't reach \(playback.device?.friendlyName ?? "your PC")")
            return false
        }

        // Give Cider a moment to replace its queue before adding to it.
        try? await Task.sleep(for: .milliseconds(800))
        for track in list.dropFirst().prefix(queueLimit) {
            await playback.enqueue(id: track.playID ?? track.id, type: queueType(track), next: false)
        }
        await playback.fetchQueueItems()
        return true
    }

    /// Play a track inside a list (album / playlist) and keep the rest of the list queued after it.
    static func play(tracks: [MediaItem], startingAt index: Int, in container: MediaItem?) {
        guard tracks.indices.contains(index) else { return }

        Task {
            // From the top: play the album / playlist itself so Cider keeps its context.
            if index == 0, let container, let href = await resolveHref(for: container) {
                if !(await playback.play(href: href)) { toast.error("Couldn't reach your PC") }
                return
            }
            let rest = tracks[index...].filter(\.isPlayable)
            await playSequence(Array(rest), queueLimit: 50)
        }
    }

    static func playNext(_ item: MediaItem) {
        Task {
            if await playback.enqueue(id: item.playID ?? item.id, type: queueType(item), next: true) {
                Haptics.success()
                toast.show("Playing Next", symbol: "text.line.first.and.arrowtriangle.forward")
            } else {
                toast.error("Couldn't add to queue")
            }
        }
    }

    static func playLater(_ item: MediaItem) {
        Task {
            if await playback.enqueue(id: item.playID ?? item.id, type: queueType(item), next: false) {
                Haptics.success()
                toast.show("Added to Queue", symbol: "text.line.last.and.arrowtriangle.forward")
            } else {
                toast.error("Couldn't add to queue")
            }
        }
    }

    // MARK: - Library & ratings

    static func addToLibrary(_ item: MediaItem) {
        Task {
            // The song playing right now has a dedicated Cider endpoint that always works.
            if isNowPlaying(item) {
                await playback.toggleAddToLibrary()
                toast.show("Added to Library", symbol: "plus.circle.fill")
                return
            }
            await run("Added to Library", symbol: "plus.circle.fill") { api in
                try await api.addToLibrary(item)
            }
        }
    }

    static func removeFromLibrary(_ item: MediaItem) {
        Task {
            await run("Removed from Library", symbol: "minus.circle.fill") { api in
                try await api.removeFromLibrary(item)
            }
        }
    }

    static func love(_ item: MediaItem) {
        Task {
            if isNowPlaying(item), !playback.isLiked {
                await playback.toggleLike()
                toast.show("Loved", symbol: "heart.fill")
                return
            }
            await run("Loved", symbol: "heart.fill") { api in
                try await api.rate(item, value: 1)
            }
        }
    }

    static func dislike(_ item: MediaItem) {
        Task {
            await run("Suggest Less", symbol: "hand.thumbsdown.fill") { api in
                try await api.rate(item, value: -1)
            }
        }
    }

    static func add(_ item: MediaItem, to playlist: MediaItem) {
        Task {
            await run("Added to \(playlist.title)", symbol: "music.note.list") { api in
                try await api.add(item, toPlaylist: playlist)
            }
        }
    }

    // MARK: - Navigation

    static func goToAlbum(of item: MediaItem) {
        Task {
            guard let api = await AppleMusicAPI.current() else { return }
            if let id = item.albumRefID {
                AppRouter.shared.push(.album(MediaItem(seedID: id, type: item.isLibrary ? "library-albums" : "albums", title: item.albumName)))
                return
            }
            let (album, _) = await api.relations(ofSong: item)
            if let album {
                AppRouter.shared.push(.album(album))
            } else {
                toast.error("Album not found")
            }
        }
    }

    static func goToArtist(of item: MediaItem) {
        Task {
            guard let api = await AppleMusicAPI.current() else { return }
            if let id = item.artistRefID {
                AppRouter.shared.push(.artist(MediaItem(seedID: id, type: item.isLibrary ? "library-artists" : "artists", title: item.artistName)))
                return
            }
            let artist: MediaItem?
            if item.kind == .album {
                artist = await api.artist(ofAlbum: item)
            } else {
                artist = await api.relations(ofSong: item).artist
            }
            if let artist {
                AppRouter.shared.push(.artist(artist))
            } else {
                toast.error("Artist not found")
            }
        }
    }

    /// From the full player: jump to the album / artist of what's playing.
    static func goToNowPlaying(album: Bool) {
        guard let track = playback.currentTrack, !track.catalogId.isEmpty else { return }
        let seed = MediaItem(seedID: track.catalogId, type: "songs", title: track.title, artistName: track.artist)
        AppRouter.shared.showPlayer = false
        if album { goToAlbum(of: seed) } else { goToArtist(of: seed) }
    }

    // MARK: - Helpers

    static func isNowPlaying(_ item: MediaItem) -> Bool {
        guard item.kind == .song, let track = playback.currentTrack else { return false }
        return (!track.catalogId.isEmpty && track.catalogId == item.catalogID) || (!track.id.isEmpty && track.id == (item.playID ?? item.id))
    }

    private static func queueType(_ item: MediaItem) -> String {
        if let kind = item.playKind { return kind }
        switch item.kind {
            case .song: return "song"
            case .album: return "album"
            case .playlist: return "playlist"
            case .station: return "station"
            case .musicVideo: return "musicVideo"
            default: return "song"
        }
    }

    private static func resolveHref(for item: MediaItem) async -> String? {
        if let href = item.href, !href.isEmpty { return href }
        if item.isLibrary {
            return "/v1/me/library/\(item.kind.apiType)/\(item.id)"
        }
        let storefront = await playback.storefront()
        return "/v1/catalog/\(storefront)/\(item.kind.apiType)/\(item.catalogID ?? item.id)"
    }

    private static func run(_ success: String, symbol: String, _ work: (AppleMusicAPI) async throws -> Void) async {
        guard let api = await AppleMusicAPI.current() else {
            toast.error("No PC connected")
            return
        }
        do {
            try await work(api)
            Haptics.success()
            toast.show(success, symbol: symbol)
        } catch {
            Haptics.error()
            toast.error((error as? LocalizedError)?.errorDescription ?? "Cider couldn't do that")
        }
    }
}

// MARK: - Toasts

@MainActor
final class ToastCenter: ObservableObject {
    static let shared = ToastCenter()

    struct Toast: Identifiable, Equatable {
        let id = UUID()
        let message: String
        let symbol: String
        let isError: Bool
    }

    @Published private(set) var current: Toast?

    private init() {}

    func show(_ message: String, symbol: String = "checkmark.circle.fill") {
        present(Toast(message: message, symbol: symbol, isError: false))
    }

    func error(_ message: String) {
        present(Toast(message: message, symbol: "exclamationmark.triangle.fill", isError: true))
    }

    private func present(_ toast: Toast) {
        withAnimation(.spring(duration: 0.35)) { current = toast }
        Task {
            try? await Task.sleep(for: .seconds(2.2))
            if current?.id == toast.id {
                withAnimation(.easeOut(duration: 0.25)) { current = nil }
            }
        }
    }
}

struct ToastOverlay: View {
    @ObservedObject private var center = ToastCenter.shared

    var body: some View {
        VStack {
            if let toast = center.current {
                HStack(spacing: 10) {
                    Image(systemName: toast.symbol)
                        .foregroundStyle(toast.isError ? Color.orange : Color.cider)
                    Text(toast.message)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(2)
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 12)
                .glassEffect(.regular, in: Capsule())
                .padding(.top, 8)
                .transition(.move(edge: .top).combined(with: .opacity))
                .id(toast.id)
            }
            Spacer()
        }
        .allowsHitTesting(false)
    }
}
