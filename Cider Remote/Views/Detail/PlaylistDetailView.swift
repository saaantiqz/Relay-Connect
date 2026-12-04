// Playlist page: header, songs with artwork, total length.

import SwiftUI

struct PlaylistDetailView: View {
    let seed: MediaItem

    @State private var playlist: MediaItem?
    @State private var tracks: [MediaItem] = []
    @State private var phase: LoadPhase = .loading

    private var shown: MediaItem { playlist ?? seed }

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                DetailHeader(
                    item: shown,
                    meta: tracks.isEmpty ? "" : "\(tracks.count) songs",
                    showsArtistLink: true,
                    onPlay: { MediaActions.play(shown) },
                    onShuffle: { MediaActions.shuffle(shown, tracks: tracks) }
                )

                switch phase {
                    case .loading:
                        LoadingStateView()
                    case .failed(let message):
                        ErrorStateView(message: message) { Task { await load() } }
                    case .empty:
                        ContentUnavailableView("Empty playlist", systemImage: "music.note.list", description: Text("Add songs to this playlist in Cider or Apple Music."))
                    case .loaded:
                        LazyVStack(spacing: 0) {
                            ForEach(Array(tracks.enumerated()), id: \.offset) { index, track in
                                TrackRow(item: track) {
                                    MediaActions.play(tracks: tracks, startingAt: index, in: shown)
                                }
                                Divider().padding(.leading, 58)
                            }
                        }
                        .padding(.horizontal)

                        Text(totalText)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding()
                            .padding(.bottom, 20)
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
            if playlist == nil { await load() }
        }
        .refreshable { await load() }
    }

    private var totalText: String {
        let minutes = Int(tracks.compactMap(\.durationMs).reduce(0, +) / 60000)
        let songs = "\(tracks.count) \(tracks.count == 1 ? "song" : "songs")"
        guard minutes > 0 else { return songs }
        return minutes >= 60 ? "\(songs), \(minutes / 60) hr \(minutes % 60) min" : "\(songs), \(minutes) minutes"
    }

    private func load() async {
        guard let api = await AppleMusicAPI.current() else { return }
        if playlist == nil { phase = .loading }
        do {
            let result = try await api.playlist(seed)
            withAnimation {
                playlist = result.playlist
                tracks = result.tracks
                phase = result.tracks.isEmpty ? .empty : .loaded
            }
        } catch {
            phase = .from(error)
        }
    }
}
