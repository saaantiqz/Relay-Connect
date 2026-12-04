// One library section (Songs, Albums, Artists, Playlists, Recently Added):
// infinite scroll, sorting and a search field scoped to that section.

import SwiftUI

@MainActor
final class LibraryListModel: ObservableObject {
    enum Sort: String, CaseIterable, Identifiable {
        case title, artist, dateAdded
        var id: String { rawValue }

        var label: String {
            switch self {
                case .title: "Title"
                case .artist: "Artist"
                case .dateAdded: "Recently Added"
            }
        }

        var apiValue: String {
            switch self {
                case .title: "name"
                case .artist: "artistName"
                case .dateAdded: "-dateAdded"
            }
        }
    }

    let section: LibrarySection

    @Published private(set) var items: [MediaItem] = []
    @Published private(set) var phase: LoadPhase = .loading
    @Published private(set) var isLoadingMore = false
    @Published var sort: Sort {
        didSet {
            guard sort != oldValue else { return }
            UserDefaults.standard.set(sort.rawValue, forKey: sortKey)
            Task { await reload() }
        }
    }

    private var next: String?
    private var serverSortUnsupported = false
    private var generation = 0
    private let pageSize: Int

    private var sortKey: String { "librarySort.\(section.rawValue)" }

    init(section: LibrarySection) {
        self.section = section
        self.pageSize = section == .recentlyAdded ? 25 : 100
        let saved = UserDefaults.standard.string(forKey: "librarySort.\(section.rawValue)").flatMap(Sort.init(rawValue:))
        self.sort = saved ?? .title
    }

    var availableSorts: [Sort] {
        switch section {
            case .songs, .albums: [.title, .artist, .dateAdded]
            case .playlists: [.title, .dateAdded]
            case .artists, .recentlyAdded: []
        }
    }

    var searchTypes: [String] {
        switch section {
            case .songs: ["library-songs"]
            case .albums: ["library-albums"]
            case .artists: ["library-artists"]
            case .playlists: ["library-playlists"]
            case .recentlyAdded: ["library-albums", "library-playlists"]
        }
    }

    private func path(withSort: Bool) -> String {
        let base: String
        switch section {
            case .songs: base = "/v1/me/library/songs?limit=\(pageSize)"
            case .albums: base = "/v1/me/library/albums?limit=\(pageSize)"
            case .artists: base = "/v1/me/library/artists?limit=\(pageSize)&include=catalog"
            case .playlists: base = "/v1/me/library/playlists?limit=\(pageSize)"
            case .recentlyAdded: return "/v1/me/library/recently-added?limit=\(pageSize)"
        }
        guard withSort, !availableSorts.isEmpty, !serverSortUnsupported else { return base }
        return base + "&sort=\(sort.apiValue)"
    }

    func loadIfNeeded() async {
        if items.isEmpty { await reload() }
    }

    func reload() async {
        guard let api = await AppleMusicAPI.current() else { return }
        generation += 1
        let current = generation
        if items.isEmpty { phase = .loading }

        do {
            var page: AppleMusicAPI.Page
            do {
                page = try await api.page(path(withSort: true))
            } catch {
                // Older API / Cider builds reject `sort` — fall back to sorting on the phone.
                guard !availableSorts.isEmpty, !serverSortUnsupported else { throw error }
                serverSortUnsupported = true
                page = try await api.page(path(withSort: false))
            }
            guard current == generation else { return }
            items = arrange(page.items)
            next = page.next
            phase = items.isEmpty ? .empty : .loaded
        } catch {
            guard current == generation else { return }
            if items.isEmpty { phase = .from(error) }
        }
    }

    func loadMore(after item: MediaItem) async {
        guard let next, !isLoadingMore, phase == .loaded,
              let index = items.firstIndex(of: item), index >= items.count - 10,
              let api = await AppleMusicAPI.current() else { return }

        isLoadingMore = true
        defer { isLoadingMore = false }
        let current = generation

        guard let page = try? await api.page(AppleMusicAPI.nextPath(next, keeping: pageSize)), current == generation else { return }
        let known = Set(items.map(\.id))
        items = arrange(items + page.items.filter { !known.contains($0.id) })
        self.next = page.next
    }

    /// Client-side ordering, only needed when the server ignored our sort.
    private func arrange(_ list: [MediaItem]) -> [MediaItem] {
        guard serverSortUnsupported, !availableSorts.isEmpty else { return list }
        switch sort {
            case .title:
                return list.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
            case .artist:
                return list.sorted {
                    let order = $0.artistName.localizedStandardCompare($1.artistName)
                    return order == .orderedSame ? $0.title.localizedStandardCompare($1.title) == .orderedAscending : order == .orderedAscending
                }
            case .dateAdded:
                return list.sorted { ($0.dateAdded ?? "") > ($1.dateAdded ?? "") }
        }
    }
}

struct LibrarySectionView: View {
    let section: LibrarySection

    @StateObject private var model: LibraryListModel
    @State private var query = ""
    @State private var results: [MediaItem] = []
    @State private var isSearching = false

    init(section: LibrarySection) {
        self.section = section
        _model = StateObject(wrappedValue: LibraryListModel(section: section))
    }

    private var trimmedQuery: String { query.trimmingCharacters(in: .whitespaces) }

    var body: some View {
        ScrollView {
            if trimmedQuery.isEmpty {
                content(model.items, paginated: true)
            } else if isSearching && results.isEmpty {
                LoadingStateView()
            } else if results.isEmpty {
                ContentUnavailableView.search(text: trimmedQuery)
                    .padding(.top, 40)
            } else {
                content(results, paginated: false)
            }
        }
        .navigationTitle(section.title)
        .navigationBarTitleDisplayMode(.large)
        .searchable(text: $query, prompt: "Search \(section.title)")
        .toolbar {
            if !model.availableSorts.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Picker("Sort By", selection: $model.sort) {
                            ForEach(model.availableSorts) { sort in
                                Text(sort.label).tag(sort)
                            }
                        }
                    } label: {
                        Image(systemName: "arrow.up.arrow.down")
                    }
                    .onChange(of: model.sort) { _, _ in Haptics.selection() }
                }
            }
        }
        .task { await model.loadIfNeeded() }
        .refreshable { await model.reload() }
        .task(id: trimmedQuery) { await search() }
    }

    @ViewBuilder
    private func content(_ items: [MediaItem], paginated: Bool) -> some View {
        if paginated {
            switch model.phase {
                case .loading:
                    LoadingStateView()
                case .failed(let message):
                    ErrorStateView(message: message) { Task { await model.reload() } }
                case .empty:
                    ContentUnavailableView("No \(section.title.lowercased()) yet", systemImage: section.symbol, description: Text("Things you add to your Apple Music library show up here."))
                        .padding(.top, 40)
                case .loaded:
                    list(items, paginated: true)
            }
        } else {
            list(items, paginated: false)
        }
    }

    @ViewBuilder
    private func list(_ items: [MediaItem], paginated: Bool) -> some View {
        switch section {
            case .songs:
                LazyVStack(spacing: 0) {
                    ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                        TrackRow(item: item) {
                            MediaActions.play(tracks: items, startingAt: index, in: nil)
                        }
                        .onAppear { if paginated { Task { await model.loadMore(after: item) } } }
                        Divider().padding(.leading, 58)
                    }
                }
                .padding(.horizontal)
            case .artists:
                LazyVStack(spacing: 0) {
                    ForEach(items) { item in
                        ArtistRow(item: item)
                            .onAppear { if paginated { Task { await model.loadMore(after: item) } } }
                        Divider().padding(.leading, 72)
                    }
                }
                .padding(.horizontal)
            default:
                MediaGrid(items: items) { item in
                    if paginated { Task { await model.loadMore(after: item) } }
                }
                .padding(.top, 8)
        }

        if paginated && model.isLoadingMore {
            ProgressView().padding()
        }
    }

    private func search() async {
        let term = trimmedQuery
        guard !term.isEmpty else {
            results = []
            isSearching = false
            return
        }
        isSearching = true
        try? await Task.sleep(for: .milliseconds(300))
        guard !Task.isCancelled, let api = await AppleMusicAPI.current() else { return }
        let found = (try? await api.librarySearch(term, types: model.searchTypes, limit: 25)) ?? [:]
        guard !Task.isCancelled else { return }
        results = model.searchTypes.flatMap { found[$0] ?? [] }
        isSearching = false
    }
}

struct ArtistRow: View {
    let item: MediaItem

    var body: some View {
        Button {
            openMedia(item)
        } label: {
            HStack(spacing: 14) {
                ArtworkView(url: item.artworkURL(160), isCircle: true, symbol: "music.microphone")
                    .frame(width: 56, height: 56)
                Text(item.title)
                    .font(.body.weight(.medium))
                    .foregroundStyle(.primary)
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.footnote.bold())
                    .foregroundStyle(.tertiary)
            }
            .padding(.vertical, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            MediaMenuItems(item: item)
        }
    }
}
