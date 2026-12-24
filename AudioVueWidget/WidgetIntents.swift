import AppIntents
import WidgetKit

// MARK: - Choosing the widget's room

struct RoomEntity: AppEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Room"
    static var defaultQuery = RoomQuery()

    let id: String
    let name: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)")
    }
}

struct RoomQuery: EntityQuery {
    func entities(for identifiers: [String]) async throws -> [RoomEntity] {
        SharedStore.rooms
            .filter { identifiers.contains($0.id) }
            .map { RoomEntity(id: $0.id, name: $0.name) }
    }

    func suggestedEntities() async throws -> [RoomEntity] {
        SharedStore.rooms.map { RoomEntity(id: $0.id, name: $0.name) }
    }

    func defaultResult() async -> RoomEntity? {
        SharedStore.rooms.first.map { RoomEntity(id: $0.id, name: $0.name) }
    }
}

/// The widget's settings (press and hold the widget ▸ Edit Widget).
struct SelectRoomIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "Choose Room"
    static var description = IntentDescription("Pick the Sonos room this widget shows and controls.")

    @Parameter(title: "Room")
    var room: RoomEntity?

    init() {}
}

// MARK: - Widget buttons

/// Runs a command on a room, then waits a moment so the widget's refresh (which WidgetKit
/// starts right after a button's intent finishes) sees the new song or state.
private func control(_ roomID: String, _ command: (WidgetSonos) async throws -> Void) async {
    guard SharedStore.isPro, let room = SharedStore.room(id: roomID) else { return }
    try? await command(WidgetSonos(host: room.host))
    try? await Task.sleep(for: .milliseconds(600))
}

struct PlayPauseIntent: AppIntent {
    static var title: LocalizedStringResource = "Play or Pause"
    static var isDiscoverable = false

    @Parameter(title: "Room ID")
    var roomID: String

    init() {}
    init(roomID: String) { self.roomID = roomID }

    func perform() async throws -> some IntentResult {
        await control(roomID) { try await $0.playPause() }
        return .result()
    }
}

struct NextTrackIntent: AppIntent {
    static var title: LocalizedStringResource = "Next Track"
    static var isDiscoverable = false

    @Parameter(title: "Room ID")
    var roomID: String

    init() {}
    init(roomID: String) { self.roomID = roomID }

    func perform() async throws -> some IntentResult {
        await control(roomID) { try await $0.next() }
        return .result()
    }
}

struct ChangeVolumeIntent: AppIntent {
    static var title: LocalizedStringResource = "Change Volume"
    static var isDiscoverable = false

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
        await control(roomID) { try await $0.changeVolume(by: delta) }
        return .result()
    }
}
