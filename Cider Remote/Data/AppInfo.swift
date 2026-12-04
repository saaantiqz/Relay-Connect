// Name, version and project links for this fork, shown in Settings.

import Foundation

enum AppInfo {
    static let name = "Relay Connect"

    static var version: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
    }

    static var build: String {
        Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?"
    }

    struct Project: Identifiable {
        let id: String
        let title: String
        let role: String
        let detail: String
        let url: URL
        let symbol: String
    }

    static let thisRepo = URL(string: "https://github.com/saaantiqz/Relay-Connect")!

    /// Credits, newest first.
    static let projects: [Project] = [
        Project(
            id: "connect",
            title: "saaantiqz/Relay-Connect",
            role: "This fork",
            detail: "Library, search, mini player, Control Center & volume buttons. Vibe coded with Claude (AI), directed by saantiqz.",
            url: thisRepo,
            symbol: "sparkles"
        ),
        Project(
            id: "dudebeast",
            title: "DudeBeast01/Cider-Remote-4-test",
            role: "Fork this is based on",
            detail: "The iOS 26 version of the original app, with GitHub Actions IPA builds.",
            url: URL(string: "https://github.com/DudeBeast01/Cider-Remote-4-test")!,
            symbol: "arrow.triangle.branch"
        ),
        Project(
            id: "original",
            title: "ciderapp/Cider-Remote",
            role: "Original app (Cider Remote by Cider Collective)",
            detail: "Pairing, player, lyrics, queue and Shortcuts come from the original app.",
            url: URL(string: "https://github.com/ciderapp/Cider-Remote")!,
            symbol: "music.note.house"
        )
    ]
}
