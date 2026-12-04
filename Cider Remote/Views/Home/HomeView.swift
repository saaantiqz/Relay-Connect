// Home: recently played, your mixes / recommendations, heavy rotation, recently added.

import SwiftUI

@MainActor
final class HomeModel: ObservableObject {
    @Published private(set) var shelves: [AppleMusicAPI.Shelf] = []
    @Published private(set) var phase: LoadPhase = .loading
    private var loadedFor: UUID?

    func loadIfNeeded() async {
        guard let device = PlaybackController.shared.device, loadedFor != device.id else { return }
        await load()
    }

    func load() async {
        guard let api = await AppleMusicAPI.current() else { return }
        if shelves.isEmpty { phase = .loading }

        async let played = try? api.recentlyPlayed()
        async let tracks = try? api.recentlyPlayedTracks()
        async let rotation = try? api.heavyRotation()
        async let recs = try? api.recommendations()
        async let added = try? api.recentlyAdded(limit: 15)

        var result: [AppleMusicAPI.Shelf] = []
        if let played = await played, !played.isEmpty {
            result.append(.init(id: "recent", title: "Recently Played", items: played))
        }
        if let tracks = await tracks, !tracks.isEmpty {
            result.append(.init(id: "recent-tracks", title: "Recently Played Songs", items: tracks))
        }
        let recommendations = await recs ?? []
        result += recommendations.prefix(2)
        if let rotation = await rotation, !rotation.isEmpty {
            result.append(.init(id: "rotation", title: "Heavy Rotation", items: rotation))
        }
        result += recommendations.dropFirst(2)
        if let added = await added, !added.isEmpty {
            result.append(.init(id: "added", title: "Recently Added", items: added))
        }

        withAnimation(.easeInOut) {
            shelves = result
            phase = result.isEmpty ? .failed("Couldn't load your music from Cider.") : .loaded
        }
        if !result.isEmpty { loadedFor = PlaybackController.shared.device?.id }
    }
}

struct HomeView: View {
    @ObservedObject private var playback = PlaybackController.shared
    @StateObject private var model = HomeModel()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 30) {
                if playback.connection != .connected {
                    ConnectionCard()
                        .padding(.horizontal)
                        .transition(.move(edge: .top).combined(with: .opacity))
                }

                if playback.device != nil {
                    quickLinks

                    switch model.phase {
                        case .loading:
                            LoadingStateView()
                        case .failed(let message):
                            ErrorStateView(message: message) { Task { await model.load() } }
                        case .empty, .loaded:
                            ForEach(model.shelves) { shelf in
                                ShelfView(title: shelf.title, items: shelf.items)
                            }
                    }
                }
            }
            .padding(.vertical)
            .animation(.easeInOut, value: playback.connection)
        }
        .navigationTitle(greeting)
        .navigationBarTitleDisplayMode(.large)
        .deviceToolbar()
        .refreshable {
            await model.load()
        }
        .task(id: playback.device?.id) {
            await model.loadIfNeeded()
        }
    }

    private var quickLinks: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                chip("Browse", symbol: "square.grid.2x2", route: .browse)
                chip("Radio", symbol: "dot.radiowaves.left.and.right", route: .radio)
                chip("Playlists", symbol: "music.note.list", route: .section(.playlists))
                chip("Songs", symbol: "music.note", route: .section(.songs))
            }
            .padding(.horizontal)
        }
    }

    private func chip(_ title: String, symbol: String, route: Route) -> some View {
        Button {
            Haptics.light()
            AppRouter.shared.push(route)
        } label: {
            Label(title, systemImage: symbol)
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
        }
        .buttonStyle(.glass)
    }

    private var greeting: String {
        switch Calendar.current.component(.hour, from: .now) {
            case 5..<12: "Good morning"
            case 12..<18: "Good afternoon"
            default: "Good evening"
        }
    }
}

// MARK: - Connection card

private struct ConnectionCard: View {
    @ObservedObject private var playback = PlaybackController.shared

    var body: some View {
        Button {
            Haptics.selection()
            if playback.connection == .offline {
                playback.retry()
            } else {
                AppRouter.shared.showDevicePicker = true
            }
        } label: {
            HStack(spacing: 14) {
                Image(systemName: icon)
                    .font(.title2)
                    .foregroundStyle(Color.cider)
                    .frame(width: 44, height: 44)
                    .glassEffect(.regular, in: Circle())

                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.headline)
                        .foregroundStyle(.primary)
                    Text(subtitle)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                if playback.connection == .connecting || playback.connection == .reconnecting {
                    ProgressView()
                } else {
                    Image(systemName: "chevron.right")
                        .foregroundStyle(.tertiary)
                }
            }
            .padding()
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassEffect(.regular.interactive(), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private var icon: String {
        switch playback.connection {
            case .offline: "wifi.exclamationmark"
            case .noDevice: "desktopcomputer.trianglebadge.exclamationmark"
            default: "hifispeaker.fill"
        }
    }

    private var title: String {
        guard let device = playback.device else { return "No PC connected" }
        switch playback.connection {
            case .connected: return "Playing on \(device.friendlyName)"
            case .connecting: return "Connecting to \(device.friendlyName)…"
            case .reconnecting: return "Reconnecting to \(device.friendlyName)…"
            case .offline: return "\(device.friendlyName) is offline"
            case .noDevice: return "No PC connected"
        }
    }

    private var subtitle: String {
        guard playback.device != nil else { return "Tap to pair or choose a Cider PC" }
        switch playback.connection {
            case .offline: return "Make sure Cider is open · Tap to retry"
            default: return "Tap to switch PC"
        }
    }
}
