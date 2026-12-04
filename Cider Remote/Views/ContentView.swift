//
//  ContentView.swift
//  Cider Remote
//
//  Created by Elijah Klaumann on 8/26/24.
//

import SwiftUI

struct ContentView: View {
    var body: some View {
        RootView()
            .appPromptSheet(isHost: false)
    }
}

// MARK: - Pairing / permission prompts

/// Shows `AppPrompt` sheets (new device, camera, old device…).
/// The root hosts them normally; the device list hosts them while it's open,
/// because a sheet can't be presented from under another sheet.
private struct AppPromptSheetModifier: ViewModifier {
    let isHost: Bool

    @ObservedObject private var prompt: AppPrompt = .shared
    @ObservedObject private var router: AppRouter = .shared

    private var binding: Binding<Prompts?> {
        Binding(
            get: {
                let pickerOpen = router.devicePickerVisible
                return (isHost == pickerOpen) ? prompt.showingPrompt : nil
            },
            set: { newValue in
                if newValue == nil, (isHost == router.devicePickerVisible) {
                    prompt.showingPrompt = nil
                }
            }
        )
    }

    func body(content: Content) -> some View {
        content
            .sheet(item: binding) { item in
                ZStack {
                    switch item {
                        case .accesCamera:
                            CameraPromptView()
                        case .newDevice:
                            FriendlyNamePromptView()
                        case .oldDevice:
                            OldDeviceAlertView()
                        case .update:
                            UpdatePromptView()
                    }
                }
                .presentationDetents([.medium])
            }
    }
}

extension View {
    /// - Parameter isHost: `true` for the device list, `false` for the app root.
    func appPromptSheet(isHost: Bool) -> some View {
        modifier(AppPromptSheetModifier(isHost: isHost))
    }
}

struct UpdatePromptView: View {
    var prompt: Prompt {
        var p: Prompt = Prompt(
            symbol: "wand.and.sparkles.inverse",
            title: "Remote v4.0.0",
            view: AnyView(self.txt),
            actionLabel: "OK",
            action: {
                UserDefaults.standard.set(false, forKey: "updatePopup_v4")
            }
        )
        return p.cancellable(false)
    }

    var body: some View {
        FullPrompt(prompt) {
            AppPrompt.shared.showingPrompt = nil
        }
    }

    var txt: some View {
        Text("Welcome to Remote Beta v4.0.0. Please remember to report bugs and issues within the TestFlight feedback feature or GitHub issues. Cheers, Lumaa")
            .font(.subheadline)
            .multilineTextAlignment(.leading)
            .padding(.horizontal)
    }
}

struct OldDeviceAlertView: View {
    var prompt: Prompt {
        var p: Prompt = Prompt(
            symbol: "exclamationmark.triangle",
            title: "Incompatible Device",
            view: AnyView(self.txt),
            actionLabel: "OK",
            action: {}
        )
        return p.cancellable(false)
    }

    var body: some View {
        FullPrompt(prompt) {
            AppPrompt.shared.showingPrompt = nil
        }
    }

    var txt: some View {
        Text("The scanned QR code is from an older version of Cider. Please update your Cider client to the latest version to use this remote.")
            .font(.subheadline)
            .multilineTextAlignment(.center)
            .padding(.horizontal)
    }
}

struct FriendlyNamePromptView: View {
    @Environment(\.colorScheme) private var systemColorScheme

    @State private var friendlyName: String = ""

    var prompt: Prompt {
        return .init(symbol: "desktopcomputer", title: "New Device Found", view: AnyView(self.fields), actionLabel: "OK", action: {
            self.addNewDevice(withName: friendlyName)
        })
    }

    var body: some View {
        FullPrompt(prompt) {
            AppPrompt.shared.showingPrompt = nil
        }
    }

    @ViewBuilder
    var fields: some View {
        Text("Please enter a friendly name for this device:")
            .font(.subheadline)
            .multilineTextAlignment(.center)

        VStack(alignment: .leading, spacing: 8) {
            Text("Friendly Name")
                .font(.caption)
                .foregroundStyle(.secondary)

            TextField("e.g. Living Room PC", text: $friendlyName)
                .textFieldStyle(RoundedBorderTextFieldStyle())
                .autocapitalization(.words)
        }
    }

    private func addNewDevice(withName friendlyName: String) {
        guard let connectionInfo = DeviceManager.shared.connectionInfo else { return }

        let newDevice = Device(
            id: UUID(),
            host: connectionInfo.address,
            token: connectionInfo.token,
            friendlyName: friendlyName,
            creationTime: Int(Date().timeIntervalSince1970),
            version: connectionInfo.initialData.version,
            platform: connectionInfo.initialData.platform,
            backend: connectionInfo.initialData.platform, // Using platform as backend for now
            connectionMethod: connectionInfo.method,
            isActive: false,
            os: connectionInfo.initialData.os
        )

        if let existingIndex = DeviceManager.shared.devices.firstIndex(where: { $0.host == newDevice.host }) {
            // Update existing device
            DeviceManager.shared.set(newDevice, at: existingIndex)
        } else {
            // Add new device
            DeviceManager.shared.add(newDevice)
        }

        Task { await DeviceManager.shared.checkDeviceActivity(newDevice) }

        // Start controlling the newly paired PC straight away.
        PlaybackController.shared.connect(to: newDevice)

        // Reset the new device info and close the prompt
        DeviceManager.shared.connectionInfo = nil
        AppPrompt.shared.showingPrompt = nil
    }
}

struct CameraPromptView: View {
    @Environment(\.openURL) private var openURL: OpenURLAction

    var prompt: Prompt {
        return .init(symbol: "camera", title: "Enable Camera", view: AnyView(self.text), actionLabel: "Open Settings", action: {
            if let url = URL(string: UIApplication.openSettingsURLString) {
                openURL(url)
            }
        })
    }

    var body: some View {
        FullPrompt(prompt) {
            AppPrompt.shared.showingPrompt = nil
        }
    }

    @ViewBuilder
    var text: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Relay Connect needs access to your camera to scan the device's QR code")
                .multilineTextAlignment(.leading)

            Text("Devices cannot be added without the camera and/or the QR code")
                .multilineTextAlignment(.leading)
        }
    }
}

struct StatusIndicator: View {
    let status: DeviceStatus

    var color: Color {
        switch status {
            case .offline:
                Color.red
            case .online:
                Color.green
            case .refreshing:
                Color.clear
        }
    }

    var body: some View {
        if status != DeviceStatus.refreshing {
            Circle()
                .fill(color)
                .frame(width: 12, height: 12)
                .overlay(
                    Circle()
                        .stroke(Color.white, lineWidth: 2)
                )
                .shadow(color: color.opacity(0.5), radius: 2)
        } else {
            ProgressView()
                .progressViewStyle(.circular)
                .frame(width: 12, height: 12)
        }
    }
}

struct DeviceIconView: View {
    let device: Device

    var body: some View {
        deviceImage
            .resizable()
            .aspectRatio(contentMode: .fit)
            .frame(width: 40, height: 40)
            .padding(8)
            .background(Color.secondary.opacity(0.1))
            .clipShape(RoundedRectangle(cornerRadius: 10))
    }

    var deviceImage: Image {
		let osType = device.os

        switch osType {
			case .windows:
				return Image("Windows")
			case .macos:
				return Image("macOS")
			case .linux:
				return Image("Linux")
			default:
				return Image(systemName: "desktopcomputer")
        }
    }
}

struct DeleteButton: View {
    let action: () -> Void
    
    var body: some View {
        Button(action: action) {
            Image(systemName: "trash")
                .foregroundStyle(.red)
                .offset(x: 60)
        }
        .padding()
    }
}

enum DeviceStatus {
    case offline
    case online
    case refreshing
}

#Preview {
    ContentView()
}
