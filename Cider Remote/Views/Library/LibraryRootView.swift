// iPhone "Library" tab: section list + recently added grid.

import SwiftUI

struct LibraryRootView: View {
    var body: some View {
        RequiresDevice { _ in
            LibraryRootContent()
        }
        .navigationTitle("Library")
        .navigationBarTitleDisplayMode(.large)
        .deviceToolbar()
    }
}

private struct LibraryRootContent: View {
    @StateObject private var recent = LibraryListModel(section: .recentlyAdded)

    private let sections: [LibrarySection] = [.playlists, .albums, .artists, .songs]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                VStack(spacing: 0) {
                    ForEach(sections) { section in
                        NavigationLink(value: Route.section(section)) {
                            row(section)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal)
                .padding(.bottom, 26)

                NavigationLink(value: Route.section(.recentlyAdded)) {
                    HStack(spacing: 4) {
                        Text("Recently Added")
                            .font(.title2.bold())
                        Image(systemName: "chevron.right")
                            .font(.headline)
                            .foregroundStyle(.secondary)
                    }
                    .foregroundStyle(.primary)
                }
                .buttonStyle(.plain)
                .padding(.horizontal)
                .padding(.bottom, 12)

                switch recent.phase {
                    case .loading:
                        LoadingStateView()
                    case .failed(let message):
                        ErrorStateView(message: message) { Task { await recent.reload() } }
                    case .empty:
                        ContentUnavailableView("Nothing added yet", systemImage: "clock", description: Text("Albums and playlists you add show up here."))
                    case .loaded:
                        MediaGrid(items: recent.items) { item in
                            Task { await recent.loadMore(after: item) }
                        }
                }
            }
        }
        .task { await recent.loadIfNeeded() }
        .refreshable {
            await recent.reload()
            await LibraryCache.shared.refresh(force: true)
        }
    }

    private func row(_ section: LibrarySection) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                Image(systemName: section.symbol)
                    .font(.title3)
                    .foregroundStyle(Color.cider)
                    .frame(width: 30)

                Text(section.title)
                    .font(.title3)

                Spacer()

                Image(systemName: "chevron.right")
                    .font(.footnote.bold())
                    .foregroundStyle(.tertiary)
            }
            .padding(.vertical, 12)
            .contentShape(Rectangle())

            Divider()
                .padding(.leading, 44)
        }
    }
}
