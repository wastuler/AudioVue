import Foundation
import Observation

/// Live state and controls for one group, polled while its screen is visible.
@Observable
@MainActor
final class GroupPlayer {
    var group: ZoneGroup
    private(set) var state: TransportState = .unknown
    private(set) var track: TrackInfo = .empty
    private(set) var groupVolume: Double = 0
    private(set) var groupMuted = false
    private(set) var shuffle = false
    private(set) var repeatMode: RepeatMode = .off
    /// The room's current media URI (queue, station or TV), used to highlight the playing source.
    private(set) var mediaURI = ""
    /// The station or channel's name while the room plays radio (e.g. "Classic Rewind"),
    /// shown above the song. Empty for playlists, albums and TV.
    private(set) var stationName = ""
    /// The station or channel's own artwork (its logo), from the speaker.
    private(set) var stationArtURL: URL?
    /// The saved source last started in this room from AudioVue (remembered between launches).
    private(set) var startedSourceID: String?
    private(set) var volumes: [String: Double] = [:]
    private(set) var muted: [String: Bool] = [:]
    var errorMessage: String?

    @ObservationIgnored private var lastVolumeChange = Date.distantPast
    @ObservationIgnored private var groupVolumeTask: Task<Void, Never>?
    @ObservationIgnored private var volumeTasks: [String: Task<Void, Never>] = [:]

    private var coordinator: SonosDevice { SonosDevice(host: group.coordinator.host) }

    /// The Sample Room: everything below is simulated on the phone, with no network.
    var isSample: Bool { SampleRoom.isSample(group.coordinator.id) }
    @ObservationIgnored private var sampleIndex = 0
    @ObservationIgnored private var sampleLastTick = Date()
    @ObservationIgnored private var sampleStarted = false

    init(group: ZoneGroup) {
        self.group = group
        startedSourceID = UserDefaults.standard.string(forKey: Self.startedKey(group.id))
    }

    private static func startedKey(_ groupID: String) -> String { "startedSource.\(groupID)" }

    // MARK: Which source is playing

    /// True when this saved source is what the room is playing now.
    /// Stations and streams are matched by their URI, so they light up even when started
    /// from the Sonos app. Playlists and albums play through the queue, so they light up
    /// when AudioVue started them and the room is still on its queue.
    func isPlaying(_ source: SavedSource) -> Bool {
        if isSample { return state != .stopped && !track.isTV && startedSourceID == source.id }
        guard !track.isTV, !mediaURI.isEmpty, state != .stopped else { return false }
        if let favorite = source.favorite, !favorite.isQueueable {
            return Self.sameStream(favorite.uri, mediaURI)
        }
        if let link = source.link, link.kind == .station {
            return mediaURI.contains(link.itemID)
        }
        if let stream = source.stream {
            // Sonos may report the link as given or in its "x-rincon-mp3radio://" form.
            let strip = { (s: String) -> String in
                guard let r = s.range(of: "://") else { return s }
                return String(s[r.upperBound...])
            }
            return strip(stream.streamURL) == strip(mediaURI) || strip(stream.url) == strip(mediaURI)
        }
        return mediaURI.hasPrefix("x-rincon-queue:") && startedSourceID == source.id
    }

    /// True when two station addresses are the same station. Sonos often reports a favorite
    /// differently from how it's saved: another scheme (a SiriusXM favorite saved as
    /// x-sonosapi-stream: plays as x-sonosapi-hls:), other letter case in escapes (%3A / %3a)
    /// and other settings after "?". So compare only the station part.
    private static func sameStream(_ a: String, _ b: String) -> Bool {
        if a == b { return true }
        let key = { (s: String) -> String in
            var s = s.split(separator: "?", maxSplits: 1).first.map(String.init) ?? s
            if let colon = s.firstIndex(of: ":") { s = String(s[s.index(after: colon)...]) }   // drop the scheme
            return (s.removingPercentEncoding ?? s).lowercased()
        }
        let ka = key(a), kb = key(b)
        return !ka.isEmpty && ka == kb
    }

    private func rememberStarted(_ sourceID: String?) {
        startedSourceID = sourceID
        UserDefaults.standard.set(sourceID, forKey: Self.startedKey(group.id))
    }

    /// Polls until the calling task is cancelled (i.e. the view disappears).
    func run() async {
        while !Task.isCancelled {
            await refresh()
            try? await Task.sleep(for: .seconds(2))
        }
    }

    func refresh() async {
        if isSample { sampleTick(); return }
        let device = coordinator
        do {
            async let newState = device.transportState()
            async let newTrack = device.trackInfo()
            state = try await newState
            track = try await newTrack
            if let media = try? await device.mediaInfo() {
                let uri = media.uri
                mediaURI = uri
                let isRadio = !uri.isEmpty && !uri.hasPrefix("x-rincon-queue:") && !uri.hasPrefix("x-sonos-htastream:")
                stationName = isRadio ? media.title : ""
                stationArtURL = isRadio ? media.artURL : nil
                // The room moved off its queue (TV, radio…), so a playlist we started is no longer playing.
                if !uri.isEmpty, !uri.hasPrefix("x-rincon-queue:"), startedSourceID != nil { rememberStarted(nil) }
            }
            if let mode = try? await device.playMode() {
                shuffle = PlayMode.isShuffle(mode)
                repeatMode = PlayMode.repeatMode(mode)
            }

            // Don't fight the user's finger while they're dragging a slider.
            if Date().timeIntervalSince(lastVolumeChange) > 3 {
                groupVolume = Double(try await device.groupVolume())
                groupMuted = try await device.isGroupMuted()
                for member in group.members {
                    let speaker = SonosDevice(host: member.host)
                    volumes[member.id] = Double(try await speaker.volume())
                    muted[member.id] = try await speaker.isMuted()
                }
            }
            errorMessage = nil
            LiveActivityController.update(group: group, state: state, track: track,
                                          volume: Int(groupVolume.rounded()), muted: groupMuted)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    // MARK: Transport

    func togglePlayPause() async {
        if isSample {
            if track.isTV {
                errorMessage = "TV audio can't be paused from Sonos. Pause it on the TV instead."
            } else {
                sampleTick()
                if state == .stopped { sampleLoad(sampleIndex, station: nil) }
                state = state.isPlaying ? .paused : .playing
            }
            return
        }
        let device = coordinator
        errorMessage = nil

        if state.isPlaying {
            do {
                try await device.pause()
            } catch let error as SonosError where error.upnpCode == "701" {
                // Live radio and TV/line-in can't be paused (UPnP 701). Fall back to Stop.
                do {
                    try await device.stop()
                } catch let stopError as SonosError where stopError.upnpCode == "701" {
                    // Stop isn't allowed either (typically the TV input) or it's already stopped.
                    if track.isTV {
                        errorMessage = "TV audio can't be paused from Sonos. Pause it on the TV instead."
                    }
                } catch {
                    errorMessage = error.localizedDescription
                }
            } catch {
                errorMessage = error.localizedDescription
            }
        } else {
            do {
                try await device.play()
            } catch let error as SonosError where error.upnpCode == "701" {
                errorMessage = "There's nothing to play in this room. Choose something in the Sonos app first."
            } catch {
                errorMessage = error.localizedDescription
            }
        }

        // Read the real state back from the speaker instead of guessing,
        // keeping any message from above (refresh() clears errors on success).
        let message = errorMessage
        await refresh()
        if let message { errorMessage = message }
    }

    /// The "None" source: stops this room, including the TV input, like Stop All Rooms.
    func stopRoom() async {
        errorMessage = nil
        if isSample {
            state = .stopped
            track = SampleRoom.tracks[sampleIndex]
            mediaURI = ""
            stationName = ""
            rememberStarted(nil)
            return
        }
        await perform { try await coordinator.stopIncludingTV(coordinatorID: group.coordinator.id) }
        let message = errorMessage
        await refresh()
        if let message { errorMessage = message }
    }

    func next() async {
        if isSample { sampleSkip(by: 1); return }
        await perform { try await coordinator.next() }
        await refresh()
    }

    func previous() async {
        if isSample { sampleSkip(by: -1); return }
        await perform { try await coordinator.previous() }
        await refresh()
    }

    /// Shuffle only applies to the queue (playlists, albums, tracks), not radio or TV.
    func toggleShuffle() async {
        let newValue = !shuffle
        shuffle = newValue
        errorMessage = nil
        if isSample { return }
        do {
            try await coordinator.setShuffle(newValue)
        } catch let error as SonosError where error.upnpCode == "712" {
            shuffle = !newValue
            errorMessage = "Shuffle works with playlists and albums, not radio, stations or TV."
        } catch {
            shuffle = !newValue
            errorMessage = error.localizedDescription
        }
    }

    /// Cycles repeat Off → All → One, keeping shuffle as it is.
    func cycleRepeat() async {
        let old = repeatMode
        repeatMode = old.next
        errorMessage = nil
        if isSample { return }
        do {
            try await coordinator.setPlayMode(PlayMode.make(shuffle: shuffle, repeat: repeatMode))
        } catch let error as SonosError where error.upnpCode == "712" {
            repeatMode = old
            errorMessage = "Repeat works with playlists and albums, not radio, stations or TV."
        } catch {
            repeatMode = old
            errorMessage = error.localizedDescription
        }
    }

    func seek(to seconds: TimeInterval) async {
        track.position = seconds
        if isSample { sampleLastTick = .now; return }
        await perform { try await coordinator.seek(to: seconds) }
    }

    // MARK: Saved sources

    /// Plays a saved source (share link or Sonos Favorite) in this group now,
    /// or adds it to the end of the queue.
    func play(_ source: SavedSource, replaceQueue: Bool = true, shuffle: Bool = false) async {
        if isSample {
            errorMessage = nil
            guard replaceQueue else { return }
            self.shuffle = shuffle
            sampleIndex = shuffle ? Int.random(in: 0..<SampleRoom.tracks.count) : 0
            sampleLoad(sampleIndex, station: source.canQueue ? nil : source.displayTitle)
            state = .playing
            rememberStarted(source.id)
            return
        }
        let device = coordinator
        let coordinatorID = group.coordinator.id
        errorMessage = nil
        if let link = source.link {
            do {
                try await device.playShareLink(link, title: source.displayTitle,
                                               coordinatorID: coordinatorID, replaceQueue: replaceQueue, shuffle: shuffle)
            } catch let error as SonosError {
                // The speaker answered but refused the link. Almost always this means the
                // music service isn't added in the Sonos app, so say exactly what to do.
                if error.isBlockedBySonosSettings {
                    errorMessage = error.localizedDescription
                } else {
                    switch error {
                    case .upnpFault, .http: errorMessage = Self.serviceSetupMessage(for: link)
                    default:                errorMessage = error.localizedDescription
                    }
                }
            } catch {
                errorMessage = error.localizedDescription
            }
        } else {
            await perform {
                if let favorite = source.favorite {
                    try await device.playFavorite(favorite, coordinatorID: coordinatorID, replaceQueue: replaceQueue, shuffle: shuffle)
                } else if let stream = source.stream {
                    try await device.playStream(stream, title: source.displayTitle)
                }
            }
        }
        if replaceQueue, errorMessage == nil { rememberStarted(source.id) }
        let message = errorMessage
        await refresh()
        if let message { errorMessage = message }
    }

    // MARK: Volume (debounced so dragging a slider doesn't flood the speaker)

    func setGroupVolume(_ value: Double) {
        groupVolume = value
        lastVolumeChange = .now
        groupVolumeTask?.cancel()
        if isSample { return }
        let device = coordinator
        groupVolumeTask = Task {
            try? await Task.sleep(for: .milliseconds(120))
            guard !Task.isCancelled else { return }
            await perform { try await device.setGroupVolume(Int(value.rounded())) }
        }
    }

    func setVolume(_ value: Double, for speaker: Speaker) {
        volumes[speaker.id] = value
        lastVolumeChange = .now
        volumeTasks[speaker.id]?.cancel()
        if isSample { groupVolume = value; return }
        volumeTasks[speaker.id] = Task {
            try? await Task.sleep(for: .milliseconds(120))
            guard !Task.isCancelled else { return }
            await perform { try await SonosDevice(host: speaker.host).setVolume(Int(value.rounded())) }
        }
    }

    /// Mutes or unmutes the whole room (every speaker in the group).
    func setGroupMuted(_ muted: Bool) async {
        groupMuted = muted
        for member in group.members { self.muted[member.id] = muted }
        lastVolumeChange = .now
        if isSample { return }
        let device = coordinator
        await perform { try await device.setGroupMuted(muted) }
    }

    func toggleMute(_ speaker: Speaker) async {
        let newValue = !(muted[speaker.id] ?? false)
        muted[speaker.id] = newValue
        if group.members.count == 1 { groupMuted = newValue }   // keep the Mute chip in step
        lastVolumeChange = .now
        if isSample { return }
        await perform { try await SonosDevice(host: speaker.host).setMuted(newValue) }
    }

    // MARK: Sample Room simulation

    /// Called on each refresh (every 2 seconds): starts the sample the first time, then
    /// moves the song along and goes to the next one at the end.
    private func sampleTick() {
        let now = Date()
        defer { sampleLastTick = now }
        if !sampleStarted {
            sampleStarted = true
            groupVolume = 25
            volumes[SampleRoom.speakerID] = 25
            sampleLoad(0, station: nil)
            state = .playing
            return
        }
        guard state == .playing, !track.isTV else { return }
        track.position += now.timeIntervalSince(sampleLastTick)
        if track.duration > 0, track.position >= track.duration {
            if repeatMode == .one { track.position = 0 } else { sampleSkip(by: 1) }
        }
    }

    private func sampleSkip(by step: Int) {
        guard !track.isTV else { return }
        let count = SampleRoom.tracks.count
        sampleIndex = shuffle ? Int.random(in: 0..<count) : (sampleIndex + step + count) % count
        sampleLoad(sampleIndex, station: stationName.isEmpty ? nil : stationName)
        if state == .stopped { state = .playing }
    }

    /// Shows a sample song: as a playlist track, or under a station name for radio.
    private func sampleLoad(_ index: Int, station: String?) {
        var song = SampleRoom.tracks[index]
        song.position = 0
        if station != nil { song.duration = 0 }    // radio has no song length
        track = song
        stationName = station ?? ""
        stationArtURL = nil
        mediaURI = station == nil ? "x-rincon-queue:\(SampleRoom.speakerID)#0" : "sample-radio"
        sampleLastTick = .now
    }

    /// The Sample Room's TV tile.
    func sampleSwitchToTV() {
        track = TrackInfo(uri: "x-sonos-htastream:\(SampleRoom.speakerID):spdif")
        mediaURI = track.uri
        stationName = ""
        state = .playing
        rememberStarted(nil)
    }

    /// Friendly explanation for a music link the speaker wouldn't play.
    static func serviceSetupMessage(for link: MusicLink) -> String {
        let service = link.service.displayName
        let kind = link.kind.displayName
        if link.kind == .station {
            return "Sonos couldn't play this \(service) station. Make sure \(service) is added in the Sonos app (Settings ▸ Services & Voice), then try again. If it still won't play, mark the station as a favorite (the heart) in the Sonos app and add it from Sonos Favorites instead."
        }
        return "Sonos couldn't play this \(service) \(kind). Make sure \(service) is added in the Sonos app (Settings ▸ Services & Voice) and the \(kind) is public, then try again."
    }

    private func perform(_ operation: () async throws -> Void) async {
        do {
            try await operation()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
