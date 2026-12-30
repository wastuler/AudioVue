import Foundation

/// Release notes shown on the About panel's Version History page.
/// Add a new entry at the top for each release. (Notes before 1.0.101 were cleared;
/// version numbers continue from there.)
struct VersionEntry: Identifiable {
    let version: String
    let notes: String
    var id: String { version }
}

enum VersionHistory {
    static let entries: [VersionEntry] = [
        .init(version: "1.0.104", notes: "New Sound Settings (Pro): Night Sound and Speech Enhancement for soundbars, plus bass, treble and loudness for each speaker."),
        .init(version: "1.0.103", notes: "New Sample Room: try every control without Sonos speakers, from the \"Looking for Sonos…\" screen, Add Speaker by IP (or the address 127.0.0.1), or About ▸ Show Sample Room. It shows in grey so it stands apart from your rooms."),
        .init(version: "1.0.102", notes: "Exporting and importing sources is now part of AudioVue Pro. Tidier Pro badge. Sonos Favorite station tiles now light up green while they play."),
        .init(version: "1.0.101", notes: "Control your Sonos rooms over your home Wi‑Fi: playback, volume and presets, grouping, TV and Stop All Rooms. Add sources from Sonos Favorites or links from Spotify, Apple Music, TIDAL, Deezer, Pandora, SiriusXM and internet radio, shown as tiles or a list you can fold and sort. Includes Home Screen and Lock Screen widgets, a Lock Screen card, source export and import, and AudioVue Pro."),
    ]
}
