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
            VStack(spacing: 28) {
                artwork
                trackText
                if player.track.duration > 0 { progress }
                transportControls
                volumeSection
                SourcesView(player: player)
                if let message = player.errorMessage {
                    Text(message)
                        .font(.footnote)
                        .foregroundStyle(.red)
                        .multilineTextAlignment(.center)
                }
            }
            .padding()
        }
    }

    private var artwork: some View {
        AsyncImage(url: player.track.artURL) { phase in
            if let image = phase.image {
                image.resizable().scaledToFill()
            } else {
                ZStack {
                    Rectangle().fill(.quaternary)
                    Image(systemName: "music.note")
                        .font(.system(size: 64))
                        .foregroundStyle(.secondary)
                }
            }
        }
        .frame(width: 280, height: 280)
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .shadow(radius: 10, y: 4)
    }

    private var trackText: some View {
        VStack(spacing: 4) {
            Text(player.track.displayTitle)
                .font(.title2.bold())
            Text(player.track.displaySubtitle)
                .foregroundStyle(.secondary)
        }
        .multilineTextAlignment(.center)
        .lineLimit(2)
    }

    private var progress: some View {
        let duration = player.track.duration
        let livePosition = min(player.track.position, duration)
        return VStack(spacing: 4) {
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

    private var transportControls: some View {
        HStack(spacing: 44) {
            Button { Task { await player.previous() } } label: {
                Image(systemName: "backward.fill").font(.title)
            }
            .disabled(player.track.isTV)
            Button { Task { await player.togglePlayPause() } } label: {
                Image(systemName: player.state.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                    .font(.system(size: 68))
            }
            // TV input can't be paused by Sonos; only allow Play if the TV stream has stopped.
            .disabled(player.track.isTV && player.state.isPlaying)
            .accessibilityHint(player.track.isTV && player.state.isPlaying
                               ? "Unavailable while watching TV. Pause on the TV instead." : "")
            Button { Task { await player.next() } } label: {
                Image(systemName: "forward.fill").font(.title)
            }
            .disabled(player.track.isTV)
        }
        .buttonStyle(.borderless)
        .overlay(alignment: .leading) { shuffleButton.offset(x: -56) }
    }

    /// Shuffle on/off for the room's queue (playlists and albums). Highlighted when on.
    private var shuffleButton: some View {
        Button { Task { await player.toggleShuffle() } } label: {
            Image(systemName: "shuffle")
                .font(.title3.weight(.semibold))
                .foregroundStyle(player.shuffle ? Color.accentColor : Color.secondary)
                .padding(8)
                .background(player.shuffle ? Color.accentColor.opacity(0.15) : Color.clear, in: Circle())
        }
        .buttonStyle(.borderless)
        .disabled(player.track.isTV)
        .accessibilityLabel(player.shuffle ? "Shuffle on" : "Shuffle off")
        .accessibilityHint("Shuffles the playlist or album playing in this room")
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
