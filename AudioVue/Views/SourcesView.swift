import SwiftUI

/// "Sources" grid on the room screen: TV input tile(s) for soundbars, saved music
/// tiles (Spotify, Apple Music, Sonos Favorites such as Pandora stations) and an Add
/// tile. Tapping a tile switches the room to that source.
struct SourcesView: View {
    @Environment(SonosSystem.self) private var system
    @Environment(SavedSources.self) private var sources
    let player: GroupPlayer

    /// ID of the tile currently being switched to (a speaker ID for TV, a source ID otherwise).
    @State private var loadingID: String?
    @State private var tvNote: String?
    @State private var showingAddSource = false

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 10), count: 3)

    var body: some View {
        let tvSpeakers = system.homeTheaterSpeakers(in: player.group)

        VStack(alignment: .leading, spacing: 12) {
            Text("Sources").font(.headline)
                .padding(.bottom, 2)

            LazyVGrid(columns: columns, spacing: 14) {
                noneTile
                ForEach(tvSpeakers) { speaker in
                    tvTile(for: speaker, showName: tvSpeakers.count > 1)
                }
                ForEach(sources.items) { source in
                    sourceTile(for: source)
                }
                addTile
            }

            if let tvNote {
                Text(tvNote)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .sheet(isPresented: $showingAddSource) {
            AddSourceView(host: player.group.coordinator.host)
                .environment(sources)
        }
    }

    // MARK: None tile (stop this room)

    private var noneTile: some View {
        let isActive = player.state == .stopped
        return Button {
            Task { await stopRoom() }
        } label: {
            SourceTile(
                title: "None",
                subtitle: isActive ? "Stopped" : "Stop playback",
                isActive: isActive,
                isLoading: loadingID == Self.noneID
            ) {
                ZStack {
                    Rectangle().fill(Color.gray.opacity(0.18))
                    Image(systemName: "stop.circle")
                        .font(.system(size: 30))
                        .foregroundStyle(.secondary)
                }
            }
        }
        .buttonStyle(.plain)
        .disabled(loadingID != nil || isActive)
        .accessibilityLabel(isActive ? "None, this room is stopped" : "None: stop playback in this room")
    }

    private static let noneID = "none"

    // MARK: TV tile

    private func tvTile(for speaker: Speaker, showName: Bool) -> some View {
        let isActive = player.track.isTV && speaker.id == player.group.coordinator.id
        return Button {
            Task { await switchToTV(speaker) }
        } label: {
            SourceTile(
                title: showName ? "TV · \(speaker.name)" : "TV",
                subtitle: isActive ? "Playing" : "HDMI input",
                isActive: isActive,
                isLoading: loadingID == speaker.id
            ) {
                ZStack {
                    Rectangle().fill(Color.indigo.opacity(0.18))
                    Image(systemName: "tv")
                        .font(.system(size: 30))
                        .foregroundStyle(.indigo)
                }
            }
        }
        .buttonStyle(.plain)
        .disabled(loadingID != nil || isActive)
        .accessibilityLabel(isActive ? "TV, currently playing" : "Switch to TV")
    }

    // MARK: Music tile

    private func sourceTile(for source: SavedSource) -> some View {
        let isActive = player.isPlaying(source)
        return Button {
            Task { await play(source, replaceQueue: true) }
        } label: {
            SourceTile(
                title: source.displayTitle,
                subtitle: isActive ? (player.state.isPlaying ? "Playing" : "Paused") : source.serviceLabel,
                isActive: isActive,
                isLoading: loadingID == source.id
            ) {
                AsyncImage(url: source.artworkURL) { phase in
                    if let image = phase.image {
                        image.resizable().scaledToFill()
                    } else {
                        ZStack {
                            Rectangle().fill(.quaternary)
                            Image(systemName: source.systemImage)
                                .font(.title)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .buttonStyle(.plain)
        .disabled(loadingID != nil)
        .contextMenu {
            Button { Task { await play(source, replaceQueue: true) } } label: {
                Label("Play Now", systemImage: "play.fill")
            }
            if source.canQueue {
                Button { Task { await play(source, replaceQueue: true, shuffle: true) } } label: {
                    Label("Shuffle Play", systemImage: "shuffle")
                }
                Button { Task { await play(source, replaceQueue: false) } } label: {
                    Label("Add to Queue", systemImage: "text.badge.plus")
                }
            }
            if let link = source.link, let url = link.webURL {
                Link(destination: url) {
                    Label("Open in \(link.service.displayName)", systemImage: "arrow.up.right.square")
                }
            }
            Button(role: .destructive) { sources.remove(source) } label: {
                Label("Remove Tile", systemImage: "trash")
            }
        }
        .accessibilityLabel(isActive ? "\(source.displayTitle), currently playing" : "Play \(source.displayTitle), \(source.serviceLabel)")
    }

    // MARK: Add tile

    private var addTile: some View {
        Button {
            showingAddSource = true
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10)
                        .strokeBorder(style: StrokeStyle(lineWidth: 1.5, dash: [6]))
                        .foregroundStyle(.tertiary)
                    Image(systemName: "plus")
                        .font(.title)
                        .foregroundStyle(.tint)
                }
                .aspectRatio(1, contentMode: .fit)
                Text("Add Source")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.secondary)
                Text(" ").font(.caption) // keeps rows aligned with tiles that have a subtitle
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Add a music source")
    }

    // MARK: Actions

    @MainActor
    private func play(_ source: SavedSource, replaceQueue: Bool, shuffle: Bool = false) async {
        loadingID = source.id
        tvNote = nil
        defer { loadingID = nil }
        await player.play(source, replaceQueue: replaceQueue, shuffle: shuffle)
    }

    @MainActor
    private func stopRoom() async {
        loadingID = Self.noneID
        tvNote = nil
        defer { loadingID = nil }
        await player.stopRoom()
    }

    @MainActor
    private func switchToTV(_ speaker: Speaker) async {
        loadingID = speaker.id
        defer { loadingID = nil }
        let wasCoordinator = speaker.id == player.group.coordinator.id
        do {
            try await system.switchToTV(speaker)
            await player.refresh()
            tvNote = wasCoordinator ? nil
                : "\(speaker.name) left this group to play the TV. You'll find it under Rooms."
        } catch {
            player.errorMessage = error.localizedDescription
        }
    }
}

/// Shared look for every tile in the Sources grid.
private struct SourceTile<Artwork: View>: View {
    let title: String
    let subtitle: String
    let isActive: Bool
    let isLoading: Bool
    @ViewBuilder let artwork: () -> Artwork

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            // A fixed square that the artwork fills and is cropped to. (Sizing the square
            // from the artwork itself let wide images, like Apple's 1200×630 previews,
            // stretch the tile and spill over its neighbours.)
            Color.clear
                .aspectRatio(1, contentMode: .fit)
                .overlay {
                    artwork()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .overlay {
                    if isLoading {
                        ZStack {
                            Rectangle().fill(Color.black.opacity(0.4))
                            ProgressView().tint(.white)
                        }
                    }
                }
                .overlay(alignment: .topTrailing) {
                    if isActive {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.title3)
                            .symbolRenderingMode(.palette)
                            .foregroundStyle(.white, .green)
                            .padding(6)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .contentShape(RoundedRectangle(cornerRadius: 10))
            .overlay {
                RoundedRectangle(cornerRadius: 10)
                    .strokeBorder(isActive ? Color.green : Color.clear, lineWidth: 2.5)
            }

            Text(title)
                .font(.footnote.weight(.medium))
                .lineLimit(1)
                .foregroundStyle(.primary)
            Text(subtitle)
                .font(.caption2)
                .lineLimit(1)
                .foregroundStyle(isActive ? Color.green : Color.secondary)
        }
    }
}
