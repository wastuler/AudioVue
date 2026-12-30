import Foundation

/// Typed wrapper around the UPnP actions of one speaker.
struct SonosDevice {
    let host: String
    private var soap: SOAPClient { SOAPClient(host: host) }

    // MARK: Transport — send to the group coordinator

    func play() async throws {
        try await soap.call(.avTransport, "Play", ["InstanceID": "0", "Speed": "1"])
    }

    func pause() async throws {
        try await soap.call(.avTransport, "Pause", ["InstanceID": "0"])
    }

    func stop() async throws {
        try await soap.call(.avTransport, "Stop", ["InstanceID": "0"])
    }

    /// Stops playback, including the TV input. Sonos rejects Stop while a soundbar is
    /// playing TV (UPnP 701), so for TV the room is switched to its own music queue and
    /// stopped, which silences the TV audio. (With TV Autoplay on, Sonos switches back to
    /// TV automatically the next time the TV starts sending audio.)
    func stopIncludingTV(coordinatorID: String) async throws {
        do {
            try await stop()
        } catch let error as SonosError where error.upnpCode == "701" {
            let track = try await trackInfo()
            guard track.isTV else { return }          // nothing playing: already stopped
            try await soap.call(.avTransport, "SetAVTransportURI",
                                ["InstanceID": "0",
                                 "CurrentURI": "x-rincon-queue:\(coordinatorID)#0",
                                 "CurrentURIMetaData": ""])
            _ = try? await stop()
        }
    }

    func next() async throws {
        try await soap.call(.avTransport, "Next", ["InstanceID": "0"])
    }

    func previous() async throws {
        try await soap.call(.avTransport, "Previous", ["InstanceID": "0"])
    }

    func seek(to seconds: TimeInterval) async throws {
        try await soap.call(.avTransport, "Seek",
                            ["InstanceID": "0", "Unit": "REL_TIME", "Target": TimeFormat.hms(seconds)])
    }

    // MARK: Shuffle / repeat

    /// Sonos play mode: NORMAL, SHUFFLE_NOREPEAT, SHUFFLE (shuffle + repeat all),
    /// REPEAT_ALL, REPEAT_ONE or SHUFFLE_REPEAT_ONE.
    func playMode() async throws -> String {
        let r = try await soap.call(.avTransport, "GetTransportSettings", ["InstanceID": "0"])
        return r["PlayMode"] ?? "NORMAL"
    }

    /// Only works while the room plays its queue (playlists, albums, tracks). Radio,
    /// stations and the TV input reject it with UPnP error 712.
    func setPlayMode(_ mode: String) async throws {
        try await soap.call(.avTransport, "SetPlayMode", ["InstanceID": "0", "NewPlayMode": mode])
    }

    /// Turns shuffle on or off, keeping the current repeat setting.
    func setShuffle(_ on: Bool) async throws {
        let current = (try? await playMode()) ?? "NORMAL"
        try await setPlayMode(PlayMode.withShuffle(on, from: current))
    }

    /// What the room is set to play: "x-rincon-queue:…" for its queue (playlists,
    /// albums), the station/stream URI for radio, "x-sonos-htastream:…" for TV.
    /// What the room is set to play: its address, the name given with it (for a station or
    /// channel, e.g. "CH 17 - The Coffee House") and its artwork (a channel's logo).
    func mediaInfo() async throws -> (uri: String, title: String, artURL: URL?) {
        let r = try await soap.call(.avTransport, "GetMediaInfo", ["InstanceID": "0"])
        let meta = XML.leafValues(in: r["CurrentURIMetaData"] ?? "", keepPrefix: true)
        return (r["CurrentURI"] ?? "", meta["dc:title"] ?? "", artworkURL(meta["upnp:albumArtURI"]))
    }

    /// An artwork address from the speaker: relative ones are served by the speaker itself;
    /// internet ones are switched to https, since iOS blocks plain http pictures
    /// (SiriusXM sends http://pri.art.prod.streaming.siriusxm.com/…).
    private func artworkURL(_ raw: String?) -> URL? {
        guard let raw, !raw.isEmpty else { return nil }
        if !raw.hasPrefix("http") { return URL(string: "http://\(host):1400\(raw)") }
        if raw.hasPrefix("http://"), !raw.contains("://\(host)") {
            return URL(string: "https://" + raw.dropFirst("http://".count))
        }
        return URL(string: raw)
    }

    func transportState() async throws -> TransportState {
        let r = try await soap.call(.avTransport, "GetTransportInfo", ["InstanceID": "0"])
        return TransportState(rawValue: r["CurrentTransportState"] ?? "") ?? .unknown
    }

    func trackInfo() async throws -> TrackInfo {
        let r = try await soap.call(.avTransport, "GetPositionInfo", ["InstanceID": "0"])
        let meta = XML.leafValues(in: r["TrackMetaData"] ?? "", keepPrefix: true)

        let artURL = artworkURL(meta["upnp:albumArtURI"])

        var title = meta["dc:title"] ?? ""
        var artist = meta["dc:creator"] ?? ""
        var album = meta["upnp:album"] ?? ""
        var streamInfo = meta["r:streamContent"] ?? ""
        // SiriusXM packs the song into the radio text: "TYPE=SNG|TITLE …|ARTIST …|ALBUM …".
        if let song = StreamContent.parse(streamInfo) {
            if !song.title.isEmpty { title = song.title }
            if !song.artist.isEmpty { artist = song.artist }
            if !song.album.isEmpty { album = song.album }
            streamInfo = ""
        }

        return TrackInfo(
            title: title,
            artist: artist,
            album: album,
            streamInfo: streamInfo,
            uri: r["TrackURI"] ?? "",
            artURL: artURL,
            duration: TimeFormat.seconds(r["TrackDuration"]),
            position: TimeFormat.seconds(r["RelTime"])
        )
    }

    // MARK: Per-speaker volume

    func volume() async throws -> Int {
        let r = try await soap.call(.renderingControl, "GetVolume", ["InstanceID": "0", "Channel": "Master"])
        return Int(r["CurrentVolume"] ?? "") ?? 0
    }

    func setVolume(_ volume: Int) async throws {
        try await soap.call(.renderingControl, "SetVolume",
                            ["InstanceID": "0", "Channel": "Master",
                             "DesiredVolume": String(min(100, max(0, volume)))])
    }

    // MARK: Sound settings (per speaker)

    /// Bass, treble and loudness for this speaker, plus Night Sound and Speech Enhancement
    /// for soundbars (nil when the speaker doesn't have them).
    func soundSettings(homeTheater: Bool) async throws -> SoundSettings {
        var settings = SoundSettings()
        settings.bass = Int(try await soap.call(.renderingControl, "GetBass", ["InstanceID": "0"])["CurrentBass"] ?? "") ?? 0
        settings.treble = Int(try await soap.call(.renderingControl, "GetTreble", ["InstanceID": "0"])["CurrentTreble"] ?? "") ?? 0
        settings.loudness = try await soap.call(.renderingControl, "GetLoudness",
                                                ["InstanceID": "0", "Channel": "Master"])["CurrentLoudness"] == "1"
        if homeTheater {
            settings.nightSound = try? await eqValue("NightMode").map { $0 > 0 }
            settings.speechEnhancement = try? await eqValue("DialogLevel").map { $0 > 0 }
        }
        return settings
    }

    func setBass(_ value: Int) async throws {
        try await soap.call(.renderingControl, "SetBass",
                            ["InstanceID": "0", "DesiredBass": String(min(10, max(-10, value)))])
    }

    func setTreble(_ value: Int) async throws {
        try await soap.call(.renderingControl, "SetTreble",
                            ["InstanceID": "0", "DesiredTreble": String(min(10, max(-10, value)))])
    }

    func setLoudness(_ on: Bool) async throws {
        try await soap.call(.renderingControl, "SetLoudness",
                            ["InstanceID": "0", "Channel": "Master", "DesiredLoudness": on ? "1" : "0"])
    }

    func setNightSound(_ on: Bool) async throws {
        try await soap.call(.renderingControl, "SetEQ",
                            ["InstanceID": "0", "EQType": "NightMode", "DesiredValue": on ? "1" : "0"])
    }

    func setSpeechEnhancement(_ on: Bool) async throws {
        try await soap.call(.renderingControl, "SetEQ",
                            ["InstanceID": "0", "EQType": "DialogLevel", "DesiredValue": on ? "1" : "0"])
    }

    /// A soundbar EQ setting such as "NightMode" or "DialogLevel", or nil if not supported.
    private func eqValue(_ type: String) async throws -> Int? {
        let r = try await soap.call(.renderingControl, "GetEQ", ["InstanceID": "0", "EQType": type])
        return r["CurrentValue"].flatMap { Int($0) }
    }

    func isMuted() async throws -> Bool {
        let r = try await soap.call(.renderingControl, "GetMute", ["InstanceID": "0", "Channel": "Master"])
        return r["CurrentMute"] == "1"
    }

    func setMuted(_ muted: Bool) async throws {
        try await soap.call(.renderingControl, "SetMute",
                            ["InstanceID": "0", "Channel": "Master", "DesiredMute": muted ? "1" : "0"])
    }

    // MARK: Group volume — send to the group coordinator

    func groupVolume() async throws -> Int {
        let r = try await soap.call(.groupRenderingControl, "GetGroupVolume", ["InstanceID": "0"])
        return Int(r["CurrentVolume"] ?? "") ?? 0
    }

    func isGroupMuted() async throws -> Bool {
        let r = try await soap.call(.groupRenderingControl, "GetGroupMute", ["InstanceID": "0"])
        return r["CurrentMute"] == "1"
    }

    func setGroupMuted(_ muted: Bool) async throws {
        try await soap.call(.groupRenderingControl, "SetGroupMute",
                            ["InstanceID": "0", "DesiredMute": muted ? "1" : "0"])
    }

    func setGroupVolume(_ volume: Int) async throws {
        // Snapshot keeps the relative balance between rooms when scaling the group volume.
        try await soap.call(.groupRenderingControl, "SnapshotGroupVolume", ["InstanceID": "0"])
        try await soap.call(.groupRenderingControl, "SetGroupVolume",
                            ["InstanceID": "0", "DesiredVolume": String(min(100, max(0, volume)))])
    }

    // MARK: Home theater (TV / HDMI input)

    /// e.g. "Sonos Arc", "Sonos Beam", "Sonos One".
    /// Reads the speaker's own description: model, serial number, software version, MAC address and more.
    func details() async throws -> SpeakerDetails {
        let data = try await soap.get("/xml/device_description.xml")
        let v = XML.leafValues(in: data)   // first occurrence = the speaker itself, not its sub-devices
        func field(_ key: String) -> String {
            (v[key] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        }
        var d = SpeakerDetails()
        d.roomName = field("roomName")
        d.productName = field("displayName")
        d.modelName = field("modelName")
        d.modelNumber = field("modelNumber")
        d.serialNumber = field("serialNum")
        d.displayVersion = field("displayVersion")
        d.softwareBuild = field("softwareVersion")
        d.hardwareVersion = field("hardwareVersion")
        d.softwareGeneration = field("swGen")
        d.macAddress = field("MACAddress")
        d.playerID = field("UDN").replacingOccurrences(of: "uuid:", with: "")
        d.ipAddress = host
        return d
    }

    func modelName() async throws -> String {
        let data = try await soap.get("/xml/device_description.xml")
        return XML.leafValues(in: data)["modelName"] ?? ""
    }

    /// Soundbars and the Amp have an HDMI (ARC/eARC) or optical TV input.
    static func isHomeTheaterModel(_ model: String) -> Bool {
        let m = model.lowercased()
        return ["arc", "beam", "ray", "playbar", "playbase", "amp"].contains { m.contains($0) }
    }

    /// Switches this speaker to its TV input. Must be sent to the home theater speaker itself,
    /// and that speaker must be its group's coordinator (see `GroupPlayer.switchToTV`).
    func switchToTV(uuid: String) async throws {
        try await soap.call(.avTransport, "SetAVTransportURI",
                            ["InstanceID": "0",
                             "CurrentURI": "x-sonos-htastream:\(uuid):spdif",
                             "CurrentURIMetaData": ""])
        _ = try? await play()
    }

    // MARK: Music sources — send to the group coordinator

    /// Plays (or queues) a Spotify / Apple Music share link through the account linked in the Sonos app.
    /// Uses the share-link method: AddURIToQueue with the service's item ID and account token.
    func playShareLink(_ link: MusicLink, title: String, coordinatorID: String, replaceQueue: Bool, shuffle: Bool = false) async throws {
        if link.kind == .station {
            try await playStation(link, title: title)
            return
        }
        let encoded = link.serviceURI.replacingOccurrences(of: ":", with: "%3a")
        let itemID = link.kind.sonosKey + encoded
        let enqueueURI = link.kind.sonosPrefix + encoded

        var added = false
        var lastError: Error?
        for service in link.service.sonosServiceNumbers {
            let didl = """
            <DIDL-Lite xmlns:dc="http://purl.org/dc/elements/1.1/" \
            xmlns:upnp="urn:schemas-upnp-org:metadata-1-0/upnp/" \
            xmlns:r="urn:schemas-rinconnetworks-com:metadata-1-0/" \
            xmlns="urn:schemas-upnp-org:metadata-1-0/DIDL-Lite/">\
            <item id="\(itemID)" parentID="" restricted="true">\
            <dc:title>\(XML.escape(title))</dc:title>\
            <upnp:class>\(link.kind.upnpClass)</upnp:class>\
            <desc id="cdudn" nameSpace="urn:schemas-rinconnetworks-com:metadata-1-0/">\
            SA_RINCON\(service)_X_#Svc\(service)-0-Token</desc>\
            </item></DIDL-Lite>
            """
            do {
                if replaceQueue {
                    try await soap.call(.avTransport, "RemoveAllTracksFromQueue", ["InstanceID": "0"])
                }
                try await addToQueue(uri: enqueueURI, metadata: didl)
                added = true
                break
            } catch {
                lastError = error
            }
        }
        guard added else {
            throw SonosError.message("Couldn't load from \(link.service.displayName). Make sure \(link.service.displayName) is added in the Sonos app under Your Services. (\(lastError?.localizedDescription ?? "unknown error"))")
        }
        if replaceQueue { try await playQueue(coordinatorID: coordinatorID, shuffle: shuffle) }
    }

    /// Plays a station or channel (Apple Music, Pandora or SiriusXM) directly, the way Sonos plays a station
    /// favorite: `x-sonosapi-radio:<station>?sid=<service>&flags=…&sn=<account>`. Sonos also
    /// wants the account's number (sn) and token, so these are copied from one of your Sonos
    /// Favorites from the same service when there is one, with the generic account as a fallback.
    /// (Formats taken from station favorites on a real system.)
    private func playStation(_ link: MusicLink, title: String) async throws {
        let encoded = link.serviceURI.replacingOccurrences(of: ":", with: "%3a")
        let sid = link.service.sonosServiceID
        let service = link.service.sonosServiceNumbers.first ?? ""
        let format = link.service.stationFormat

        var accounts: [(sn: String, token: String)] = []
        for favorite in (try? await favorites()) ?? [] where favorite.uri.contains("sid=\(sid)&") {
            guard let sn = URLComponents(string: "x://x?" + (favorite.uri.split(separator: "?", maxSplits: 1).last.map(String.init) ?? ""))?
                    .queryItems?.first(where: { $0.name == "sn" })?.value,
                  let range = favorite.metadata.range(of: "SA_RINCON\(service)_X_#Svc\(service)-[^<]+?-Token",
                                                       options: .regularExpression) else { continue }
            let token = String(favorite.metadata[range])
            if !accounts.contains(where: { $0.sn == sn && $0.token == token }) { accounts.append((sn, token)) }
        }
        accounts.append(("1", "SA_RINCON\(service)_X_#Svc\(service)-0-Token"))

        var lastError: Error = SonosError.message("Couldn't play this station.")
        for account in accounts {
            let uri = "\(format.scheme)\(encoded)?sid=\(sid)&flags=\(format.flags)&sn=\(account.sn)"
            let didl = """
            <DIDL-Lite xmlns:dc="http://purl.org/dc/elements/1.1/" \
            xmlns:upnp="urn:schemas-upnp-org:metadata-1-0/upnp/" \
            xmlns:r="urn:schemas-rinconnetworks-com:metadata-1-0/" \
            xmlns="urn:schemas-upnp-org:metadata-1-0/DIDL-Lite/">\
            <item id="\(format.itemKey)\(encoded)" parentID="\(format.itemKey)\(encoded)" restricted="true">\
            <dc:title>\(XML.escape(title))</dc:title>\
            <upnp:class>object.item.audioItem.audioBroadcast</upnp:class>\
            <desc id="cdudn" nameSpace="urn:schemas-rinconnetworks-com:metadata-1-0/">\(account.token)</desc>\
            </item></DIDL-Lite>
            """
            do {
                try await soap.call(.avTransport, "SetAVTransportURI",
                                    ["InstanceID": "0", "CurrentURI": uri, "CurrentURIMetaData": didl])
                try await play()
                return
            } catch {
                lastError = error
            }
        }
        throw lastError
    }

    /// Plays an internet radio stream or audio file directly (no account, no queue).
    /// Tries the link as is first, then Sonos's "mp3radio" form, which some streams need.
    func playStream(_ stream: StreamLink, title: String) async throws {
        var link = stream
        if link.isPlaylistFile, link.playURL == nil { link = await StreamLink.resolve(link).link }
        let url = link.streamURL
        let didl = """
        <DIDL-Lite xmlns:dc="http://purl.org/dc/elements/1.1/" \
        xmlns:upnp="urn:schemas-upnp-org:metadata-1-0/upnp/" \
        xmlns:r="urn:schemas-rinconnetworks-com:metadata-1-0/" \
        xmlns="urn:schemas-upnp-org:metadata-1-0/DIDL-Lite/">\
        <item id="R:0/0/0" parentID="R:0/0" restricted="true">\
        <dc:title>\(XML.escape(title))</dc:title>\
        <upnp:class>object.item.audioItem.audioBroadcast</upnp:class>\
        <desc id="cdudn" nameSpace="urn:schemas-rinconnetworks-com:metadata-1-0/">SA_RINCON65031_</desc>\
        </item></DIDL-Lite>
        """
        var candidates = [url]
        if let schemeEnd = url.range(of: "://") {
            candidates.append("x-rincon-mp3radio://" + url[schemeEnd.upperBound...])
        }
        var lastError: Error?
        for uri in candidates {
            do {
                try await soap.call(.avTransport, "SetAVTransportURI",
                                    ["InstanceID": "0", "CurrentURI": uri, "CurrentURIMetaData": didl])
                try await play()
                return
            } catch {
                lastError = error
            }
        }
        throw SonosError.message("Sonos couldn't play that link. Check that it's a direct audio stream. (\(lastError?.localizedDescription ?? "unknown error"))")
    }

    /// Plays a Sonos Favorite. Playlists/albums go through the queue; stations and
    /// streams (Pandora, radio, Apple Music stations…) play directly.
    func playFavorite(_ favorite: SonosFavorite, coordinatorID: String, replaceQueue: Bool, shuffle: Bool = false) async throws {
        if favorite.isQueueable {
            if replaceQueue {
                try await soap.call(.avTransport, "RemoveAllTracksFromQueue", ["InstanceID": "0"])
            }
            try await addToQueue(uri: favorite.uri, metadata: favorite.metadata)
            if replaceQueue { try await playQueue(coordinatorID: coordinatorID, shuffle: shuffle) }
        } else {
            guard replaceQueue else {
                throw SonosError.message("Stations and live streams can't be added to the queue. Tap the tile to play it instead.")
            }
            try await soap.call(.avTransport, "SetAVTransportURI",
                                ["InstanceID": "0", "CurrentURI": favorite.uri, "CurrentURIMetaData": favorite.metadata])
            try await play()
        }
    }

    /// Lists the Sonos Favorites saved in the Sonos app (any service).
    func favorites() async throws -> [SonosFavoriteItem] {
        let r = try await soap.call(.contentDirectory, "Browse",
                                    ["ObjectID": "FV:2",
                                     "BrowseFlag": "BrowseDirectChildren",
                                     "Filter": "dc:title,res,dc:creator,upnp:albumArtURI,r:description,r:resMD",
                                     "StartingIndex": "0",
                                     "RequestedCount": "200",
                                     "SortCriteria": ""])
        return DIDLItemParser.parse(r["Result"] ?? "").compactMap { item in
            guard let uri = item["res"], !uri.isEmpty else { return nil }
            var artURL: URL?
            if let art = item["upnp:albumArtURI"], !art.isEmpty {
                artURL = art.hasPrefix("http") ? URL(string: art) : URL(string: "http://\(host):1400\(art)")
            }
            return SonosFavoriteItem(
                id: item["@id"] ?? uri,
                title: item["dc:title"] ?? "Favorite",
                uri: uri,
                metadata: item["r:resMD"] ?? "",
                artURL: artURL,
                serviceName: item["r:description"]
            )
        }
    }

    private func addToQueue(uri: String, metadata: String) async throws {
        try await soap.call(.avTransport, "AddURIToQueue",
                            ["InstanceID": "0",
                             "EnqueuedURI": uri,
                             "EnqueuedURIMetaData": metadata,
                             "DesiredFirstTrackNumberEnqueued": "0",
                             "EnqueueAsNext": "0"])
    }

    /// Points the room at its queue (also switches away from TV/radio) and starts at track 1.
    /// With `shuffle`, shuffle is turned on first, so "track 1" is a random track.
    private func playQueue(coordinatorID: String, shuffle: Bool = false) async throws {
        try await soap.call(.avTransport, "SetAVTransportURI",
                            ["InstanceID": "0", "CurrentURI": "x-rincon-queue:\(coordinatorID)#0", "CurrentURIMetaData": ""])
        if shuffle { try? await setShuffle(true) }
        _ = try? await soap.call(.avTransport, "Seek", ["InstanceID": "0", "Unit": "TRACK_NR", "Target": "1"])
        try await play()
    }

    // MARK: Topology & grouping

    func zoneGroups() async throws -> [ZoneGroup] {
        let r = try await soap.call(.zoneGroupTopology, "GetZoneGroupState")
        return ZoneGroupStateParser.parse(r["ZoneGroupState"] ?? "")
    }

    /// Makes this speaker join the group led by `coordinatorID`.
    func join(coordinatorID: String) async throws {
        try await soap.call(.avTransport, "SetAVTransportURI",
                            ["InstanceID": "0", "CurrentURI": "x-rincon:\(coordinatorID)", "CurrentURIMetaData": ""])
    }

    /// Removes this speaker from its current group.
    func leaveGroup() async throws {
        try await soap.call(.avTransport, "BecomeCoordinatorOfStandaloneGroup", ["InstanceID": "0"])
    }
}
