// Shared header for album / playlist pages: big artwork (or animated cover),
// title, artist link, badges, Play / Shuffle and the editorial note.

import SwiftUI
import AVKit

struct DetailHeader: View {
    let item: MediaItem
    var video: URL? = nil
    var meta: String = ""
    var showsArtistLink: Bool = true
    let onPlay: () -> Void
    let onShuffle: () -> Void

    @State private var noteExpanded = false

    var body: some View {
        VStack(spacing: 14) {
            Group {
                if let video {
                    LoopingVideo(url: video)
                        .aspectRatio(1, contentMode: .fit)
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                } else {
                    ArtworkView(url: item.artworkURL(800), cornerRadius: 16, symbol: item.kind == .playlist ? "music.note.list" : "square.stack")
                }
            }
            .frame(maxWidth: 280)
            .shadow(color: .black.opacity(0.45), radius: 24, y: 12)
            .padding(.top, 8)

            VStack(spacing: 4) {
                Text(item.title)
                    .font(.title2.bold())
                    .multilineTextAlignment(.center)

                if showsArtistLink && !item.subtitle.isEmpty {
                    Button {
                        if item.kind == .album { MediaActions.goToArtist(of: item) }
                    } label: {
                        Text(item.subtitle)
                            .font(.title3)
                            .foregroundStyle(Color.cider)
                            .multilineTextAlignment(.center)
                    }
                    .buttonStyle(.plain)
                    .disabled(item.kind != .album)
                }

                HStack(spacing: 8) {
                    if !meta.isEmpty {
                        Text(meta)
                    }
                    if item.audioType != .unknown {
                        item.audioType.view
                    }
                    if item.isExplicit {
                        ExplicitBadge()
                    }
                }
                .font(.footnote.weight(.medium))
                .foregroundStyle(.secondary)
                .padding(.top, 2)
            }
            .padding(.horizontal)

            HStack(spacing: 14) {
                Button {
                    onPlay()
                } label: {
                    Label("Play", systemImage: "play.fill")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.glassProminent)
                .tint(Color.cider)

                Button {
                    onShuffle()
                } label: {
                    Label("Shuffle", systemImage: "shuffle")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.glass)
            }
            .frame(maxWidth: 420)
            .padding(.horizontal)

            if let note = item.editorialNote?.strippingHTML, !note.isEmpty {
                Text(note)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .lineLimit(noteExpanded ? nil : 3)
                    .frame(maxWidth: 600, alignment: .leading)
                    .padding(.horizontal)
                    .onTapGesture {
                        withAnimation(.easeInOut) { noteExpanded.toggle() }
                    }
            }
        }
        .padding(.bottom, 8)
    }
}

/// Muted, looping animated cover.
struct LoopingVideo: View {
    let url: URL
    @State private var player: AVPlayer? = nil
    @State private var observer: NSObjectProtocol? = nil

    var body: some View {
        ZStack {
            if let player {
                UninteractableVideoPlayer(player: player)
            } else {
                Color.black.opacity(0.2)
            }
        }
        .onAppear {
            guard player == nil else { player?.play(); return }
            let newPlayer = AVPlayer(url: url)
            newPlayer.isMuted = true
            observer = NotificationCenter.default.addObserver(forName: AVPlayerItem.didPlayToEndTimeNotification, object: newPlayer.currentItem, queue: .main) { _ in
                newPlayer.seek(to: .zero)
                newPlayer.play()
            }
            newPlayer.play()
            player = newPlayer
        }
        .onDisappear {
            player?.pause()
        }
    }
}

/// Full-page artwork gradient behind detail screens.
struct DetailBackground: View {
    let item: MediaItem?
    @State private var colors: [Color] = []

    var body: some View {
        ArtworkBackground(colors: colors, opacity: 0.5)
            .task(id: item?.id) {
                let found = await ArtworkPalette.colors(for: item)
                withAnimation(.easeInOut(duration: 1.0)) { colors = found }
            }
    }
}

extension String {
    /// Apple editorial notes contain light HTML.
    var strippingHTML: String {
        replacingOccurrences(of: "<br />", with: "\n")
            .replacingOccurrences(of: "<br/>", with: "\n")
            .replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
