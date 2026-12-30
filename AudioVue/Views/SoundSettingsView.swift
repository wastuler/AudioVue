import SwiftUI

/// Room ▸ Sound Settings: Night Sound and Speech Enhancement for soundbars, and bass,
/// treble and loudness for each speaker in the room. Changes are sent to the speaker
/// straight away (sliders when you let go).
struct SoundSettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(SonosSystem.self) private var system
    let group: ZoneGroup

    @State private var speakerID: String
    @State private var settings: SoundSettings?
    @State private var error: String?
    /// The Sample Room keeps its settings here instead of on a speaker.
    @State private var sampleSettings = SoundSettings(nightSound: false, speechEnhancement: false)

    init(group: ZoneGroup) {
        self.group = group
        _speakerID = State(initialValue: group.coordinator.id)
    }

    private var speaker: Speaker { group.members.first { $0.id == speakerID } ?? group.coordinator }
    private var isSample: Bool { SampleRoom.isSample(group.coordinator.id) }
    private var device: SonosDevice { SonosDevice(host: speaker.host) }

    var body: some View {
        NavigationStack {
            Form {
                if group.members.count > 1 {
                    Section {
                        Picker("Speaker", selection: $speakerID) {
                            ForEach(group.members) { member in
                                Text(member.name).tag(member.id)
                            }
                        }
                    } footer: {
                        Text("Each room in a group has its own sound settings.")
                    }
                }

                if let settings {
                    controls(settings)
                } else if let error {
                    Section {
                        Label(error, systemImage: "exclamationmark.triangle")
                            .foregroundStyle(.secondary)
                        Button("Try Again") { Task { await load() } }
                    }
                } else {
                    Section { HStack { Spacer(); ProgressView(); Spacer() } }
                }
            }
            .navigationTitle("Sound Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .task(id: speakerID) { await load() }
        }
    }

    // MARK: Controls

    @ViewBuilder
    private func controls(_ current: SoundSettings) -> some View {
        if current.nightSound != nil || current.speechEnhancement != nil {
            Section {
                if let night = current.nightSound {
                    Toggle(isOn: Binding(get: { night }, set: { value in
                        apply { $0.nightSound = value } send: { try await $0.setNightSound(value) }
                    })) {
                        Label("Night Sound", systemImage: "moon.fill")
                    }
                }
                if let speech = current.speechEnhancement {
                    Toggle(isOn: Binding(get: { speech }, set: { value in
                        apply { $0.speechEnhancement = value } send: { try await $0.setSpeechEnhancement(value) }
                    })) {
                        Label("Speech Enhancement", systemImage: "waveform.and.mic")
                    }
                }
            } header: {
                Text("TV")
            } footer: {
                Text("Night Sound quiets loud moments and lifts quiet ones, for watching late. Speech Enhancement makes dialogue clearer. Both apply when the soundbar plays TV.")
            }
        }

        Section {
            levelSlider("Bass", value: current.bass, icon: "speaker.wave.1") { value in
                apply { $0.bass = value } send: { try await $0.setBass(value) }
            }
            levelSlider("Treble", value: current.treble, icon: "speaker.wave.3") { value in
                apply { $0.treble = value } send: { try await $0.setTreble(value) }
            }
            Toggle(isOn: Binding(get: { current.loudness }, set: { value in
                apply { $0.loudness = value } send: { try await $0.setLoudness(value) }
            })) {
                Label("Loudness", systemImage: "dial.medium")
            }
        } header: {
            Text("EQ · \(speaker.name)")
        } footer: {
            Text("Loudness boosts bass and treble at low volume so music sounds fuller.")
        }

        Section {
            Button("Reset EQ") {
                apply { $0.bass = 0; $0.treble = 0; $0.loudness = true } send: { device in
                    try await device.setBass(0)
                    try await device.setTreble(0)
                    try await device.setLoudness(true)
                }
            }
            .disabled(current.bass == 0 && current.treble == 0 && current.loudness)
        } footer: {
            if isSample {
                Text("Sample Room: settings change here, but nothing is sent to a speaker.")
            }
        }
    }

    /// A -10…10 slider with its value. Sends the change when the finger lifts.
    private func levelSlider(_ title: String, value: Int, icon: String,
                             onCommit: @escaping (Int) -> Void) -> some View {
        LevelSlider(title: title, icon: icon, value: value, onCommit: onCommit)
    }

    // MARK: Loading and saving

    private func load() async {
        error = nil
        if isSample {
            settings = sampleSettings
            return
        }
        settings = nil
        do {
            settings = try await device.soundSettings(homeTheater: system.isHomeTheater(speaker))
        } catch {
            self.error = error.localizedDescription
        }
    }

    /// Updates the screen at once, then sends the change; reloads from the speaker if it fails.
    private func apply(_ change: (inout SoundSettings) -> Void,
                       send: @escaping (SonosDevice) async throws -> Void) {
        guard var updated = settings else { return }
        change(&updated)
        settings = updated
        if isSample { sampleSettings = updated; return }
        let device = device
        Task {
            do {
                try await send(device)
            } catch {
                self.error = error.localizedDescription
                await load()
            }
        }
    }
}

/// Bass or treble: -10…10 in steps of 1, shown as e.g. "+3".
private struct LevelSlider: View {
    let title: String
    let icon: String
    let value: Int
    let onCommit: (Int) -> Void

    @State private var draft: Double = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Label(title, systemImage: icon)
                Spacer()
                Text(label(Int(draft.rounded())))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            HStack(spacing: 8) {
                Text("−10").font(.caption2).foregroundStyle(.secondary)
                Slider(value: $draft, in: -10...10, step: 1, onEditingChanged: { editing in
                    if !editing { onCommit(Int(draft.rounded())) }
                })
                .accessibilityLabel(title)
                .accessibilityValue(label(Int(draft.rounded())))
                Text("+10").font(.caption2).foregroundStyle(.secondary)
            }
        }
        .onAppear { draft = Double(value) }
        .onChange(of: value) { _, newValue in draft = Double(newValue) }
    }

    private func label(_ v: Int) -> String { v > 0 ? "+\(v)" : "\(v)" }
}
