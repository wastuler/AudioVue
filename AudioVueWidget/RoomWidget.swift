import SwiftUI
import UIKit
import WidgetKit

// MARK: - Timeline

struct RoomEntry: TimelineEntry {
    enum Status { case ok, needsPro, noRooms, unreachable }

    let date: Date
    var status: Status = .ok
    var room: WidgetRoom?
    var playing = NowPlaying()
    var artwork: UIImage?
}

struct RoomProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> RoomEntry {
        RoomEntry(date: .now,
                  room: WidgetRoom(id: "", name: "Living Room", host: ""),
                  playing: NowPlaying(state: "PLAYING", title: "Song Title", artist: "Artist", volume: 25))
    }

    func snapshot(for configuration: SelectRoomIntent, in context: Context) async -> RoomEntry {
        if context.isPreview && SharedStore.rooms.isEmpty { return placeholder(in: context) }
        return await entry(for: configuration)
    }

    func timeline(for configuration: SelectRoomIntent, in context: Context) async -> Timeline<RoomEntry> {
        let entry = await entry(for: configuration)
        // Ask to refresh sooner while music plays. iOS decides the actual times.
        let minutes: Double = entry.playing.isPlaying ? 5 : 30
        return Timeline(entries: [entry], policy: .after(.now.addingTimeInterval(minutes * 60)))
    }

    private func entry(for configuration: SelectRoomIntent) async -> RoomEntry {
        guard SharedStore.isPro else { return RoomEntry(date: .now, status: .needsPro) }
        let rooms = SharedStore.rooms
        let chosen = configuration.room.flatMap { choice in
            rooms.first { $0.id == choice.id } ?? rooms.first { $0.name == choice.name }
        }
        guard let room = chosen ?? rooms.first else { return RoomEntry(date: .now, status: .noRooms) }

        do {
            let playing = try await WidgetSonos(host: room.host).nowPlaying()
            var artwork: UIImage?
            if let url = playing.artURL, !playing.isStopped { artwork = await Artwork.load(url) }
            return RoomEntry(date: .now, room: room, playing: playing, artwork: artwork)
        } catch {
            return RoomEntry(date: .now, status: .unreachable, room: room)
        }
    }
}

/// Downloads album art and shrinks it, since widgets have a small memory budget.
enum Artwork {
    static func load(_ url: URL) async -> UIImage? {
        var request = URLRequest(url: url)
        request.timeoutInterval = 4
        guard let (data, _) = try? await URLSession.shared.data(for: request),
              let image = UIImage(data: data) else { return nil }
        let side: CGFloat = 300
        let scale = min(1, side / max(image.size.width, image.size.height))
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
    }
}

// MARK: - Widget

struct RoomWidget: Widget {
    let kind = "AudioVueRoom"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: kind, intent: SelectRoomIntent.self, provider: RoomProvider()) { entry in
            RoomWidgetView(entry: entry)
        }
        .configurationDisplayName("AudioVue Room")
        .description("See what's playing in a Sonos room and control it.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular, .accessoryCircular])
    }
}

@main
struct AudioVueWidgetBundle: WidgetBundle {
    var body: some Widget {
        RoomWidget()
        RoomLiveActivity()
    }
}

// MARK: - Views

struct RoomWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: RoomEntry

    var body: some View {
        Group {
            switch entry.status {
            case .needsPro:
                message("Unlock AudioVue Pro in the app to use widgets.", icon: "lock.fill")
            case .noRooms:
                message("Open AudioVue once so the widget can find your rooms.", icon: "hifispeaker.2")
            case .unreachable:
                message("Can't reach \(entry.room?.name ?? "this room"). Check that you're on your home Wi‑Fi.",
                        icon: "wifi.exclamationmark")
            case .ok:
                content
            }
        }
        .containerBackground(for: .widget) { background }
    }

    @ViewBuilder
    private var content: some View {
        switch family {
        case .systemMedium:         medium
        case .accessoryRectangular: rectangular
        case .accessoryCircular:    circular
        default:                    small
        }
    }

    // MARK: Home Screen

    private var small: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .top) {
                artwork.frame(width: 52, height: 52).clipShape(RoundedRectangle(cornerRadius: 8))
                Spacer(minLength: 0)
                if let room = entry.room, !entry.playing.isTV {
                    playPauseButton(room, size: 34)
                }
            }
            Spacer(minLength: 0)
            Text(entry.room?.name ?? "")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Text(entry.playing.displayTitle)
                .font(.subheadline.weight(.semibold))
                .lineLimit(2)
            if !entry.playing.displaySubtitle.isEmpty {
                Text(entry.playing.displaySubtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var medium: some View {
        HStack(spacing: 14) {
            artwork
                .frame(width: 118, height: 118)
                .clipShape(RoundedRectangle(cornerRadius: 12))
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 4) {
                    Text(entry.room?.groupName ?? entry.room?.name ?? "")
                        .lineLimit(1)
                    if let volume = entry.playing.volume {
                        Spacer(minLength: 4)
                        Label("\(volume)", systemImage: "speaker.wave.2.fill")
                            .labelStyle(.titleAndIcon)
                    }
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)

                Text(entry.playing.displayTitle)
                    .font(.headline)
                    .lineLimit(2)
                if !entry.playing.displaySubtitle.isEmpty {
                    Text(entry.playing.displaySubtitle)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
                if let room = entry.room {
                    HStack {
                        volumeButton(room, delta: -5, icon: "speaker.minus.fill")
                        Spacer(minLength: 0)
                        if !entry.playing.isTV {
                            playPauseButton(room, size: 36)
                            Spacer(minLength: 0)
                            Button(intent: NextTrackIntent(roomID: room.id)) {
                                Image(systemName: "forward.fill").font(.title3)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Next track")
                            Spacer(minLength: 0)
                        }
                        volumeButton(room, delta: 5, icon: "speaker.plus.fill")
                    }
                    .foregroundStyle(.tint)
                }
            }
        }
    }

    // MARK: Lock Screen

    private var rectangular: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text(entry.room?.name ?? "")
                    .font(.caption2.weight(.semibold))
                    .widgetAccentable()
                    .lineLimit(1)
                Text(entry.playing.displayTitle)
                    .font(.headline)
                    .lineLimit(1)
                if !entry.playing.displaySubtitle.isEmpty {
                    Text(entry.playing.displaySubtitle)
                        .font(.caption)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
            if let room = entry.room, !entry.playing.isTV {
                playPauseButton(room, size: 26)
            }
        }
    }

    @ViewBuilder
    private var circular: some View {
        if let room = entry.room, !entry.playing.isTV {
            Button(intent: PlayPauseIntent(roomID: room.id)) {
                Image(systemName: entry.playing.isPlaying ? "pause.fill" : "play.fill")
                    .font(.title2)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(entry.playing.isPlaying ? "Pause \(room.name)" : "Play \(room.name)")
        } else {
            Image(systemName: entry.playing.isTV ? "tv" : "hifispeaker.fill")
                .font(.title2)
        }
    }

    // MARK: Pieces

    @ViewBuilder
    private var artwork: some View {
        if let image = entry.artwork {
            Image(uiImage: image).resizable().scaledToFill()
        } else {
            ZStack {
                Rectangle().fill(Color.gray.opacity(0.2))
                Image(systemName: entry.playing.isTV ? "tv" : "music.note")
                    .font(.title2)
                    .foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private var background: some View {
        switch family {
        case .accessoryRectangular, .accessoryCircular:
            AccessoryWidgetBackground()
        default:
            Color(.systemBackground)
        }
    }

    private func playPauseButton(_ room: WidgetRoom, size: CGFloat) -> some View {
        Button(intent: PlayPauseIntent(roomID: room.id)) {
            Image(systemName: entry.playing.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                .resizable()
                .frame(width: size, height: size)
                .foregroundStyle(.tint)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(entry.playing.isPlaying ? "Pause" : "Play")
    }

    private func volumeButton(_ room: WidgetRoom, delta: Int, icon: String) -> some View {
        Button(intent: ChangeVolumeIntent(roomID: room.id, delta: delta)) {
            Image(systemName: icon).font(.title3)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(delta > 0 ? "Volume up" : "Volume down")
    }

    @ViewBuilder
    private func message(_ text: String, icon: String) -> some View {
        if family == .accessoryCircular {
            Image(systemName: icon).font(.title3)
        } else {
            messageText(text, icon: icon)
        }
    }

    private func messageText(_ text: String, icon: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: icon).font(.title3).foregroundStyle(.secondary)
            Text(text)
                .font(family == .accessoryRectangular ? .caption2 : .caption)
                .foregroundStyle(.secondary)
                .lineLimit(4)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}
