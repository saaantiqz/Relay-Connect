// Persistent now-playing bar shown above the tab bar (iPhone) or
// floating at the bottom of the detail column (iPad).
// Tap → full player. Swipe left/right → next / previous.

import SwiftUI

struct MiniPlayerBar: View {
    enum Style {
        /// Inside `.tabViewBottomAccessory` — the system draws the glass.
        case accessory
        /// Floating capsule on iPad — we draw the glass ourselves.
        case floating
    }

    var style: Style = .accessory

    @Environment(\.tabViewBottomAccessoryPlacement) private var placement
    @ObservedObject private var playback = PlaybackController.shared
    @ObservedObject private var router = AppRouter.shared

    @State private var swipeOffset: CGFloat = 0

    private var isCompact: Bool {
        style == .accessory && placement == .inline
    }

    var body: some View {
        content
            .padding(.horizontal, style == .floating ? 14 : 12)
            .padding(.vertical, style == .floating ? 10 : 0)
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
            .offset(x: swipeOffset)
            .onTapGesture {
                Haptics.light()
                router.openPlayerOrPicker()
            }
            .gesture(swipeGesture)
            .modifier(FloatingGlass(enabled: style == .floating))
            .contextMenu { contextItems }
    }

    // MARK: - Layout

    @ViewBuilder
    private var content: some View {
        HStack(spacing: 12) {
            artwork

            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                    .contentTransition(.opacity)

                subtitle
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            // Progress sits under the title/artist only, never across the artwork or buttons.
            .overlay(alignment: .bottom) {
                if playback.currentTrack != nil && !isCompact {
                    MiniProgressLine()
                        .offset(y: style == .floating ? 7 : 5)
                }
            }

            controls
        }
    }

    @ViewBuilder
    private var artwork: some View {
        let size: CGFloat = isCompact ? 28 : 38
        ZStack {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.white.opacity(0.08))

            if let track = playback.currentTrack, let image = UIImage(data: track.artworkData) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else if let track = playback.currentTrack, let url = URL(string: track.artwork) {
                AsyncImage(url: url) { image in
                    image.resizable().scaledToFill()
                } placeholder: {
                    Image(systemName: "music.note")
                        .foregroundStyle(.secondary)
                }
            } else {
                Image(systemName: playback.device == nil ? "desktopcomputer" : "music.note")
                    .foregroundStyle(Color.cider)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private var title: String {
        if playback.device == nil { return "Not connected" }
        if let track = playback.currentTrack, !track.title.isEmpty { return track.title }
        return "Nothing playing"
    }

    @ViewBuilder
    private var subtitle: some View {
        if let device = playback.device {
            switch playback.connection {
                case .connecting:
                    Text("Connecting to \(device.friendlyName)…")
                case .reconnecting:
                    Text("\(Image(systemName: "arrow.triangle.2.circlepath")) Reconnecting to \(device.friendlyName)…")
                case .offline:
                    Text("\(Image(systemName: "wifi.exclamationmark")) \(device.friendlyName) is offline")
                default:
                    if let artist = playback.currentTrack?.artist, !artist.isEmpty {
                        Text("\(artist) · \(Image(systemName: "hifispeaker.fill")) \(device.friendlyName)")
                    } else {
                        Text("\(Image(systemName: "hifispeaker.fill")) Playing on \(device.friendlyName)")
                    }
            }
        } else {
            Text("Tap to choose a PC")
        }
    }

    @ViewBuilder
    private var controls: some View {
        if playback.device != nil {
            HStack(spacing: isCompact ? 4 : 8) {
                Button {
                    Task { await playback.togglePlayPause() }
                } label: {
                    Image(systemName: playback.isPlaying ? "pause.fill" : "play.fill")
                        .font(.title3)
                        .frame(width: 34, height: 34)
                        .contentTransition(.symbolEffect(.replace))
                }
                .disabled(playback.currentTrack == nil)

                if !isCompact {
                    Button {
                        Task { await playback.next() }
                    } label: {
                        Image(systemName: "forward.fill")
                            .font(.title3)
                            .frame(width: 34, height: 34)
                    }
                    .disabled(playback.currentTrack == nil)
                }
            }
            .buttonStyle(.plain)
            .foregroundStyle(.primary)
        } else {
            Image(systemName: "chevron.right")
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private var contextItems: some View {
        if playback.device != nil {
            Button {
                router.showDevicePicker = true
            } label: {
                Label("Switch PC", systemImage: "desktopcomputer")
            }

            if playback.connection != .connected {
                Button {
                    playback.retry()
                } label: {
                    Label("Reconnect", systemImage: "arrow.clockwise")
                }
            }
        }
    }

    // MARK: - Gestures

    private var swipeGesture: some Gesture {
        DragGesture(minimumDistance: 20)
            .onChanged { value in
                guard playback.currentTrack != nil, abs(value.translation.width) > abs(value.translation.height) else { return }
                swipeOffset = value.translation.width * 0.4
            }
            .onEnded { value in
                let dx = value.translation.width
                withAnimation(.spring(duration: 0.3)) { swipeOffset = 0 }
                guard playback.currentTrack != nil, abs(dx) > abs(value.translation.height) else { return }

                if dx < -60 {
                    Task { await playback.next() }
                } else if dx > 60 {
                    Task { await playback.previous() }
                }
            }
    }
}

/// Thin progress line; observes only the clock so the rest of the bar stays still.
private struct MiniProgressLine: View {
    @ObservedObject private var clock = PlaybackController.shared.clock
    @ObservedObject private var playback = PlaybackController.shared

    var body: some View {
        GeometryReader { proxy in
            let fraction = playback.duration > 0 ? min(max(clock.currentTime / playback.duration, 0), 1) : 0
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.12))
                Capsule().fill(Color.cider)
                    .frame(width: proxy.size.width * fraction)
                    .animation(.linear(duration: 0.25), value: fraction)
            }
        }
        .frame(height: 2)
        .allowsHitTesting(false)
    }
}

private struct FloatingGlass: ViewModifier {
    let enabled: Bool

    @ViewBuilder
    func body(content: Content) -> some View {
        if enabled {
            content
                .glassEffect(.regular.interactive(), in: Capsule())
                .shadow(color: .black.opacity(0.25), radius: 12, y: 4)
        } else {
            content
        }
    }
}

/// Small glass pill shown when the PC connection isn't live.
struct ConnectionBanner: View {
    @ObservedObject private var playback = PlaybackController.shared

    var body: some View {
        HStack(spacing: 8) {
            if playback.connection == .offline {
                Image(systemName: "wifi.exclamationmark")
                    .foregroundStyle(.orange)
            } else {
                ProgressView()
                    .controlSize(.small)
            }

            Text(label)
                .font(.footnote.weight(.semibold))
                .lineLimit(1)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .glassEffect(.regular.interactive(), in: Capsule())
        .onTapGesture {
            if playback.connection == .offline { playback.retry() }
        }
        .transition(.move(edge: .top).combined(with: .opacity))
    }

    private var label: String {
        let name = playback.device?.friendlyName ?? "PC"
        switch playback.connection {
            case .connecting: return "Connecting to \(name)…"
            case .reconnecting: return "Reconnecting to \(name)…"
            case .offline: return "\(name) offline · Tap to retry"
            default: return name
        }
    }
}
