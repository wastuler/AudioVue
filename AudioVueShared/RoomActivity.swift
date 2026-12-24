import ActivityKit
import AppIntents
import Foundation

// The Lock Screen / Dynamic Island card for a room (a Live Activity). Shared by the app,
// which starts and updates it, and the widget extension, which draws it.

nonisolated struct RoomActivityAttributes: ActivityAttributes {
    nonisolated struct ContentState: Codable, Hashable, Sendable {
        var title: String
        var subtitle: String
        var isTV: Bool
        var isPlaying: Bool
        var volume: Int
        var muted: Bool
        /// Up to three saved volume presets for one-tap levels.
        var presets: [Int]
        /// The room leads with a soundbar and isn't on TV, so a "TV" button makes sense.
        var canSwitchToTV: Bool

        /// Fills in the presets and TV button from what the app shared.
        static func make(roomID: String, title: String, subtitle: String, isTV: Bool,
                         isPlaying: Bool, volume: Int, muted: Bool) -> ContentState {
            ContentState(
                title: title, subtitle: subtitle, isTV: isTV, isPlaying: isPlaying,
                volume: volume, muted: muted,
                presets: Array(SharedStore.presets(for: roomID).prefix(3)),
                canSwitchToTV: !isTV && SharedStore.room(id: roomID)?.isHomeTheater == true
            )
        }
    }

    /// The room's speaker ID (its group's coordinator), used to find its address.
    var roomID: String
    var roomName: String
}

// MARK: - Buttons on the card

/// The card's buttons wake AudioVue briefly in the background (that's what
/// `LiveActivityIntent` does), send the command to the speakers, then refresh the card.
/// No server is involved.
nonisolated enum RoomActivityUpdater {
    static func run(_ roomID: String, _ command: (WidgetSonos) async throws -> Void) async {
        guard let room = SharedStore.room(id: roomID) else { return }
        let sonos = WidgetSonos(host: room.host)
        try? await command(sonos)
        try? await Task.sleep(for: .milliseconds(400))
        await refresh(roomID, sonos: sonos)
    }

    static func refresh(_ roomID: String, sonos: WidgetSonos) async {
        guard let playing = try? await sonos.nowPlaying() else { return }
        let muted = (try? await sonos.isMuted()) ?? false
        let state = RoomActivityAttributes.ContentState.make(
            roomID: roomID,
            title: playing.displayTitle,
            subtitle: playing.displaySubtitle,
            isTV: playing.isTV,
            isPlaying: playing.isPlaying,
            volume: playing.volume ?? 0,
            muted: muted
        )
        for activity in Activity<RoomActivityAttributes>.activities where activity.attributes.roomID == roomID {
            await activity.update(ActivityContent(state: state, staleDate: nil))
        }
    }

    static func endCards(for roomID: String) async {
        for activity in Activity<RoomActivityAttributes>.activities where activity.attributes.roomID == roomID {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
    }
}

nonisolated struct ActivityVolumeIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Change Room Volume"
    static let isDiscoverable = false

    @Parameter(title: "Room ID")
    var roomID: String

    @Parameter(title: "Change")
    var delta: Int

    init() {}
    init(roomID: String, delta: Int) {
        self.roomID = roomID
        self.delta = delta
    }

    func perform() async throws -> some IntentResult {
        let delta = delta
        await RoomActivityUpdater.run(roomID) { try await $0.changeVolume(by: delta) }
        return .result()
    }
}

nonisolated struct ActivityMuteIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Mute or Unmute Room"
    static let isDiscoverable = false

    @Parameter(title: "Room ID")
    var roomID: String

    init() {}
    init(roomID: String) { self.roomID = roomID }

    func perform() async throws -> some IntentResult {
        await RoomActivityUpdater.run(roomID) { try await $0.toggleMute() }
        return .result()
    }
}

nonisolated struct ActivityPlayPauseIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Play or Pause Room"
    static let isDiscoverable = false

    @Parameter(title: "Room ID")
    var roomID: String

    init() {}
    init(roomID: String) { self.roomID = roomID }

    func perform() async throws -> some IntentResult {
        await RoomActivityUpdater.run(roomID) { try await $0.playPause() }
        return .result()
    }
}

nonisolated struct ActivityStopIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Stop Room"
    static let isDiscoverable = false

    @Parameter(title: "Room ID")
    var roomID: String

    init() {}
    init(roomID: String) { self.roomID = roomID }

    /// Stops the room like the None tile, then removes the card.
    func perform() async throws -> some IntentResult {
        if let room = SharedStore.room(id: roomID) {
            try? await WidgetSonos(host: room.host).stop(coordinatorID: roomID)
        }
        await RoomActivityUpdater.endCards(for: roomID)
        return .result()
    }
}

nonisolated struct ActivityPresetIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Set Room Volume"
    static let isDiscoverable = false

    @Parameter(title: "Room ID")
    var roomID: String

    @Parameter(title: "Level")
    var level: Int

    init() {}
    init(roomID: String, level: Int) {
        self.roomID = roomID
        self.level = level
    }

    func perform() async throws -> some IntentResult {
        let level = level
        await RoomActivityUpdater.run(roomID) { try await $0.setVolume(level) }
        return .result()
    }
}

nonisolated struct ActivitySwitchToTVIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Switch Room to TV"
    static let isDiscoverable = false

    @Parameter(title: "Room ID")
    var roomID: String

    init() {}
    init(roomID: String) { self.roomID = roomID }

    func perform() async throws -> some IntentResult {
        let roomID = roomID
        await RoomActivityUpdater.run(roomID) { try await $0.switchToTV(speakerID: roomID) }
        return .result()
    }
}
