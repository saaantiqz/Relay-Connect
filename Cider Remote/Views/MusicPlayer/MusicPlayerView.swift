//
//  MusicPlayerView.swift
//  Cider Remote
//
//  Full-screen player. All state comes from `PlaybackController.shared`,
//  so opening/closing this screen never drops the connection to the PC.
//

import SwiftUI
import AVKit

struct MusicPlayerView: View {
    @Environment(\.dismiss) private var dismiss: DismissAction
    @Environment(\.scenePhase) private var scenePhase: ScenePhase

    @ObservedObject private var playback = PlaybackController.shared
    @ObservedObject private var clock = PlaybackController.shared.clock
    @StateObject private var userDevice: UserDevice = .shared

    // Animated cover video
    @State private var player: AVPlayer? = nil
    @State private var loopObserver: NSObjectProtocol? = nil

    @State private var isVoluming: Bool = false
    @State private var showingLyrics: Bool = false
    @State private var showingQueue: Bool = false
    @State private var showingDevicePicker: Bool = false

    private var expandedView: Bool {
        !showingQueue && !showingLyrics
    }

    private var videoArtwork: URL? { playback.videoArtwork }

    private static let horizontalPadding: CGFloat = 20.0
    /// Room for the close button above the artwork.
    private static let artworkTopInset: CGFloat = 56.0

    private var showsFullBleedVideo: Bool {
        videoArtwork != nil && player != nil && expandedView
    }

    // MARK: - View

    var body: some View {
        ZStack {
            if let device = playback.device, playback.currentTrack != nil {
                if userDevice.horizontalOrientation.isLandscape() {
                    landscape(userDevice.horizontalOrientation, device: device)
                } else {
                    portrait(device: device)
                }
            } else {
                emptyState
            }
        }
        .overlay(alignment: .top) {
            topBar
        }
        .onAppear {
            setupAVPlayer()
            alwaysOn(UserDefaults.standard.bool(forKey: "alwaysOn"))
        }
        .onDisappear {
            player?.pause()
            alwaysOn(false)
        }
        .onChange(of: playback.videoArtwork) { _, _ in
            resetAVPlayer()
        }
        .onChange(of: showingQueue) { _, newValue in
            if newValue { player?.pause() } else { player?.play() }
            if newValue {
                Task { await playback.refreshModes() }
                withAnimation(.easeOut.speed(1.3)) { showingLyrics = false }
            }
        }
        .onChange(of: showingLyrics) { _, newValue in
            if newValue { player?.pause() } else { player?.play() }
            if newValue {
                withAnimation(.easeOut.speed(1.3)) { showingQueue = false }
            }
        }
        .onChange(of: scenePhase) { _, newValue in
            if newValue == .active, expandedView {
                player?.play()
            }
        }
        .sheet(isPresented: $showingDevicePicker) {
            DevicePickerSheet()
        }
        .environment(\.colorScheme, .dark)
    }

    // MARK: - Top bar (close + connection status)

    @ViewBuilder
    private var topBar: some View {
        HStack {
            Button {
                Haptics.light()
                dismiss()
            } label: {
                Image(systemName: "chevron.down")
                    .font(.headline.bold())
                    .foregroundStyle(.white)
                    .frame(width: 36, height: 36)
            }
            .buttonStyle(.plain)
            .glassEffect(.regular.interactive(), in: Circle())
            .accessibilityLabel("Close player")

            Spacer()

            if playback.connection == .reconnecting || playback.connection == .offline || playback.connection == .connecting {
                ConnectionBanner()
            }

            Spacer()

            Color.clear.frame(width: 36, height: 36)
        }
        .padding(.horizontal, Self.horizontalPadding)
        .padding(.top, 8)
    }

    // MARK: - Empty / offline state

    @ViewBuilder
    private var emptyState: some View {
        ZStack {
            ArtworkBackground(colors: [Color.cider.opacity(0.4)])

            if let device = playback.device {
                if playback.connection == .connecting || playback.connection == .reconnecting {
                    ContentUnavailableView {
                        ProgressView()
                            .controlSize(.large)
                            .padding(.bottom, 8)
                        Text(playback.connection == .connecting ? "Connecting to \(device.friendlyName)…" : "Reconnecting to \(device.friendlyName)…")
                            .font(.title3.bold())
                    } description: {
                        Text("Make sure Cider is open on your PC and both devices are on the same network.")
                    }
                } else if playback.connection == .offline {
                    ContentUnavailableView {
                        Label("\(device.friendlyName) is offline", systemImage: "wifi.exclamationmark")
                    } description: {
                        Text(playback.lastError ?? "Couldn't reach Cider on your PC.")
                    } actions: {
                        Button("Try Again") { playback.retry() }
                            .buttonStyle(.glassProminent)
                        Button("Choose Another PC") { showingDevicePicker = true }
                            .buttonStyle(.glass)
                    }
                } else {
                    ContentUnavailableView {
                        Label("Nothing playing", systemImage: "music.note")
                    } description: {
                        Text("Pick something from your library or search to play it on \(device.friendlyName).")
                    } actions: {
                        Button("Close") { dismiss() }
                            .buttonStyle(.glass)
                    }
                }
            } else {
                ContentUnavailableView {
                    Label("No PC selected", systemImage: "desktopcomputer")
                } description: {
                    Text("Choose the Cider PC you want to control.")
                } actions: {
                    Button("Choose a PC") { showingDevicePicker = true }
                        .buttonStyle(.glassProminent)
                }
            }
        }
        .tint(Color.cider)
    }

    // MARK: - Layouts

    @ViewBuilder
    private func portrait(device: Device) -> some View {
        VStack {
            if expandedView {
                artwork
                    // Below the close button (it sits in the safe area), unless it's a full-bleed animated cover.
                    .padding(.top, showsFullBleedVideo ? 0.0 : Self.artworkTopInset)
                    .padding(.horizontal, showsFullBleedVideo ? 0.0 : 28.0)
                    .gesture(swipeDownToClose)
            } else {
                HStack {
                    artwork
                }
                .padding(.top, Self.artworkTopInset)
                .padding(.horizontal, Self.horizontalPadding + 15.0)
            }

            if showingQueue {
                QueueView(device: device, queueItems: $playback.queueItems, sourceQueue: $playback.sourceQueue, currentTrack: $playback.currentTrack) {
                    queueActions
                        .padding(.horizontal, Self.horizontalPadding)
                }
                .minimalView()
            } else if showingLyrics {
                LyricsView(device: device, currentTrack: $playback.currentTrack, currentTime: $clock.currentTime)
                    .frame(height: 600)
            }

            Spacer()
        }
        .ignoresSafeArea(.container, edges: showsFullBleedVideo ? .all : [.bottom, .horizontal])
        .frame(maxHeight: .infinity)
        .background {
            ArtworkBackground(colors: playback.backgroundColors)
        }
        .overlay(alignment: .bottom) {
            VStack {
                if expandedView {
                    trackData
                        .padding(.horizontal, Self.horizontalPadding)
                }

                if !showingLyrics {
                    playbackActions
                        .padding(.horizontal, Self.horizontalPadding)
                        .transition(
                            .move(edge: .bottom)
                            .combined(with: .opacity)
                            .animation(.spring(duration: 0.4))
                        )
                }

                navigationActions
                    .padding(.horizontal, 30.0)
                    .padding(.vertical, 10.0)
            }
            .padding(.bottom, 30.0)
        }
    }

    @ViewBuilder
    private func landscape(_ orientation: UserDevice.HorizontalOrientation, device: Device) -> some View {
        SidedStack(side: orientation == .landscapeLeft ? SidedStack.Side.left : SidedStack.Side.right) {
            if expandedView {
                artwork
                    .padding(.top, videoArtwork != nil ? 0.0 : Self.artworkTopInset)
                    .padding(.horizontal, videoArtwork != nil ? 0.0 : 80.0)
            }

            if showingQueue {
                QueueView(device: device, queueItems: $playback.queueItems, sourceQueue: $playback.sourceQueue, currentTrack: $playback.currentTrack) {
                    queueActions
                        .padding(.horizontal, Self.horizontalPadding)
                }
                .minimalView()
            }
        } `right`: {
            VStack {
                if !showingLyrics {
                    trackData
                        .padding(.horizontal, Self.horizontalPadding)

                    playbackActions
                        .padding(.horizontal, Self.horizontalPadding)
                        .transition(
                            .move(edge: .bottom)
                            .combined(with: .opacity)
                            .animation(.spring(duration: 0.4))
                        )
                } else {
                    Spacer()
                }

                navigationActions
                    .padding(.horizontal, 30.0)
                    .padding(.vertical, 10.0)
            }
            .frame(height: 350)
        }
        .ignoresSafeArea(.container)
        .background {
            ArtworkBackground(colors: playback.backgroundColors)
        }
        .overlay(alignment: .center) {
            if showingLyrics {
                LyricsView(device: device, currentTrack: $playback.currentTrack, currentTime: $clock.currentTime)
                    .frame(maxHeight: .infinity)
            }
        }
    }

    private var swipeDownToClose: some Gesture {
        DragGesture(minimumDistance: 30)
            .onEnded { value in
                if value.translation.height > 120 && abs(value.translation.width) < value.translation.height {
                    Haptics.light()
                    dismiss()
                }
            }
    }

    // MARK: - Pieces

    @ViewBuilder
    private var artwork: some View {
        if let track = playback.currentTrack {
            if videoArtwork != nil && expandedView, let player {
                UninteractableVideoPlayer(player: player)
                    .aspectRatio(userDevice.horizontalOrientation.isPortrait() ? LibraryAlbum.AnimatedCover.tall.ratio : LibraryAlbum.AnimatedCover.square.ratio, contentMode: .fit)
                    .frame(maxWidth: .infinity)
                    .mask(alignment: .center) {
                        if userDevice.horizontalOrientation.isPortrait() {
                            LinearGradient(
                                colors: [Color.white, Color.white, Color.white, Color.white.opacity(0.75), Color.white.opacity(0.65), Color.white.opacity(0.5), Color.white.opacity(0.2), Color.clear],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        } else {
                            RadialGradient(
                                colors: [Color.white, Color.white, Color.white, Color.white.opacity(0.75), Color.white.opacity(0.65), Color.white.opacity(0.5), Color.white.opacity(0.2), Color.clear],
                                center: .center,
                                startRadius: 0,
                                endRadius: 180
                            )
                        }
                    }
            } else {
                AsyncImage(url: URL(string: track.artwork)) { phase in
                    switch phase {
                        case .empty:
                            Rectangle()
                                .fill(Color.gray.opacity(0.2))
                                .overlay { ProgressView() }
                        case .success(let image):
                            image
                                .resizable()
                                .aspectRatio(contentMode: .fit)
                        case .failure:
                            Rectangle()
                                .fill(Color.gray.opacity(0.2))
                                .overlay {
                                    Image(systemName: "music.note")
                                        .font(.largeTitle)
                                        .foregroundStyle(.secondary)
                                }
                        @unknown default:
                            EmptyView()
                    }
                }
                .scaledToFit()
                .frame(maxWidth: expandedView ? .infinity : 40, maxHeight: expandedView ? nil : 40, alignment: .center)
                .aspectRatio(1.0, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: expandedView ? 16 : 4))
                .shadow(color: .black.opacity(0.4), radius: expandedView ? 20 : 0, y: expandedView ? 10 : 0)
                .scaleEffect(expandedView && !playback.isPlaying ? 0.9 : 1.0)
                .animation(.spring(duration: 0.45, bounce: 0.25), value: playback.isPlaying)
            }
        }
    }

    @ViewBuilder
    private var trackData: some View {
        if let currentTrack = playback.currentTrack {
            GlassEffectContainer {
                HStack {
                    VStack(alignment: .leading) {
                        Text(currentTrack.title)
                            .font(.title2.bold())
                            .lineLimit(1)
                            .frame(maxWidth: .infinity, alignment: .leading)

                        Text(currentTrack.artist)
                            .font(.title2)
                            .foregroundStyle(Color.secondary)
                            .opacity(0.5)
                            .lineLimit(1)
                    }

                    Button {
                        Task { await playback.toggleLike() }
                    } label: {
                        Image(systemName: playback.isLiked ? "star.fill" : "star")
                            .resizable()
                            .scaledToFit()
                            .frame(width: 20, height: 20)
                            .foregroundStyle(playback.isLiked ? Color.cider : Color.primary)
                            .contentTransition(.symbolEffect(.replace))
                    }
                    .padding(10)
                    .glassEffect(.regular.interactive(), in: Circle())

                    MoreActionsMenu(
                        currentTrack: currentTrack,
                        toggleAddToLibrary: { await playback.toggleAddToLibrary() },
                        toggleLike: { await playback.toggleLike() },
                        dismissView: dismiss,
                        isInLibrary: $playback.isInLibrary,
                        isLiked: $playback.isLiked
                    )
                }
            }
        }
    }

    @ViewBuilder
    private var playbackActions: some View {
        VStack(spacing: 25.0) {
            CustomSlider(value: $clock.currentTime, isDragging: $clock.isScrubbing, bounds: 0...max(playback.duration, 1)) { dragging in
                if !dragging {
                    Task { await playback.seek(to: clock.currentTime) }
                }
            }
            .tint(Color.cider)
            .overlay(alignment: .bottom) {
                HStack {
                    Text(formatTime(clock.currentTime))
                        .font(.caption.bold(clock.isScrubbing).monospacedDigit())
                        .foregroundStyle(clock.isScrubbing ? Color.white : Color.secondary)
                        .opacity(clock.isScrubbing ? 1.0 : 0.5)
                        .contentTransition(.identity)

                    Spacer()

                    if playback.audioFormat != .unknown {
                        playback.audioFormat.view
                            .opacity(0.5)

                        Spacer()
                    }

                    Text("-" + formatTime(max(playback.duration - clock.currentTime, 0)))
                        .font(.caption.bold(clock.isScrubbing).monospacedDigit())
                        .foregroundStyle(clock.isScrubbing ? Color.white : Color.secondary)
                        .opacity(clock.isScrubbing ? 1.0 : 0.5)
                        .contentTransition(.identity)
                }
                .offset(y: 5.0 + (clock.isScrubbing ? 12.0 : 0.0))
            }

            HStack(spacing: 70.0) {
                Button {
                    Task { await playback.previous() }
                } label: {
                    Image(systemName: "backward.fill")
                        .font(.title.bold())
                        .foregroundStyle(Color.white)
                }
                .buttonStyle(.plain)

                Button {
                    Task { await playback.togglePlayPause() }
                } label: {
                    Image(systemName: playback.isPlaying ? "pause.fill" : "play.fill")
                        .resizable()
                        .scaledToFit()
                        .frame(width: 40, height: 40)
                        .foregroundStyle(Color.white)
                        .contentTransition(.symbolEffect(.replace.wholeSymbol))
                }
                .buttonStyle(.plain)

                Button {
                    Task { await playback.next() }
                } label: {
                    Image(systemName: "forward.fill")
                        .font(.title.bold())
                        .foregroundStyle(Color.white)
                }
                .buttonStyle(.plain)
            }

            HStack {
                Image(systemName: "speaker.fill")
                    .foregroundStyle(.secondary)
                    .opacity(0.5)

                CustomSlider(value: $playback.volume, isDragging: $isVoluming, bounds: 0...1) { dragging in
                    if !dragging {
                        Task { await playback.setVolume(playback.volume) }
                    }
                }

                Image(systemName: "speaker.wave.3.fill")
                    .foregroundStyle(.secondary)
                    .opacity(0.5)
            }
        }
    }

    @ViewBuilder
    private var navigationActions: some View {
        HStack {
            Button {
                Haptics.selection()
                withAnimation(.easeOut.speed(1.3)) { showingLyrics.toggle() }
            } label: {
                Image(systemName: "quote.bubble")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 20, height: 20)
                    .foregroundColor(showingLyrics ? Color.black.opacity(0.5) : Color.white.opacity(0.5))
            }
            .buttonStyle(.plain)
            .padding(7.5)
            .background(showingLyrics ? Color.white.opacity(0.5) : Color.clear)
            .clipShape(Circle())

            Spacer()

            // "Playing on PC" — tap to switch PCs
            Button {
                Haptics.selection()
                showingDevicePicker = true
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "hifispeaker.fill")
                        .foregroundStyle(Color.cider)
                    Text(playback.device?.friendlyName ?? "Choose PC")
                        .font(.callout.bold())
                        .foregroundStyle(Color.white)
                        .lineLimit(1)
                }
                .padding(.horizontal)
                .padding(.vertical, 7.5)
            }
            .buttonStyle(.glass)

            Spacer()

            Button {
                Haptics.selection()
                withAnimation(.easeOut.speed(1.3)) { showingQueue.toggle() }
            } label: {
                Image(systemName: "list.bullet")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 20, height: 20)
                    .foregroundColor(showingQueue ? Color.black.opacity(0.5) : Color.white.opacity(0.5))
            }
            .buttonStyle(.plain)
            .padding(7.5)
            .background(showingQueue ? Color.white.opacity(0.5) : Color.clear)
            .clipShape(Circle())
        }
    }

    @ViewBuilder
    private var queueActions: some View {
        GlassEffectContainer {
            HStack {
                Button {
                    Task { await playback.toggleAutoplay() }
                } label: {
                    Image(systemName: "infinity")
                        .resizable()
                        .scaledToFit()
                        .frame(width: 30, height: 30)
                }
                .buttonStyle(.plain)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
                .glassEffect(.regular.interactive().tint(playback.isAutoPlaying ? Color.cider : Color.clear), in: Capsule())

                Button {
                    Task { await playback.cycleRepeat() }
                } label: {
                    Image(systemName: playback.repeatMode.symbol)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 30, height: 30)
                        .contentTransition(.symbolEffect(.replace.magic(fallback: .downUp)))
                }
                .buttonStyle(.plain)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
                .glassEffect(.regular.interactive().tint(playback.repeatMode != .none ? Color.cider : Color.clear), in: Capsule())

                Button {
                    Task { await playback.cycleShuffle() }
                } label: {
                    Image(systemName: "shuffle")
                        .resizable()
                        .scaledToFit()
                        .frame(width: 30, height: 30)
                        .contentTransition(.symbolEffect(.replace.magic(fallback: .downUp)))
                }
                .buttonStyle(.plain)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
                .glassEffect(.regular.interactive().tint(playback.shuffleMode == .shuffling ? Color.cider : Color.clear), in: Capsule())
            }
        }
    }

    // MARK: - Helpers

    private func formatTime(_ time: Double) -> String {
        guard time.isFinite, time >= 0 else { return "0:00" }
        let minutes = Int(time) / 60
        let seconds = Int(time) % 60
        return String(format: "%d:%02d", minutes, seconds)
    }

    private func setupAVPlayer() {
        guard player == nil, let videoArtwork else { return }

        let newPlayer = AVPlayer(url: videoArtwork)
        newPlayer.isMuted = true
        player = newPlayer

        loopObserver = NotificationCenter.default.addObserver(forName: AVPlayerItem.didPlayToEndTimeNotification, object: newPlayer.currentItem, queue: .main) { _ in
            newPlayer.seek(to: CMTime.zero)
            newPlayer.play()
        }

        newPlayer.play()
    }

    private func resetAVPlayer() {
        player?.pause()
        if let loopObserver {
            NotificationCenter.default.removeObserver(loopObserver)
        }
        loopObserver = nil
        player = nil
        setupAVPlayer()
    }

    private func alwaysOn(_ bool: Bool) {
        UIApplication.shared.isIdleTimerDisabled = bool
    }
}

// MARK: - Extensions

private extension View {
    @ViewBuilder
    func minimalView(height: CGFloat? = 450) -> some View {
        self
            .mask(alignment: .center) {
                LinearGradient(
                    colors: [Color.white, Color.white, Color.white, Color.white.opacity(0.9), Color.white.opacity(0.8), Color.white.opacity(0.75), Color.white.opacity(0.65), Color.clear],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
            .frame(height: height)
    }
}
