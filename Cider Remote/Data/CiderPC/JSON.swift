// Safe readers for loosely-typed JSON from Cider and the Apple Music API.
// Apple Music responses often miss fields or change number/bool types,
// so never force-cast — go through these helpers instead.

import Foundation

enum JSON {
    static func bool(_ value: Any?) -> Bool? {
        switch value {
            case let b as Bool: return b
            case let i as Int: return i != 0
            case let d as Double: return d != 0
            case let s as String: return ["true", "1", "yes"].contains(s.lowercased())
            default: return nil
        }
    }

    static func int(_ value: Any?) -> Int? {
        switch value {
            case let i as Int: return i
            case let d as Double: return Int(d)
            case let s as String: return Int(s)
            default: return nil
        }
    }

    static func double(_ value: Any?) -> Double? {
        switch value {
            case let d as Double: return d
            case let i as Int: return Double(i)
            case let s as String: return Double(s)
            default: return nil
        }
    }

    /// Turns an Apple Music `artwork` object into a usable URL string.
    static func artworkURL(_ artwork: Any?, size: Int = 700) -> String? {
        guard let artwork = artwork as? [String: Any],
              let url = artwork["url"] as? String, !url.isEmpty else { return nil }
        return url
            .replacingOccurrences(of: "{w}", with: "\(size)")
            .replacingOccurrences(of: "{h}", with: "\(size)")
            .replacingOccurrences(of: "{f}", with: "jpg")
    }
}
