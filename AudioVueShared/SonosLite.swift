import Foundation

// Shared by the app and the widget extension (folder AudioVueShared is in both targets).
// Types are `nonisolated` because the app target defaults to the main actor and the
// widget target doesn't; this keeps them behaving the same in both.

// MARK: - Rooms shared by the app

/// A room the widget can show. The AudioVue app writes the list into the shared App Group
/// each time it reads the system's rooms (see `WidgetBridge` in the app).
nonisolated struct WidgetRoom: Codable, Hashable, Sendable {
    let id: String          // the room's speaker ID (RINCON_…)
    let name: String        // room name, e.g. "Living Room"
    let host: String        // address of the speaker leading the room's group; commands go here
    var groupName: String?  // e.g. "Living Room + 1" when grouped
    var isHomeTheater: Bool? // a soundbar or Amp, so it has a TV input
}

nonisolated enum SharedStore {
    static let appGroup = "group.my.audiovue"
    static let roomsKey = "widget.rooms"
    static let proKey = "widget.isPro"
    static let presetsKey = "widget.presets"

    static var rooms: [WidgetRoom] {
        guard let data = UserDefaults(suiteName: appGroup)?.data(forKey: roomsKey),
              let rooms = try? JSONDecoder().decode([WidgetRoom].self, from: data) else { return [] }
        return rooms
    }

    static var isPro: Bool {
        UserDefaults(suiteName: appGroup)?.bool(forKey: proKey) ?? false
    }

    static func room(id: String) -> WidgetRoom? {
        rooms.first { $0.id == id }
    }

    /// The room's saved volume presets (levels 0–100), lowest first.
    static func presets(for roomID: String) -> [Int] {
        guard let data = UserDefaults(suiteName: appGroup)?.data(forKey: presetsKey),
              let all = try? JSONDecoder().decode([String: [Int]].self, from: data) else { return [] }
        return all[roomID] ?? []
    }
}

// MARK: - Radio "now playing" text

/// Some services pack the current song into the radio text instead of the usual fields.
/// SiriusXM sends "TYPE=SNG|TITLE 9 Crimes|ARTIST Damien Rice|ALBUM 9".
nonisolated enum StreamContent {
    struct Parsed: Equatable, Sendable {
        var title = ""
        var artist = ""
        var album = ""
    }

    /// The song inside SiriusXM-style text, or nil for plain text like "Artist - Title".
    static func parse(_ text: String) -> Parsed? {
        guard text.contains("|"), text.hasPrefix("TYPE=") || text.contains("|TITLE ") else { return nil }
        var parsed = Parsed()
        for part in text.split(separator: "|").map({ $0.trimmingCharacters(in: .whitespaces) }) {
            if part.hasPrefix("TITLE ") { parsed.title = String(part.dropFirst(6)) }
            else if part.hasPrefix("ARTIST ") { parsed.artist = String(part.dropFirst(7)) }
            else if part.hasPrefix("ALBUM ") { parsed.album = String(part.dropFirst(6)) }
        }
        return parsed.title.isEmpty && parsed.artist.isEmpty ? nil : parsed
    }
}

// MARK: - What a room is playing

nonisolated struct NowPlaying: Sendable {
    var state = "STOPPED"   // PLAYING, PAUSED_PLAYBACK, STOPPED, TRANSITIONING
    var title = ""
    var artist = ""
    var isTV = false
    var artURL: URL?
    var volume: Int?

    var isPlaying: Bool { state == "PLAYING" || state == "TRANSITIONING" }
    var isStopped: Bool { state == "STOPPED" && !isTV }

    var displayTitle: String {
        if isTV { return "TV" }
        if isStopped || title.isEmpty { return "Nothing Playing" }
        return title
    }

    var displaySubtitle: String {
        if isTV { return "HDMI input" }
        return isStopped ? "" : artist
    }
}

nonisolated struct WidgetSonosError: Error {
    let message: String
}

// MARK: - The few Sonos commands the widget needs

/// UPnP over HTTP on port 1400, the same way the app talks to the speakers.
nonisolated struct WidgetSonos: Sendable {
    let host: String

    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 4
        config.timeoutIntervalForResource = 8
        return URLSession(configuration: config)
    }()

    private enum Service {
        case avTransport, groupRendering

        var path: String {
            switch self {
            case .avTransport:    return "/MediaRenderer/AVTransport/Control"
            case .groupRendering: return "/MediaRenderer/GroupRenderingControl/Control"
            }
        }

        var urn: String {
            switch self {
            case .avTransport:    return "urn:schemas-upnp-org:service:AVTransport:1"
            case .groupRendering: return "urn:schemas-upnp-org:service:GroupRenderingControl:1"
            }
        }
    }

    @discardableResult
    private func call(_ service: Service, _ action: String,
                      _ args: [(String, String)] = [("InstanceID", "0")]) async throws -> [String: String] {
        guard let url = URL(string: "http://\(host):1400\(service.path)") else {
            throw WidgetSonosError(message: "Invalid speaker address")
        }
        let body = args.map { "<\($0.0)>\(Self.escape($0.1))</\($0.0)>" }.joined()
        let envelope = "<?xml version=\"1.0\" encoding=\"utf-8\"?>"
            + "<s:Envelope xmlns:s=\"http://schemas.xmlsoap.org/soap/envelope/\" "
            + "s:encodingStyle=\"http://schemas.xmlsoap.org/soap/encoding/\">"
            + "<s:Body><u:\(action) xmlns:u=\"\(service.urn)\">\(body)</u:\(action)></s:Body></s:Envelope>"

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("text/xml; charset=\"utf-8\"", forHTTPHeaderField: "Content-Type")
        request.setValue("\"\(service.urn)#\(action)\"", forHTTPHeaderField: "SOAPACTION")
        request.httpBody = Data(envelope.utf8)

        let (data, response) = try await Self.session.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else {
            throw WidgetSonosError(message: "\(action) failed")
        }
        return LeafParser.values(in: data)
    }

    func nowPlaying() async throws -> NowPlaying {
        var info = NowPlaying()
        let transport = try await call(.avTransport, "GetTransportInfo")
        info.state = transport["CurrentTransportState"] ?? "STOPPED"

        let position = try await call(.avTransport, "GetPositionInfo")
        info.isTV = (position["TrackURI"] ?? "").hasPrefix("x-sonos-htastream:")
        let meta = LeafParser.values(in: Data((position["TrackMetaData"] ?? "").utf8), keepPrefix: true)
        info.title = meta["dc:title"] ?? ""
        let creator = meta["dc:creator"] ?? ""
        let stream = meta["r:streamContent"] ?? ""
        if let song = StreamContent.parse(stream) {
            if !song.title.isEmpty { info.title = song.title }
            info.artist = song.artist
        } else {
            info.artist = creator.isEmpty ? stream : creator
        }
        if let art = meta["upnp:albumArtURI"], !art.isEmpty {
            if !art.hasPrefix("http") {
                info.artURL = URL(string: "http://\(host):1400\(art)")
            } else if art.hasPrefix("http://") {
                info.artURL = URL(string: "https://" + art.dropFirst("http://".count))   // iOS blocks http pictures
            } else {
                info.artURL = URL(string: art)
            }
        }

        if let volume = try? await call(.groupRendering, "GetGroupVolume") {
            info.volume = volume["CurrentVolume"].flatMap { Int($0) }
        }
        return info
    }

    func playPause() async throws {
        let state = try await call(.avTransport, "GetTransportInfo")["CurrentTransportState"] ?? ""
        if state == "PLAYING" || state == "TRANSITIONING" {
            try await call(.avTransport, "Pause")
        } else {
            try await call(.avTransport, "Play", [("InstanceID", "0"), ("Speed", "1")])
        }
    }

    func next() async throws {
        try await call(.avTransport, "Next")
    }

    func isMuted() async throws -> Bool {
        try await call(.groupRendering, "GetGroupMute")["CurrentMute"] == "1"
    }

    /// Mutes or unmutes the whole room (every speaker in its group).
    func toggleMute() async throws {
        let muted = try await isMuted()
        try await call(.groupRendering, "SetGroupMute", [("InstanceID", "0"), ("DesiredMute", muted ? "0" : "1")])
    }

    /// Sets the whole room's volume (every speaker in its group).
    func setVolume(_ level: Int) async throws {
        try await call(.groupRendering, "SnapshotGroupVolume")
        try await call(.groupRendering, "SetGroupVolume",
                       [("InstanceID", "0"), ("DesiredVolume", String(min(100, max(0, level))))])
    }

    /// Stops the room, including the TV input. Sonos refuses Stop while a soundbar plays TV,
    /// so for TV the room is switched to its own (silent) queue and stopped, like the None tile.
    func stop(coordinatorID: String) async throws {
        do {
            try await call(.avTransport, "Stop")
        } catch {
            try await call(.avTransport, "SetAVTransportURI",
                           [("InstanceID", "0"), ("CurrentURI", "x-rincon-queue:\(coordinatorID)#0"),
                            ("CurrentURIMetaData", "")])
            _ = try? await call(.avTransport, "Stop")
        }
    }

    /// Switches a soundbar (which must lead its group) to its TV input.
    func switchToTV(speakerID: String) async throws {
        try await call(.avTransport, "SetAVTransportURI",
                       [("InstanceID", "0"), ("CurrentURI", "x-sonos-htastream:\(speakerID):spdif"),
                        ("CurrentURIMetaData", "")])
        _ = try? await call(.avTransport, "Play", [("InstanceID", "0"), ("Speed", "1")])
    }

    /// Changes the whole room's volume (every speaker in its group) by `delta`.
    func changeVolume(by delta: Int) async throws {
        try await call(.groupRendering, "SnapshotGroupVolume")
        try await call(.groupRendering, "SetRelativeGroupVolume",
                       [("InstanceID", "0"), ("Adjustment", String(delta))])
    }

    private static func escape(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;")
         .replacingOccurrences(of: "<", with: "&lt;")
         .replacingOccurrences(of: ">", with: "&gt;")
         .replacingOccurrences(of: "\"", with: "&quot;")
    }
}

// MARK: - Minimal XML reader

/// Returns the text of every leaf element (first occurrence wins). Escaped XML inside a
/// value, like TrackMetaData, comes back unescaped and can be read again.
nonisolated private enum LeafParser {
    static func values(in data: Data, keepPrefix: Bool = false) -> [String: String] {
        let collector = Collector(keepPrefix: keepPrefix)
        let parser = XMLParser(data: data)
        parser.delegate = collector
        parser.parse()
        return collector.values
    }

    nonisolated private final class Collector: NSObject, XMLParserDelegate {
        let keepPrefix: Bool
        var values: [String: String] = [:]
        private var text = ""
        private var hasChildStack: [Bool] = []

        init(keepPrefix: Bool) { self.keepPrefix = keepPrefix }

        func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                    qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
            if !hasChildStack.isEmpty { hasChildStack[hasChildStack.count - 1] = true }
            hasChildStack.append(false)
            text = ""
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) {
            text += string
        }

        func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?,
                    qualifiedName qName: String?) {
            let hadChildren = hasChildStack.popLast() ?? false
            defer { text = "" }
            guard !hadChildren else { return }
            let key = keepPrefix
                ? elementName
                : (elementName.split(separator: ":").last.map(String.init) ?? elementName)
            if values[key] == nil { values[key] = text }
        }
    }
}
