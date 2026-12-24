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
        let state = RoomActivityAttributes.ContentState(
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
