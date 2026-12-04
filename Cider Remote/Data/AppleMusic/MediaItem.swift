// One model for every Apple Music resource the app shows:
// catalog + library songs, albums, playlists, artists and stations.
// Built only from safe optional reads — missing fields never crash.

import Foundation

struct MediaItem: Identifiable, Hashable {
    enum Kind: String {
        case song, album, playlist, artist, station, musicVideo, unknown

        /// Plural Apple Music API type name, e.g. "songs".
        var apiType: String {
            switch self {
                case .song: "songs"
                case .album: "albums"
                case .playlist: "playlists"
                case .artist: "artists"
                case .station: "stations"
                case .musicVideo: "music-videos"
                case .unknown: "songs"
            }
        }
    }

    let id: String
    /// Raw API type, e.g. "library-songs" or "albums".
    let type: String
    let kind: Kind
    let isLibrary: Bool

    let title: String
    let artistName: String
    let albumName: String
    let curatorName: String
    let artworkTemplate: String?
    let href: String?
    let url: URL?

    /// From `playParams`: what Cider/MusicKit needs to queue the item.
    let playID: String?
    let playKind: String?
    let catalogID: String?

    let durationMs: Double?
    let trackNumber: Int?
    let discNumber: Int?
    let trackCount: Int?
    var audioTraits: [String]
    let isExplicit: Bool
    let releaseDate: String?
    let dateAdded: String?
    let editorialNote: String?
    let genre: String?
    let canEdit: Bool

    /// Related ids when the response included them.
    let albumRefID: String?
    let artistRefID: String?

    // MARK: Derived

    var subtitle: String {
        switch kind {
            case .playlist: curatorName.isEmpty ? (isLibrary ? "Playlist" : "Apple Music") : curatorName
            case .artist: "Artist"
            case .station: "Radio Station"
            default: artistName
        }
    }

    var isPlayable: Bool { playID != nil || href != nil }

    var durationText: String? {
        guard let durationMs, durationMs > 0 else { return nil }
        let total = Int(durationMs / 1000)
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    var releaseYear: String? {
        guard let releaseDate, releaseDate.count >= 4 else { return nil }
        return String(releaseDate.prefix(4))
    }

    var audioType: Track.AudioType { Track.AudioType.find(audioTraits) }

    func artworkURL(_ size: Int = 600) -> URL? {
        guard let artworkTemplate, !artworkTemplate.isEmpty else { return nil }
        let filled = artworkTemplate
            .replacingOccurrences(of: "{w}", with: "\(size)")
            .replacingOccurrences(of: "{h}", with: "\(size)")
            .replacingOccurrences(of: "{c}", with: "cc")
            .replacingOccurrences(of: "{f}", with: "jpg")
        return URL(string: filled)
    }

    // MARK: Hashable (identity only)

    static func == (lhs: MediaItem, rhs: MediaItem) -> Bool {
        lhs.id == rhs.id && lhs.type == rhs.type
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
        hasher.combine(type)
    }

    // MARK: Parsing

    init?(resource: [String: Any]) {
        guard let id = resource["id"] as? String, !id.isEmpty else { return nil }
        let type = resource["type"] as? String ?? ""
        let attributes = resource["attributes"] as? [String: Any] ?? [:]
        let playParams = attributes["playParams"] as? [String: Any]
        let relationships = resource["relationships"] as? [String: Any]

        self.id = id
        self.type = type
        self.isLibrary = type.hasPrefix("library-") || id.hasPrefix("i.") || id.hasPrefix("l.") || id.hasPrefix("p.") || id.hasPrefix("r.")
        self.kind = Self.kind(for: type)

        let name = attributes["name"] as? String ?? ""
        self.title = name.isEmpty ? "Unknown" : name
        self.artistName = attributes["artistName"] as? String ?? ""
        self.albumName = attributes["albumName"] as? String ?? ""
        self.curatorName = attributes["curatorName"] as? String ?? ""

        var artwork = (attributes["artwork"] as? [String: Any])?["url"] as? String
        if artwork == nil, let editorial = attributes["editorialArtwork"] as? [String: Any] {
            // Some artist / station resources only carry editorial artwork.
            for key in ["superHeroWide", "bannerUber", "storeFlowcase", "subscriptionHero"] {
                if let url = (editorial[key] as? [String: Any])?["url"] as? String {
                    artwork = url
                    break
                }
            }
        }
        if artwork == nil, let catalog = (relationships?["catalog"] as? [String: Any])?["data"] as? [[String: Any]],
           let catalogAttributes = catalog.first?["attributes"] as? [String: Any] {
            // Library artists have no artwork; the catalog twin does.
            artwork = (catalogAttributes["artwork"] as? [String: Any])?["url"] as? String
        }
        self.artworkTemplate = artwork

        self.href = resource["href"] as? String
        self.url = (attributes["url"] as? String).flatMap(URL.init(string:))

        self.playID = playParams?["id"] as? String
        self.playKind = playParams?["kind"] as? String
        self.catalogID = (playParams?["catalogId"] as? String) ?? (playParams?["reportingId"] as? String) ?? (type.hasPrefix("library-") ? nil : id)

        self.durationMs = JSON.double(attributes["durationInMillis"])
        self.trackNumber = JSON.int(attributes["trackNumber"])
        self.discNumber = JSON.int(attributes["discNumber"])
        self.trackCount = JSON.int(attributes["trackCount"])
        self.audioTraits = attributes["audioTraits"] as? [String] ?? []
        self.isExplicit = (attributes["contentRating"] as? String) == "explicit"
        self.releaseDate = attributes["releaseDate"] as? String
        self.dateAdded = attributes["dateAdded"] as? String
        self.genre = (attributes["genreNames"] as? [String])?.first
        self.canEdit = JSON.bool(attributes["canEdit"]) ?? false

        let notes = attributes["editorialNotes"] as? [String: Any]
        let description = attributes["description"] as? [String: Any]
        self.editorialNote = (notes?["short"] as? String) ?? (notes?["standard"] as? String) ?? (description?["short"] as? String) ?? (description?["standard"] as? String)

        self.albumRefID = ((relationships?["albums"] as? [String: Any])?["data"] as? [[String: Any]])?.first?["id"] as? String
        self.artistRefID = ((relationships?["artists"] as? [String: Any])?["data"] as? [[String: Any]])?.first?["id"] as? String
    }

    /// Lightweight placeholder used to open a detail page before it's loaded.
    init(seedID id: String, type: String, title: String, artistName: String = "", artworkTemplate: String? = nil) {
        self.id = id
        self.type = type
        self.kind = Self.kind(for: type)
        self.isLibrary = type.hasPrefix("library-")
        self.title = title
        self.artistName = artistName
        self.albumName = ""
        self.curatorName = ""
        self.artworkTemplate = artworkTemplate
        self.href = nil
        self.url = nil
        self.playID = nil
        self.playKind = nil
        self.catalogID = type.hasPrefix("library-") ? nil : id
        self.durationMs = nil
        self.trackNumber = nil
        self.discNumber = nil
        self.trackCount = nil
        self.audioTraits = []
        self.isExplicit = false
        self.releaseDate = nil
        self.dateAdded = nil
        self.editorialNote = nil
        self.genre = nil
        self.canEdit = false
        self.albumRefID = nil
        self.artistRefID = nil
    }

    private static func kind(for type: String) -> Kind {
        let base = type.replacingOccurrences(of: "library-", with: "")
        switch base {
            case "songs": return .song
            case "albums": return .album
            case "playlists": return .playlist
            case "artists": return .artist
            case "stations": return .station
            case "music-videos": return .musicVideo
            default: return .unknown
        }
    }

    /// Parses an array of resources, skipping anything unreadable.
    static func list(_ value: Any?) -> [MediaItem] {
        (value as? [[String: Any]] ?? []).compactMap(MediaItem.init(resource:))
    }
}
