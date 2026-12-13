import SwiftUI

struct GroupDetailView: View {
    @Environment(SonosSystem.self) private var system
    let coordinatorID: String

    @State private var player: GroupPlayer?
    @State private var showingGrouping = false
    @State private var showingSpeakerInfo = false

    private var group: ZoneGroup? { system.groups.first { $0.id == coordinatorID } }

    var body: some View {
        Group {
            if let player {
                NowPlayingView(player: player)
            } else if group == nil {
                ContentUnavailableView("Room Unavailable",
                                       systemImage: "hifispeaker.slash",
                                       description: Text("This group no longer exists — it may have been regrouped from another controller."))
            } else {
                ProgressView()
            }
        }
        .navigationTitle(group?.name ?? "Room")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button { showingSpeakerInfo = true } label: {
                    Label("Speaker Info", systemImage: "info.circle")
                }
                .disabled(group == nil)
                Button { showingGrouping = true } label: {
                    Label("Group Rooms", systemImage: "square.stack.3d.up")
                }
                .disabled(group == nil)
            }
        }
        .sheet(isPresented: $showingGrouping) {
            GroupingSheet(coordinatorID: coordinatorID)
                .environment(system)
        }
        .sheet(isPresented: $showingSpeakerInfo) {
            if let group {
                SpeakerInfoView(group: group)
            }
        }
        .task {
            // Runs while the screen is visible; cancelled automatically on disappear.
            guard let group else { return }
            let p = player ?? GroupPlayer(group: group)
            player = p
            await p.run()
        }
        .onChange(of: group) { _, newGroup in
            if let newGroup { player?.group = newGroup }
        }
    }
}

struct NowPlayingView: View {
    @Environment(SonosSystem.self) private var system
    let player: GroupPlayer

    @State private var scrubbing = false
    @State private var scrubValue: Double = 0

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                // Card 1: everything that controls what's playing.
                VStack(spacing: 16) {
                    nowPlayingHeader
                    if showsTrack, player.track.duration > 0 { progress }
                    transportControls
                    Divider()
                    volumeSection
                }
                .roomCard()

                // Card 2: what to play.
                SourcesView(player: player)
                    .roomCard()

                if let message = player.errorMessage {
                    Text(message)
                        .font(.footnote)
                        .foregroundStyle(.red)
                        .multilineTextAlignment(.center)
                }
            }
            .padding(.horizontal)
            .padding(.vertical, 8)
        }
        .background(Color(.systemGroupedBackground))
    }

    // MARK: Now playing

    /// When the room is stopped (e.g. after choosing None), Sonos still reports the last
    /// track in its queue. Show the card as empty instead of that leftover song.
    private var showsTrack: Bool { player.state != .stopped }

    private var nowPlayingHeader: some View {
        HStack(spacing: 14) {
            artwork
            VStack(alignment: .leading, spacing: 3) {
                Text(showsTrack ? player.track.displayTitle : "Nothing Playing")
                    .font(.headline)
                    .lineLimit(2)
                Text(showsTrack ? player.track.displaySubtitle : "Choose a source below")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            Spacer(minLength: 0)
        }
    }

    private var artwork: some View {
        // AsyncImage keeps showing its last loaded picture when its URL changes to nil,
        // so swap in a plain placeholder when stopped, and reload whenever the art changes.
        Group {
            if showsTrack, let url = player.track.artURL {
                AsyncImage(url: url) { phase in
                    if let image = phase.image {
                        image.resizable().scaledToFill()
                    } else {
                        artworkPlaceholder
                    }
                }
                .id(url)
            } else {
                artworkPlaceholder
            }
        }
        .frame(width: 80, height: 80)
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }

    private var artworkPlaceholder: some View {
        ZStack {
            Rectangle().fill(.quaternary)
            Image(systemName: !showsTrack ? "speaker.slash" : player.track.isTV ? "tv" : "music.note")
                .font(.title)
                .foregroundStyle(.secondary)
        }
    }

    private var progress: some View {
        let duration = player.track.duration
        let livePosition = min(player.track.position, duration)
        return VStack(spacing: 2) {
            Slider(
                value: Binding(get: { scrubbing ? scrubValue : livePosition },
                               set: { scrubValue = $0 }),
                in: 0...duration
            ) { editing in
                if editing {
                    scrubValue = livePosition
                    scrubbing = true
                } else {
                    scrubbing = false
                    let target = scrubValue
                    Task { await player.seek(to: target) }
                }
            }
            HStack {
                Text(TimeFormat.display(scrubbing ? scrubValue : livePosition))
                Spacer()
                Text(TimeFormat.display(duration))
            }
            .font(.caption.monospacedDigit())
            .foregroundStyle(.secondary)
        }
    }

    // MARK: Transport: shuffle · back · play/pause · forward · repeat

    private var transportControls: some View {
        let isTV = player.track.isTV
        let repeatLabel: String
        switch player.repeatMode {
        case .off: repeatLabel = "Repeat off"
        case .all: repeatLabel = "Repeat all"
        case .one: repeatLabel = "Repeat one"
        }
        return HStack {
            modeButton(systemImage: "shuffle", isOn: player.shuffle,
                       label: player.shuffle ? "Shuffle on" : "Shuffle off") {
                await player.toggleShuffle()
            }
            .disabled(isTV)
            Spacer()
            Button { Task { await player.previous() } } label: {
                Image(systemName: "backward.fill").font(.title2)
            }
            .disabled(isTV)
            .accessibilityLabel("Previous")
            Spacer()
            Button { Task { await player.togglePlayPause() } } label: {
                Image(systemName: player.state.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                    .font(.system(size: 60))
            }
            // TV input can't be paused by Sonos; only allow Play if the TV stream has stopped.
            .disabled(isTV && player.state.isPlaying)
            .accessibilityLabel(player.state.isPlaying ? "Pause" : "Play")
            .accessibilityHint(isTV && player.state.isPlaying
                               ? "Unavailable while watching TV. Pause on the TV instead." : "")
            Spacer()
            Button { Task { await player.next() } } label: {
                Image(systemName: "forward.fill").font(.title2)
            }
            .disabled(isTV)
            .accessibilityLabel("Next")
            Spacer()
            modeButton(systemImage: player.repeatMode == .one ? "repeat.1" : "repeat",
                       isOn: player.repeatMode != .off,
                       label: repeatLabel) {
                await player.cycleRepeat()
            }
            .disabled(isTV)
        }
        .buttonStyle(.borderless)
        .padding(.horizontal, 2)
    }

    /// Shuffle / repeat toggle: highlighted with a tinted circle when on.
    private func modeButton(systemImage: String, isOn: Bool, label: String,
                            action: @escaping () async -> Void) -> some View {
        Button { Task { await action() } } label: {
            Image(systemName: systemImage)
                .font(.body.weight(.semibold))
                .foregroundStyle(isOn ? Color.accentColor : Color.secondary)
                .frame(width: 38, height: 38)
                .background(isOn ? Color.accentColor.opacity(0.15) : Color.clear, in: Circle())
        }
        .accessibilityLabel(label)
    }

    private var volumeSection: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 12) {
                if player.group.members.count == 1 {
                    muteButton(for: player.group.coordinator)
                } else {
                    Image(systemName: "speaker.fill").foregroundStyle(.secondary)
                }
                Slider(value: Binding(get: { player.groupVolume },
                                      set: { player.setGroupVolume($0) }),
                       in: 0...100)
                Text("\(Int(player.groupVolume))")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .frame(width: 28, alignment: .trailing)
            }

            VolumePresetsRow(player: player)

            if player.group.members.count > 1 {
                Text("Rooms").font(.headline)
                ForEach(player.group.members) { member in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(member.name).font(.subheadline)
                        HStack(spacing: 12) {
                            muteButton(for: member)
                            Slider(value: Binding(get: { player.volumes[member.id] ?? 0 },
                                                  set: { player.setVolume($0, for: member) }),
                                   in: 0...100)
                            Text("\(Int(player.volumes[member.id] ?? 0))")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                                .frame(width: 28, alignment: .trailing)
                        }
                    }
                }
            }
        }
    }

    private func muteButton(for speaker: Speaker) -> some View {
        let isMuted = player.muted[speaker.id] ?? false
        return Button { Task { await player.toggleMute(speaker) } } label: {
            Image(systemName: isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                .foregroundStyle(isMuted ? .red : .secondary)
                .frame(width: 24)
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(isMuted ? "Unmute \(speaker.name)" : "Mute \(speaker.name)")
    }
}

private extension View {
    /// White rounded card used on the room screen.
    func roomCard() -> some View {
        self
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.secondarySystemGroupedBackground),
                        in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}
