// Made by Lumaa

import SwiftUI

struct SettingsView: View {
    @Environment(\.openURL) private var openURL: OpenURLAction
    @Environment(\.dismiss) private var dismiss: DismissAction

    // advanced
    @AppStorage("alwaysOn") private var alwaysOn: Bool = false
    @AppStorage("alertLiveActivity") private var alertLiveActivity: Bool = false
    @AppStorage(PhoneVolume.settingKey) private var phoneVolumeControl: Bool = true
    @AppStorage(SystemNowPlaying.settingKey) private var systemNowPlaying: Bool = true

    // devices
    @AppStorage("deviceDetails") private var deviceDetails: Bool = false
    @AppStorage("refreshInterval") private var refreshInterval: Double = 10.0

	// other
	@State private var onboardingScreen: Bool = false

    var body: some View {
        NavigationStack {
            List {
                Section(header: Text("Feedback")) {
                    Button {
                        if let url = URL(string: "https://github.com/ciderapp/Cider-Remote/issues/new") {
                            openURL(url)
                        }
                    } label: {
                        Label("Report a Bug", systemImage: "ladybug.fill")
                    }

                    Button {
                        if let url = URL(string: "https://apps.apple.com/app/id6670149407?action=write-review") {
                            openURL(url)
                        }
                    } label: {
                        Label("Review Cider Remote", systemImage: "star.fill")
                    }
                }

                Section(header: Text("Advanced")) {
                    Toggle("Always-on Immersive", isOn: $alwaysOn)

                    Toggle(isOn: $phoneVolumeControl) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Volume Buttons Control PC")
                            Text("Your iPhone's volume buttons change Cider's volume while the app is open.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .onChange(of: phoneVolumeControl) { _, enabled in
                        if enabled { PhoneVolume.shared.start() } else { PhoneVolume.shared.stop() }
                    }

                    Toggle(isOn: $systemNowPlaying) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Show in Control Center & Lock Screen")
                            Text("Shows the PC's song in iOS's Now Playing controls. Plays silent audio on the phone, so other audio apps on the phone will pause.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .onChange(of: systemNowPlaying) { _, enabled in
                        if enabled { SystemNowPlaying.shared.start() } else { SystemNowPlaying.shared.stop() }
                        if PhoneVolume.shared.isEnabled { PhoneVolume.shared.start() }
                    }

                    Toggle(isOn: $alertLiveActivity) {
                        HStack(spacing: 8.0) {
                            unstablePill

                            Text("Playback Notification")
                        }
                    }
                }

                Section(header: Text("Devices")) {
                    Toggle("Device Information", isOn: $deviceDetails)

                    VStack(alignment: .leading) {
                        HStack(alignment: .center) {
                            Text("Refresh Interval")
                                .foregroundStyle(Color(uiColor: UIColor.label))
                            Spacer()
                            Text("\(Int(refreshInterval)) seconds")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }

                        Slider(value: $refreshInterval, in: 5...60, step: 5) {
                            Text("Refresh Interval: \(Int(refreshInterval)) seconds")
                        }
                    }
                }

				Section {
					Button {
						self.onboardingScreen = true
					} label: {
						Text("Show Onboarding")
					}
				}
				.fullScreenCover(isPresented: $onboardingScreen) {
					OnboardingView {
						self.onboardingScreen = false
					}
				}

                // App name + version
                Section {
                    HStack(spacing: 14) {
                        Image("Logo")
                            .resizable()
                            .scaledToFit()
                            .frame(width: 52, height: 52)
                            .padding(6)
                            .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 16, style: .continuous))

                        VStack(alignment: .leading, spacing: 3) {
                            Text(AppInfo.name)
                                .font(.headline)
                            Text("Version \(AppInfo.version) (\(AppInfo.build))")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                            Text("Unofficial · Vibe coded")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(Color.cider)
                        }
                    }
                    .padding(.vertical, 4)

                    NavigationLink {
                        ChangelogsView()
                    } label: {
                        Text("Changelogs")
                    }
                }

                Section {
                    Label {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Unofficial, vibe-coded fork")
                                .font(.subheadline.weight(.semibold))
                            Text("This version was written by AI (Claude), directed by saantiqz. It isn't made or supported by Cider Collective. Expect bugs.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    } icon: {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                    }
                }

                // Credits: this fork, the fork it's based on, and the original app
                Section {
                    ForEach(AppInfo.projects) { project in
                        Link(destination: project.url) {
                            HStack(alignment: .top, spacing: 12) {
                                Image(systemName: project.symbol)
                                    .font(.title3)
                                    .foregroundStyle(Color.cider)
                                    .frame(width: 28)

                                VStack(alignment: .leading, spacing: 3) {
                                    Text(project.role)
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.secondary)
                                        .textCase(.uppercase)
                                    Text(project.title)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(.primary)
                                    Text(project.detail)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .multilineTextAlignment(.leading)
                                }

                                Spacer(minLength: 4)

                                Image(systemName: "arrow.up.right")
                                    .font(.caption.bold())
                                    .foregroundStyle(.tertiary)
                            }
                            .padding(.vertical, 4)
                        }
                    }

                    NavigationLink {
                        ContributorsView()
                    } label: {
                        Text("Cider Collective contributors")
                    }
                } header: {
                    Text("Credits")
                } footer: {
                    Text("© Cider Collective 2024-2026. Licensed under CC BY-NC-SA 4.0. Cider and Apple Music are trademarks of their respective owners.")
                }

                Section {
                    ShareLink("Share \(AppInfo.name)", item: AppInfo.thisRepo)
                }
            }
            .navigationTitle(Text("Settings"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                    }
                }
            }
        }
    }

    private var unstablePill: some View {
        Text("Unstable")
            .font(.caption)
            .padding(.horizontal, 6.0)
            .padding(.vertical, 3.0)
            .background(Color.blue)
            .foregroundStyle(Color.white)
            .clipShape(Capsule())
    }
}
