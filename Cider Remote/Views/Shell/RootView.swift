// App shell.
// iPhone (compact width): tab bar Home · Library + Search, mini player above the tab bar.
// iPad (regular width): Cider-style sidebar in a NavigationSplitView, floating mini player.

import SwiftUI

struct RootView: View {
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.scenePhase) private var scenePhase

    @ObservedObject private var router = AppRouter.shared
    @ObservedObject private var playback = PlaybackController.shared
    @AppStorage(PhoneVolume.settingKey) private var phoneVolumeControl: Bool = true
    @Namespace private var playerTransition

    var body: some View {
        Group {
            if sizeClass == .regular {
                SidebarShell(playerTransition: playerTransition)
            } else {
                TabShell(playerTransition: playerTransition)
            }
        }
        .overlay(alignment: .top) {
            ToastOverlay()
        }
        .overlay(alignment: .top) {
            VolumeHUD()
        }
        .background {
            if phoneVolumeControl {
                VolumeButtonBridge()
                    .frame(width: 1, height: 1)
            }
        }
        .fullScreenCover(isPresented: $router.showPlayer) {
            MusicPlayerView()
                .overlay(alignment: .top) { ToastOverlay() }
                .overlay(alignment: .top) { VolumeHUD() }
                .background {
                    if phoneVolumeControl {
                        VolumeButtonBridge()
                            .frame(width: 1, height: 1)
                    }
                }
                .navigationTransition(.zoom(sourceID: "miniPlayer", in: playerTransition))
        }
        .sheet(isPresented: $router.showDevicePicker) {
            DevicePickerSheet()
        }
        .onAppear {
            router.isSplitLayout = sizeClass == .regular
        }
        .onChange(of: sizeClass) { _, newValue in
            router.isSplitLayout = newValue == .regular
        }
        .task {
            PlaybackController.shared.restoreLastDevice()
            SystemNowPlaying.endOldLiveActivities()
            SystemNowPlaying.shared.start()
            PhoneVolume.shared.start()
        }
        .task(id: playback.device?.id) {
            await LibraryCache.shared.refresh()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                PlaybackController.shared.appBecameActive()
                SystemNowPlaying.shared.start()
                PhoneVolume.shared.start()
            } else if phase == .background, !SystemNowPlaying.isEnabled {
                // With Control Center integration on, the app keeps running in the
                // background, so the volume buttons keep controlling the PC.
                PhoneVolume.shared.stop()
            }
        }
        .tint(Color.cider)
        .preferredColorScheme(.dark)
    }
}

// MARK: - iPhone

private struct TabShell: View {
    let playerTransition: Namespace.ID
    @ObservedObject private var router = AppRouter.shared

    var body: some View {
        TabView(selection: tabSelection) {
            Tab("Home", systemImage: "house.fill", value: AppTab.home) {
                NavigationStack(path: $router.homePath) {
                    HomeView()
                        .routeDestinations()
                }
            }

            Tab("Library", systemImage: "square.stack.fill", value: AppTab.library) {
                NavigationStack(path: $router.libraryPath) {
                    LibraryRootView()
                        .routeDestinations()
                }
            }

            Tab(value: AppTab.search, role: .search) {
                NavigationStack(path: $router.searchPath) {
                    SearchView()
                        .routeDestinations()
                }
            }
        }
        .tabBarMinimizeBehavior(.onScrollDown)
        .tabViewBottomAccessory {
            MiniPlayerBar(style: .accessory)
                .matchedTransitionSource(id: "miniPlayer", in: playerTransition)
        }
    }

    /// Tapping the selected tab again pops it back to its root.
    private var tabSelection: Binding<AppTab> {
        Binding(
            get: { router.tab },
            set: { newTab in
                if newTab == router.tab {
                    switch newTab {
                        case .home: router.homePath = NavigationPath()
                        case .library: router.libraryPath = NavigationPath()
                        case .search: router.searchPath = NavigationPath()
                    }
                } else {
                    Haptics.selection()
                }
                router.tab = newTab
            }
        )
    }
}

// MARK: - iPad

private struct SidebarShell: View {
    let playerTransition: Namespace.ID
    @ObservedObject private var router = AppRouter.shared
    @State private var columnVisibility: NavigationSplitViewVisibility = .all

    var body: some View {
        NavigationSplitView(columnVisibility: $columnVisibility) {
            List(selection: $router.sidebarItem) {
                Section {
                    ForEach(SidebarItem.main) { item in
                        NavigationLink(value: item) {
                            Label(item.title, systemImage: item.symbol)
                        }
                    }
                }

                Section("Library") {
                    ForEach(SidebarItem.library) { item in
                        NavigationLink(value: item) {
                            Label(item.title, systemImage: item.symbol)
                        }
                    }
                }

                Section("Playlists") {
                    SidebarPlaylists()
                }
            }
            .navigationTitle("Cider")
            .deviceToolbar()
        } detail: {
            NavigationStack(path: $router.detailPath) {
                detail(for: router.sidebarItem ?? .home)
                    .routeDestinations()
            }
            .safeAreaInset(edge: .bottom) {
                MiniPlayerBar(style: .floating)
                    .matchedTransitionSource(id: "miniPlayer", in: playerTransition)
                    .frame(maxWidth: 560)
                    .padding(.horizontal)
                    .padding(.bottom, 8)
            }
        }
        .onChange(of: router.sidebarItem) { _, _ in
            router.detailPath = NavigationPath()
        }
    }

    @ViewBuilder
    private func detail(for item: SidebarItem) -> some View {
        switch item {
            case .home:
                HomeView()
            case .browse:
                BrowseView()
            case .radio:
                RadioView()
            case .search:
                SearchView()
            case .library(let section):
                RequiresDevice { _ in LibrarySectionView(section: section) }
                    .deviceToolbar()
                    .id(section)
        }
    }
}

/// The user's playlists listed in the iPad sidebar, like Cider desktop.
private struct SidebarPlaylists: View {
    @ObservedObject private var cache = LibraryCache.shared
    @ObservedObject private var router = AppRouter.shared

    var body: some View {
        if cache.playlists.isEmpty {
            Text(cache.isLoading ? "Loading…" : "No playlists")
                .foregroundStyle(.secondary)
        } else {
            ForEach(cache.playlists) { playlist in
                Button {
                    router.detailPath = NavigationPath()
                    router.detailPath.append(Route.playlist(playlist))
                } label: {
                    Label {
                        Text(playlist.title).lineLimit(1)
                    } icon: {
                        ArtworkView(url: playlist.artworkURL(80), cornerRadius: 4, symbol: "music.note.list")
                            .frame(width: 22, height: 22)
                    }
                }
                .buttonStyle(.plain)
                .contextMenu {
                    MediaMenuItems(item: playlist)
                }
            }
        }
    }
}
