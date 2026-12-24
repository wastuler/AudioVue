import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

/// The Lock Screen card and Dynamic Island for a playing room.
struct RoomLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: RoomActivityAttributes.self) { context in
            LockScreenCard(attributes: context.attributes, state: context.state)
                .padding(16)
        } dynamicIsland: { context in
            let state = context.state
            let roomID = context.attributes.roomID
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Image(systemName: state.isTV ? "tv" : "hifispeaker.fill")
                        .font(.title2)
                        .foregroundStyle(.tint)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    VolumeBadge(state: state)
                }
                DynamicIslandExpandedRegion(.center) {
                    VStack(spacing: 1) {
                        Text(context.attributes.roomName)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Text(state.title).font(.headline).lineLimit(1)
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    ActivityControls(roomID: roomID, state: state)
                        .padding(.top, 4)
                }
            } compactLeading: {
                Image(systemName: state.isTV ? "tv" : "hifispeaker.fill")
                    .foregroundStyle(.tint)
            } compactTrailing: {
                VolumeBadge(state: state)
            } minimal: {
                Image(systemName: state.isTV ? "tv" : "hifispeaker.fill")
                    .foregroundStyle(.tint)
            }
        }
    }
}

private struct LockScreenCard: View {
    let attributes: RoomActivityAttributes
    let state: RoomActivityAttributes.ContentState

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(attributes.roomName).font(.headline).lineLimit(1)
                Spacer()
                Text("AUDIOVUE")
                    .font(.caption2.weight(.bold))
                    .kerning(1.5)
                    .foregroundStyle(.secondary)
            }
            HStack(spacing: 8) {
                Image(systemName: state.isTV ? "tv" : "music.note")
                    .foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 0) {
                    Text(state.title).font(.subheadline.weight(.semibold)).lineLimit(1)
                    if !state.subtitle.isEmpty {
                        Text(state.subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                Spacer()
                VolumeBadge(state: state)
            }
            ActivityControls(roomID: attributes.roomID, state: state)
        }
    }
}

private struct VolumeBadge: View {
    let state: RoomActivityAttributes.ContentState

    var body: some View {
        Label("\(state.volume)", systemImage: state.muted ? "speaker.slash.fill" : "speaker.wave.2.fill")
            .font(.caption.weight(.semibold).monospacedDigit())
            .foregroundStyle(state.muted ? .red : .secondary)
    }
}

/// Mute, volume down, play/pause (not for TV) and volume up, like the Sonos app's card.
private struct ActivityControls: View {
    let roomID: String
    let state: RoomActivityAttributes.ContentState

    var body: some View {
        HStack(spacing: 8) {
            pill(ActivityMuteIntent(roomID: roomID),
                 icon: state.muted ? "speaker.slash.fill" : "speaker.wave.1.fill",
                 label: state.muted ? "Unmute" : "Mute",
                 tint: state.muted ? .red : .primary)
            pill(ActivityVolumeIntent(roomID: roomID, delta: -5), icon: "minus", label: "Volume down")
            if !state.isTV {
                pill(ActivityPlayPauseIntent(roomID: roomID),
                     icon: state.isPlaying ? "pause.fill" : "play.fill",
                     label: state.isPlaying ? "Pause" : "Play")
            }
            pill(ActivityVolumeIntent(roomID: roomID, delta: 5), icon: "plus", label: "Volume up")
        }
    }

    private func pill<I: AppIntent>(_ intent: I, icon: String, label: String, tint: Color = .primary) -> some View {
        Button(intent: intent) {
            Image(systemName: icon)
                .font(.body.weight(.semibold))
                .foregroundStyle(tint)
                .frame(maxWidth: .infinity, minHeight: 34)
                .background(.quaternary, in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}
