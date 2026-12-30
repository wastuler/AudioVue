import SwiftUI

struct GroupDetailView: View {
    @Environment(SonosSystem.self) private var system
    let coordinatorID: String

    @State private var player: GroupPlayer?
    @State private var showingGrouping = false
    @State private var proPrompt: ProPrompt?
    @Environment(ProStore.self) private var pro
    @State private var showingSpeakerInfo = false
    @State private var showingSound = false

    private var isSample: Bool { SampleRoom.isSample(coordinatorID) }
    private var group: ZoneGroup? {
        isSample ? SampleRoom.group : system.groups.first { $0.id == coordinatorID }
    }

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
                Button {
                    if pro.isPro || isSample {
                        showingSound = true
                    } else {
                        proPrompt = ProPrompt(reason: "Sound settings (Night Sound, Speech Enhancement, bass, treble and loudness) are part of AudioVue Pro.")
                    }
                } label: {
                    Label("Sound Settings", systemImage: "slider.horizontal.3")
                }
                .disabled(group == nil)
                if !isSample {
                    Button { showingSpeakerInfo = true } label: {
                        Label("Speaker Info", systemImage: "info.circle")
                    }
                    .disabled(group == nil)
                    Button {
                        if pro.isPro {
                            showingGrouping = true
                        } else {
                            proPrompt = ProPrompt(reason: "Grouping rooms is part of AudioVue Pro.")
                        }
                    } label: {
                        Label("Group Rooms", systemImage: "square.stack.3d.up")
                    }
                    .disabled(group == nil)
                }
            }
        }
        .sheet(item: $proPrompt) { prompt in
            ProPaywallView(reason: prompt.reason)
        }
        .onAppear {
            // The first room a free user opens becomes their free room.
            if !isSample, !pro.isPro, pro.canOpenRoom(coordinatorID, among: system.groups.map(\.id)) {
                pro.useAsFreeRoom(coordinatorID)
            }
        }
        .sheet(isPresented: $showingGrouping) {
            GroupingSheet(coordinatorID: coordinatorID)
                .environment(system)
        }
        .sheet(isPresented: $showingSound) {
            if let group {
                SoundSettingsView(group: group)
                    .environment(system)
            }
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
    @Environment(SavedSources.self) private var sources
    let player: GroupPlayer

    @State private var scrubbing = false
    @State private var scrubValue: Double = 0

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                if player.isSample {
                    Label("This is a sample room. Nothing plays, but every control works so you can see how AudioVue looks with your Sonos speakers.",
                          systemImage: "sparkles")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                        .background(RoundedRectangle(cornerRadius: 12).fill(Color.accentColor.opacity(0.1)))
                }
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
            // On iPad, keep the cards a comfortable width, centred.
            .frame(maxWidth: 760)
            .padding(.horizontal)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity)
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
                let station = showsTrack ? player.stationName : ""
                let songTitle = player.track.title
                // Radio: the channel's name above the song ("Classic Rewind" over "9 Crimes").
                // Between songs or on talk shows, the channel's name is the title.
                if !station.isEmpty, !songTitle.isEmpty, station != songTitle {
                    Label(station, systemImage: "dot.radiowaves.left.and.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tint)
                        .lineLimit(1)
                }
                Text(showsTrack ? (songTitle.isEmpty && !station.isEmpty ? station : player.track.displayTitle) : "Nothing Playing")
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

    /// Pictures to try, in order: the song's own artwork, then for radio the channel's
    /// artwork (the logo the speaker reports for the channel, the playing tile's picture,
    /// then the logo the speaker serves for what it's playing). SiriusXM's song artwork is refused outside its own player, so it's skipped.
    private var artworkCandidates: [URL] {
        var urls: [URL] = []
        if let art = player.track.artURL, art.host?.contains("imgsrv-sxm") != true { urls.append(art) }
        let uri = player.mediaURI
        let isRadio = !uri.isEmpty && !uri.hasPrefix("x-rincon-queue:") && !uri.hasPrefix("x-sonos-htastream:")
        guard isRadio else { return urls }
        let host = player.group.coordinator.host
        if let logo = player.stationArtURL { urls.append(logo) }
        if let tile = sources.items.first(where: { player.isPlaying($0) }),
           let art = tile.artworkURL(speakerHost: host) {
            urls.append(art)
        }
        if !player.isSample, let encoded = uri.addingPercentEncoding(withAllowedCharacters: .alphanumerics),
           let logo = URL(string: "http://\(host):1400/getaa?s=1&u=\(encoded)") {
            urls.append(logo)
        }
        var seen = Set<URL>()
        return urls.filter { seen.insert($0).inserted }
    }

    private var artwork: some View {
        // AsyncImage keeps showing its last loaded picture when its URL changes to nil,
        // so swap in a plain placeholder when stopped, and reload whenever the art changes.
        Group {
            let urls = showsTrack ? artworkCandidates : []
            if let first = urls.first {
                ArtworkChain(urls: urls) { artworkPlaceholder }
                    .id(first)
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
            volumeControl(title: player.group.members.count > 1 ? "Group Volume" : "Volume",
                          value: player.groupVolume,
                          muted: player.group.members.count == 1 ? (player.muted[player.group.coordinator.id] ?? false) : player.groupMuted,
                          set: { player.setGroupVolume($0) }) {
                if player.group.members.count == 1 {
                    muteButton(for: player.group.coordinator)
                } else {
                    Image(systemName: "speaker.fill")
                        .foregroundStyle(.secondary)
                        .frame(width: 24)
                }
            }

            VolumePresetsRow(player: player)

            if player.group.members.count > 1 {
                Text("Rooms").font(.headline)
                ForEach(player.group.members) { member in
                    volumeControl(title: member.name,
                                  value: player.volumes[member.id] ?? 0,
                                  muted: player.muted[member.id] ?? false,
                                  set: { player.setVolume($0, for: member) }) {
                        muteButton(for: member)
                    }
                }
            }
        }
    }

    /// Volume slider with its name and a Stepper above it (exact one-step changes; hold to
    /// keep stepping), the current level riding directly above the slider's knob, and 0 and 100
    /// at the slider's ends:
    ///
    ///     Volume                   [ − | + ]
    ///                  37
    ///     🔈  0 ━━━━━━━●──────────── 100
    private func volumeControl<Leading: View>(title: String, value: Double, muted: Bool,
                                              set: @escaping (Double) -> Void,
                                              @ViewBuilder leading: () -> Leading) -> some View {
        let level = Int(value.rounded())
        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Spacer()
                // Apple's standard − | + control: one step per tap, speeds up while held.
                Stepper(value: Binding(get: { level }, set: { set(Double($0)) }), in: 0...100) {
                    Text(title)
                }
                .labelsHidden()
                .fixedSize()
                .accessibilityLabel("\(title) step")
                .accessibilityValue(muted ? "Muted, \(level) percent" : "\(level) percent")
            }
            HStack(spacing: 8) {
                leading()
                Text("0")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
                Slider(value: Binding(get: { value }, set: set), in: 0...100) {
                    Text(title)
                }
                .overlay(alignment: .topLeading) {
                    // The level, kept centred over the knob as it moves.
                    GeometryReader { geo in
                        let knobRadius: CGFloat = 14
                        let x = knobRadius + CGFloat(min(max(value, 0), 100) / 100) * (geo.size.width - 2 * knobRadius)
                        Text(muted ? "Muted" : "\(level)")
                            .font(.headline.monospacedDigit())
                            .foregroundStyle(muted ? Color.red : Color.primary)
                            .contentTransition(.numericText(value: Double(level)))
                            .fixedSize()
                            .position(x: x, y: -12)
                    }
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                }
                .accessibilityValue(muted ? "Muted, \(level) percent" : "\(level) percent")
                Text("100")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            .padding(.top, 22)   // room for the level above the knob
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

/// Shows the first picture that loads from a list, falling back to the next one when a
/// picture fails, and to the placeholder when none load.
private struct ArtworkChain<Placeholder: View>: View {
    let urls: [URL]
    @ViewBuilder let placeholder: () -> Placeholder

    var body: some View {
        if let first = urls.first {
            AsyncImage(url: first) { phase in
                switch phase {
                case .success(let image):
                    image.resizable().scaledToFill()
                case .failure:
                    AnyView(ArtworkChain(urls: Array(urls.dropFirst()), placeholder: placeholder))
                default:
                    placeholder()
                }
            }
        } else {
            placeholder()
        }
    }
}
