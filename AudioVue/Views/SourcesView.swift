import SwiftUI

/// "Sources" grid on the room screen: TV input tile(s) for soundbars, saved music
/// tiles (Spotify, Apple Music, Sonos Favorites such as Pandora stations) and an Add
/// tile. Tapping a tile switches the room to that source.
///
/// Without Pro, only the free tile plays; the other music tiles are grayed out with a
/// lock and open the upgrade sheet. TV and None are never locked.
struct SourcesView: View {
    @Environment(SonosSystem.self) private var system
    @Environment(SavedSources.self) private var sources
    @Environment(ProStore.self) private var pro
    let player: GroupPlayer

    /// ID of the tile currently being switched to (a speaker ID for TV, a source ID otherwise).
    @State private var loadingID: String?
    @State private var tvNote: String?
    @State private var showingAddSource = false
    @State private var proPrompt: ProPrompt?
    @State private var infoSource: SavedSource?
    /// Tiles (grid) or a compact list; remembered on this device.
    @AppStorage("sourcesAsList") private var asList = false
    /// Saved sources folded away under their heading; remembered on this device.
    @AppStorage("savedSourcesCollapsed") private var savedCollapsed = false
    @AppStorage("savedSourcesSort") private var sortOrder: SourceSort = .added

    /// Three tiles across on iPhone; more, smaller-than-huge tiles on iPad.
    private let columns = [GridItem(.adaptive(minimum: 96, maximum: 170), spacing: 10)]

    var body: some View {
        let tvSpeakers = system.homeTheaterSpeakers(in: player.group)
        // The Sample Room shows its own sample sources first, and nothing in it is locked.
        let unlocked = player.isSample
            ? Set((SampleRoom.sources + sources.items).map(\.id))
            : pro.unlockedSourceIDs(in: sources.items)

        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Sources").font(.headline)
                Spacer()
                Picker("Layout", selection: $asList.animation()) {
                    Image(systemName: "square.grid.2x2").tag(false)
                        .accessibilityLabel("Tiles")
                    Image(systemName: "list.bullet").tag(true)
                        .accessibilityLabel("List")
                }
                .pickerStyle(.segmented)
                .fixedSize()
            }
            .padding(.bottom, 2)

            // None and TV always show.
            layout {
                noneTile
                ForEach(tvSpeakers) { speaker in
                    tvTile(for: speaker, showName: tvSpeakers.count > 1)
                }
            }

            savedHeader

            // Saved sources: hidden when folded, except the one that's playing.
            if savedCollapsed {
                let playing = sortedItems.filter { player.isPlaying($0) }
                if !playing.isEmpty {
                    layout {
                        ForEach(playing) { source in
                            sourceTile(for: source, isLocked: !unlocked.contains(source.id))
                        }
                    }
                }
            } else {
                layout {
                    ForEach(sortedItems) { source in
                        sourceTile(for: source, isLocked: !unlocked.contains(source.id))
                    }
                    addTile
                }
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
        .sheet(item: $proPrompt) { prompt in
            ProPaywallView(reason: prompt.reason)
        }
        .onChange(of: player.mediaURI) { _, uri in
            // Remember the exact address a station tile played, for its artwork.
            guard let source = sources.items.first(where: { $0.link?.kind == .station && uri.contains($0.link?.itemID ?? "\u{0}") })
            else { return }
            sources.rememberPlayedURI(uri, for: source.id)
        }
        .sheet(item: $infoSource) { source in
            SourceInfoView(
                source: source,
                playState: player.isPlaying(source) ? (player.state.isPlaying ? "Playing" : "Paused") : nil,
                isLocked: !pro.unlockedSourceIDs(in: sources.items).contains(source.id)
            )
            .environment(sources)
            .environment(pro)
        }
    }

    /// The grid or the list, whichever is chosen.
    @ViewBuilder
    private func layout<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        Group {
            if asList {
                LazyVStack(spacing: 4) { content() }
            } else {
                LazyVGrid(columns: columns, spacing: 14) { content() }
            }
        }
        .environment(\.sourcesAsList, asList)
    }

    /// "My Sources (12)": tap to fold the saved sources away; the menu on the right sorts them.
    private var savedHeader: some View {
        HStack(spacing: 6) {
            Button {
                withAnimation { savedCollapsed.toggle() }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "chevron.down")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .rotationEffect(.degrees(savedCollapsed ? -90 : 0))
                    Text("My Sources")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                    Text("\(sortedItems.count)")
                        .font(.caption.weight(.semibold).monospacedDigit())
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1)
                        .background(Capsule().fill(Color.secondary.opacity(0.15)))
                    Spacer()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("My Sources, \(sortedItems.count)")
            .accessibilityValue(savedCollapsed ? "Collapsed" : "Expanded")
            .accessibilityHint(savedCollapsed ? "Shows your saved sources" : "Hides your saved sources")

            Menu {
                Picker("Sort By", selection: $sortOrder.animation()) {
                    ForEach(SourceSort.allCases) { order in
                        Label(order.label, systemImage: order.systemImage).tag(order)
                    }
                }
            } label: {
                HStack(spacing: 3) {
                    Image(systemName: "arrow.up.arrow.down")
                    Text(sortOrder.shortLabel)
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Capsule().fill(Color.secondary.opacity(0.12)))
            }
            .accessibilityLabel("Sort My Sources, \(sortOrder.label)")
        }
        .padding(.top, 4)
    }

    /// Saved sources in the chosen order. Only the display changes; the saved order (which
    /// also decides the free tile) stays the order they were added.
    private var sortedItems: [SavedSource] {
        let items = player.isSample ? SampleRoom.sources + sources.items : sources.items
        switch sortOrder {
        case .added:
            return items
        case .newest:
            return items.reversed()
        case .name:
            return items.sorted { $0.displayTitle.localizedStandardCompare($1.displayTitle) == .orderedAscending }
        case .service:
            return items.sorted {
                let a = $0.serviceLabel, b = $1.serviceLabel
                if a != b { return a.localizedStandardCompare(b) == .orderedAscending }
                return $0.displayTitle.localizedStandardCompare($1.displayTitle) == .orderedAscending
            }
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

    private func sourceTile(for source: SavedSource, isLocked: Bool) -> some View {
        // A locked tile never shows the green "now playing" outline, even if the room happens to
        // be playing it (started earlier or from the Sonos app): on a locked tile it looks like a selection.
        let isActive = !isLocked && player.isPlaying(source)
        return Button {
            if isLocked {
                proPrompt = ProPrompt(reason: lockReason(for: source))
            } else {
                Task { await play(source, replaceQueue: true) }
            }
        } label: {
            SourceTile(
                title: source.displayTitle,
                subtitle: isActive ? "\(player.state.isPlaying ? "Playing" : "Paused") · \(source.serviceLabel)" : source.serviceLabel,
                isActive: isActive,
                isLoading: loadingID == source.id,
                isLocked: isLocked,
                badge: source.badge
            ) {
                AsyncImage(url: source.artworkURL(speakerHost: player.isSample ? nil : player.group.coordinator.host)) { phase in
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
            if isLocked {
                lockedMenu(for: source)
            } else {
                playMenu(for: source)
            }
            Button { infoSource = source } label: {
                Label("Info", systemImage: "info.circle")
            }
            Button(role: .destructive) { sources.remove(source) } label: {
                Label("Delete Source", systemImage: "trash")
            }
        }
        .accessibilityLabel(isLocked
            ? "\(source.displayTitle), \(source.serviceLabel), locked. Requires AudioVue Pro"
            : isActive ? "\(source.displayTitle), currently playing" : "Play \(source.displayTitle), \(source.serviceLabel)")
    }

    /// Long-press menu for a tile that plays.
    @ViewBuilder
    private func playMenu(for source: SavedSource) -> some View {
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
    }

    /// Long-press menu for a locked tile: make it the free tile (when Free allows that
    /// kind of tile) or unlock Pro.
    @ViewBuilder
    private func lockedMenu(for source: SavedSource) -> some View {
        if !ProStore.requiresPro(source) {
            Button { pro.useAsFreeSource(source) } label: {
                Label("Make This My Free Tile", systemImage: "lock.open")
            }
        }
        Button { proPrompt = ProPrompt(reason: lockReason(for: source)) } label: {
            Label("Unlock AudioVue Pro", systemImage: "star.circle")
        }
    }

    /// What the upgrade sheet says when a locked tile is tapped.
    private func lockReason(for source: SavedSource) -> String {
        if source.stream != nil {
            return "Internet radio and audio links are part of AudioVue Pro."
        }
        if let service = source.link?.service, service == .tidal || service == .deezer {
            return "\(service.displayName) links are part of AudioVue Pro."
        }
        return "Free includes the TV tile and \(ProStore.freeTileLimit) source tile. Unlock Pro to play all your tiles, or press and hold this tile to make it your free one."
    }

    // MARK: Add tile

    private var addTile: some View {
        Button {
            showingAddSource = true
        } label: {
            if asList {
                HStack(spacing: 12) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 8)
                            .strokeBorder(style: StrokeStyle(lineWidth: 1.5, dash: [5]))
                            .foregroundStyle(.tertiary)
                        Image(systemName: "plus").font(.title3).foregroundStyle(.tint)
                    }
                    .frame(width: 52, height: 52)
                    Text("Add Source")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                .padding(8)
                .contentShape(Rectangle())
            } else {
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
        if player.isSample { player.sampleSwitchToTV(); return }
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
    /// Grayed out with a lock: needs Pro (see `ProStore.unlockedSourceIDs`).
    var isLocked = false
    /// Small corner badge telling where the tile comes from (star = Sonos Favorite, URL = pasted link).
    var badge: SavedSource.Badge? = nil
    @ViewBuilder let artwork: () -> Artwork
    @Environment(\.sourcesAsList) private var asRow

    var body: some View {
        if asRow { row } else { tile }
    }

    /// List layout: small artwork, title and service, badge and state on the right.
    private var row: some View {
        HStack(spacing: 12) {
            Color.clear
                .frame(width: 52, height: 52)
                .overlay {
                    artwork()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .grayscale(isLocked ? 1 : 0)
                        .opacity(isLocked ? 0.4 : 1)
                }
                .overlay {
                    if isLoading {
                        ZStack {
                            Rectangle().fill(Color.black.opacity(0.4))
                            ProgressView().tint(.white)
                        }
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 8))

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline.weight(.medium))
                    .lineLimit(1)
                    .foregroundStyle(isLocked ? Color.secondary : Color.primary)
                if isLocked {
                    Label("Pro", systemImage: "lock.fill")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    Text(subtitle)
                        .font(.caption)
                        .lineLimit(1)
                        .foregroundStyle(isActive ? Color.green : Color.secondary)
                }
            }
            Spacer(minLength: 8)

            switch badge {
            case .favorite:
                Image(systemName: "star.fill")
                    .font(.caption)
                    .foregroundStyle(.yellow)
                    .accessibilityHidden(true)
            case .url:
                Text("URL")
                    .font(.system(size: 9, weight: .heavy, design: .rounded))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 5)
                    .frame(height: 16)
                    .background(Capsule().fill(Color.blue.opacity(0.85)))
                    .accessibilityHidden(true)
            case nil:
                EmptyView()
            }
            if isActive {
                Image(systemName: "checkmark.circle.fill")
                    .font(.title3)
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(.white, .green)
            } else if isLocked {
                Image(systemName: "lock.fill").foregroundStyle(.secondary)
            }
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 12).fill(isActive ? Color.green.opacity(0.08) : Color.clear))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(isActive ? Color.green : Color.clear, lineWidth: 1.5))
        .contentShape(RoundedRectangle(cornerRadius: 12))
    }

    /// Grid layout: square artwork with the title underneath.
    private var tile: some View {
        VStack(alignment: .leading, spacing: 4) {
            // A fixed square that the artwork fills and is cropped to. (Sizing the square
            // from the artwork itself let wide images, like Apple's 1200×630 previews,
            // stretch the tile and spill over its neighbours.)
            Color.clear
                .aspectRatio(1, contentMode: .fit)
                .overlay {
                    artwork()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .grayscale(isLocked ? 1 : 0)
                        .opacity(isLocked ? 0.4 : 1)
                }
                .overlay {
                    if isLocked {
                        Image(systemName: "lock.fill")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 40, height: 40)
                            .background(Circle().fill(Color.black.opacity(0.55)))
                    }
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
                .overlay(alignment: .bottomTrailing) {
                    switch badge {
                    case .favorite:
                        Image(systemName: "star.fill")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(.yellow)
                            .frame(width: 22, height: 22)
                            .background(Circle().fill(Color.black.opacity(0.55)))
                            .padding(6)
                            .accessibilityHidden(true)
                    case .url:
                        Text("URL")
                            .font(.system(size: 10, weight: .heavy, design: .rounded))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 6)
                            .frame(height: 18)
                            .background(Capsule().fill(Color.blue.opacity(0.85)))
                            .overlay(Capsule().strokeBorder(.white.opacity(0.7), lineWidth: 1))
                            .padding(6)
                            .accessibilityHidden(true)
                    case nil:
                        EmptyView()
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
                .foregroundStyle(isLocked ? Color.secondary : Color.primary)
            if isLocked {
                Label("Pro", systemImage: "lock.fill")
                    .font(.caption2)
                    .lineLimit(1)
                    .foregroundStyle(.secondary)
            } else {
                Text(subtitle)
                    .font(.caption2)
                    .lineLimit(1)
                    .foregroundStyle(isActive ? Color.green : Color.secondary)
            }
        }
    }
}

extension EnvironmentValues {
    /// True when the Sources card shows a list instead of tiles.
    @Entry var sourcesAsList = false
}

/// How My Sources are ordered on screen.
enum SourceSort: String, CaseIterable, Identifiable {
    case added, newest, name, service

    var id: String { rawValue }

    var label: String {
        switch self {
        case .added:   return "Date Added"
        case .newest:  return "Recently Added"
        case .name:    return "Name"
        case .service: return "Service"
        }
    }

    var shortLabel: String {
        switch self {
        case .added:   return "Added"
        case .newest:  return "Newest"
        case .name:    return "Name"
        case .service: return "Service"
        }
    }

    var systemImage: String {
        switch self {
        case .added:   return "calendar"
        case .newest:  return "clock"
        case .name:    return "textformat"
        case .service: return "music.note.list"
        }
    }
}
