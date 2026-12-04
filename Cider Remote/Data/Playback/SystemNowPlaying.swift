// Shows what the PC is playing in iOS's own Now Playing controls
// (Control Center, lock screen, Dynamic Island media, AirPods / CarPlay buttons)
// and sends those buttons to Cider.
//
// iOS only lists apps there that are playing audio themselves, so while the PC
// plays we loop a silent sound on the phone. It's silent, but it does take over
// the phone's audio (like any music app), which is why it can be turned off in Settings.

import ActivityKit
import AVFoundation
import Combine
import MediaPlayer
import UIKit

/// One place that decides how the app's audio session is set up.
@MainActor
enum AudioSessionSetup {
    static func apply() {
        let session = AVAudioSession.sharedInstance()
        if SystemNowPlaying.isEnabled {
            // Needed to become the "Now Playing" app.
            try? session.setCategory(.playback, mode: .default, options: [])
        } else {
            // Volume buttons only: never interrupt other audio.
            try? session.setCategory(.ambient, options: [.mixWithOthers])
        }
        try? session.setActive(true)
    }
}

@MainActor
final class SystemNowPlaying {
    static let shared = SystemNowPlaying()
    nonisolated static let settingKey = "systemNowPlaying"

    static var isEnabled: Bool {
        UserDefaults.standard.object(forKey: settingKey) as? Bool ?? true
    }

    private var silentPlayer: AVAudioPlayer?
    private var commandTargets: [(MPRemoteCommand, Any)] = []
    private var observer: AnyCancellable?
    private var interruptionObserver: NSObjectProtocol?
    private var artworkKey: String?
    private var artwork: MPMediaItemArtwork?
    private var isRunning = false

    private var playback: PlaybackController { .shared }

    private init() {}

    /// Older versions showed a Live Activity; close any that are still on screen.
    static func endOldLiveActivities() {
        for activity in Activity<NowPlayingLiveActivity.NowPlayingAttributes>.activities {
            Task {
                await activity.end(nil, dismissalPolicy: .immediate)
            }
        }
    }

    // MARK: - Lifecycle

    func start() {
        guard Self.isEnabled else {
            stop()
            return
        }
        AudioSessionSetup.apply()
        guard !isRunning else {
            update()
            return
        }
        isRunning = true

        registerCommands()

        // Any change to track / play state / connection → refresh (next run loop, so values are new).
        observer = playback.objectWillChange.sink { [weak self] _ in
            Task { @MainActor in self?.update() }
        }

        interruptionObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            let typeValue = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            Task { @MainActor in
                if typeValue == AVAudioSession.InterruptionType.ended.rawValue {
                    try? AVAudioSession.sharedInstance().setActive(true)
                    self?.update()
                }
            }
        }

        update()
    }

    func stop() {
        isRunning = false
        observer = nil
        if let interruptionObserver {
            NotificationCenter.default.removeObserver(interruptionObserver)
        }
        interruptionObserver = nil
        silentPlayer?.stop()
        silentPlayer = nil
        for (command, target) in commandTargets {
            command.removeTarget(target)
        }
        commandTargets = []
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        AudioSessionSetup.apply()
    }

    /// Call after a seek or a corrected position so the lock screen bar stays accurate.
    func refreshPosition() {
        guard isRunning, var info = MPNowPlayingInfoCenter.default().nowPlayingInfo else { return }
        info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = playback.clock.currentTime
        info[MPNowPlayingInfoPropertyPlaybackRate] = playback.isPlaying ? 1.0 : 0.0
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    // MARK: - Now playing info

    private func update() {
        guard isRunning else { return }
        let center = MPNowPlayingInfoCenter.default()

        guard playback.device != nil, let track = playback.currentTrack, !track.title.isEmpty else {
            center.nowPlayingInfo = nil
            silentPlayer?.pause()
            return
        }

        var info: [String: Any] = [
            MPMediaItemPropertyTitle: track.title,
            MPMediaItemPropertyArtist: track.artist,
            MPMediaItemPropertyAlbumTitle: track.album,
            MPMediaItemPropertyPlaybackDuration: max(playback.duration, 0),
            MPNowPlayingInfoPropertyElapsedPlaybackTime: playback.clock.currentTime,
            MPNowPlayingInfoPropertyPlaybackRate: playback.isPlaying ? 1.0 : 0.0,
            MPNowPlayingInfoPropertyDefaultPlaybackRate: 1.0,
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.audio.rawValue
        ]

        let key = "\(track.id)|\(track.title)|\(track.artworkData.count)"
        if key != artworkKey {
            artworkKey = key
            artwork = UIImage(data: track.artworkData).map(Self.makeArtwork)
        }
        if let artwork {
            info[MPMediaItemPropertyArtwork] = artwork
        }

        center.nowPlayingInfo = info

        // Keep the phone "playing" only while the PC is, so iOS shows the right button.
        if playback.isPlaying {
            startSilence()
        } else {
            silentPlayer?.pause()
        }
    }

    /// Built outside the main actor: iOS asks for artwork on a background thread.
    nonisolated private static func makeArtwork(_ image: UIImage) -> MPMediaItemArtwork {
        MPMediaItemArtwork(boundsSize: image.size) { _ in image }
    }

    // MARK: - Buttons (Control Center, lock screen, headphones)

    private func registerCommands() {
        let center = MPRemoteCommandCenter.shared()

        add(center.playCommand) { playback in
            await playback.requestPlayback(true)
        }
        add(center.pauseCommand) { playback in
            await playback.requestPlayback(false)
        }
        add(center.togglePlayPauseCommand) { playback in
            await playback.togglePlayPause()
        }
        add(center.nextTrackCommand) { playback in
            await playback.next()
        }
        add(center.previousTrackCommand) { playback in
            await playback.previous()
        }

        center.changePlaybackPositionCommand.isEnabled = true
        let seekTarget = center.changePlaybackPositionCommand.addTarget { event in
            guard let event = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            let position = event.positionTime
            Self.runInBackground { playback in
                await playback.seek(to: position)
                SystemNowPlaying.shared.refreshPosition()
            }
            return .success
        }
        commandTargets.append((center.changePlaybackPositionCommand, seekTarget))

        center.skipForwardCommand.isEnabled = false
        center.skipBackwardCommand.isEnabled = false
    }

    private func add(_ command: MPRemoteCommand, _ action: @escaping @MainActor (PlaybackController) async -> Void) {
        command.isEnabled = true
        let target = command.addTarget { _ in
            Self.runInBackground(action)
            return .success
        }
        commandTargets.append((command, target))
    }

    /// Runs a command even if the app was just woken in the background.
    nonisolated private static func runInBackground(_ action: @escaping @MainActor (PlaybackController) async -> Void) {
        Task { @MainActor in
            let taskID = UIApplication.shared.beginBackgroundTask(withName: "CiderRemoteCommand")
            await action(PlaybackController.shared)
            if taskID != .invalid {
                UIApplication.shared.endBackgroundTask(taskID)
            }
        }
    }

    // MARK: - Silent audio

    private func startSilence() {
        if silentPlayer == nil {
            silentPlayer = try? AVAudioPlayer(data: Self.silentWAV())
            silentPlayer?.numberOfLoops = -1
            silentPlayer?.prepareToPlay()
        }
        guard let silentPlayer, !silentPlayer.isPlaying else { return }
        try? AVAudioSession.sharedInstance().setActive(true)
        silentPlayer.play()
    }

    /// One second of 16-bit mono silence as an in-memory WAV file.
    nonisolated private static func silentWAV() -> Data {
        let sampleRate: UInt32 = 22_050
        let samples = Data(count: Int(sampleRate) * 2)
        var data = Data()

        func append<T>(_ value: T) {
            withUnsafeBytes(of: value) { data.append(contentsOf: $0) }
        }

        data.append(contentsOf: Array("RIFF".utf8))
        append(UInt32(36 + samples.count).littleEndian)
        data.append(contentsOf: Array("WAVE".utf8))
        data.append(contentsOf: Array("fmt ".utf8))
        append(UInt32(16).littleEndian)          // chunk size
        append(UInt16(1).littleEndian)           // PCM
        append(UInt16(1).littleEndian)           // mono
        append(sampleRate.littleEndian)
        append((sampleRate * 2).littleEndian)    // byte rate
        append(UInt16(2).littleEndian)           // block align
        append(UInt16(16).littleEndian)          // bits per sample
        data.append(contentsOf: Array("data".utf8))
        append(UInt32(samples.count).littleEndian)
        data.append(samples)
        return data
    }
}
