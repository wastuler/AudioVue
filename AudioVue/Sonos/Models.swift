import Foundation

struct Speaker: Identifiable, Hashable {
    let id: String      // RINCON_xxxxxxxxxxxx01400
    let name: String    // Room name, e.g. "Kitchen"
    let host: String    // IPv4 address
}

struct ZoneGroup: Identifiable, Hashable {
    let groupID: String
    /// Coordinator first. Transport commands (play/pause/next…) must go to the coordinator.
    let members: [Speaker]

    var coordinator: Speaker { members[0] }
    /// Keyed by coordinator so a group keeps its identity when rooms join or leave it.
    var id: String { coordinator.id }

    var name: String {
        members.count > 1 ? "\(coordinator.name) + \(members.count - 1)" : coordinator.name
    }
}

enum TransportState: String {
    case playing = "PLAYING"
    case paused = "PAUSED_PLAYBACK"
    case stopped = "STOPPED"
    case transitioning = "TRANSITIONING"
    case unknown

    var isPlaying: Bool { self == .playing || self == .transitioning }
}

struct TrackInfo: Equatable {
    var title = ""
    var artist = ""
    var album = ""
    var streamInfo = ""     // radio "now playing" text
    var uri = ""            // TrackURI; "x-sonos-htastream:…" when on the TV input
    var artURL: URL?
    var duration: TimeInterval = 0
    var position: TimeInterval = 0

    static let empty = TrackInfo()

    var isTV: Bool { uri.hasPrefix("x-sonos-htastream:") }

    var displayTitle: String {
        if isTV { return "TV" }
        return title.isEmpty ? "Nothing Playing" : title
    }

    var displaySubtitle: String {
        if isTV { return "HDMI input" }
        let parts = [artist, album].filter { !$0.isEmpty }
        return parts.isEmpty ? streamInfo : parts.joined(separator: " — ")
    }
}

/// How often the room list re-reads the system topology in the background.
/// Each refresh is a single small request (one GetZoneGroupState call to one speaker).
enum RefreshInterval: Int, CaseIterable, Identifiable {
    case off = 0
    case seconds10 = 10
    case seconds15 = 15
    case seconds30 = 30
    case minute1 = 60
    case minutes5 = 300

    var id: Int { rawValue }

    var label: String {
        switch self {
        case .off:       return "Off"
        case .seconds10: return "Every 10 seconds"
        case .seconds15: return "Every 15 seconds"
        case .seconds30: return "Every 30 seconds"
        case .minute1:   return "Every minute"
        case .minutes5:  return "Every 5 minutes"
        }
    }
}

enum TimeFormat {
    /// "0:03:21" → 201
    static func seconds(_ s: String?) -> TimeInterval {
        guard let s, !s.isEmpty, s != "NOT_IMPLEMENTED" else { return 0 }
        return s.split(separator: ":").compactMap { Double($0) }.reduce(0) { $0 * 60 + $1 }
    }

    /// 201 → "0:03:21" (format Sonos expects for Seek)
    static func hms(_ t: TimeInterval) -> String {
        let total = max(0, Int(t))
        return String(format: "%d:%02d:%02d", total / 3600, (total % 3600) / 60, total % 60)
    }

    /// 201 → "3:21"
    static func display(_ t: TimeInterval) -> String {
        let total = max(0, Int(t))
        let h = total / 3600, m = (total % 3600) / 60, s = total % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }
}

/// A favorite as returned by the speaker's Sonos Favorites list.
struct SonosFavoriteItem: Identifiable, Hashable {
    let id: String
    let title: String
    let uri: String
    let metadata: String
    let artURL: URL?
    let serviceName: String?
}

/// Hardware and software details a speaker reports about itself
/// (from http://<ip>:1400/xml/device_description.xml).
struct SpeakerDetails: Hashable {
    struct Row: Identifiable, Hashable {
        let label: String
        let value: String
        var id: String { label }
    }

    var roomName = ""
    var productName = ""      // e.g. "Era 100"
    var modelName = ""        // e.g. "Sonos Era 100"
    var modelNumber = ""      // e.g. "S39"
    var serialNumber = ""
    var displayVersion = ""   // version shown in the Sonos app, e.g. "16.4"
    var softwareBuild = ""    // internal build, e.g. "80.1-58180"
    var hardwareVersion = ""
    var softwareGeneration = ""   // "1" = S1, "2" = S2
    var macAddress = ""
    var playerID = ""         // RINCON_…
    var ipAddress = ""

    /// Labelled rows in display order, leaving out anything the speaker didn't report.
    var rows: [Row] {
        var software = displayVersion
        if !softwareBuild.isEmpty {
            software = software.isEmpty ? softwareBuild : "\(software) (\(softwareBuild))"
        }
        let generation = softwareGeneration.isEmpty ? "" : "S\(softwareGeneration)"
        return [
            Row(label: "Room", value: roomName),
            Row(label: "Product", value: productName),
            Row(label: "Model", value: modelName),
            Row(label: "Model Number", value: modelNumber),
            Row(label: "Serial Number", value: serialNumber),
            Row(label: "Software Version", value: software),
            Row(label: "System", value: generation),
            Row(label: "Hardware Version", value: hardwareVersion),
            Row(label: "IP Address", value: ipAddress),
            Row(label: "MAC Address", value: macAddress),
            Row(label: "Player ID", value: playerID),
        ].filter { !$0.value.isEmpty }
    }

    /// Plain-text version for copying.
    var summary: String {
        rows.map { "\($0.label): \($0.value)" }.joined(separator: "\n")
    }
}

/// Repeat setting for a room's queue.
enum RepeatMode: Equatable {
    case off, all, one

    /// Off → All → One → Off, like the Music app.
    var next: RepeatMode {
        switch self {
        case .off: return .all
        case .all: return .one
        case .one: return .off
        }
    }
}

/// Helpers for Sonos play modes (shuffle and repeat are combined into one value:
/// NORMAL, SHUFFLE_NOREPEAT, SHUFFLE, REPEAT_ALL, REPEAT_ONE, SHUFFLE_REPEAT_ONE).
enum PlayMode {
    static func isShuffle(_ mode: String) -> Bool { mode.hasPrefix("SHUFFLE") }

    static func repeatMode(_ mode: String) -> RepeatMode {
        switch mode {
        case "SHUFFLE", "REPEAT_ALL": return .all
        case "REPEAT_ONE", "SHUFFLE_REPEAT_ONE": return .one
        default: return .off
        }
    }

    static func make(shuffle: Bool, repeat r: RepeatMode) -> String {
        switch (shuffle, r) {
        case (false, .off): return "NORMAL"
        case (false, .all): return "REPEAT_ALL"
        case (false, .one): return "REPEAT_ONE"
        case (true, .off): return "SHUFFLE_NOREPEAT"
        case (true, .all): return "SHUFFLE"
        case (true, .one): return "SHUFFLE_REPEAT_ONE"
        }
    }

    /// The mode with shuffle turned on or off, keeping the repeat setting.
    static func withShuffle(_ on: Bool, from mode: String) -> String {
        make(shuffle: on, repeat: repeatMode(mode))
    }
}

/// A speaker's sound settings (Room ▸ Sound Settings).
struct SoundSettings: Equatable {
    var bass = 0                     // -10…10
    var treble = 0                   // -10…10
    var loudness = true
    var nightSound: Bool?            // soundbars only; nil = not available
    var speechEnhancement: Bool?     // soundbars only; nil = not available
}
