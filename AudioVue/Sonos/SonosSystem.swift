import Foundation
import Observation

/// App-wide model: knows the speakers on the network and how they are grouped.
@Observable
@MainActor
final class SonosSystem {
    private(set) var groups: [ZoneGroup] = []
    private(set) var isRefreshing = false
    var lastError: String?

    var allSpeakers: [Speaker] {
        groups.flatMap(\.members)
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    /// Speakers with a TV input (soundbars, Amp), detected from their model name.
    private(set) var homeTheaterIDs: Set<String> = []

    func isHomeTheater(_ speaker: Speaker) -> Bool { homeTheaterIDs.contains(speaker.id) }

    /// The home theater speakers in a group, coordinator first.
    func homeTheaterSpeakers(in group: ZoneGroup) -> [Speaker] {
        group.members.filter(isHomeTheater)
    }

    /// Switches a soundbar to its HDMI/TV input. If the soundbar is currently a non‑coordinator
    /// member of another group, it leaves that group first (Sonos only lets a coordinator change source).
    /// Other rooms in the soundbar's own group will also play the TV audio.
    func switchToTV(_ speaker: Speaker) async throws {
        let device = SonosDevice(host: speaker.host)
        let isCoordinator = groups.contains { $0.coordinator.id == speaker.id }
        if !isCoordinator {
            try await device.leaveGroup()
            try? await Task.sleep(for: .milliseconds(500))
        }
        try await device.switchToTV(uuid: speaker.id)
        await refresh()
    }

    // MARK: System name

    /// Name shown above the room list. nil = use the account household name / default.
    private(set) var customSystemName: String? = UserDefaults.standard.string(forKey: "systemName")

    /// Saves a custom system name; blank or nil goes back to the default.
    func setSystemName(_ name: String?) {
        let trimmed = name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if trimmed.isEmpty {
            customSystemName = nil
            UserDefaults.standard.removeObject(forKey: "systemName")
        } else {
            customSystemName = trimmed
            UserDefaults.standard.set(trimmed, forKey: "systemName")
        }
    }

    // MARK: Playback state (for the home screen's ON/OFF indicators)

    /// Last known transport state per room, keyed by group ID (coordinator ID).
    private(set) var playbackStates: [String: TransportState] = [:]
    /// Last known track/station per room, keyed by group ID.
    private(set) var nowPlaying: [String: TrackInfo] = [:]

    /// Asks each room's coordinator what it's doing (two small requests per room).
    func refreshPlaybackStates() async {
        let targets = groups.map { (id: $0.id, host: $0.coordinator.host) }
        var states: [String: TransportState] = [:]
        var tracks: [String: TrackInfo] = [:]
        await withTaskGroup(of: (String, TransportState?, TrackInfo?).self) { taskGroup in
            for target in targets {
                taskGroup.addTask {
                    let device = SonosDevice(host: target.host)
                    async let state = try? device.transportState()
                    async let track = try? device.trackInfo()
                    return (target.id, await state, await track)
                }
            }
            for await (id, state, track) in taskGroup {
                if let state { states[id] = state }
                if let track { tracks[id] = track }
            }
        }
        playbackStates = states
        nowPlaying = tracks
    }

    func setPlaybackState(_ state: TransportState, for groupID: String) {
        playbackStates[groupID] = state
    }

    // MARK: Stop all

    /// Stops every room, including rooms playing the TV. Returns the names of rooms that
    /// couldn't be stopped (rooms that were already stopped don't count as failures).
    func stopAllRooms() async -> [String] {
        LiveActivityController.endAll()
        let targets = groups.map { (name: $0.name, host: $0.coordinator.host, id: $0.coordinator.id) }
        var failed: [String] = []
        await withTaskGroup(of: String?.self) { taskGroup in
            for target in targets {
                taskGroup.addTask {
                    do {
                        // Also handles rooms playing the TV input.
                        try await SonosDevice(host: target.host).stopIncludingTV(coordinatorID: target.id)
                        return nil
                    } catch {
                        return target.name
                    }
                }
            }
            for await name in taskGroup {
                if let name { failed.append(name) }
            }
        }
        await refreshPlaybackStates()
        return failed.sorted()
    }

    // MARK: Auto-refresh

    @ObservationIgnored private var autoRefreshTask: Task<Void, Never>?

    /// Starts (or restarts) periodic topology refreshes. `.off` stops them.
    func startAutoRefresh(every interval: RefreshInterval) {
        autoRefreshTask?.cancel()
        autoRefreshTask = nil
        guard interval != .off else { return }
        autoRefreshTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(interval.rawValue))
                guard !Task.isCancelled else { return }
                await self?.refresh()
            }
        }
    }

    func stopAutoRefresh() {
        autoRefreshTask?.cancel()
        autoRefreshTask = nil
    }

    @ObservationIgnored private var checkedModels: Set<String> = []
    @ObservationIgnored private var hosts: [String] = []
    @ObservationIgnored private let discovery = SonosDiscovery()
    @ObservationIgnored private var started = false
    @ObservationIgnored private let manualHostsKey = "manualHosts"

    func start() {
        guard !started else { return }
        started = true
        for host in UserDefaults.standard.stringArray(forKey: manualHostsKey) ?? [] {
            remember(host)
        }
        discovery.onHostFound = { [weak self] host in self?.hostDiscovered(host) }
        discovery.start()
        Task { await refresh() }
    }

    /// Adds a speaker by IP (useful if Bonjour is blocked, e.g. on segmented/VLAN networks).
    func addManualHost(_ raw: String) async {
        let host = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !host.isEmpty else { return }
        var saved = UserDefaults.standard.stringArray(forKey: manualHostsKey) ?? []
        if !saved.contains(host) {
            saved.append(host)
            UserDefaults.standard.set(saved, forKey: manualHostsKey)
        }
        remember(host, preferred: true)
        await refresh()
    }

    /// Re-reads the zone group topology from the first speaker that answers.
    func refresh() async {
        guard !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }

        var candidates = hosts
        for host in groups.flatMap({ $0.members.map(\.host) }) where !candidates.contains(host) {
            candidates.append(host)
        }

        for host in candidates {
            do {
                let result = try await SonosDevice(host: host).zoneGroups()
                guard !result.isEmpty else { continue }
                groups = result.sorted {
                    $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
                }
                lastError = nil
                WidgetBridge.saveRooms(groups, homeTheaterIDs: homeTheaterIDs)
                for speaker in result.flatMap(\.members) { remember(speaker.host) }
                detectHomeTheaters(result.flatMap(\.members))
                loadMissingSpeakerDetails(result.flatMap(\.members))
                await refreshPlaybackStates()
                return
            } catch {
                lastError = error.localizedDescription
            }
        }
    }

    // MARK: Speaker details (model, serial number…) for the home screen

    /// Hardware details per speaker, keyed by speaker ID. Read once per speaker, since they don't change.
    private(set) var speakerDetails: [String: SpeakerDetails] = [:]
    @ObservationIgnored private var detailsRequested: Set<String> = []

    private func loadMissingSpeakerDetails(_ speakers: [Speaker]) {
        let missing = speakers.filter { !detailsRequested.contains($0.id) }
        guard !missing.isEmpty else { return }
        missing.forEach { detailsRequested.insert($0.id) }
        Task {
            for speaker in missing {
                do {
                    speakerDetails[speaker.id] = try await SonosDevice(host: speaker.host).details()
                } catch {
                    detailsRequested.remove(speaker.id)   // try again on the next refresh
                }
            }
        }
    }

    private func detectHomeTheaters(_ speakers: [Speaker]) {
        for speaker in speakers where !checkedModels.contains(speaker.id) {
            checkedModels.insert(speaker.id)
            Task {
                do {
                    let model = try await SonosDevice(host: speaker.host).modelName()
                    if SonosDevice.isHomeTheaterModel(model) {
                        homeTheaterIDs.insert(speaker.id)
                        WidgetBridge.saveRooms(groups, homeTheaterIDs: homeTheaterIDs)
                    }
                } catch {
                    checkedModels.remove(speaker.id) // retry on next refresh
                }
            }
        }
    }

    private func hostDiscovered(_ host: String) {
        let isNew = !hosts.contains(host)
        remember(host)
        if isNew && groups.isEmpty {
            Task { await refresh() }
        }
    }

    private func remember(_ host: String, preferred: Bool = false) {
        if let index = hosts.firstIndex(of: host) {
            guard preferred else { return }
            hosts.remove(at: index)
        }
        if preferred { hosts.insert(host, at: 0) } else { hosts.append(host) }
    }
}
