// Artist page: hero, top songs, albums, singles, similar artists.

import SwiftUI

struct ArtistDetailView: View {
    let seed: MediaItem

    @State private var page: AppleMusicAPI.ArtistPage?
    @State private var phase: LoadPhase = .loading
    @State private var showAllSongs = false

    private var artist: MediaItem { page?.artist ?? seed }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                hero

                switch phase {
                    case .loading:
                        LoadingStateView()
                    case .failed(let message):
                        ErrorStateView(message: message) { Task { await load() } }
                    case .empty:
                        ContentUnavailableView("Nothing here yet", systemImage: "music.microphone")
                    case .loaded:
                        if let page {
                            if !page.topSongs.isEmpty {
                                topSongs(page.topSongs)
                            }
                            ForEach(page.sections) { section in
                                ShelfView(title: section.title, items: section.items, cardWidth: section.id == "similar-artists" ? 130 : 160)
                            }
                        }
                }
            }
            .padding(.bottom, 30)
        }
        .background { DetailBackground(item: artist) }
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let url = artist.url {
                ToolbarItem(placement: .topBarTrailing) {
                    ShareLink(item: url) {
                        Image(systemName: "square.and.arrow.up")
                    }
                }
            }
        }
        .task(id: seed.id) {
            if page == nil { await load() }
        }
        .refreshable { await load() }
    }

    private var hero: some View {
        VStack(spacing: 14) {
            ArtworkView(url: artist.artworkURL(700), isCircle: true, symbol: "music.microphone")
                .frame(width: 200, height: 200)
                .shadow(color: .black.opacity(0.45), radius: 24, y: 12)

            Text(artist.title)
                .font(.largeTitle.bold())
                .multilineTextAlignment(.center)

            if let songs = page?.topSongs, !songs.isEmpty {
                Button {
                    MediaActions.play(tracks: songs, startingAt: 0, in: nil)
                } label: {
                    Label("Play", systemImage: "play.fill")
                        .font(.headline)
                        .padding(.horizontal, 30)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.glassProminent)
                .tint(Color.cider)
            }

            if let note = artist.editorialNote?.strippingHTML, !note.isEmpty {
                Text(note)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .lineLimit(3)
                    .frame(maxWidth: 600)
                    .padding(.horizontal)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 8)
    }

    private func topSongs(_ songs: [MediaItem]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Top Songs")
                    .font(.title2.bold())
                Spacer()
                if songs.count > 5 {
                    Button(showAllSongs ? "Show Less" : "See All") {
                        withAnimation { showAllSongs.toggle() }
                    }
                    .foregroundStyle(Color.cider)
                }
            }

            ForEach(Array((showAllSongs ? songs : Array(songs.prefix(5))).enumerated()), id: \.offset) { index, song in
                TrackRow(item: song, hiddenSubtitle: artist.title) {
                    MediaActions.play(tracks: songs, startingAt: index, in: nil)
                }
                Divider().padding(.leading, 58)
            }
        }
        .padding(.horizontal)
        .frame(maxWidth: 900, alignment: .leading)
    }

    private func load() async {
        guard let api = await AppleMusicAPI.current() else { return }
        if page == nil { phase = .loading }
        do {
            let result = try await api.artist(seed)
            withAnimation {
                page = result
                phase = (result.topSongs.isEmpty && result.sections.isEmpty) ? .empty : .loaded
            }
        } catch {
            phase = .from(error)
        }
    }
}
