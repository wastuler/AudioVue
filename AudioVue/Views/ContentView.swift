import SwiftUI

struct ContentView: View {
    @Environment(SonosSystem.self) private var system
    @Environment(\.scenePhase) private var scenePhase
    @State private var showingAddHost = false
    @State private var hostText = ""
    @Environment(SavedSources.self) private var sources
    @Environment(ProStore.self) private var pro
    @State private var proPrompt: ProPrompt?
    @State private var showingAbout = false
    @State private var listError: String?
    @State private var stoppingAll = false
    @State private var stopAllError: String?
    @State private var showingRename = false
    @State private var renameText = ""
    @AppStorage("roomListRefreshInterval") private var refreshInterval: RefreshInterval = .seconds30
    @AppStorage(SampleRoom.showKey) private var showSampleRoom = false
    /// Room screens pushed on the stack (by coordinator ID), so the Sample Room can be opened directly.
    @State private var path: [String] = []

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                if system.groups.isEmpty {
                    emptyState
                } else {
                    roomList
                }
            }
            .background { LogoWatermark() }
            .navigationTitle("AudioVue")
            // The title is drawn by `homeTitle` so it can carry the Free / Pro badge.
            .toolbarTitleDisplayMode(.inline)
            .sheet(item: $proPrompt) { prompt in
                ProPaywallView(reason: prompt.reason)
            }
            .navigationDestination(for: String.self) { coordinatorID in
                GroupDetailView(coordinatorID: coordinatorID)
            }
            .toolbar {
                ToolbarItem(placement: .principal) {
                    // Hides the small system title; `homeTitle` shows the name instead.
                    Color.clear.frame(width: 1, height: 1).accessibilityHidden(true)
                }
                ToolbarItemGroup(placement: .topBarLeading) {
                    Button { showingAbout = true } label: {
                        Label("About", systemImage: "info.circle")
                    }
                }
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        Section("Refresh room list") {
                            Picker("Auto-refresh", selection: $refreshInterval) {
                                ForEach(RefreshInterval.allCases) { interval in
                                    Text(interval.label).tag(interval)
                                }
                            }
                        }
                        Button {
                            Task { await system.refresh() }
                        } label: {
                            Label("Refresh Now", systemImage: "arrow.clockwise")
                        }
                    } label: {
                        Label("Auto-refresh",
                              systemImage: refreshInterval == .off ? "arrow.clockwise.circle"
                                                                   : "arrow.clockwise.circle.fill")
                    }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button { showingAddHost = true } label: {
                        Label("Add by IP", systemImage: "plus")
                    }
                }
            }
            .sheet(isPresented: $showingAbout) {
                AboutView()
                    .environment(system)
                    .environment(sources)
            }
            .alert("Name Your Sonos System", isPresented: $showingRename) {
                TextField("My Sonos System", text: $renameText)
                    .textInputAutocapitalization(.words)
                Button("Save") { system.setSystemName(renameText) }
                Button("Use Default") { system.setSystemName(nil) }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Shown above your rooms. Leave it blank to use your Sonos account's household name.")
            }
            .alert("Add Speaker by IP", isPresented: $showingAddHost) {
                TextField("192.168.1.50", text: $hostText)
                    .keyboardType(.numbersAndPunctuation)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                Button("Add") {
                    let host = hostText.trimmingCharacters(in: .whitespacesAndNewlines)
                    hostText = ""
                    if SampleRoom.isSampleAddress(host) {
                        openSampleRoom()
                    } else {
                        Task { await system.addManualHost(host) }
                    }
                }
                Button("Use the Sample Room") {
                    hostText = ""
                    openSampleRoom()
                }
                Button("Cancel", role: .cancel) { hostText = "" }
            } message: {
                Text("Any one speaker is enough — the rest of the system is found from it. No Sonos speakers? Use the Sample Room, or enter \(SampleRoom.address).")
            }
        }
        .task {
            system.startAutoRefresh(every: refreshInterval)
        }
        .onChange(of: refreshInterval) { _, interval in
            system.startAutoRefresh(every: interval)
        }
        .onChange(of: scenePhase) { _, phase in
            // Only refresh while the app is in the foreground.
            if phase == .active {
                Task { await system.refresh() }
                system.startAutoRefresh(every: refreshInterval)
            } else {
                system.stopAutoRefresh()
            }
        }
    }

    /// Shows the Sample Room in the room list and opens it.
    private func openSampleRoom() {
        showSampleRoom = true
        path = [SampleRoom.speakerID]
    }

    /// Your own name for the system if you set one.
    private var systemName: String {
        system.customSystemName ?? "My Sonos System"
    }

    @MainActor
    private func stopAllRooms() async {
        stoppingAll = true
        defer { stoppingAll = false }
        let failed = await system.stopAllRooms()
        if !failed.isEmpty {
            stopAllError = "These rooms didn't respond: \(failed.joined(separator: ", ")). Check that they're powered on and connected to Wi‑Fi."
        }
    }

    private var roomList: some View {
        roomListContent
            .scrollContentBackground(.hidden)   // let the faint logo show through
    }

    private var roomListContent: some View {
        List {
          Section {
           ForEach(system.groups) { group in
            let tvSpeaker = system.homeTheaterSpeakers(in: group).first
            let unlocked = pro.canOpenRoom(group.id, among: system.groups.map(\.id))
            Group {
                if unlocked {
                    NavigationLink(value: group.id) {
                        GroupRow(group: group, hasTV: tvSpeaker != nil,
                                 status: system.playbackStates[group.id],
                                 track: system.nowPlaying[group.id],
                                 details: system.speakerDetails)
                    }
                } else {
                    // Free includes one room; the others show a lock and open the upgrade sheet.
                    Button {
                        proPrompt = ProPrompt(reason: "Free includes 1 room. Unlock Pro to control every room, or long-press this room to make it your free room.")
                    } label: {
                        HStack {
                            GroupRow(group: group, hasTV: tvSpeaker != nil,
                                     status: system.playbackStates[group.id],
                                     track: system.nowPlaying[group.id],
                                     details: system.speakerDetails)
                                .opacity(0.55)
                            Image(systemName: "lock.fill")
                                .foregroundStyle(.secondary)
                                .accessibilityLabel("Locked, requires AudioVue Pro")
                        }
                    }
                    .tint(.primary)
                    .contextMenu {
                        Button {
                            pro.useAsFreeRoom(group.id)
                        } label: {
                            Label("Make This My Free Room", systemImage: "lock.open")
                        }
                        Button {
                            proPrompt = ProPrompt(reason: nil)
                        } label: {
                            Label("Unlock AudioVue Pro", systemImage: "star.circle")
                        }
                    }
                }
            }
            .swipeActions(edge: .leading, allowsFullSwipe: true) {
                if let tvSpeaker, unlocked {
                    Button {
                        Task {
                            do { try await system.switchToTV(tvSpeaker) }
                            catch { listError = error.localizedDescription }
                        }
                    } label: {
                        Label("TV", systemImage: "tv")
                    }
                    .tint(.indigo)
                }
            }
           }
          } header: {
           VStack(alignment: .leading, spacing: 14) {
            homeTitle
            HStack(spacing: 6) {
                Image(systemName: "house.fill")
                Text(systemName)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Button {
                    renameText = system.customSystemName ?? ""
                    showingRename = true
                } label: {
                    Image(systemName: "pencil")
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Rename Sonos system")
                Spacer()
                Text(system.groups.count == 1 ? "1 room" : "\(system.groups.count) rooms")
            }
           }
           .textCase(nil)
          }

          if showSampleRoom {
            Section {
                NavigationLink(value: SampleRoom.speakerID) {
                    // Lighter and grey, so it reads as a demo rather than one of your rooms.
                    HStack(spacing: 12) {
                        Image(systemName: "sparkles")
                            .foregroundStyle(.secondary)
                            .frame(width: 28)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Sample Room")
                                .font(.body)
                                .foregroundStyle(.secondary)
                            Text("Try AudioVue without speakers")
                                .font(.caption)
                                .foregroundStyle(.tertiary)
                        }
                    }
                    .padding(.vertical, 4)
                }
            } footer: {
                Text("A pretend room for trying AudioVue. Turn it off in About.")
            }
          }
        }
        .refreshable { await system.refresh() }
        .onAppear {
            // Catch up after returning from a room screen or changes made in other apps.
            Task { await system.refreshPlaybackStates() }
        }
        .safeAreaInset(edge: .bottom) {
            Button {
                Task { await stopAllRooms() }
            } label: {
                HStack {
                    if stoppingAll { ProgressView() } else { Image(systemName: "stop.circle.fill") }
                    Text("Stop All Rooms").bold()
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
            }
            .buttonStyle(.bordered)
            .tint(.red)
            .controlSize(.large)
            .disabled(stoppingAll)
            .padding(.horizontal)
            .padding(.vertical, 8)
            .background(.bar)
        }
        .alert("Couldn't Stop Every Room",
               isPresented: Binding(get: { stopAllError != nil }, set: { if !$0 { stopAllError = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(stopAllError ?? "")
        }
        .alert("Room Action Failed",
               isPresented: Binding(get: { listError != nil }, set: { if !$0 { listError = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(listError ?? "")
        }
    }

    /// "AudioVue" in large type with a Free or Pro badge beside it. In Free, tapping the
    /// badge opens the upgrade sheet.
    private var homeTitle: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text("AudioVue")
                .font(.largeTitle.bold())
                .foregroundStyle(Color("BrandNavy"))   // logo navy; a light tint in Dark Mode
                .accessibilityAddTraits(.isHeader)
            if pro.isPro {
                // HStack rather than Label: Label leaves a wide gap between the star and "Pro".
                HStack(spacing: 3) {
                    Image(systemName: "star.fill")
                    Text("Pro")
                }
                .font(.caption.weight(.bold))
                .foregroundStyle(.white)
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background(Capsule().fill(.tint))
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("AudioVue Pro")
            } else {
                Button {
                    proPrompt = ProPrompt(reason: nil)
                } label: {
                    Text("Free")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(Color.secondary.opacity(0.15)))
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("AudioVue Free")
                .accessibilityHint("Shows what AudioVue Pro adds")
            }
            Spacer(minLength: 0)
        }
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 0) {
            homeTitle
                .padding(.horizontal, 20)
                .padding(.top, 4)
            emptyStateContent
        }
    }

    private var emptyStateContent: some View {
        ContentUnavailableView {
            Label("Looking for Sonos…", systemImage: "hifispeaker.2")
        } description: {
            Text(system.lastError ?? "Make sure this device is on the same Wi‑Fi network as your speakers and that Local Network access is allowed in Settings.")
        } actions: {
            Button("Add by IP Address") { showingAddHost = true }
                .buttonStyle(.borderedProminent)
            Button("Retry") { Task { await system.refresh() } }
            // For people without Sonos speakers (and App Review): a simulated room.
            NavigationLink(value: SampleRoom.speakerID) {
                Label("Explore the Sample Room", systemImage: "sparkles")
            }
            .padding(.top, 8)
        }
    }
}

struct GroupRow: View {
    let group: ZoneGroup
    var hasTV = false
    var status: TransportState?
    var track: TrackInfo?
    var details: [String: SpeakerDetails] = [:]

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: hasTV ? "tv.fill"
                  : group.members.count > 1 ? "hifispeaker.2.fill" : "hifispeaker.fill")
                .foregroundStyle(.tint)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(group.name).font(.headline)
                // One line per speaker: model and serial number.
                ForEach(group.members) { speaker in
                    speakerLine(speaker)
                }
                if let line = nowPlayingLine {
                    HStack(spacing: 4) {
                        if status?.isPlaying == true {
                            Image(systemName: track?.isTV == true ? "tv" : "waveform")
                                .symbolEffect(.variableColor.iterative, options: .repeating)
                        }
                        Text(line).lineLimit(1)
                    }
                    .font(.caption)
                    .foregroundStyle(status?.isPlaying == true ? Color.accentColor : Color.secondary)
                }
            }
        }
    }

    /// "Kitchen · Era 100 · SN 48-A6-B8-12-34-56:5" (room name only shown in groups).
    @ViewBuilder
    private func speakerLine(_ speaker: Speaker) -> some View {
        let info = details[speaker.id]
        let model = info.map { $0.productName.isEmpty ? $0.modelName : $0.productName } ?? ""
        let serial = info?.serialNumber ?? ""
        if group.members.count > 1 || info != nil {
            HStack(spacing: 4) {
                if group.members.count > 1 {
                    Text(speaker.name).fontWeight(.medium)
                }
                if !model.isEmpty {
                    if group.members.count > 1 { Text("·") }
                    Text(model)
                }
                if !serial.isEmpty {
                    Text("·")
                    Text(serial).monospacedDigit()
                        .accessibilityLabel("Serial number \(serial)")
                }
            }
            .font(.caption2)
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .minimumScaleFactor(0.85)
        }
    }

    /// "Song — Artist", a station name, "TV", "Paused · Song" or "Stopped".
    private var nowPlayingLine: String? {
        guard let status else { return nil }
        let what: String? = {
            guard let track else { return nil }
            if track.isTV { return "TV" }
            guard !track.title.isEmpty else {
                return track.streamInfo.isEmpty ? nil : track.streamInfo
            }
            let detail = track.artist.isEmpty ? track.streamInfo : track.artist
            return detail.isEmpty ? track.title : "\(track.title) — \(detail)"
        }()

        switch status {
        case .playing, .transitioning:
            return what ?? "Playing"
        case .paused:
            return what.map { "Paused · \($0)" } ?? "Paused"
        case .stopped, .unknown:
            return "Stopped"
        }
    }
}

/// The AudioVue logo, very faint, centered behind the home screen.
private struct LogoWatermark: View {
    var body: some View {
        ZStack {
            Color(.systemGroupedBackground)
            Image("AboutIcon")
                .resizable()
                .scaledToFit()
                .frame(width: 260, height: 260)
                .clipShape(RoundedRectangle(cornerRadius: 58, style: .continuous))
                .opacity(0.06)
                .accessibilityHidden(true)
        }
        .ignoresSafeArea()
    }
}
