import Foundation
import Observation

// MARK: - Share links (Spotify, Apple Music)

/// A playlist, album or track from a streaming service, parsed from a share link.
///
/// Supported:
/// - Spotify:     https://open.spotify.com/{playlist|album|track}/ID   or  spotify:{kind}:ID
/// - Apple Music: https://music.apple.com/us/album/name/123            (album)
///                https://music.apple.com/us/album/name/123?i=456      (song)
///                https://music.apple.com/us/song/name/456             (song)
///                https://music.apple.com/us/playlist/name/pl.abc…     (playlist)
struct MusicLink: Codable, Hashable {
    enum Service: String, Codable {
        case spotify, appleMusic

        var displayName: String { self == .spotify ? "Spotify" : "Apple Music" }

        /// Sonos service type numbers to try (service ID × 256 + 7). Spotify differs by region.
        var sonosServiceNumbers: [String] { self == .spotify ? ["2311", "3079"] : ["52231"] }
    }

    enum Kind: String, Codable {
        case playlist, album, track

        /// DIDL item-ID prefix.
        var sonosKey: String {
            switch self {
            case .playlist: return "1006206c"
            case .album:    return "00040000"
            case .track:    return "00032020"
            }
        }
        /// Prefix for the URI handed to AddURIToQueue.
        var sonosPrefix: String {
            switch self {
            case .playlist: return "x-rincon-cpcontainer:1006206c"
            case .album:    return "x-rincon-cpcontainer:1004206c"
            case .track:    return ""
            }
        }
        var upnpClass: String {
            switch self {
            case .playlist: return "object.container.playlistContainer"
            case .album:    return "object.container.album.musicAlbum"
            case .track:    return "object.item.audioItem.musicTrack"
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
            return "\(kind == .track ? "song" : kind.rawValue):\(itemID)"
        }
    }

    var webURL: URL? {
        if let originalURL, let url = URL(string: originalURL) { return url }
        switch service {
        case .spotify:    return URL(string: "https://open.spotify.com/\(kind.rawValue)/\(itemID)")
        case .appleMusic: return nil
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
            guard parts.count >= 3, let kind = Kind(rawValue: parts[1]), Self.isSafeID(parts[2]) else { return nil }
            self.init(service: .spotify, kind: kind, itemID: parts[2])
            return
        }

        guard let url = URL(string: text), let host = url.host?.lowercased() else { return nil }
        let path = url.pathComponents.filter { $0 != "/" }

        if host.hasSuffix("spotify.com") {
            let parts = path.filter { !$0.hasPrefix("intl-") }
            guard parts.count >= 2, let kind = Kind(rawValue: parts[0]), Self.isSafeID(parts[1]) else { return nil }
            self.init(service: .spotify, kind: kind, itemID: parts[1], originalURL: text)
            return
        }

        if host == "music.apple.com" || host == "itunes.apple.com" || host == "geo.music.apple.com" {
            let country = path.first.flatMap { $0.count == 2 ? $0 : nil }
            let songParam = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                .queryItems?.first { $0.name == "i" }?.value
            guard let last = path.last, Self.isSafeID(last) else { return nil }

            if path.contains("playlist") {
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
        return nil
    }

    /// Short description for messages, e.g. "Spotify playlist" or "Apple Music song".
    var summary: String {
        let kindName: String
        switch kind {
        case .playlist: kindName = "playlist"
        case .album:    kindName = "album"
        case .track:    kindName = "song"
        }
        return "\(service.displayName) \(kindName)"
    }

    /// Finds the first supported link in arbitrary text (for example a share message that
    /// contains a link). Returns the link and the exact URL text that was matched.
    /// A friendly explanation when the text is a YouTube or YouTube Music link,
    /// which Sonos can't play from a link. Nil for anything else.
    static func youTubeHint(for text: String) -> String? {
        let lower = text.lowercased()
        if lower.contains("music.youtube.com") {
            return "YouTube Music links can't play on Sonos from a link. In the Sonos app, add the playlist or album to Sonos Favorites, then pick it from the Sonos Favorites list above."
        }
        if lower.contains("youtube.com") || lower.contains("youtu.be") {
            return "YouTube links can't play on Sonos. For music, use YouTube Music in the Sonos app and add it to Sonos Favorites, then pick it from the Sonos Favorites list above."
        }
        return nil
    }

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
    var title: String?
    var imageURL: URL?

    var id: String {
        if let link { return "\(link.service.rawValue):\(link.serviceURI)" }
        return "fav:\(favorite?.uri ?? UUID().uuidString)"
    }

    var displayTitle: String {
        if let title, !title.isEmpty { return title }
        guard let link else { return "Sonos Favorite" }
        switch link.kind {
        case .playlist: return "\(link.service.displayName) Playlist"
        case .album:    return "\(link.service.displayName) Album"
        case .track:    return "\(link.service.displayName) Song"
        }
    }

    var serviceLabel: String {
        if let link { return link.service.displayName }
        return favorite?.serviceName.flatMap { $0.isEmpty ? nil : $0 } ?? "Sonos Favorite"
    }

    var canQueue: Bool { link != nil || favorite?.isQueueable == true }

    var systemImage: String {
        if let link { return link.kind == .track ? "music.note" : "music.note.list" }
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

    /// Built-in tiles. Each is added once per device (new installs and updates alike);
    /// if the user removes one, it isn't added back.
    private static let defaultLinks = [
        "https://open.spotify.com/playlist/0IUFoGptgAdh5QgytWlw1B",
        "https://open.spotify.com/playlist/37i9dQZF1DXcBWIGoYBM5M",
    ]
    @ObservationIgnored private let seededKey = "seededDefaultSources"

    init() {
        let defaults = UserDefaults.standard
        var hadSavedTiles = false
        if let data = defaults.data(forKey: storageKey),
           let saved = try? JSONDecoder().decode([SavedSource].self, from: data) {
            items = saved
            hadSavedTiles = true
        }

        // Which built-ins this device has already received.
        var seeded = Set(defaults.stringArray(forKey: seededKey) ?? [])
        if defaults.stringArray(forKey: seededKey) == nil, hadSavedTiles,
           let first = Self.defaultLinks.first.flatMap(MusicLink.init(string:)) {
            // Installs from before v1.31 already got the first built-in tile (or removed it).
            seeded.insert(SavedSource(link: first).id)
        }

        for link in Self.defaultLinks.compactMap(MusicLink.init(string:)) {
            let source = SavedSource(link: link)
            guard !seeded.contains(source.id) else { continue }
            if !items.contains(where: { $0.id == source.id }) { items.append(source) }
            seeded.insert(source.id)
        }
        defaults.set(Array(seeded), forKey: seededKey)
        save()
        startCloudSync()
        Task { await loadMissingDetails() }
    }

    func contains(favoriteURI uri: String) -> Bool {
        items.contains { $0.favorite?.uri == uri }
    }

    /// Adds a Spotify or Apple Music share link. Returns false if the link isn't recognised.
    @discardableResult
    func addLink(_ text: String) -> Bool {
        guard let link = MusicLink(string: text) else { return false }
        let source = SavedSource(link: link)
        if !items.contains(where: { $0.id == source.id }) {
            items.append(source)
            userChanged()
            Task { await loadMissingDetails() }
        }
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

    func remove(_ source: SavedSource) {
        items.removeAll { $0.id == source.id }
        userChanged()
    }

    /// Fills in titles and artwork for share links (favorites already come with both).
    func loadMissingDetails() async {
        for source in items where source.title == nil {
            guard let link = source.link,
                  let details = await Self.fetchDetails(for: link),
                  let index = items.firstIndex(where: { $0.id == source.id }) else { continue }
            items[index].title = details.title
            items[index].imageURL = details.image
        }
        save()
        if syncEnabled, localModified >= cloud.double(forKey: cloudModifiedKey), localModified > 0 {
            pushToCloud()
        }
    }

    private static func fetchDetails(for link: MusicLink) async -> (title: String?, image: URL?)? {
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
            // iTunes Lookup API covers albums and songs (not playlists).
            guard link.kind != .playlist else { return nil }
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
            items = remoteItems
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
