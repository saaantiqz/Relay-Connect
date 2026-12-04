// Browse (top charts) and Radio (your station + Apple Music live radio).

import SwiftUI

/// Loads a list of shelves with a shared loading / error flow.
@MainActor
final class ShelvesModel: ObservableObject {
    @Published private(set) var shelves: [AppleMusicAPI.Shelf] = []
    @Published private(set) var phase: LoadPhase = .loading

    private let loader: (AppleMusicAPI) async throws -> [AppleMusicAPI.Shelf]

    init(loader: @escaping (AppleMusicAPI) async throws -> [AppleMusicAPI.Shelf]) {
        self.loader = loader
    }

    func load() async {
        guard let api = await AppleMusicAPI.current() else { return }
        if shelves.isEmpty { phase = .loading }
        do {
            let result = try await loader(api)
            withAnimation {
                shelves = result
                phase = result.isEmpty ? .empty : .loaded
            }
        } catch {
            if shelves.isEmpty { phase = .from(error) }
        }
    }
}

struct ShelvesScreen: View {
    let title: String
    let emptySymbol: String
    @ObservedObject var model: ShelvesModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 30) {
                switch model.phase {
                    case .loading:
                        LoadingStateView()
                    case .failed(let message):
                        ErrorStateView(message: message) { Task { await model.load() } }
                    case .empty:
                        ContentUnavailableView("Nothing here right now", systemImage: emptySymbol)
                    case .loaded:
                        ForEach(model.shelves) { shelf in
                            ShelfView(title: shelf.title, items: shelf.items)
                        }
                }
            }
            .padding(.vertical)
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.large)
        .deviceToolbar()
        .refreshable { await model.load() }
        .task {
            if model.shelves.isEmpty { await model.load() }
        }
    }
}

struct BrowseView: View {
    @StateObject private var model = ShelvesModel { api in try await api.charts() }

    var body: some View {
        RequiresDevice { _ in
            ShelvesScreen(title: "Browse", emptySymbol: "square.grid.2x2", model: model)
        }
    }
}

struct RadioView: View {
    @StateObject private var model = ShelvesModel { api in try await api.radioStations() }

    var body: some View {
        RequiresDevice { _ in
            ShelvesScreen(title: "Radio", emptySymbol: "dot.radiowaves.left.and.right", model: model)
        }
    }
}
