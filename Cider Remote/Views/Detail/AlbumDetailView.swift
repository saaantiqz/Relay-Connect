// Album page: header, track list grouped by disc, release info.

import SwiftUI

struct AlbumDetailView: View {
    let seed: MediaItem

    @State private var album: MediaItem?
    @State private var tracks: [MediaItem] = []
    @State private var video: URL?
    @State private var phase: LoadPhase = .loading

    private var shown: MediaItem { album ?? seed }

    private var discs: [Int] {
        Array(Set(tracks.map { $0.discNumber ?? 1 })).sorted()
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                DetailHeader(
                    item: shown,
                    video: video,
                    meta: meta,
                    onPlay: { MediaActions.play(shown) },
                    onShuffle: { MediaActions.shuffle(shown, tracks: tracks) }
                )

                switch phase {
                    case .loading:
                        LoadingStateView()
                    case .failed(let message):
                        ErrorStateView(message: message) { Task { await load() } }
                    case .empty:
                        ContentUnavailableView("No tracks", systemImage: "music.note", description: Text("This album has no playable tracks."))
                    case .loaded:
                        trackList
                        footer
                }
            }
            .frame(maxWidth: 900)
            .frame(maxWidth: .infinity)
        }
        .background { DetailBackground(item: shown) }
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    MediaMenuItems(item: shown)
                } label: {
                    Image(systemName: "ellipsis")
                }
            }
        }
        .task(id: seed.id) {
            if album == nil { await load() }
        }
        .refreshable { await load() }
    }

    private var meta: String {
        [shown.genre, shown.releaseYear].compactMap { $0 }.joined(separator: " · ")
    }

    @ViewBuilder
    private var trackList: some View {
        LazyVStack(alignment: .leading, spacing: 0) {
            ForEach(discs, id: \.self) { disc in
                if discs.count > 1 {
                    HStack(spacing: 8) {
                        Image(.compactDisc)
                            .resizable()
                            .frame(width: 18, height: 18)
                        Text("Disc \(disc)")
                            .font(.headline)
                    }
                    .foregroundStyle(.secondary)
                    .padding(.top, 18)
                    .padding(.bottom, 4)
                }

                ForEach(tracks.filter { ($0.discNumber ?? 1) == disc }) { track in
                    TrackRow(
                        item: track,
                        number: track.trackNumber ?? ((tracks.firstIndex(of: track) ?? 0) + 1),
                        showArtwork: false,
                        hiddenSubtitle: shown.artistName
                    ) {
                        if let index = tracks.firstIndex(of: track) {
                            MediaActions.play(tracks: tracks, startingAt: index, in: shown)
                        }
                    }
                    Divider().padding(.leading, 40)
                }
            }
        }
        .padding(.horizontal)
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let date = shown.releaseDate {
                Text(Self.formatDate(date))
            }
            Text(totalText)
        }
        .font(.footnote)
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .padding(.bottom, 20)
    }

    private var totalText: String {
        let minutes = Int(tracks.compactMap(\.durationMs).reduce(0, +) / 60000)
        let songs = "\(tracks.count) \(tracks.count == 1 ? "song" : "songs")"
        return minutes > 0 ? "\(songs), \(minutes) minutes" : songs
    }

    private func load() async {
        guard let api = await AppleMusicAPI.current() else { return }
        if album == nil { phase = .loading }
        do {
            let result = try await api.album(seed)
            withAnimation {
                album = result.album
                tracks = result.tracks
                video = result.video
                phase = result.tracks.isEmpty ? .empty : .loaded
            }
        } catch {
            phase = .from(error)
        }
    }

    static func formatDate(_ raw: String) -> String {
        let input = DateFormatter()
        input.dateFormat = "yyyy-MM-dd"
        input.locale = Locale(identifier: "en_US_POSIX")
        guard let date = input.date(from: raw) else { return raw }
        return date.formatted(date: .long, time: .omitted)
    }
}
