// Use the iPhone's volume buttons to control the PC's volume in Cider.
//
// While the app is open, the phone's media volume mirrors Cider's volume:
// pressing a button changes the phone level, we read it and send it to the PC.
// A hidden MPVolumeView hides the system volume HUD and lets us move the
// phone level to match when the PC volume changes elsewhere.

import SwiftUI
import AVFoundation
import MediaPlayer

@MainActor
final class PhoneVolume: ObservableObject {
    static let shared = PhoneVolume()
    nonisolated static let settingKey = "phoneVolumeControl"

    /// Shown briefly as an on-screen level after a button press.
    @Published private(set) var hudValue: Double? = nil

    /// Every hidden volume view on screen (root + full player); we use the visible one.
    fileprivate let volumeViews = NSHashTable<MPVolumeView>.weakObjects()

    private var slider: UISlider? {
        let view = volumeViews.allObjects.first(where: { $0.window != nil }) ?? volumeViews.allObjects.first
        return view?.subviews.compactMap { $0 as? UISlider }.first
    }

    private var observation: NSKeyValueObservation?
    private var ignoreUntil = Date.distantPast
    private var sendTask: Task<Void, Never>?
    private var hudTask: Task<Void, Never>?

    var isEnabled: Bool {
        UserDefaults.standard.object(forKey: Self.settingKey) as? Bool ?? true
    }

    private init() {}

    func start() {
        guard isEnabled, observation == nil else { return }
        let session = AVAudioSession.sharedInstance()
        // Ambient + mix: we never interrupt other audio, we just need an active session.
        try? session.setCategory(.ambient, options: [.mixWithOthers])
        try? session.setActive(true)

        observation = session.observe(\.outputVolume, options: [.new]) { [weak self] _, change in
            guard let value = change.newValue else { return }
            Task { @MainActor in
                self?.phoneVolumeChanged(Double(value))
            }
        }

        syncPhoneToPC()
    }

    func stop() {
        observation?.invalidate()
        observation = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation])
    }

    /// Move the phone's level to the PC's current volume (no command is sent back).
    func syncPhoneToPC() {
        guard isEnabled, observation != nil, PlaybackController.shared.device != nil else { return }
        setPhoneLevel(PlaybackController.shared.volume)
    }

    // MARK: - Private

    private func phoneVolumeChanged(_ value: Double) {
        guard isEnabled, Date() > ignoreUntil else { return }
        let playback = PlaybackController.shared
        guard playback.device != nil else { return }

        playback.volume = value
        showHUD(value)
        Haptics.selection()

        // Coalesce fast repeated presses into one request.
        sendTask?.cancel()
        sendTask = Task {
            try? await Task.sleep(for: .milliseconds(120))
            guard !Task.isCancelled else { return }
            await playback.setVolume(value)
        }
    }

    private func setPhoneLevel(_ value: Double) {
        let clamped = Float(min(max(value, 0), 1))
        guard let slider, abs(slider.value - clamped) > 0.001 else { return }
        ignoreUntil = Date().addingTimeInterval(0.4)
        slider.value = clamped
        slider.sendActions(for: .valueChanged)
    }

    private func showHUD(_ value: Double) {
        hudValue = value
        hudTask?.cancel()
        hudTask = Task {
            try? await Task.sleep(for: .seconds(1.2))
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.25)) { hudValue = nil }
        }
    }
}

/// Invisible MPVolumeView: hides the system volume HUD and gives us its slider.
struct VolumeButtonBridge: UIViewRepresentable {
    func makeUIView(context: Context) -> MPVolumeView {
        let view = MPVolumeView(frame: CGRect(x: 0, y: 0, width: 100, height: 40))
        view.alpha = 0.001
        view.isUserInteractionEnabled = false
        PhoneVolume.shared.volumeViews.add(view)
        DispatchQueue.main.async {
            PhoneVolume.shared.syncPhoneToPC()
        }
        return view
    }

    func updateUIView(_ uiView: MPVolumeView, context: Context) {}
}

/// Small glass pill showing the PC volume while you press the buttons.
struct VolumeHUD: View {
    @ObservedObject private var volume = PhoneVolume.shared
    @ObservedObject private var playback = PlaybackController.shared

    var body: some View {
        VStack {
            if let value = volume.hudValue {
                HStack(spacing: 10) {
                    Image(systemName: value <= 0.001 ? "speaker.slash.fill" : value < 0.5 ? "speaker.wave.1.fill" : "speaker.wave.3.fill")
                        .frame(width: 22)
                        .contentTransition(.symbolEffect(.replace))

                    GeometryReader { proxy in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.white.opacity(0.15))
                            Capsule().fill(Color.cider)
                                .frame(width: proxy.size.width * value)
                        }
                    }
                    .frame(width: 120, height: 6)

                    Text(playback.device?.friendlyName ?? "PC")
                        .font(.footnote.weight(.semibold))
                        .lineLimit(1)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .glassEffect(.regular, in: Capsule())
                .padding(.top, 8)
                .transition(.move(edge: .top).combined(with: .opacity))
                .animation(.easeOut(duration: 0.15), value: value)
            }
            Spacer()
        }
        .animation(.spring(duration: 0.3), value: volume.hudValue == nil)
        .allowsHitTesting(false)
    }
}
