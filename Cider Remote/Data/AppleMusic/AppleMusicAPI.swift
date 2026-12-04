// Every Apple Music request goes through Cider (`amapi/run-v3`) using the
// account signed in on the PC — no MusicKit / developer token needed here.

import Foundation

struct AppleMusicAPI {
    let device: Device
    let storefront: String

    /// API for the PC currently being controlled.
    @MainActor
    static func current() async -> AppleMusicAPI? {
        guard let device = PlaybackController.shared.device else { return nil }
        let storefront = await PlaybackController.shared.storefront()
        return AppleMusicAPI(device: device, storefront: storefront)
    }

    struct Page {
        var items: [MediaItem]
        var next: String?
    }

    struct Shelf: Identifiable {
        let id: String
        let title: String
        let items: [MediaItem]
    }

    enum APIError: LocalizedError {
        case apple(String)
        case unsupported

        var errorDescription: String? {
            switch self {
                case .apple(let message): message
                case .unsupported: "Cider on your PC couldn't do that."
            }
        }
    }

    // MARK: - Core

    /// Returns the raw Apple Music response object ({ data, next, results, meta… }).
    func get(_ path: String) async throws -> [String: Any] {
        let raw = try await device.sendRequest(endpoint: "amapi/run-v3", method: "POST", body: ["path": path], version: "v1")
        return try Self.unwrap(raw)
    }

    /// Write requests (library, ratings, playlists). Cider forwards `fetchOptions`
    /// to MusicKit on recent versions; older ones only support GET.
    func send(_ path: String, method: String, json: [String: Any]? = nil) async throws {
        var fetchOptions: [String: Any] = ["method": method]
        if let json, let data = try? JSONSerialization.data(withJSONObject: json), let text = String(data: data, encoding: .utf8) {
            fetchOptions["body"] = text
        }
        let raw = try await device.sendRequest(
            endpoint: "amapi/run-v3",
            method: "POST",
            body: ["path": path, "fetchOptions": fetchOptions, "options": ["fetchOptions": fetchOptions]],
            version: "v1"
        )
        if let dict = raw as? [String: Any], let errors = dict["errors"] as? [[String: Any]], !errors.isEmpty {
            throw APIError.apple(errors.first?["title"] as? String ?? "Apple Music error")
        }
    }

    private static func unwrap(_ raw: Any) throws -> [String: Any] {
        if let array = raw as? [[String: Any]] {
            return ["data": array]
        }
        guard let dict = raw as? [String: Any] else { throw NetworkError.invalidResponse }

        // Cider wraps the Apple Music response in { data: <response> } (v1),
        // while v2 clients already get <response>. Apple's own `data` is always an array.
        let response = (dict["data"] as? [String: Any]) ?? dict

        if let errors = response["errors"] as? [[String: Any]], !errors.isEmpty {
            let title = errors.first?["detail"] as? String ?? errors.first?["title"] as? String ?? "Apple Music error"
            throw APIError.apple(title)
        }
        return response
    }

    func page(_ path: String) async throws -> Page {
        let response = try await get(path)
        return Page(items: MediaItem.list(response["data"]), next: response["next"] as? String)
    }

    /// First resource of a response, plus the raw dictionary for relationships / views.
    func resource(_ path: String) async throws -> (item: MediaItem, raw: [String: Any]) {
        let response = try await get(path)
        guard let raw = (response["data"] as? [[String: Any]])?.first, let item = MediaItem(resource: raw) else {
            throw NetworkError.decodingError
        }
        return (item, raw)
    }

    static func encode(_ term: String) -> String {
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "&+=?#/")
        return term.addingPercentEncoding(withAllowedCharacters: allowed) ?? term
    }

    /// Next-page path, making sure the original query options are kept.
    static func nextPath(_ next: String, keeping limit: Int) -> String {
        next.contains("limit=") ? next : next + (next.contains("?") ? "&" : "?") + "limit=\(limit)"
    }

    // MARK: - Home

    func recentlyPlayed() async throws -> [MediaItem] {
        try await page("/v1/me/recent/played?limit=10").items
    }

    func recentlyPlayedTracks() async throws -> [MediaItem] {
        try await page("/v1/me/recent/played/tracks?limit=20&types=songs,library-songs").items
    }

    func heavyRotation() async throws -> [MediaItem] {
        try await page("/v1/me/history/heavy-rotation?limit=10").items
    }

    func recentlyAdded(limit: Int = 10) async throws -> [MediaItem] {
        try await page("/v1/me/library/recently-added?limit=\(limit)").items
    }

    /// Personal recommendations ("Made for You", mixes…), one shelf each.
    func recommendations() async throws -> [Shelf] {
        let response = try await get("/v1/me/recommendations?limit=10")
        let recs = response["data"] as? [[String: Any]] ?? []
        return recs.compactMap { rec in
            let attributes = rec["attributes"] as? [String: Any] ?? [:]
            let title = (attributes["title"] as? [String: Any])?["stringForDisplay"] as? String ?? "For You"
            let contents = ((rec["relationships"] as? [String: Any])?["contents"] as? [String: Any])?["data"]
            let items = MediaItem.list(contents)
            guard !items.isEmpty else { return nil }
            return Shelf(id: rec["id"] as? String ?? title, title: title, items: items)
        }
    }

    // MARK: - Browse & Radio

    func charts() async throws -> [Shelf] {
        let response = try await get("/v1/catalog/\(storefront)/charts?types=songs,albums,playlists&limit=25")
        let results = response["results"] as? [String: Any] ?? [:]
        var shelves: [Shelf] = []
        for key in ["playlists", "albums", "songs"] {
            for chart in results[key] as? [[String: Any]] ?? [] {
                let items = MediaItem.list(chart["data"])
                guard !items.isEmpty else { continue }
                let name = chart["name"] as? String ?? key.capitalized
                shelves.append(Shelf(id: "\(key)-\(chart["chart"] as? String ?? name)", title: name, items: items))
            }
        }
        return shelves
    }

    func radioStations() async throws -> [Shelf] {
        var shelves: [Shelf] = []
        if let personal = try? await page("/v1/catalog/\(storefront)/stations?filter[identity]=personal").items, !personal.isEmpty {
            shelves.append(Shelf(id: "personal", title: "Your Station", items: personal))
        }
        if let live = try? await page("/v1/catalog/\(storefront)/stations?filter[featured]=apple-music-live-radio").items, !live.isEmpty {
            shelves.append(Shelf(id: "live", title: "Apple Music Live Radio", items: live))
        }
        if let recent = try? await page("/v1/me/recent/radio-stations?limit=10").items, !recent.isEmpty {
            shelves.append(Shelf(id: "recent", title: "Recently Played Stations", items: recent))
        }
        if shelves.isEmpty { throw APIError.apple("No radio stations available") }
        return shelves
    }

    // MARK: - Library

    func librarySearch(_ term: String, types: [String], limit: Int = 25) async throws -> [String: [MediaItem]] {
        let path = "/v1/me/library/search?term=\(Self.encode(term))&types=\(types.joined(separator: ","))&limit=\(limit)"
        let response = try await get(path)
        let results = response["results"] as? [String: Any] ?? [:]
        var output: [String: [MediaItem]] = [:]
        for (key, value) in results {
            output[key] = MediaItem.list((value as? [String: Any])?["data"])
        }
        return output
    }

    /// Library playlists the user can add songs to.
    func editablePlaylists() async throws -> [MediaItem] {
        var items: [MediaItem] = []
        var path: String? = "/v1/me/library/playlists?limit=100"
        var pages = 0
        while let current = path, pages < 5 {
            let result = try await page(current)
            items += result.items
            path = result.next.map { Self.nextPath($0, keeping: 100) }
            pages += 1
        }
        return items.filter(\.canEdit)
    }

    // MARK: - Detail pages

    /// Album with all tracks (follows track pagination).
    func album(_ seed: MediaItem) async throws -> (album: MediaItem, tracks: [MediaItem], video: URL?) {
        let path = seed.isLibrary
            ? "/v1/me/library/albums/\(seed.id)?include=tracks,artists"
            : "/v1/catalog/\(storefront)/albums/\(seed.id)?include=tracks,artists&extend=editorialVideo"
        let (album, raw) = try await resource(path)
        var tracks = try await relatedTracks(raw)

        // Library albums: catalog twin gives audio traits / animated cover.
        var video = Self.squareVideo(raw)
        var traitsAlbum = album
        if seed.isLibrary, let catalog = try? await resource("/v1/me/library/albums/\(seed.id)/catalog?extend=editorialVideo") {
            traitsAlbum = catalog.item
            video = Self.squareVideo(catalog.raw)
        }
        if tracks.isEmpty, seed.isLibrary {
            tracks = (try? await page("/v1/me/library/albums/\(seed.id)/tracks?limit=100").items) ?? []
        }
        return (traitsAlbum.audioTraits.isEmpty ? album : album.withTraits(traitsAlbum.audioTraits), tracks, video)
    }

    func playlist(_ seed: MediaItem) async throws -> (playlist: MediaItem, tracks: [MediaItem]) {
        let path = seed.isLibrary
            ? "/v1/me/library/playlists/\(seed.id)?include=tracks"
            : "/v1/catalog/\(storefront)/playlists/\(seed.id)?include=tracks"
        let (playlist, raw) = try await resource(path)
        var tracks = try await relatedTracks(raw)
        if tracks.isEmpty {
            let tracksPath = seed.isLibrary
                ? "/v1/me/library/playlists/\(seed.id)/tracks?limit=100"
                : "/v1/catalog/\(storefront)/playlists/\(seed.id)/tracks?limit=100"
            tracks = (try? await allPages(from: tracksPath, limit: 100, maxPages: 10)) ?? []
        }
        return (playlist, tracks)
    }

    struct ArtistPage {
        var artist: MediaItem
        var sections: [Shelf]
        var topSongs: [MediaItem]
    }

    func artist(_ seed: MediaItem) async throws -> ArtistPage {
        var catalogID: String? = seed.isLibrary ? nil : seed.id

        if seed.isLibrary {
            if let (_, raw) = try? await resource("/v1/me/library/artists/\(seed.id)?include=catalog"),
               let catalog = ((raw["relationships"] as? [String: Any])?["catalog"] as? [String: Any])?["data"] as? [[String: Any]] {
                catalogID = catalog.first?["id"] as? String
            }
        }

        guard let catalogID else {
            // Library-only artist: show their albums from the library.
            let albums = try await page("/v1/me/library/artists/\(seed.id)/albums?limit=100").items
            return ArtistPage(artist: seed, sections: [Shelf(id: "albums", title: "Albums", items: albums)], topSongs: [])
        }

        let views = "top-songs,full-albums,singles,latest-release,appears-on,similar-artists"
        let (artist, raw) = try await resource("/v1/catalog/\(storefront)/artists/\(catalogID)?views=\(views)&extend=editorialArtwork,artistBio")
        let rawViews = raw["views"] as? [String: Any] ?? [:]

        func view(_ key: String) -> [MediaItem] {
            MediaItem.list((rawViews[key] as? [String: Any])?["data"])
        }
        func title(_ key: String, _ fallback: String) -> String {
            ((rawViews[key] as? [String: Any])?["attributes"] as? [String: Any])?["title"] as? String ?? fallback
        }

        var sections: [Shelf] = []
        for (key, fallback) in [("latest-release", "Latest Release"), ("full-albums", "Albums"), ("singles", "Singles & EPs"), ("appears-on", "Appears On"), ("similar-artists", "Similar Artists")] {
            let items = view(key)
            if !items.isEmpty {
                sections.append(Shelf(id: key, title: title(key, fallback), items: items))
            }
        }
        return ArtistPage(artist: artist, sections: sections, topSongs: view("top-songs"))
    }

    /// Album and artist for a song, for "Go to Album / Artist".
    func relations(ofSong song: MediaItem) async -> (album: MediaItem?, artist: MediaItem?) {
        if song.isLibrary {
            let album = try? await page("/v1/me/library/songs/\(song.id)/albums").items.first
            let artist = try? await page("/v1/me/library/songs/\(song.id)/artists").items.first
            if album != nil || artist != nil { return (album, artist) }
        }
        guard let catalogID = song.catalogID else { return (nil, nil) }
        guard let (_, raw) = try? await resource("/v1/catalog/\(storefront)/songs/\(catalogID)?include=albums,artists") else { return (nil, nil) }
        let relationships = raw["relationships"] as? [String: Any]
        let album = MediaItem.list((relationships?["albums"] as? [String: Any])?["data"]).first
        let artist = MediaItem.list((relationships?["artists"] as? [String: Any])?["data"]).first
        return (album, artist)
    }

    func artist(ofAlbum album: MediaItem) async -> MediaItem? {
        let path = album.isLibrary
            ? "/v1/me/library/albums/\(album.id)/artists"
            : "/v1/catalog/\(storefront)/albums/\(album.id)/artists"
        return try? await page(path).items.first
    }

    // MARK: - Search

    struct SearchResults {
        var top: [MediaItem] = []
        var songs: [MediaItem] = []
        var albums: [MediaItem] = []
        var artists: [MediaItem] = []
        var playlists: [MediaItem] = []

        var isEmpty: Bool { top.isEmpty && songs.isEmpty && albums.isEmpty && artists.isEmpty && playlists.isEmpty }
    }

    func searchCatalog(_ term: String) async throws -> SearchResults {
        let path = "/v1/catalog/\(storefront)/search?term=\(Self.encode(term))&types=songs,albums,artists,playlists&limit=25&with=topResults"
        let response = try await get(path)
        let results = response["results"] as? [String: Any] ?? [:]
        func list(_ key: String) -> [MediaItem] { MediaItem.list((results[key] as? [String: Any])?["data"]) }

        var output = SearchResults(top: list("top"), songs: list("songs"), albums: list("albums"), artists: list("artists"), playlists: list("playlists"))
        if output.top.isEmpty {
            output.top = Array(output.artists.prefix(2) + output.songs.prefix(4) + output.albums.prefix(3) + output.playlists.prefix(2))
        }
        return output
    }

    func searchLibrary(_ term: String) async throws -> SearchResults {
        let results = try await librarySearch(term, types: ["library-songs", "library-albums", "library-artists", "library-playlists"])
        var output = SearchResults(
            songs: results["library-songs"] ?? [],
            albums: results["library-albums"] ?? [],
            artists: results["library-artists"] ?? [],
            playlists: results["library-playlists"] ?? []
        )
        output.top = Array(output.artists.prefix(2) + output.songs.prefix(4) + output.albums.prefix(3) + output.playlists.prefix(2))
        return output
    }

    func suggestions(_ term: String) async -> [String] {
        let path = "/v1/catalog/\(storefront)/search/suggestions?term=\(Self.encode(term))&kinds=terms&limit=8"
        guard let response = try? await get(path) else { return [] }
        let list = (response["results"] as? [String: Any])?["suggestions"] as? [[String: Any]] ?? []
        return list.compactMap { ($0["searchTerm"] as? String) ?? ($0["displayTerm"] as? String) }
    }

    // MARK: - Library changes (best effort, see `send`)

    func addToLibrary(_ item: MediaItem) async throws {
        guard let catalogID = item.catalogID else { throw APIError.unsupported }
        try await send("/v1/me/library?ids[\(item.kind.apiType)]=\(catalogID)", method: "POST")
    }

    func removeFromLibrary(_ item: MediaItem) async throws {
        guard item.isLibrary else { throw APIError.unsupported }
        try await send("/v1/me/library/\(item.kind.apiType)/\(item.id)", method: "DELETE")
    }

    /// 1 = love, -1 = dislike.
    func rate(_ item: MediaItem, value: Int) async throws {
        let type = item.isLibrary ? "library-\(item.kind.apiType)" : item.kind.apiType
        try await send("/v1/me/ratings/\(type)/\(item.id)", method: "PUT", json: ["type": "rating", "attributes": ["value": value]])
    }

    func add(_ item: MediaItem, toPlaylist playlist: MediaItem) async throws {
        let type = item.isLibrary ? "library-songs" : "songs"
        try await send("/v1/me/library/playlists/\(playlist.id)/tracks", method: "POST", json: ["data": [["id": item.id, "type": type]]])
    }

    // MARK: - Helpers

    private func relatedTracks(_ raw: [String: Any]) async throws -> [MediaItem] {
        guard let tracks = (raw["relationships"] as? [String: Any])?["tracks"] as? [String: Any] else { return [] }
        var items = MediaItem.list(tracks["data"])
        if let next = tracks["next"] as? String {
            items += (try? await allPages(from: Self.nextPath(next, keeping: 100), limit: 100, maxPages: 10)) ?? []
        }
        return items
    }

    func allPages(from path: String, limit: Int, maxPages: Int) async throws -> [MediaItem] {
        var items: [MediaItem] = []
        var current: String? = path
        var count = 0
        while let p = current, count < maxPages {
            let result = try await page(p)
            items += result.items
            current = result.next.map { Self.nextPath($0, keeping: limit) }
            count += 1
        }
        return items
    }

    private static func squareVideo(_ raw: [String: Any]) -> URL? {
        let attributes = raw["attributes"] as? [String: Any]
        guard let videos = attributes?["editorialVideo"] as? [String: Any] else { return nil }
        for key in [LibraryAlbum.AnimatedCover.square.rawValue, "motionSquareVideo1x1"] {
            if let video = (videos[key] as? [String: Any])?["video"] as? String, let url = URL(string: video) {
                return url
            }
        }
        return nil
    }
}

extension MediaItem {
    /// Copy with audio traits taken from the catalog version.
    func withTraits(_ traits: [String]) -> MediaItem {
        var copy = self
        copy.audioTraits = traits
        return copy
    }
}
