// App-wide navigation: selected tab / sidebar item, navigation stacks,
// and what's presented (full player, device picker).

import SwiftUI

enum AppTab: Hashable {
    case home
    case search
    case library
}

/// Library sections (used by the iPhone Library tab and the iPad sidebar).
enum LibrarySection: String, Hashable, CaseIterable, Identifiable {
    case recentlyAdded, playlists, albums, artists, songs

    var id: String { rawValue }

    var title: String {
        switch self {
            case .recentlyAdded: "Recently Added"
            case .songs: "Songs"
            case .albums: "Albums"
            case .artists: "Artists"
            case .playlists: "Playlists"
        }
    }

    var symbol: String {
        switch self {
            case .recentlyAdded: "clock"
            case .songs: "music.note"
            case .albums: "square.stack"
            case .artists: "music.microphone"
            case .playlists: "music.note.list"
        }
    }
}

/// Every screen that can be pushed onto a navigation stack.
enum Route: Hashable {
    case album(MediaItem)
    case playlist(MediaItem)
    case artist(MediaItem)
    case section(LibrarySection)
    case browse
    case radio
    case shelf(title: String, items: [MediaItem])

    /// Where tapping a card / row for this item should go (nil = just play it).
    static func destination(for item: MediaItem) -> Route? {
        switch item.kind {
            case .album: .album(item)
            case .playlist: .playlist(item)
            case .artist: .artist(item)
            default: nil
        }
    }
}

/// iPad sidebar entries, mirroring Cider's desktop sidebar.
enum SidebarItem: Hashable, Identifiable {
    case home, browse, radio, search
    case library(LibrarySection)

    var id: String {
        switch self {
            case .library(let section): "library-\(section.rawValue)"
            default: title
        }
    }

    static let main: [SidebarItem] = [.home, .browse, .radio, .search]
    static let library: [SidebarItem] = [.library(.recentlyAdded), .library(.songs), .library(.albums), .library(.artists), .library(.playlists)]

    var title: String {
        switch self {
            case .home: "Home"
            case .browse: "Browse"
            case .radio: "Radio"
            case .search: "Search"
            case .library(let section): section.title
        }
    }

    var symbol: String {
        switch self {
            case .home: "house"
            case .browse: "square.grid.2x2"
            case .radio: "dot.radiowaves.left.and.right"
            case .search: "magnifyingglass"
            case .library(let section): section.symbol
        }
    }
}

@MainActor
final class AppRouter: ObservableObject {
    static let shared = AppRouter()

    @Published var tab: AppTab = .home
    @Published var sidebarItem: SidebarItem? = .home

    /// One navigation stack per tab (iPhone) plus the detail column (iPad).
    @Published var homePath = NavigationPath()
    @Published var searchPath = NavigationPath()
    @Published var libraryPath = NavigationPath()
    @Published var detailPath = NavigationPath()

    /// Set by the root view: true when the iPad sidebar layout is showing.
    @Published var isSplitLayout = false

    @Published var showPlayer: Bool = false
    @Published var showDevicePicker: Bool = false
    /// True while the device list is on screen (it then hosts pairing prompts itself).
    @Published var devicePickerVisible: Bool = false

    private init() {}

    /// Open the full player, or the device picker if there's no PC yet.
    func openPlayerOrPicker() {
        if PlaybackController.shared.device == nil {
            showDevicePicker = true
        } else {
            showPlayer = true
        }
    }

    /// Push a screen on whichever stack is visible.
    func push(_ route: Route) {
        if isSplitLayout {
            detailPath.append(route)
            return
        }
        switch tab {
            case .home: homePath.append(route)
            case .search: searchPath.append(route)
            case .library: libraryPath.append(route)
        }
    }
}
