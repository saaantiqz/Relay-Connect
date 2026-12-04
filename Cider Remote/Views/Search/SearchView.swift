// Search Apple Music or your library. Debounced typing, suggestions,
// recent searches and Top / Songs / Albums / Artists / Playlists segments.

import SwiftUI

@MainActor
final class SearchModel: ObservableObject {
    enum Scope: String, CaseIterable, Identifiable {
        case catalog, library
        var id: String { rawValue }
        var title: String { self == .catalog ? "Apple Music" : "Your Library" }
    }

    enum Segment: String, CaseIterable, Identifiable {
        case top, songs, albums, artists, playlists
        var id: String { rawValue }
        var title: String {
            switch self {
                case .top: "Top"
                case .songs: "Songs"
                case .albums: "Albums"
                case .artists: "Artists"
                case .playlists: "Playlists"
            }
        }
    }

    @Published var query = ""
    @Published var scope: Scope = .catalog
    @Published var segment: Segment = .top
    @Published private(set) var results = AppleMusicAPI.SearchResults()
    @Published private(set) var suggestions: [String] = []
    @Published private(set) var phase: LoadPhase = .empty
    @Published private(set) var recents: [String] = []

    private static let recentsKey = "recentSearches"

    init() {
        recents = UserDefaults.standard.stringArray(forKey: Self.recentsKey) ?? []
    }

    var trimmed: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    func items(for segment: Segment) -> [MediaItem] {
        switch segment {
            case .top: results.top
            case .songs: results.songs
            case .albums: results.albums
            case .artists: results.artists
            case .playlists: results.playlists
        }
    }

    /// Runs after a 300 ms pause in typing (the caller's task is cancelled on each keystroke).
    func search() async {
        let term = trimmed
        guard !term.isEmpty else {
            results = .init()
            suggestions = []
            phase = .empty
            return
        }

        try? await Task.sleep(for: .milliseconds(300))
        guard !Task.isCancelled, let api = await AppleMusicAPI.current() else { return }

        if results.isEmpty { phase = .loading }

        if scope == .catalog {
            let list = await api.suggestions(term)
            if !Task.isCancelled { suggestions = Array(list.filter { $0.lowercased() != term.lowercased() }.prefix(4)) }
        } else {
            suggestions = []
        }

        do {
            let found: AppleMusicAPI.SearchResults
            if scope == .catalog {
                found = try await api.searchCatalog(term)
            } else {
                found = try await api.searchLibrary(term)
            }
            guard !Task.isCancelled else { return }
            withAnimation(.easeInOut(duration: 0.2)) {
                results = found
                phase = found.isEmpty ? .empty : .loaded
            }
        } catch {
            guard !Task.isCancelled else { return }
            phase = .from(error)
        }
    }

    func remember(_ term: String? = nil) {
        let value = (term ?? trimmed).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return }
        recents.removeAll { $0.caseInsensitiveCompare(value) == .orderedSame }
        recents.insert(value, at: 0)
        recents = Array(recents.prefix(15))
        UserDefaults.standard.set(recents, forKey: Self.recentsKey)
    }

    func clearRecents() {
        recents = []
        UserDefaults.standard.removeObject(forKey: Self.recentsKey)
    }
}

struct SearchView: View {
    @StateObject private var model = SearchModel()

    var body: some View {
        RequiresDevice { _ in
            SearchContent(model: model)
        }
        .navigationTitle("Search")
        .navigationBarTitleDisplayMode(.large)
        .deviceToolbar()
        .searchable(text: $model.query, prompt: model.scope == .catalog ? "Artists, songs, albums" : "Search your library")
        .searchScopes($model.scope) {
            ForEach(SearchModel.Scope.allCases) { scope in
                Text(scope.title).tag(scope)
            }
        }
        .onSubmit(of: .search) {
            model.remember()
        }
        .task(id: "\(model.trimmed)|\(model.scope.rawValue)") {
            await model.search()
        }
    }
}

private struct SearchContent: View {
    @ObservedObject var model: SearchModel

    var body: some View {
        ScrollView {
            if model.trimmed.isEmpty {
                recentSearches
            } else {
                VStack(alignment: .leading, spacing: 14) {
                    if !model.suggestions.isEmpty {
                        suggestionChips
                    }

                    Picker("Results", selection: $model.segment) {
                        ForEach(SearchModel.Segment.allCases) { segment in
                            Text(segment.title).tag(segment)
                        }
                    }
                    .pickerStyle(.segmented)
                    .padding(.horizontal)

                    switch model.phase {
                        case .loading:
                            LoadingStateView()
                        case .failed(let message):
                            ErrorStateView(message: message) { Task { await model.search() } }
                        case .empty:
                            ContentUnavailableView.search(text: model.trimmed)
                                .padding(.top, 30)
                        case .loaded:
                            results(model.items(for: model.segment))
                    }
                }
                .padding(.top, 6)
            }
        }
        .scrollDismissesKeyboard(.immediately)
        .onChange(of: model.segment) { _, _ in Haptics.selection() }
    }

    // MARK: Empty query

    @ViewBuilder
    private var recentSearches: some View {
        if model.recents.isEmpty {
            ContentUnavailableView {
                Label("Search", systemImage: "magnifyingglass")
            } description: {
                Text(model.scope == .catalog ? "Find songs, albums, artists and playlists on Apple Music. Tap anything to play it on your PC." : "Search everything in your library.")
            }
            .padding(.top, 60)
        } else {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text("Recent Searches")
                        .font(.title3.bold())
                    Spacer()
                    Button("Clear") {
                        Haptics.light()
                        withAnimation { model.clearRecents() }
                    }
                    .foregroundStyle(Color.cider)
                }
                .padding(.bottom, 8)

                ForEach(model.recents, id: \.self) { term in
                    Button {
                        Haptics.light()
                        model.query = term
                        model.remember(term)
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "clock.arrow.circlepath")
                                .foregroundStyle(.secondary)
                            Text(term)
                                .foregroundStyle(.primary)
                            Spacer()
                            Image(systemName: "arrow.up.left")
                                .font(.footnote)
                                .foregroundStyle(.tertiary)
                        }
                        .padding(.vertical, 12)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    Divider()
                }
            }
            .padding()
        }
    }

    private var suggestionChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(model.suggestions, id: \.self) { suggestion in
                    Button {
                        Haptics.light()
                        model.query = suggestion
                        model.remember(suggestion)
                    } label: {
                        Label(suggestion, systemImage: "magnifyingglass")
                            .font(.subheadline)
                            .lineLimit(1)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                    }
                    .buttonStyle(.glass)
                }
            }
            .padding(.horizontal)
        }
    }

    // MARK: Results

    @ViewBuilder
    private func results(_ items: [MediaItem]) -> some View {
        if items.isEmpty {
            ContentUnavailableView("No \(model.segment.title.lowercased())", systemImage: "magnifyingglass", description: Text("Try another tab or a different search."))
                .padding(.top, 30)
        } else {
            switch model.segment {
                case .albums, .playlists:
                    MediaGrid(items: items)
                        .simultaneousGesture(TapGesture().onEnded { model.remember() })
                default:
                    LazyVStack(spacing: 0) {
                        ForEach(items) { item in
                            SearchResultRow(item: item) { model.remember() }
                            Divider().padding(.leading, 70)
                        }
                    }
                    .padding(.horizontal)
            }
        }
    }
}

/// Mixed-type result row (songs, albums, artists, playlists).
private struct SearchResultRow: View {
    let item: MediaItem
    let onOpen: () -> Void

    var body: some View {
        if item.kind == .song {
            TrackRow(item: item, showAlbum: true) {
                onOpen()
                MediaActions.play(item)
            }
        } else {
            Button {
                onOpen()
                openMedia(item)
            } label: {
                HStack(spacing: 12) {
                    ArtworkView(url: item.artworkURL(160), cornerRadius: 8, isCircle: item.kind == .artist)
                        .frame(width: 56, height: 56)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.title)
                            .font(.body.weight(.medium))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        Text(kindLabel)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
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

    private var kindLabel: String {
        switch item.kind {
            case .album: "Album · \(item.artistName)"
            case .playlist: "Playlist · \(item.subtitle)"
            case .artist: "Artist"
            case .station: "Station"
            default: item.subtitle
        }
    }
}
