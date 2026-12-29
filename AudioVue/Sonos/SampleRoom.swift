import Foundation

/// A pretend room for trying AudioVue without a Sonos system (and for App Review). It shows
/// the room screen with simulated playback: nothing is sent on the network. Opened from the
/// "Looking for Sonos…" screen, or from the room list when About ▸ Show Sample Room is on.
enum SampleRoom {
    static let speakerID = "SAMPLE_ROOM"
    static let showKey = "showSampleRoom"

    static let speaker = Speaker(id: speakerID, name: "Sample Room", host: "sample.invalid")
    static let group = ZoneGroup(groupID: "SAMPLE_GROUP", members: [speaker])

    static func isSample(_ id: String) -> Bool { id == speakerID }

    /// Typing this in Add Speaker by IP opens the Sample Room instead (127.0.0.1 is the
    /// phone itself, so it can never be a Sonos speaker). "sample" works too.
    static let address = "127.0.0.1"

    static func isSampleAddress(_ text: String) -> Bool {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return value == address || value == "sample" || value == "localhost"
    }

    /// Made-up songs the sample "plays" in order.
    static let tracks: [TrackInfo] = [
        TrackInfo(title: "Morning Light", artist: "The Sample Band", album: "First Day", duration: 214),
        TrackInfo(title: "Open Road", artist: "Northbound", album: "Miles", duration: 187),
        TrackInfo(title: "Coffee and Rain", artist: "June Avenue", album: "Quiet Hours", duration: 242),
        TrackInfo(title: "Lanterns", artist: "The Sample Band", album: "First Day", duration: 199),
        TrackInfo(title: "Slow Tide", artist: "Harbor Lights", album: "Coastline", duration: 226),
    ]

    /// Sources shown only in the Sample Room (never saved), so there's something to tap.
    static let sources: [SavedSource] = [
        SavedSource(favorite: SonosFavorite(uri: "x-rincon-cpcontainer:sample-morning", metadata: "",
                                            serviceName: "Sample Playlist"),
                    title: "Morning Mix"),
        SavedSource(favorite: SonosFavorite(uri: "x-rincon-cpcontainer:sample-evening", metadata: "",
                                            serviceName: "Sample Playlist"),
                    title: "Evening Jazz"),
        SavedSource(favorite: SonosFavorite(uri: "x-sonosapi-stream:sample-radio", metadata: "",
                                            serviceName: "Sample Radio"),
                    title: "Sample Radio"),
    ]
}
