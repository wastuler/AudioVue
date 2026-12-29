import Foundation
import Observation

// MARK: - Share links (Spotify, Apple Music, TIDAL, Deezer)

/// A playlist, album or track from a streaming service, parsed from a share link.
/// The service must be added in the Sonos app; AudioVue never signs in to it.
///
/// Supported:
/// - Spotify:     https://open.spotify.com/{playlist|album|track}/ID   or  spotify:{kind}:ID
/// - Apple Music: https://music.apple.com/us/album/name/123            (album)
///                https://music.apple.com/us/album/name/123?i=456      (song)
///                https://music.apple.com/us/song/name/456             (song)
///                https://music.apple.com/us/playlist/name/pl.abc…     (playlist)
/// - TIDAL:       https://tidal.com/browse/{playlist|album|track}/ID   (also listen.tidal.com)
/// - Deezer:      https://www.deezer.com/us/{playlist|album|track}/ID
/// - SiriusXM:    https://www.siriusxm.com/player/channel-linear/entity/UUID (channels)
/// - Pandora:     https://www.pandora.com/station/play/ID (the app's pandora.app.link short
///                links are looked up first, in Add Source)
struct MusicLink: Codable, Hashable {
    enum Service: String, Codable {
        case spotify, appleMusic, tidal, deezer, pandora, siriusXM

        var displayName: String {
            switch self {
            case .spotify:    return "Spotify"
            case .appleMusic: return "Apple Music"
            case .tidal:      return "TIDAL"
            case .deezer:     return "Deezer"
            case .pandora:    return "Pandora"
            case .siriusXM:   return "SiriusXM"
            }
        }

        /// Sonos's ID for the service (the "sid" in Sonos addresses).
        var sonosServiceID: String {
            switch self {
            case .spotify:    return "9"
            case .appleMusic: return "204"
            case .tidal:      return "174"
            case .deezer:     return "2"
            case .pandora:    return "236"
            case .siriusXM:   return "37"
            }
        }

        /// How Sonos plays this service's stations and channels (copied from real Sonos
        /// Favorites): the address scheme, its flags, and the item-ID prefix in the metadata.
        var stationFormat: (scheme: String, flags: String, itemKey: String) {
            switch self {
            case .pandora:  return ("x-sonosapi-radio:", "8296", "100c2068")
            case .siriusXM: return ("x-sonosapi-stream:", "8292", "10092064")
            default:        return ("x-sonosapi-radio:", "28780", "100c706c")   // Apple Music
            }
        }

        /// Sonos service type numbers to try (service ID × 256 + 7). Spotify differs by region.
        var sonosServiceNumbers: [String] {
            switch self {
            case .spotify:    return ["2311", "3079"]
            case .appleMusic: return ["52231"]
            case .tidal:      return ["44551"]
            case .deezer:     return ["519"]
            case .pandora:    return ["60423"]
            case .siriusXM:   return ["9479"]
            }
        }
    }

    enum Kind: String, Codable {
        case playlist, album, track
        /// An Apple Music station (endless radio, including your personal station).
        /// Played directly like a radio favorite, not through the queue.
        case station

        /// DIDL item-ID prefix.
        var sonosKey: String {
            switch self {
            case .playlist: return "1006206c"
            case .album:    return "00040000"
            case .track:    return "00032020"
            case .station:  return "100c706c"
            }
        }
        /// Prefix for the URI handed to AddURIToQueue (stations use `SonosDevice.playStation`).
        var sonosPrefix: String {
            switch self {
            case .playlist: return "x-rincon-cpcontainer:1006206c"
            case .album:    return "x-rincon-cpcontainer:1004206c"
            case .track:    return ""
            case .station:  return "x-sonosapi-radio:"
            }
        }

        /// Plain word for messages: "playlist", "album", "song" or "station".
        var displayName: String {
            switch self {
            case .playlist: return "playlist"
            case .album:    return "album"
            case .track:    return "song"
            case .station:  return "station"
            }
        }
        var upnpClass: String {
            switch self {
            case .playlist: return "object.container.playlistContainer"
            case .album:    return "object.container.album.musicAlbum"
            case .track:    return "object.item.audioItem.musicTrack"
            case .station:  return "object.item.audioItem.audioBroadcast"
            }
        }
    }

    let service: Service
    let kind: Kind
    let itemID: String
    var country: String?
    var originalURL: String?

    /// The service's own URI for this item, as Sonos expects it.
    var serviceURI: String {
        switch service {
        case .spotify:
            return "spotify:\(kind.rawValue):\(itemID)"
        case .appleMusic:
            switch kind {
            case .track:   return "song:\(itemID)"
            case .station: return "radio:\(itemID)"
            default:       return "\(kind.rawValue):\(itemID)"
            }
        case .tidal:
            return "tidal:\(kind.rawValue):\(itemID)"
        case .deezer:
            return "deezer:\(kind.rawValue):\(itemID)"
        case .pandora:
            return "ST:\(itemID)"
        case .siriusXM:
            return "channel-linear:\(itemID)"
        }
    }

    var webURL: URL? {
        if let originalURL, let url = URL(string: originalURL) { return url }
        switch service {
        case .spotify:    return URL(string: "https://open.spotify.com/\(kind.rawValue)/\(itemID)")
        case .appleMusic: return nil
        case .tidal:      return URL(string: "https://tidal.com/browse/\(kind.rawValue)/\(itemID)")
        case .deezer:     return URL(string: "https://www.deezer.com/\(kind.rawValue)/\(itemID)")
        case .pandora:    return URL(string: "https://www.pandora.com/station/play/\(itemID)")
        case .siriusXM:   return URL(string: "https://www.siriusxm.com/player/channel-linear/entity/\(itemID)")
        }
    }

    init(service: Service, kind: Kind, itemID: String, country: String? = nil, originalURL: String? = nil) {
        self.service = service
        self.kind = kind
        self.itemID = itemID
        self.country = country
        self.originalURL = originalURL
    }

    init?(string: String) {
        let text = string.trimmingCharacters(in: .whitespacesAndNewlines)

        // spotify:playlist:ID
        if text.hasPrefix("spotify:") {
            let parts = text.split(separator: ":").map(String.init)
            guard parts.count >= 3, let kind = Kind(rawValue: parts[1]), kind != .station,
                  Self.isSafeID(parts[2]) else { return nil }
            self.init(service: .spotify, kind: kind, itemID: parts[2])
            return
        }

        guard let url = URL(string: text), let host = url.host?.lowercased() else { return nil }
        let path = url.pathComponents.filter { $0 != "/" }

        if host.hasSuffix("spotify.com") {
            let parts = path.filter { !$0.hasPrefix("intl-") }
            guard parts.count >= 2, let kind = Kind(rawValue: parts[0]), kind != .station,
                  Self.isSafeID(parts[1]) else { return nil }
            self.init(service: .spotify, kind: kind, itemID: parts[1], originalURL: text)
            return
        }

        if host == "music.apple.com" || host == "itunes.apple.com" || host == "geo.music.apple.com" {
            let country = path.first.flatMap { $0.count == 2 ? $0 : nil }
            let songParam = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                .queryItems?.first { $0.name == "i" }?.value
            guard let last = path.last, Self.isSafeID(last) else { return nil }

            if path.contains("station"), last.hasPrefix("ra.") {
                // music.apple.com/us/station/<name>/ra.123 or ra.u-… (your personal station)
                self.init(service: .appleMusic, kind: .station, itemID: last, country: country, originalURL: text)
            } else if path.contains("playlist") {
                self.init(service: .appleMusic, kind: .playlist, itemID: last, country: country, originalURL: text)
            } else if path.contains("album"), let songParam, Self.isSafeID(songParam) {
                self.init(service: .appleMusic, kind: .track, itemID: songParam, country: country, originalURL: text)
            } else if path.contains("album") {
                self.init(service: .appleMusic, kind: .album, itemID: last, country: country, originalURL: text)
            } else if path.contains("song") {
                self.init(service: .appleMusic, kind: .track, itemID: last, country: country, originalURL: text)
            } else {
                return nil
            }
            return
        }

        // SiriusXM: www.siriusxm.com/player/channel-linear/entity/UUID (live channels)
        if host == "siriusxm.com" || host.hasSuffix(".siriusxm.com") {
            guard let index = path.firstIndex(of: "channel-linear"),
                  let id = path[(index + 1)...].first(where: { $0.count >= 32 && $0.contains("-") }),
                  Self.isSafeID(id) else { return nil }
            self.init(service: .siriusXM, kind: .station, itemID: id,
                      originalURL: "https://www.siriusxm.com/player/channel-linear/entity/\(id)")
            return
        }

        // Pandora: www.pandora.com/station/play/ID or /land/station/ID (stations only)
        if host == "pandora.com" || host.hasSuffix(".pandora.com") {
            guard path.contains("station"),
                  let id = path.last(where: { $0.count >= 6 && $0.allSatisfy(\.isNumber) }) else { return nil }
            // Keep a clean address: the share link's query is only tracking (utm_…, _branch_…).
            self.init(service: .pandora, kind: .station, itemID: id,
                      originalURL: "https://www.pandora.com/station/play/\(id)")
            return
        }

        // TIDAL: tidal.com/browse/album/ID, tidal.com/album/ID, listen.tidal.com/playlist/UUID
        // Deezer: www.deezer.com/us/playlist/ID, deezer.com/album/ID
        let isTidal = host == "tidal.com" || host.hasSuffix(".tidal.com")
        let isDeezer = host == "deezer.com" || host.hasSuffix(".deezer.com")
        if isTidal || isDeezer {
            guard let index = path.firstIndex(where: { Kind(rawValue: $0) != nil }),
                  index + 1 < path.count,
                  let kind = Kind(rawValue: path[index]), kind != .station,
                  Self.isSafeID(path[index + 1]) else { return nil }
            self.init(service: isTidal ? .tidal : .deezer, kind: kind, itemID: path[index + 1], originalURL: text)
            return
        }
        return nil
    }

    /// A station's address with the generic account (sn=1), used before the tile has played.
    var defaultStationURI: String {
        let format = service.stationFormat
        let encoded = serviceURI.replacingOccurrences(of: ":", with: "%3a")
        return "\(format.scheme)\(encoded)?sid=\(service.sonosServiceID)&flags=\(format.flags)&sn=1"
    }

    /// Short description for messages, e.g. "Spotify playlist" or "Apple Music song".
    var summary: String {
        "\(service.displayName) \(kind.displayName)"
    }

    /// A friendly explanation for links Sonos can't play from a link (YouTube, YouTube Music,
    /// Deezer short links, and services that only work through Sonos Favorites).
    /// Nil for anything else.
    static func youTubeHint(for text: String) -> String? {
        let lower = text.lowercased()
        if lower.contains("deezer.page.link") || lower.contains("link.deezer.com") {
            return "That's a Deezer short link. Open it in Safari, then copy the full deezer.com address and paste that here."
        }
        if lower.contains("tidal.com") || lower.contains("deezer.com") {
            return "Use a TIDAL or Deezer playlist, album or track link."
        }
        for service in ["music.amazon", "amazon.com/music", "soundcloud.com", "qobuz.com"]
        where lower.contains(service) {
            return "That service can't play from a link. In the Sonos app, add it to Sonos Favorites, then pick it from the Sonos Favorites list above."
        }
        if lower.contains("siriusxm.com") {
            return "Only SiriusXM live channel links work (siriusxm.com/player/channel-linear/…). For shows and episodes, add them to Sonos Favorites in the Sonos app and pick them from the list above."
        }
        if lower.contains("pandora.com") || lower.contains("pandora.app.link") {
            return "Only Pandora station links work. In Pandora, open a station and tap Share ▸ Copy Link. For anything else, add it to Sonos Favorites in the Sonos app and pick it from the list above."
        }
        if lower.contains("music.youtube.com") {
            return "YouTube Music links can't play on Sonos from a link. In the Sonos app, add the playlist or album to Sonos Favorites, then pick it from the Sonos Favorites list above."
        }
        if lower.contains("youtube.com") || lower.contains("youtu.be") {
            return "YouTube links can't play on Sonos. For music, use YouTube Music in the Sonos app and add it to Sonos Favorites, then pick it from the Sonos Favorites list above."
        }
        return nil
    }

    /// Pandora's app shares short links (pandora.app.link/…). This follows one to the station
    /// number inside it, or returns nil. It records every address it's sent to (stopping at
    /// non-web ones like pandora://) and searches those and the page for the station number.
    static func resolvePandoraShortLink(in text: String) async -> String? {
        guard let range = text.range(of: #"https?://pandora\.app\.link/[A-Za-z0-9_\-]+"#, options: .regularExpression),
              let url = URL(string: String(text[range])) else { return nil }
        // Tested: the short-link service only writes the station address into its page for a
        // plain, non-browser request (it answers browsers and iPhones with a script instead).
        // The desktop-browser form is a backup in case that changes.
        let agents = [
            "curl/8.7.1",
            "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15",
        ]
        for agent in agents {
            if let found = await pandoraStation(from: url, userAgent: agent) { return found }
        }
        return nil
    }

    /// Station names and artwork read from Pandora short-link pages (Pandora's own station
    /// pages don't carry them), keyed by station number. Used when the tile fills in its details.
    static var pandoraDetails: [String: (title: String?, image: String?)] = [:]

    private static func pandoraStation(from url: URL, userAgent: String) async -> String? {
        var request = URLRequest(url: url)
        request.timeoutInterval = 10
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        let tracker = RedirectTracker()
        let session = URLSession(configuration: .ephemeral, delegate: tracker, delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }

        var haystack = ""
        if let (data, response) = try? await session.data(for: request) {
            haystack = (response.url?.absoluteString ?? "") + " " + (String(data: data, encoding: .utf8) ?? "")
        }
        haystack += " " + tracker.addresses.joined(separator: " ")
        // Pages often write addresses inside JavaScript with escaped slashes
        // (http:\/\/www.pandora.com\/land\/station\/123…) or percent-encoding.
        let unescaped = haystack.replacingOccurrences(of: "\\/", with: "/")
        let decoded = unescaped.removingPercentEncoding ?? unescaped

        // pandora.com/station/play/123…, /land/station/123…, stationId=123…, "stationId":"123…", ST:123…
        // (a station number is 6+ digits a few characters after "station" or "ST:")
        let pattern = #"(?:[Ss]tation(?:Id|Token)?[^0-9A-Za-z]{1,6}(?:play/)?|ST:)([0-9]{6,})"#
        for candidate in [decoded, unescaped, haystack] {
            guard let regex = try? NSRegularExpression(pattern: pattern),
                  let match = regex.firstMatch(in: candidate, range: NSRange(candidate.startIndex..., in: candidate)),
                  let idRange = Range(match.range(at: 1), in: candidate) else { continue }
            let id = String(candidate[idRange])
            // The same page names the station: <meta property="og:title" content="Chill" />
            pandoraDetails[id] = (metaContent("og:title", in: haystack) ?? metaContent("twitter:title", in: haystack),
                                  metaContent("og:image", in: haystack) ?? metaContent("twitter:image:src", in: haystack))
            return "https://www.pandora.com/station/play/\(id)"
        }
        return nil
    }

    /// The content of a <meta property|name="key" content="…"> tag.
    private static func metaContent(_ key: String, in html: String) -> String? {
        let escaped = NSRegularExpression.escapedPattern(for: key)
        let pattern = #"<meta[^>]+(?:property|name)=["']"# + escaped + #"["'][^>]*content=["']([^"']+)["']"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
              let match = regex.firstMatch(in: html, range: NSRange(html.startIndex..., in: html)),
              let range = Range(match.range(at: 1), in: html) else { return nil }
        let value = String(html[range]).trimmingCharacters(in: .whitespaces)
        return value.isEmpty ? nil : PagePreview.cleanTitle(value)
    }

    /// Notes each redirect address and only follows web (http/https) ones.
    // nonisolated: URLSession calls this on its own queue, not the main actor.
    nonisolated private final class RedirectTracker: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
        private let lock = NSLock()
        private var seen: [String] = []
        var addresses: [String] { lock.withLock { seen } }

        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
            let location = request.url?.absoluteString ?? response.value(forHTTPHeaderField: "Location") ?? ""
            lock.withLock { seen.append(location) }
            let scheme = request.url?.scheme?.lowercased()
            completionHandler(scheme == "http" || scheme == "https" ? request : nil)
        }
    }

    /// Finds the first supported link in arbitrary text (for example a share message that
    /// contains a link). Returns the link and the exact URL text that was matched.
    static func firstValid(in text: String) -> (link: MusicLink, text: String)? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count < 5_000 else { return nil }

        if let link = MusicLink(string: trimmed) { return (link, trimmed) }

        if let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) {
            let range = NSRange(trimmed.startIndex..., in: trimmed)
            for match in detector.matches(in: trimmed, options: [], range: range) {
                guard let url = match.url?.absoluteString else { continue }
                if let link = MusicLink(string: url) { return (link, url) }
            }
        }
        for token in trimmed.split(whereSeparator: { $0.isWhitespace }) where token.hasPrefix("spotify:") {
            let candidate = String(token)
            if let link = MusicLink(string: candidate) { return (link, candidate) }
        }
        return nil
    }

    private static func isSafeID(_ s: String) -> Bool {
        !s.isEmpty && s.allSatisfy { $0.isLetter || $0.isNumber || $0 == "." || $0 == "-" || $0 == "_" }
    }

    // Decoding accepts tiles saved by v1.8–1.17 ({"kind": "...", "spotifyID": "..."}).
    private enum CodingKeys: String, CodingKey {
        case service, kind, itemID, country, originalURL, spotifyID
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        service = try c.decodeIfPresent(Service.self, forKey: .service) ?? .spotify
        kind = try c.decode(Kind.self, forKey: .kind)
        itemID = try c.decodeIfPresent(String.self, forKey: .itemID)
            ?? c.decode(String.self, forKey: .spotifyID)
        country = try c.decodeIfPresent(String.self, forKey: .country)
        originalURL = try c.decodeIfPresent(String.self, forKey: .originalURL)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(service, forKey: .service)
        try c.encode(kind, forKey: .kind)
        try c.encode(itemID, forKey: .itemID)
        try c.encodeIfPresent(country, forKey: .country)
        try c.encodeIfPresent(originalURL, forKey: .originalURL)
    }
}

// MARK: - Internet radio and audio links

/// A direct audio link: an internet radio stream (…/stream.mp3, …/live.aac), a station
/// playlist file (.pls / .m3u, resolved to the stream inside it), or an audio file such as
/// a podcast episode. Sonos plays these directly, with no account.
struct StreamLink: Codable, Hashable {
    /// The link as added.
    let url: String
    /// The stream Sonos plays (differs from `url` for .pls / .m3u playlist files).
    var playURL: String?

    private static let audioExtensions: Set<String> = ["mp3", "aac", "m4a", "ogg", "opus", "flac", "wav", "pls", "m3u", "m3u8"]
    /// Words that show up in stream addresses, e.g. ice1.somafm.com/groovesalad-128-mp3
    /// (Icecast servers often end with a format name instead of a file extension).
    private static let streamWords = ["stream", "listen", "live", "radio", "icecast", "shoutcast", "/;",
                                      "ice", "mp3", "aac", "ogg", "opus", "flac", "m3u", "pls", "hls", "audio"]

    init(url: String, playURL: String? = nil) {
        self.url = url
        self.playURL = playURL
    }

    /// Accepts http(s) links that look like audio: an audio file extension, a stream port
    /// (e.g. :8000), or stream words such as "stream", "listen" or "mp3" in the address.
    init?(string: String) {
        let text = string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let comps = URLComponents(string: text),
              let scheme = comps.scheme?.lowercased(), scheme == "http" || scheme == "https",
              let host = comps.host?.lowercased(), host.contains(".") else { return nil }
        // Links for music services and video sites are handled (or explained) elsewhere.
        let blocked = ["spotify.com", "apple.com", "tidal.com", "deezer.com", "youtube.com", "youtu.be",
                       "amazon.", "pandora.com", "soundcloud.com", "qobuz.com"]
        guard !blocked.contains(where: { host.contains($0) }) else { return nil }

        let path = comps.path.lowercased()
        let ext = (path as NSString).pathExtension
        let looksLikeAudio = Self.audioExtensions.contains(ext)
            || comps.port != nil
            || Self.streamWords.contains { (host + path).contains($0) }
        guard looksLikeAudio else { return nil }
        self.init(url: text)
    }

    var hostName: String {
        URLComponents(string: url)?.host.map { $0.hasPrefix("www.") ? String($0.dropFirst(4)) : $0 } ?? "Web Radio"
    }

    var isPlaylistFile: Bool {
        let ext = ((URLComponents(string: url)?.path ?? "") as NSString).pathExtension.lowercased()
        return ext == "pls" || ext == "m3u"
    }

    /// The URL to hand to Sonos.
    var streamURL: String { playURL ?? url }

    /// Finds the first link in arbitrary text that looks like an audio stream.
    static func firstValid(in text: String) -> (link: StreamLink, text: String)? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count < 5_000 else { return nil }
        if let link = StreamLink(string: trimmed) { return (link, trimmed) }
        if let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) {
            let range = NSRange(trimmed.startIndex..., in: trimmed)
            for match in detector.matches(in: trimmed, options: [], range: range) {
                guard let url = match.url?.absoluteString else { continue }
                if let link = StreamLink(string: url) { return (link, url) }
            }
        }
        return nil
    }

    /// Opens a .pls / .m3u file to find the stream inside, and reads the station's name
    /// from the stream's "icy-name" header when it has one.
    static func resolve(_ link: StreamLink) async -> (link: StreamLink, name: String?) {
        var resolved = link
        var name: String?

        if link.isPlaylistFile, let url = URL(string: link.url),
           let (data, _) = try? await URLSession.shared.data(from: url),
           let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) {
            for raw in text.components(separatedBy: .newlines) {
                let line = raw.trimmingCharacters(in: .whitespaces)
                let lower = line.lowercased()
                if lower.hasPrefix("title1="), name == nil {
                    name = String(line.dropFirst(7)).trimmingCharacters(in: .whitespaces)
                } else if lower.hasPrefix("#extinf:"), name == nil, let comma = line.firstIndex(of: ",") {
                    name = String(line[line.index(after: comma)...]).trimmingCharacters(in: .whitespaces)
                }
                let candidate = lower.hasPrefix("file1=") ? String(line.dropFirst(6)) : line
                if resolved.playURL == nil, candidate.lowercased().hasPrefix("http") {
                    resolved.playURL = candidate.trimmingCharacters(in: .whitespaces)
                }
            }
        }

        // Ask the stream for its station name; stop as soon as the headers arrive.
        if let url = URL(string: resolved.streamURL) {
            var request = URLRequest(url: url, timeoutInterval: 8)
            request.setValue("1", forHTTPHeaderField: "Icy-MetaData")
            if let (bytes, response) = try? await URLSession.shared.bytes(for: request) {
                bytes.task.cancel()
                if let http = response as? HTTPURLResponse,
                   let icy = http.value(forHTTPHeaderField: "icy-name"),
                   !icy.trimmingCharacters(in: .whitespaces).isEmpty {
                    name = icy.trimmingCharacters(in: .whitespaces)
                }
            }
        }
        if let n = name, n.isEmpty || n.count > 80 { name = nil }
        return (resolved, name)
    }
}

// MARK: - Sonos Favorites (Pandora, radio, Apple Music stations, anything starred in the Sonos app)

struct SonosFavorite: Codable, Hashable {
    let uri: String
    let metadata: String
    var serviceName: String?

    /// Playlists/albums go through the queue; stations and streams play directly and can't be queued.
    var isQueueable: Bool {
        uri.hasPrefix("x-rincon-cpcontainer:")
            || uri.hasPrefix("x-rincon-playlist:")
            || uri.hasPrefix("file:///jffs/settings/savedqueues.rsq")
    }
}

// MARK: - A tile in the Sources grid

struct SavedSource: Codable, Identifiable, Hashable {
    var link: MusicLink?
    var favorite: SonosFavorite?
    var stream: StreamLink?
    var title: String?
    var imageURL: URL?
    /// For stations and channels: the exact address the speaker played (it includes your
    /// account number), remembered after the first play. Used to ask the speaker for artwork.
    var playedURI: String?

    var id: String {
        if let link { return "\(link.service.rawValue):\(link.serviceURI)" }
        if let stream { return "web:\(stream.url)" }
        return "fav:\(favorite?.uri ?? UUID().uuidString)"
    }

    var displayTitle: String {
        if let title, !title.isEmpty { return title }
        if let stream { return stream.hostName }
        guard let link else { return "Sonos Favorite" }
        switch link.kind {
        case .playlist: return "\(link.service.displayName) Playlist"
        case .album:    return "\(link.service.displayName) Album"
        case .track:    return "\(link.service.displayName) Song"
        case .station:  return "\(link.service.displayName) Station"
        }
    }

    /// The artwork to show on the tile. Apple's preview images (mzstatic.com) are wide
    /// 1200×630 banners; asking Apple's image server for a 600×600 version returns the
    /// plain square cover instead. Any size name counts, e.g. "1200x630wp.png", "1200x630wp-60.jpg" or "1200x630SC.DN02-60.jpg".
    /// Artwork for the tile in a room. Stations and channels whose service won't share its
    /// artwork (SiriusXM's image server refuses outside requests; Pandora links have none)
    /// ask the room's speaker instead, which serves the station's logo at
    /// http://<speaker>:1400/getaa?s=1&u=<station address>.
    func artworkURL(speakerHost host: String?) -> URL? {
        let usable = artworkURL.flatMap { $0.host?.contains("imgsrv-sxm") == true ? nil : $0 }
        if let usable { return usable }
        guard let host, let link, link.kind == .station else { return usable }
        let uri = playedURI ?? link.defaultStationURI
        guard let encoded = uri.addingPercentEncoding(withAllowedCharacters: .alphanumerics) else { return nil }
        return URL(string: "http://\(host):1400/getaa?s=1&u=\(encoded)")
    }

    var artworkURL: URL? {
        guard let url = imageURL, let host = url.host, host.contains("mzstatic.com") else { return imageURL }
        let last = url.lastPathComponent
        guard let regex = try? NSRegularExpression(pattern: #"^\d+x\d+[^/]*\.(png|jpe?g|webp)$"#, options: [.caseInsensitive]),
              regex.firstMatch(in: last, range: NSRange(last.startIndex..., in: last)) != nil else { return imageURL }
        return url.deletingLastPathComponent().appendingPathComponent("600x600bb.jpg")
    }

    /// Corner badge on the tile: a star for Sonos Favorites, "URL" for anything pasted as a
    /// link (music links and radio/audio links).
    enum Badge { case favorite, url }

    /// False for tiles this version can't play, such as Apple TV Shortcut tiles from
    /// 1.0.84–1.0.91 (that feature was removed). Those are dropped when the list loads.
    var isPlayable: Bool { link != nil || favorite != nil || stream != nil }

    var badge: Badge? {
        if favorite != nil { return .favorite }
        if link != nil || stream != nil { return .url }
        return nil
    }

    var serviceLabel: String {
        if let link { return link.service.displayName }
        if stream != nil { return "Web radio" }
        return favorite?.serviceName.flatMap { $0.isEmpty ? nil : $0 } ?? "Sonos Favorite"
    }

    var canQueue: Bool {
        if let link { return link.kind != .station }
        return favorite?.isQueueable == true
    }

    var systemImage: String {
        if let link {
            switch link.kind {
            case .track:   return "music.note"
            case .station: return "dot.radiowaves.left.and.right"
            default:       return "music.note.list"
            }
        }
        if stream != nil { return "antenna.radiowaves.left.and.right" }
        return favorite?.isQueueable == true ? "music.note.list" : "dot.radiowaves.left.and.right"
    }
}

// MARK: - Store

/// The source tiles shown on the room screen, saved on this device.
@Observable
@MainActor
final class SavedSources {
    private(set) var items: [SavedSource] = []

    @ObservationIgnored private let storageKey = "savedPlaylists"   // same key as earlier versions

    /// New installs start with no saved tiles (just None, TV and Add Source). Tiles people
    /// already have are kept. Earlier versions added two built-in Spotify playlists; they're
    /// no longer added.
    init() {
        if let data = UserDefaults.standard.data(forKey: storageKey),
           let saved = try? JSONDecoder().decode([SavedSource].self, from: data) {
            items = saved.filter(\.isPlayable)
        }
        save()
        startCloudSync()
        Task { await loadMissingDetails() }
    }

    func contains(favoriteURI uri: String) -> Bool {
        items.contains { $0.favorite?.uri == uri }
    }

    /// Adds a music service share link or an internet radio / audio link.
    /// Returns false if the link isn't recognised.
    @discardableResult
    func addLink(_ text: String) -> Bool {
        let source: SavedSource
        if let link = MusicLink(string: text) {
            source = SavedSource(link: link)
        } else if let stream = StreamLink(string: text) {
            source = SavedSource(stream: stream)
        } else {
            return false
        }
        if !items.contains(where: { $0.id == source.id }) {
            items.append(source)
            userChanged()
        }
        // Also for a tile that already exists: pasting a Pandora short link again fills in
        // the station's name and artwork if the tile doesn't have them yet.
        Task { await loadMissingDetails() }
        return true
    }

    func addFavorite(_ favorite: SonosFavoriteItem) {
        guard !contains(favoriteURI: favorite.uri) else { return }
        items.append(SavedSource(
            favorite: SonosFavorite(uri: favorite.uri, metadata: favorite.metadata, serviceName: favorite.serviceName),
            title: favorite.title,
            imageURL: favorite.artURL
        ))
        userChanged()
    }

    func removeFavorite(uri: String) {
        items.removeAll { $0.favorite?.uri == uri }
        userChanged()
    }

    /// An .audiovue file waiting for the user to confirm (see SourcesTransfer.swift).
    var pendingImport: SourcesImportOffer?

    /// Adds tiles from an .audiovue file, then fills in any missing names and artwork.
    func addImported(_ incoming: [SavedSource]) {
        let have = Set(items.map(\.id))
        items.append(contentsOf: incoming.filter { !have.contains($0.id) })
        userChanged()
        Task { await loadMissingDetails() }
    }

    /// Remembers the exact station address a tile played (see `SavedSource.playedURI`).
    func rememberPlayedURI(_ uri: String, for id: String) {
        guard let index = items.firstIndex(where: { $0.id == id }), items[index].playedURI != uri else { return }
        items[index].playedURI = uri
        save()
    }

    func remove(_ source: SavedSource) {
        items.removeAll { $0.id == source.id }
        userChanged()
    }

    /// Fills in missing titles and artwork for every kind of tile:
    /// - Spotify: Spotify's public oEmbed service
    /// - Apple Music albums and songs: Apple's iTunes lookup service
    /// - Deezer: Deezer's public API
    /// - Apple Music playlists, TIDAL, and any of the above that come back without art:
    ///   the preview tags (og:title / og:image) on the item's public web page
    /// - Radio and audio links: the station name from the stream, and artwork from the
    ///   station's website (its preview image or app icon)
    /// Sonos Favorites already come with their name and art from the speakers.
    func loadMissingDetails() async {
        for source in items where source.stream != nil && (source.title == nil || source.imageURL == nil) {
            guard var stream = source.stream else { continue }
            var name: String?
            if source.title == nil {
                let resolved = await StreamLink.resolve(stream)
                stream = resolved.link
                name = resolved.name ?? stream.hostName
            }
            var image: URL?
            if source.imageURL == nil { image = await PagePreview.siteArtwork(for: stream) }
            guard let index = items.firstIndex(where: { $0.id == source.id }) else { continue }
            items[index].stream = stream
            if let name { items[index].title = name }
            if let image { items[index].imageURL = image }
        }
        for source in items where source.link != nil && (source.title == nil || source.imageURL == nil) {
            guard let link = source.link,
                  let details = await Self.fetchDetails(for: link),
                  let index = items.firstIndex(where: { $0.id == source.id }) else { continue }
            if items[index].title == nil, let title = details.title { items[index].title = title }
            if items[index].imageURL == nil, let image = details.image { items[index].imageURL = image }
        }
        save()
        if syncEnabled, localModified >= cloud.double(forKey: cloudModifiedKey), localModified > 0 {
            pushToCloud()
        }
    }

    /// Title and artwork for a share link: the service's own lookup first, then the
    /// public web page's preview tags for anything still missing.
    private static func fetchDetails(for link: MusicLink) async -> (title: String?, image: URL?)? {
        let primary = await serviceDetails(for: link)
        if primary?.title != nil, primary?.image != nil { return primary }
        if link.service == .pandora { return primary }   // its web pages only say "Pandora Music & Radio"
        if link.service == .siriusXM {
            // The channel page names the channel, but its artwork address is refused outside
            // SiriusXM's player, so the tile asks the speaker for artwork instead.
            guard let page = link.webURL, let preview = await PagePreview.fetch(page) else { return primary }
            return (preview.title.map(PagePreview.cleanTitle), nil)
        }
        var page = link.webURL
        if page == nil, link.service == .appleMusic {
            let kind = link.kind == .track ? "song" : link.kind.rawValue
            page = URL(string: "https://music.apple.com/\(link.country ?? "us")/\(kind)/\(link.itemID)")
        }
        guard let page, let preview = await PagePreview.fetch(page) else { return primary }
        let title = primary?.title ?? preview.title.map(PagePreview.cleanTitle)
        let image = primary?.image ?? preview.image
        return (title == nil && image == nil) ? nil : (title, image)
    }

    /// Pandora's artwork address is plain http (which iOS blocks) and small (130×130).
    /// Tries a bigger https version, then the https version of the original.
    private static func pandoraArtwork(_ address: String?) async -> URL? {
        guard let address else { return nil }
        let secure = address.replacingOccurrences(of: "http://", with: "https://")
        let bigger = secure.replacingOccurrences(of: "130W_130H", with: "500W_500H")
        for candidate in [bigger, secure].compactMap(URL.init(string:)) {
            var request = URLRequest(url: candidate)
            request.httpMethod = "HEAD"
            request.timeoutInterval = 6
            if let (_, response) = try? await URLSession.shared.data(for: request),
               let http = response as? HTTPURLResponse, http.statusCode == 200,
               http.value(forHTTPHeaderField: "Content-Type")?.hasPrefix("image") ?? true {
                return candidate
            }
        }
        return nil
    }

    private static func serviceDetails(for link: MusicLink) async -> (title: String?, image: URL?)? {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase

        switch link.service {
        case .spotify:
            // Spotify's public oEmbed endpoint (no account needed).
            struct OEmbed: Decodable { let title: String?; let thumbnailUrl: String? }
            guard let web = link.webURL else { return nil }
            var c = URLComponents(string: "https://open.spotify.com/oembed")!
            c.queryItems = [URLQueryItem(name: "url", value: web.absoluteString)]
            guard let url = c.url,
                  let (data, _) = try? await URLSession.shared.data(from: url),
                  let info = try? decoder.decode(OEmbed.self, from: data) else { return nil }
            return (info.title, info.thumbnailUrl.flatMap(URL.init(string:)))

        case .appleMusic:
            // iTunes Lookup API covers albums and songs. Playlists come from the public
            // playlist web page instead (see fetchDetails / PagePreview).
            guard link.kind != .playlist, link.kind != .station else { return nil }
            struct Lookup: Decodable {
                struct Result: Decodable { let collectionName: String?; let trackName: String?; let artworkUrl100: String? }
                let results: [Result]
            }
            var c = URLComponents(string: "https://itunes.apple.com/lookup")!
            c.queryItems = [URLQueryItem(name: "id", value: link.itemID),
                            URLQueryItem(name: "country", value: link.country ?? "us")]
            guard let url = c.url,
                  let (data, _) = try? await URLSession.shared.data(from: url),
                  let first = (try? JSONDecoder().decode(Lookup.self, from: data))?.results.first else { return nil }
            let title = link.kind == .track ? (first.trackName ?? first.collectionName) : first.collectionName
            let art = first.artworkUrl100?.replacingOccurrences(of: "100x100", with: "600x600")
            return (title, art.flatMap(URL.init(string:)))

        case .deezer:
            // Deezer's public API (no account needed).
            struct Item: Decodable {
                struct Album: Decodable { let coverXl: String? }
                let title: String?
                let pictureXl: String?
                let coverXl: String?
                let album: Album?
            }
            guard let url = URL(string: "https://api.deezer.com/\(link.kind.rawValue)/\(link.itemID)"),
                  let (data, _) = try? await URLSession.shared.data(from: url),
                  let item = try? decoder.decode(Item.self, from: data) else { return nil }
            let art = item.pictureXl ?? item.coverXl ?? item.album?.coverXl
            return (item.title, art.flatMap(URL.init(string:)))

        case .tidal:
            return nil   // No public TIDAL lookup; fetchDetails reads the TIDAL web page instead.

        case .siriusXM:
            return nil   // fetchDetails reads the channel's web page instead.

        case .pandora:
            // Pandora has no public lookup and its station pages carry no name, but the short
            // link the station was added from does (see resolvePandoraShortLink).
            guard let details = MusicLink.pandoraDetails[link.itemID] else { return nil }
            return (details.title, await pandoraArtwork(details.image))
        }
    }

    // MARK: - iCloud sync (key-value storage)
    //
    // The tile list is mirrored to NSUbiquitousKeyValueStore together with the time of the
    // last user edit. Whichever copy (this device or iCloud) was edited more recently wins.
    // A fresh install has no edit time yet, so it takes the iCloud copy if there is one.
    // Requires the iCloud capability with "Key-value storage" enabled.

    @ObservationIgnored private let cloud = NSUbiquitousKeyValueStore.default
    @ObservationIgnored private let cloudItemsKey = "sources.items"
    @ObservationIgnored private let cloudModifiedKey = "sources.modified"
    @ObservationIgnored private let localModifiedKey = "sourcesModified"
    @ObservationIgnored private let syncEnabledKey = "iCloudSyncEnabled"
    @ObservationIgnored private var cloudObserver: NSObjectProtocol?

    /// On by default; switched in About ▸ iCloud.
    private(set) var syncEnabled = UserDefaults.standard.object(forKey: "iCloudSyncEnabled") as? Bool ?? true
    private(set) var lastSynced: Date?

    /// True when the device is signed in to iCloud.
    var iCloudAvailable: Bool { FileManager.default.ubiquityIdentityToken != nil }

    private var localModified: Double {
        get { UserDefaults.standard.double(forKey: localModifiedKey) }
        set { UserDefaults.standard.set(newValue, forKey: localModifiedKey) }
    }

    func setSyncEnabled(_ enabled: Bool) {
        syncEnabled = enabled
        UserDefaults.standard.set(enabled, forKey: syncEnabledKey)
        if enabled { startCloudSync() } else { stopCloudSync() }
    }

    /// Pulls the latest from iCloud now (also runs on launch and when iCloud reports a change).
    func syncNow() {
        guard syncEnabled else { return }
        cloud.synchronize()
        reconcileWithCloud()
    }

    private func startCloudSync() {
        guard syncEnabled else { return }
        if cloudObserver == nil {
            cloudObserver = NotificationCenter.default.addObserver(
                forName: NSUbiquitousKeyValueStore.didChangeExternallyNotification,
                object: cloud, queue: .main
            ) { [weak self] _ in
            // Delivered on the main queue (queue: .main), so we are already on the main actor.
            MainActor.assumeIsolated { self?.reconcileWithCloud() }
            }
        }
        syncNow()
    }

    private func stopCloudSync() {
        if let cloudObserver { NotificationCenter.default.removeObserver(cloudObserver) }
        cloudObserver = nil
    }

    /// Records a user edit (add/remove), saves locally and shares it.
    private func userChanged() {
        localModified = Date().timeIntervalSince1970
        save()
        pushToCloud()
    }

    private func reconcileWithCloud() {
        guard syncEnabled else { return }
        let remoteModified = cloud.double(forKey: cloudModifiedKey)
        if remoteModified > localModified,
           let data = cloud.data(forKey: cloudItemsKey),
           let remoteItems = try? JSONDecoder().decode([SavedSource].self, from: data) {
            items = remoteItems.filter(\.isPlayable)
            localModified = remoteModified
            save()
            lastSynced = Date()
            Task { await loadMissingDetails() }
        } else if localModified > remoteModified {
            pushToCloud()
        } else if remoteModified > 0 {
            lastSynced = Date()
        }
    }

    private func pushToCloud() {
        guard syncEnabled, let data = try? JSONEncoder().encode(items) else { return }
        cloud.set(data, forKey: cloudItemsKey)
        cloud.set(localModified, forKey: cloudModifiedKey)
        cloud.synchronize()
        lastSynced = Date()
    }

    private func save() {
        if let data = try? JSONEncoder().encode(items) {
            UserDefaults.standard.set(data, forKey: storageKey)
        }
    }
}

// MARK: - Web page previews (artwork and names for any source)

/// Reads the link-preview tags that web pages publish for Messages, social apps and search
/// engines (og:title, og:image, twitter:image, apple-touch-icon). No account needed. If a
/// page changes or can't be reached, these return nil and the tile keeps its plain icon.
enum PagePreview {
    private static let agents = [
        // A normal browser first, then a link-preview fetcher, which some sites
        // (single-page apps like TIDAL) answer with their preview tags.
        "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1",
        "facebookexternalhit/1.1 (+http://www.facebook.com/externalhit_uatext.php)",
    ]

    /// The page's title and preview image (or app icon when it has no preview image).
    static func fetch(_ page: URL) async -> (title: String?, image: URL?)? {
        var best: (title: String?, image: URL?)?
        for agent in agents {
            var request = URLRequest(url: page, timeoutInterval: 8)
            request.setValue(agent, forHTTPHeaderField: "User-Agent")
            guard let (data, response) = try? await URLSession.shared.data(for: request),
                  let http = response as? HTTPURLResponse, http.statusCode == 200,
                  (http.mimeType ?? "text/html").contains("html") else { continue }
            let html = String(decoding: data.prefix(400_000), as: UTF8.self)
            let base = http.url ?? page

            let title = meta("og:title", in: html) ?? meta("twitter:title", in: html)
            let image = (meta("og:image", in: html) ?? meta("og:image:secure_url", in: html)
                         ?? meta("twitter:image", in: html) ?? touchIcon(in: html))
                .flatMap { URL(string: $0, relativeTo: base)?.absoluteURL }
            if image != nil { return (title, image) }
            if title != nil, best == nil { best = (title, nil) }
        }
        return best
    }

    /// Artwork for a radio or audio link, taken from the station's website: first the
    /// stream's own host, then its main domain (ice1.somafm.com → somafm.com).
    static func siteArtwork(for stream: StreamLink) async -> URL? {
        guard let comps = URLComponents(string: stream.url), let host = comps.host?.lowercased() else { return nil }
        var hosts = [host]
        let labels = host.split(separator: ".")
        if labels.count > 2 { hosts.append(labels.suffix(2).joined(separator: ".")) }
        for candidate in hosts {
            for scheme in ["https", "http"] {
                guard let url = URL(string: "\(scheme)://\(candidate)/") else { continue }
                if let image = await fetch(url)?.image { return image }
            }
        }
        return nil
    }

    /// Removes service names that pages add to their titles ("… on Apple Music", "… | TIDAL").
    static func cleanTitle(_ raw: String) -> String {
        var title = raw.replacingOccurrences(of: "\u{200E}", with: "")      // left-to-right marks
            .replacingOccurrences(of: "\u{00A0}", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        for service in ["Apple Music", "TIDAL", "Tidal", "Deezer", "Spotify", "SiriusXM", "Pandora"] {
            for joiner in [" on ", " | ", " - ", " – "] where title.hasSuffix(joiner + service) {
                title = String(title.dropLast((joiner + service).count))
            }
        }
        return title.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func meta(_ property: String, in html: String) -> String? {
        // <meta property="og:image" content="…"> with the attributes in either order.
        let name = NSRegularExpression.escapedPattern(for: property)
        let patterns = [
            #"<meta[^>]+(?:property|name)=["']\#(name)["'][^>]+content=["']([^"']*)["']"#,
            #"<meta[^>]+content=["']([^"']*)["'][^>]+(?:property|name)=["']\#(name)["']"#,
        ]
        for pattern in patterns {
            if let value = firstCapture(pattern, in: html), !value.isEmpty { return decodeEntities(value) }
        }
        return nil
    }

    private static func touchIcon(in html: String) -> String? {
        firstCapture(#"<link[^>]+rel=["']apple-touch-icon[^"']*["'][^>]+href=["']([^"']+)["']"#, in: html)
            ?? firstCapture(#"<link[^>]+href=["']([^"']+)["'][^>]+rel=["']apple-touch-icon[^"']*["']"#, in: html)
    }

    private static func firstCapture(_ pattern: String, in html: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
              let match = regex.firstMatch(in: html, range: NSRange(html.startIndex..., in: html)),
              let range = Range(match.range(at: 1), in: html) else { return nil }
        return String(html[range])
    }

    private static func decodeEntities(_ s: String) -> String {
        var out = s
        for (entity, char) in [("&amp;", "&"), ("&quot;", "\""), ("&#39;", "'"), ("&#x27;", "'"),
                               ("&apos;", "'"), ("&lt;", "<"), ("&gt;", ">"), ("&nbsp;", " ")] {
            out = out.replacingOccurrences(of: entity, with: char)
        }
        return out
    }
}
