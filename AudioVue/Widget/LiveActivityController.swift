import ActivityKit
import Foundation

/// Starts, updates and ends the Lock Screen card (Live Activity) for the room you're using.
/// Called each time a room's screen refreshes. Only one room's card is shown at a time.
/// Part of AudioVue Pro. People can turn Live Activities off in Settings ▸ AudioVue.
@MainActor
enum LiveActivityController {
    static func update(group: ZoneGroup, state: TransportState, track: TrackInfo, volume: Int, muted: Bool) {
        let roomID = group.coordinator.id
        let activities = Activity<RoomActivityAttributes>.activities
        let existing = activities.first { $0.attributes.roomID == roomID }

        // Stopped (the None tile, Stop All Rooms or the Sonos app): remove the card.
        if state == .stopped, !track.isTV {
            if let existing { end(existing) }
            return
        }

        let content = RoomActivityAttributes.ContentState.make(
            roomID: roomID,
            title: track.displayTitle,
            subtitle: track.displaySubtitle,
            isTV: track.isTV,
            isPlaying: state.isPlaying,
            volume: volume,
            muted: muted
        )

        if let existing {
            guard existing.content.state != content else { return }
            Task { await existing.update(ActivityContent(state: content, staleDate: nil)) }
            return
        }

        // Start a card only for a room that's playing (or on TV), with Pro and permission.
        guard state.isPlaying || track.isTV, SharedStore.isPro,
              ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        for other in activities { end(other) }
        _ = try? Activity.request(
            attributes: RoomActivityAttributes(roomID: roomID, roomName: group.name),
            content: ActivityContent(state: content, staleDate: nil),
            pushType: nil
        )
    }

    static func endAll() {
        for activity in Activity<RoomActivityAttributes>.activities { end(activity) }
    }

    private static func end(_ activity: Activity<RoomActivityAttributes>) {
        Task { await activity.end(nil, dismissalPolicy: .immediate) }
    }
}
