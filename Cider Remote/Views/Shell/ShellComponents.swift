// Small building blocks shared by every tab / sidebar screen.

import SwiftUI

// MARK: - Device gate

/// Shows `content` only when a PC is selected, and injects it as an
/// `EnvironmentObject`. Otherwise shows a "choose a PC" state.
struct RequiresDevice<Content: View>: View {
    @ObservedObject private var playback = PlaybackController.shared
    private let content: (Device) -> Content

    init(@ViewBuilder content: @escaping (Device) -> Content) {
        self.content = content
    }

    var body: some View {
        if let device = playback.device {
            content(device)
                .environmentObject(device)
                .id(device.id)
        } else {
            NoDeviceView()
        }
    }
}

struct NoDeviceView: View {
    var body: some View {
        ContentUnavailableView {
            Label("No PC connected", systemImage: "desktopcomputer")
        } description: {
            Text("Pick the Cider PC you want to control. Everything you play here plays on that PC.")
        } actions: {
            Button("Choose a PC") {
                AppRouter.shared.showDevicePicker = true
            }
            .buttonStyle(.glassProminent)
            .tint(Color.cider)
        }
    }
}

// MARK: - Toolbar

/// Top-right button that opens the device picker, with a live status dot.
struct DeviceToolbarButton: View {
    @ObservedObject private var playback = PlaybackController.shared

    private var dotColor: Color {
        switch playback.connection {
            case .connected: .green
            case .connecting, .reconnecting: .orange
            case .offline: .red
            case .noDevice: .gray
        }
    }

    var body: some View {
        Button {
            Haptics.selection()
            AppRouter.shared.showDevicePicker = true
        } label: {
            Image(systemName: "desktopcomputer")
                .overlay(alignment: .topTrailing) {
                    Circle()
                        .fill(dotColor)
                        .frame(width: 8, height: 8)
                        .offset(x: 4, y: -3)
                }
        }
        .accessibilityLabel("Devices")
    }
}

extension View {
    /// Adds the device button to the top-right of a screen.
    func deviceToolbar() -> some View {
        toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                DeviceToolbarButton()
            }
        }
    }
}

struct DevicePickerSheet: View {
    var body: some View {
        NavigationStack {
            DevicesView()
        }
        .tint(Color.cider)
    }
}

// MARK: - Navigation destinations

extension View {
    /// Registers every pushable screen (albums, playlists, artists, library sections…).
    func routeDestinations() -> some View {
        navigationDestination(for: Route.self) { route in
            RequiresDevice { _ in
                switch route {
                    case .album(let item):
                        AlbumDetailView(seed: item)
                    case .playlist(let item):
                        PlaylistDetailView(seed: item)
                    case .artist(let item):
                        ArtistDetailView(seed: item)
                    case .section(let section):
                        LibrarySectionView(section: section)
                    case .browse:
                        BrowseView()
                    case .radio:
                        RadioView()
                    case .shelf(let title, let items):
                        ShelfGridView(title: title, items: items)
                }
            }
        }
    }
}
