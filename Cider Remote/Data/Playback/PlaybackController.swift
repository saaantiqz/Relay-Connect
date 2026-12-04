// Cider-style remote — shared playback state for the active PC.
//
// One instance for the whole app. It owns the Socket.IO connection to the
// selected Cider PC, keeps the now-playing state, and exposes every playback
// command. The mini player, the full player, Live Activity and Control Center
// all read from here, so the socket stays alive no matter which screen is open.

import SwiftUI
import SocketIO
import WidgetKit

/// Fast-changing playback position, kept separate so the whole UI
/// doesn't re-render several times a second.
@MainActor
final class PlaybackClock: ObservableObject {
    @Published var currentTime: Double = 0
    /// True while the user is dragging the time slider (socket updates are ignored).
    @Published var isScrubbing: Bool = false
}

@MainActor
final class PlaybackController: ObservableObject {
    static let shared = PlaybackController()

    // MARK: - Types

    enum ConnectionState: Equatable {
        case noDevice
        case connecting
        case connected
        case reconnecting
        case offline
    }

    enum RepeatMode: String {
        case none = "none"
        case queue = "all"
        case track = "one"

        var symbol: String {
            switch self {
                case .none, .queue: "repeat"
                case .track: "repeat.1"
            }
        }

        var next: Self {
            switch self {
                case .none: .track
                case .track: .queue
                case .queue: .none
            }
        }

        static func from(_ int: Int) -> Self {
            switch int {
                case 1: .track
                case 2: .queue
                default: .none
            }
        }
    }

    enum ShuffleMode {
        case none
        case shuffling

        var next: Self { self == .none ? .shuffling : .none }
    }

    // MARK: - Published state

    @Published private(set) var device: Device?
    @Published private(set) var connection: ConnectionState = .noDevice

    @Published var currentTrack: Track?
    @Published private(set) var isPlaying: Bool = false
    @Published private(set) var duration: Double = 0
    @Published var volume: Double = 0.5

    @Published private(set) var repeatMode: RepeatMode = .none
    @Published private(set) var shuffleMode: ShuffleMode = .none
    @Published private(set) var isAutoPlaying: Bool = false

    @Published var isLiked: Bool = false
    @Published var isInLibrary: Bool = false
    @Published private(set) var audioFormat: Track.AudioType = .unknown
    @Published private(set) var videoArtwork: URL? = nil
    @Published var backgroundColors: [Color] = []

    @Published var queueItems: [Track] = []
    @Published var sourceQueue: Queue? = nil

    @Published private(set) var lastError: String? = nil

    let clock = PlaybackClock()

    // MARK: - Private

    private var manager: SocketManager?
    private var socket: SocketIOClient?
    private var storefrontCache: [UUID: String] = [:]
    private var lastReportedTime: Double = 0
    private let imageCache = NSCache<NSString, UIImage>()

    private static let lastDeviceKey = "lastActiveDeviceID"

    private var ticker: Task<Void, Never>?
    private var lastTick = Date()

    private init() {
        startTicker()
    }

    /// Cider only reports the position every ~2 s, so count time locally in between
    /// (4× a second) and let the PC's reports correct any drift.
    private func startTicker() {
        ticker = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(250))
                self?.tick()
            }
        }
    }

    private func tick() {
        let now = Date()
        let elapsed = now.timeIntervalSince(lastTick)
        lastTick = now
        guard isPlaying, !clock.isScrubbing, duration > 0, elapsed < 1.5 else { return }
        clock.currentTime = min(clock.currentTime + elapsed, duration)
    }

    /// Apply a position reported by the PC. Small differences are ignored so the
    /// locally-counted bar doesn't jitter backwards every report.
    private func applyReportedTime(_ time: Double) {
        guard !clock.isScrubbing else { return }
        if !isPlaying || abs(clock.currentTime - time) > 0.75 {
            clock.currentTime = time
            SystemNowPlaying.shared.refreshPosition()
        }
        lastTick = Date()
    }

    // MARK: - Device selection

    /// Pick the last used PC (or the first paired one) at launch.
    func restoreLastDevice(excluding excludedID: UUID? = nil) {
        guard device == nil else { return }
        let devices = DeviceManager.shared.devices.filter { $0.id != excludedID }
        guard !devices.isEmpty else {
            connection = .noDevice
            return
        }

        let savedID = UserDefaults.standard.string(forKey: Self.lastDeviceKey).flatMap(UUID.init(uuidString:))
        let target = devices.first(where: { $0.id == savedID }) ?? devices.first(where: { $0.isActive }) ?? devices[0]
        connect(to: target)
    }

    func connect(to newDevice: Device) {
        if let device, device.id == newDevice.id, connection == .connected || connection == .connecting {
            return
        }

        disconnect(keepSelection: false)

        device = newDevice
        workingSkip = [:]
        UserDefaults.standard.set(newDevice.id.uuidString, forKey: Self.lastDeviceKey)
        connection = .connecting

        startSocket(for: newDevice)

        Task { await initialLoad() }
    }

    /// Stop talking to the current PC.
    func disconnect(keepSelection: Bool = false) {
        socket?.removeAllHandlers()
        socket?.disconnect()
        manager?.disconnect()
        socket = nil
        manager = nil

        if !keepSelection {
            device = nil
            connection = .noDevice
            resetNowPlaying()
        }
    }

    /// Call when a paired device is deleted.
    func deviceRemoved(_ removed: Device) {
        guard device?.id == removed.id else { return }
        disconnect()
        restoreLastDevice(excluding: removed.id)
    }

    /// App came back to the foreground: make sure we're live and in sync.
    func appBecameActive() {
        guard let device else {
            restoreLastDevice()
            return
        }

        if let socket {
            // Only kick it if it's fully down; it reconnects by itself otherwise.
            if socket.status == .disconnected || socket.status == .notConnected {
                socket.connect()
                if connection == .connected { connection = .reconnecting }
            }
        } else {
            startSocket(for: device)
        }

        Task { await initialLoad() }
    }

    /// Manual retry from the UI.
    func retry() {
        guard let device else { return }
        disconnect(keepSelection: true)
        connection = .connecting
        startSocket(for: device)
        Task { await initialLoad() }
    }

    private func resetNowPlaying() {
        currentTrack = nil
        isPlaying = false
        duration = 0
        clock.currentTime = 0
        queueItems = []
        sourceQueue = nil
        videoArtwork = nil
        audioFormat = .unknown
        backgroundColors = []
        isLiked = false
        isInLibrary = false
    }

    // MARK: - Socket

    private func startSocket(for device: Device) {
        guard let url = URL(string: device.fullAddress) else {
            connection = .offline
            lastError = "Invalid address for \(device.friendlyName)"
            return
        }

        let manager = SocketManager(socketURL: url, config: [
            .log(false),
            .compress,
            .reconnects(true),
            .reconnectAttempts(-1),
            .reconnectWait(2),
            .reconnectWaitMax(10)
        ])
        let socket = manager.defaultSocket
        self.manager = manager
        self.socket = socket

        socket.on(clientEvent: .connect) { [weak self] _, _ in
            Task { @MainActor in
                guard let self else { return }
                self.connection = .connected
                self.lastError = nil
                await self.getCurrentTrack()
                SystemNowPlaying.shared.start()
                ControlCenter.shared.reloadControls(ofKind: "com.saantiqz.RelayConnect.PlayPauseControl")
            }
        }

        socket.on(clientEvent: .disconnect) { [weak self] _, _ in
            Task { @MainActor in
                guard let self, self.device != nil else { return }
                self.connection = .reconnecting
            }
        }

        socket.on(clientEvent: .reconnectAttempt) { [weak self] _, _ in
            Task { @MainActor in
                guard let self, self.device != nil, self.connection != .connected else { return }
                self.connection = .reconnecting
            }
        }

        socket.on(clientEvent: .error) { [weak self] data, _ in
            Task { @MainActor in
                guard let self, self.device != nil, self.connection != .connected else { return }
                self.connection = .reconnecting
                self.lastError = (data.first as? String) ?? "Can't reach the PC"
            }
        }

        socket.on("API:Playback") { [weak self] data, _ in
            guard let payload = data.first as? [String: Any],
                  let type = payload["type"] as? String else { return }
            let info = payload["data"] as? [String: Any]

            Task { @MainActor in
                self?.handlePlaybackEvent(type: type, info: info)
            }
        }

        socket.connect()
    }

    private func handlePlaybackEvent(type: String, info: [String: Any]?) {
        if connection != .connected { connection = .connected }
        guard let info else { return }

        switch type {
            case "playbackStatus.nowPlayingStatusDidChange":
                setAdaptiveData(info)
            case "playbackStatus.nowPlayingItemDidChange":
                updateTrackInfo(info)
            case "playbackStatus.playbackStateDidChange":
                if let state = info["state"] as? String {
                    setPlaying(state == "playing")
                } else if let playing = JSON.bool(info["isPlaying"]) {
                    setPlaying(playing)
                }
            case "playbackStatus.playbackTimeDidChange":
                let time = JSON.double(info["currentPlaybackTime"])
                if let playing = JSON.bool(info["isPlaying"]) {
                    setPlaying(playing)
                } else if let time, time > lastReportedTime + 0.05 {
                    // Some Cider versions don't send isPlaying here: time moving forward means playing.
                    setPlaying(true)
                }
                if let time {
                    lastReportedTime = time
                    applyReportedTime(time)
                }
            default:
                break
        }
    }

    private func setPlaying(_ value: Bool) {
        if isPlaying != value { isPlaying = value }
    }

    // MARK: - Loading

    private func initialLoad() async {
        await getCurrentTrack()
        await fetchIsPlaying()
        await getCurrentVolume()
        await fetchQueueItems()
        await refreshModes()
    }

    func getCurrentTrack() async {
        guard let device else { return }
        do {
            let data = try await device.sendRequest(endpoint: "playback/now-playing", method: "GET")
            var info: [String: Any]? = nil
            if device.useV2 {
                info = data as? [String: Any]
            } else if let dict = data as? [String: Any] {
                info = dict["info"] as? [String: Any]
            }

            if connection != .connected, socket?.status == .connected {
                connection = .connected
            }

            guard let info, !info.isEmpty else {
                // PC is reachable but nothing is loaded.
                if currentTrack != nil { resetNowPlaying() }
                return
            }
            updateTrackInfo(info, alt: true)
        } catch {
            handleError(error)
            if socket?.status != .connected {
                connection = .offline
            }
        }
    }

    /// Asks the PC directly whether it's playing (keeps play/pause icons honest).
    /// Returns the PC's real state, or nil if this Cider version can't say.
    @discardableResult
    func fetchIsPlaying() async -> Bool? {
        guard let device else { return nil }
        let attempts: [String?] = device.useV2 ? [nil, "v1"] : [nil]
        for version in attempts {
            guard let data = try? await device.sendRequest(endpoint: "playback/is-playing", method: "GET", version: version) else { continue }
            var value: Bool? = nil
            if let dict = data as? [String: Any] {
                value = JSON.bool(dict["is_playing"]) ?? JSON.bool(dict["isPlaying"]) ?? JSON.bool(dict["playing"])
            } else {
                value = JSON.bool(data)
            }
            if let value {
                setPlaying(value)
                return value
            }
        }
        return nil
    }

    /// Explicit play / pause for Control Center, the lock screen and headphones.
    /// Those buttons can arrive after the app was asleep, when our state may be
    /// stale, so ask the PC first and use real play / pause commands.
    func requestPlayback(_ shouldPlay: Bool) async {
        guard let device else { return }
        if socket?.status != .connected { appBecameActive() }

        let actual = await fetchIsPlaying()
        if actual == shouldPlay { return }

        let word = shouldPlay ? "play" : "pause"
        let attempts: [String?] = device.useV2 ? [nil, "v1"] : [nil]
        for version in attempts {
            if (try? await device.sendRequest(endpoint: "playback/\(word)", method: "POST", version: version)) != nil {
                withAnimation { setPlaying(shouldPlay) }
                try? await Task.sleep(for: .milliseconds(700))
                await fetchIsPlaying()
                return
            }
        }

        // No explicit endpoint on this Cider: fall back to toggling.
        await togglePlayPause()
    }

    func getCurrentVolume() async {
        guard let device else { return }
        do {
            let path = device.useV2 ? "audio/volume" : "playback/volume"
            let data = try await device.sendRequest(endpoint: path, method: "GET")
            if let dict = data as? [String: Any], let value = JSON.double(dict["volume"]) {
                volume = value
                PhoneVolume.shared.syncPhoneToPC()
            }
        } catch {
            handleError(error)
        }
    }

    func fetchQueueItems() async {
        guard let device, let currentTrack else { return }
        do {
            let path = device.useV2 ? "queue" : "playback/queue"
            let data = try await device.sendRequest(endpoint: path)
            if let items = data as? [[String: Any]] {
                let tracks = items.compactMap { $0["attributes"] as? [String: Any] }.map { Self.track(from: $0) }
                var queue = Queue(tracks: tracks)
                queue.defineCurrent(track: currentTrack)
                sourceQueue = queue
                queueItems = queue.tracks
            }
        } catch {
            handleError(error)
        }
    }

    /// Repeat / shuffle / autoplay state.
    func refreshModes() async {
        guard let device else { return }

        if let result = try? await device.sendRequest(endpoint: device.useV2 ? "playback/repeat" : "playback/repeat-mode", method: "GET") as? [String: Any] {
            if device.useV2 {
                repeatMode = RepeatMode(rawValue: result["mode"] as? String ?? "none") ?? .none
            } else {
                repeatMode = .from(JSON.int(result["value"]) ?? 0)
            }
        }

        if let state = await readShuffleState(device) {
            shuffleMode = state ? .shuffling : .none
        }

        if let result = try? await device.sendRequest(endpoint: "playback/autoplay", method: "GET") as? [String: Any] {
            isAutoPlaying = JSON.bool(result["value"]) ?? false
        }
    }

    // MARK: - Parsing

    private func setAdaptiveData(_ info: [String: Any]) {
        isLiked = JSON.bool(info["inFavorites"]) ?? false
        isInLibrary = JSON.bool(info["inLibrary"]) ?? false

        if let time = JSON.double(info["currentPlaybackTime"]) {
            applyReportedTime(time)
        }
        if let millis = JSON.double(info["durationInMillis"]) {
            duration = millis / 1000
        }
    }

    private func updateTrackInfo(_ info: [String: Any], alt: Bool = false) {
        let newTrack = Self.track(from: info)
        guard !newTrack.title.isEmpty || !newTrack.id.isEmpty else { return }

        let isNewTrack = currentTrack.map {
            $0.id != newTrack.id || $0.title != newTrack.title || $0.artist != newTrack.artist
        } ?? true

        if isNewTrack {
            let isSameAlbum = currentTrack?.album == newTrack.album
            currentTrack = newTrack

            Task {
                var withArt = newTrack
                if let image = await loadImage(newTrack.artwork) {
                    withArt.artworkData = image.pngData() ?? Data()
                }
                // Only apply if the track didn't change again meanwhile.
                if currentTrack?.id == newTrack.id && currentTrack?.title == newTrack.title {
                    currentTrack = withArt
                }
                ControlCenter.shared.reloadControls(ofKind: "com.saantiqz.RelayConnect.PlayPauseControl")

                await fetchIsPlaying()
                await updateQueue(newTrack: newTrack)
                await updateColors()
                if !isSameAlbum {
                    await updateAnimatedCover()
                }
            }
        }

        if alt {
            isLiked = JSON.bool(info["inFavorites"]) ?? false
            isInLibrary = JSON.bool(info["inLibrary"]) ?? false
        }
        // Only trust isPlaying from a direct request; socket item-change events can be stale.
        if alt, let playing = JSON.bool(info["isPlaying"]) {
            setPlaying(playing)
        }

        duration = newTrack.duration
        if let time = JSON.double(info["currentPlaybackTime"]), !clock.isScrubbing {
            clock.currentTime = time
        }
    }

    /// Builds a `Track` from a Cider / Apple Music attributes dictionary. Never crashes on missing fields.
    static func track(from info: [String: Any]) -> Track {
        let playParams = info["playParams"] as? [String: Any]
        let id = playParams?["id"] as? String ?? ""
        let catalogId = playParams?["catalogId"] as? String ?? id

        return Track(
            id: id,
            catalogId: catalogId,
            title: info["name"] as? String ?? "",
            artist: info["artistName"] as? String ?? "",
            album: info["albumName"] as? String ?? "",
            artwork: JSON.artworkURL(info["artwork"], size: 1024) ?? "",
            duration: (JSON.double(info["durationInMillis"]) ?? 0) / 1000,
            artworkData: Data()
        )
    }

    private func updateQueue(newTrack: Track) async {
        if newTrack.id == queueItems.first?.id {
            queueItems = Array(queueItems.dropFirst())
        } else {
            await fetchQueueItems()
        }
    }

    private func updateColors() async {
        var colors: [Color] = [Color.cider.opacity(0.2)]
        if let image = await loadImage(currentTrack?.artwork) {
            let found = image.dominantColors(count: 25)
            if !found.isEmpty { colors = found }
        }
        withAnimation(.linear(duration: 3.5)) {
            backgroundColors = colors.shuffled()
        }
    }

    private func updateAnimatedCover() async {
        videoArtwork = nil
        audioFormat = .unknown
        guard let device, let track = currentTrack, !track.catalogId.isEmpty else { return }

        let storefront = await self.storefront()
        let path = "/v1/catalog/\(storefront)/songs/\(track.catalogId)?include=albums&extend[albums]=editorialVideo"
        guard let data = try? await device.runAppleMusicAPI(path: path) as? [[String: Any]],
              let first = data.first,
              let relations = first["relationships"] as? [String: Any],
              let albums = relations["albums"] as? [String: Any],
              let albumData = (albums["data"] as? [[String: Any]])?.first,
              let attributes = albumData["attributes"] as? [String: Any] else { return }

        if let traits = attributes["audioTraits"] as? [String] {
            audioFormat = Track.AudioType.find(traits)
        }

        if let videos = attributes["editorialVideo"] as? [String: Any],
           let tall = videos[LibraryAlbum.AnimatedCover.tall.rawValue] as? [String: Any],
           let video = tall["video"] as? String {
            videoArtwork = URL(string: video)
        }
    }

    // MARK: - Commands

    func togglePlayPause() async {
        guard let device else { return }
        Haptics.medium()
        let previous = isPlaying
        withAnimation { isPlaying.toggle() }
        do {
            _ = try await device.sendRequest(endpoint: device.useV2 ? "playback/toggle" : "playback/playpause", method: "POST")
            ControlCenter.shared.reloadControls(ofKind: "com.saantiqz.RelayConnect.PlayPauseControl")
            try? await Task.sleep(for: .milliseconds(700))
            await fetchIsPlaying()
        } catch {
            isPlaying = previous
            handleError(error)
        }
    }

    func next() async {
        guard device != nil else { return }
        Haptics.light()
        if !(await skip(forward: true)) {
            ToastCenter.shared.error("Couldn't skip on \(device?.friendlyName ?? "your PC")")
        }
    }

    /// Like Apple Music: restarts the song if it's past 3 s, otherwise goes to the previous one.
    func previous() async {
        guard device != nil else { return }
        Haptics.light()
        if clock.currentTime > 3 {
            await seek(to: 0)
            return
        }
        if !(await skip(forward: false)) {
            await seek(to: 0)
        }
    }

    // MARK: Skipping

    private struct SkipAttempt: Equatable {
        let endpoint: String
        let version: String?
        let index: Int?
    }

    /// Endpoints that worked last time, per direction, so we don't probe every time.
    private var workingSkip: [Bool: SkipAttempt] = [:]

    private var trackSignature: String {
        currentTrack.map { "\($0.id)|\($0.title)|\($0.artist)" } ?? ""
    }

    /// Different Cider versions expose next/previous differently (v2 path, v1 path,
    /// or only a queue jump). Try them in order and keep the first that really changes the song.
    private func skipCandidates(forward: Bool, device: Device) -> [SkipAttempt] {
        let word = forward ? "next" : "previous"
        var list: [SkipAttempt] = [SkipAttempt(endpoint: "playback/\(word)", version: nil, index: nil)]
        if device.useV2 {
            list.append(SkipAttempt(endpoint: "playback/\(word)", version: "v1", index: nil))
            list.append(SkipAttempt(endpoint: "queue/\(word)", version: nil, index: nil))
        }
        if let queue = sourceQueue, queue.offset >= 0 {
            let target = forward ? queue.offset : queue.offset - 2
            if target >= 0 {
                list.append(SkipAttempt(endpoint: device.useV2 ? "queue/jump" : "playback/queue/change-to-index", version: nil, index: target))
            }
        }
        if let known = workingSkip[forward], let position = list.firstIndex(where: { $0.endpoint == known.endpoint && $0.version == known.version }) {
            list.insert(list.remove(at: position), at: 0)
        }
        return list
    }

    private func skip(forward: Bool) async -> Bool {
        guard let device else { return false }
        let before = trackSignature

        for attempt in skipCandidates(forward: forward, device: device) {
            let body: [String: Any]? = attempt.index.map { ["index": $0] }
            guard (try? await device.sendRequest(endpoint: attempt.endpoint, method: "POST", body: body, version: attempt.version)) != nil else {
                continue
            }

            // Give the PC a moment; the socket usually reports the new song quickly.
            for _ in 0..<6 where trackSignature == before {
                try? await Task.sleep(for: .milliseconds(250))
            }
            if trackSignature == before {
                await getCurrentTrack()
            }
            if trackSignature != before || before.isEmpty {
                workingSkip[forward] = attempt
                return true
            }
        }
        return false
    }

    func seek(to time: Double) async {
        guard let device else { return }
        clock.currentTime = time
        SystemNowPlaying.shared.refreshPosition()
        do {
            _ = try await device.sendRequest(endpoint: "playback/seek", method: "POST", body: ["position": time])
        } catch {
            handleError(error)
        }
    }

    func setVolume(_ value: Double) async {
        guard let device else { return }
        do {
            let path = device.useV2 ? "audio/volume" : "playback/volume"
            let method = device.useV2 ? "PATCH" : "POST"
            let data = try await device.sendRequest(endpoint: path, method: method, body: ["volume": value])
            if let dict = data as? [String: Any], let newValue = JSON.double(dict["volume"]) {
                volume = newValue
            }
            PhoneVolume.shared.syncPhoneToPC()
        } catch {
            handleError(error)
        }
    }

    func cycleRepeat() async {
        guard let device else { return }
        Haptics.selection()
        let last = repeatMode
        withAnimation { repeatMode = repeatMode.next }
        do {
            _ = try await device.sendRequest(endpoint: device.useV2 ? "playback/repeat/toggle" : "playback/toggle-repeat", method: "POST")
        } catch {
            repeatMode = last
            handleError(error)
        }
    }

    /// Reads shuffle on/off, trying the v2 endpoint then the older v1 one.
    private func readShuffleState(_ device: Device) async -> Bool? {
        if device.useV2, let result = try? await device.sendRequest(endpoint: "playback/shuffle", method: "GET") as? [String: Any],
           let enabled = JSON.bool(result["enabled"]) ?? JSON.bool(result["value"]) {
            return enabled
        }
        if let result = try? await device.sendRequest(endpoint: "playback/shuffle-mode", method: "GET", version: device.useV2 ? "v1" : nil) as? [String: Any],
           let value = JSON.int(result["value"]) {
            return value == 1
        }
        return nil
    }

    /// Turn shuffle on or off (no-op if it's already in that state).
    @discardableResult
    func setShuffle(_ on: Bool) async -> Bool {
        guard let device else { return false }
        if let current = await readShuffleState(device) {
            shuffleMode = current ? .shuffling : .none
            if current == on { return true }
        } else if (shuffleMode == .shuffling) == on {
            return true
        }

        let attempts: [(endpoint: String, version: String?)] = device.useV2
            ? [("playback/shuffle/toggle", nil), ("playback/toggle-shuffle", "v1")]
            : [("playback/toggle-shuffle", nil)]

        for attempt in attempts {
            // Only fall through to the next endpoint if this one was rejected,
            // otherwise we could toggle twice and end up where we started.
            guard (try? await device.sendRequest(endpoint: attempt.endpoint, method: "POST", version: attempt.version)) != nil else { continue }
            withAnimation { shuffleMode = on ? .shuffling : .none }
            return true
        }
        return false
    }

    func cycleShuffle() async {
        guard let device else { return }
        Haptics.selection()
        let last = shuffleMode
        withAnimation { shuffleMode = shuffleMode.next }
        do {
            _ = try await device.sendRequest(endpoint: device.useV2 ? "playback/shuffle/toggle" : "playback/toggle-shuffle", method: "POST")
        } catch {
            shuffleMode = last
            handleError(error)
        }
    }

    func toggleAutoplay() async {
        guard let device else { return }
        Haptics.selection()
        withAnimation { isAutoPlaying.toggle() }
        do {
            _ = try await device.sendRequest(endpoint: device.useV2 ? "playback/autoplay/toggle" : "playback/toggle-autoplay", method: "POST")
        } catch {
            isAutoPlaying.toggle()
            handleError(error)
        }
    }

    func toggleLike() async {
        guard let device else { return }
        let rating = isLiked ? 0 : 1
        do {
            _ = try await device.sendRequest(endpoint: device.useV2 ? "library/now-playing/rating" : "playback/set-rating", method: "POST", body: ["rating": rating])
            isLiked.toggle()
            Haptics.success()
        } catch {
            handleError(error)
        }
    }

    func toggleAddToLibrary() async {
        guard let device, !isInLibrary else { return }
        do {
            _ = try await device.sendRequest(endpoint: device.useV2 ? "library/now-playing/add" : "playback/add-to-library", method: "POST")
            isInLibrary = true
            Haptics.success()
        } catch {
            handleError(error)
        }
    }

    /// Play any Apple Music href (song, album, playlist, station) on the PC.
    @discardableResult
    func play(href: String) async -> Bool {
        guard let device else { return false }
        Haptics.medium()
        do {
            _ = try await device.sendRequest(endpoint: device.useV2 ? "playback/play-href" : "playback/play-item-href", method: "POST", body: ["href": href])
            return true
        } catch {
            handleError(error)
            return false
        }
    }

    /// Add something to the PC's queue, right after the current song or at the end.
    @discardableResult
    func enqueue(id: String, type: String, next: Bool) async -> Bool {
        guard let device else { return false }
        let path = device.useV2 ? (next ? "playback/add-next" : "playback/add-later") : (next ? "playback/play-next" : "playback/play-later")
        do {
            _ = try await device.sendRequest(endpoint: path, method: "POST", body: ["id": id, "type": type])
            return true
        } catch {
            handleError(error)
            return false
        }
    }

    // MARK: - Helpers

    /// The user's Apple Music storefront (e.g. "us"), cached per device.
    func storefront() async -> String {
        guard let device else { return "us" }
        if let cached = storefrontCache[device.id] { return cached }

        if let data = try? await device.runAppleMusicAPI(path: "/v1/me/storefront?limit=1") as? [[String: Any]],
           let id = data.first?["id"] as? String, !id.isEmpty {
            storefrontCache[device.id] = id
            return id
        }
        return "us"
    }

    func trackURL() async -> URL? {
        guard let track = currentTrack, !track.catalogId.isEmpty else { return nil }
        return URL(string: "https://music.apple.com/\(await storefront())/song/\(track.catalogId)")
    }

    func loadImage(_ urlString: String?) async -> UIImage? {
        guard let urlString, !urlString.isEmpty, let url = URL(string: urlString) else { return nil }
        if let cached = imageCache.object(forKey: urlString as NSString) { return cached }
        guard let (data, _) = try? await URLSession.shared.data(from: url),
              let image = UIImage(data: data) else { return nil }
        imageCache.setObject(image, forKey: urlString as NSString)
        return image
    }

    private func handleError(_ error: Error) {
        if let networkError = error as? NetworkError {
            switch networkError {
                case .invalidURL: lastError = "Invalid URL"
                case .invalidResponse: lastError = "Invalid response from the PC"
                case .decodingError: lastError = "Couldn't read the PC's response"
                case .serverError(let message): lastError = message
            }
        } else {
            lastError = error.localizedDescription
        }
        print("[Playback] \(lastError ?? "Unknown error")")
    }
}
