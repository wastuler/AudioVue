import SwiftUI

/// Row of saved volume levels shown under a room's volume slider.
/// Tap a preset to set the volume; tap Save to store the current level;
/// long-press a preset to rename or delete it.
struct VolumePresetsRow: View {
    @Environment(VolumePresets.self) private var store
    @Environment(ProStore.self) private var pro
    @State private var proPrompt: ProPrompt?
    let player: GroupPlayer

    @State private var renaming: VolumePreset?
    @State private var renameText = ""
    @State private var showingRename = false
    @State private var editingLevel: VolumePreset?
    @State private var levelText = ""
    @State private var showingLevelEditor = false
    @State private var levelError: String?

    private var roomID: String { player.group.id }
    private var currentLevel: Int { Int(player.groupVolume.rounded()) }

    var body: some View {
        let presets = store.presets(for: roomID)
        let alreadySaved = presets.contains { $0.level == currentLevel }

        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                muteChip

                ForEach(presets) { preset in
                    presetChip(preset, isCurrent: preset.level == currentLevel)
                }

                Button {
                    // Free: one saved preset per room. Pro: as many as the room allows.
                    if pro.isPro || presets.count < ProStore.freePresetLimit {
                        store.save(level: currentLevel, for: roomID)
                    } else {
                        proPrompt = ProPrompt(reason: "Free includes \(ProStore.freePresetLimit) volume preset per room. Unlock Pro to save more.")
                    }
                } label: {
                    Label(alreadySaved ? "Saved" : "Save \(currentLevel)",
                          systemImage: alreadySaved ? "checkmark" : "plus")
                        .font(.subheadline.weight(.medium))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .overlay(Capsule().strokeBorder(style: StrokeStyle(lineWidth: 1.2, dash: [4])))
                        .foregroundStyle(.tint)
                }
                .buttonStyle(.plain)
                .disabled(alreadySaved || !store.canAdd(for: roomID))
                .opacity(alreadySaved || !store.canAdd(for: roomID) ? 0.45 : 1)
                .accessibilityLabel(alreadySaved ? "Volume \(currentLevel) already saved"
                                                 : "Save volume \(currentLevel) as a preset")
            }
            .padding(.vertical, 2)
        }
        .sheet(item: $proPrompt) { prompt in
            ProPaywallView(reason: prompt.reason)
        }
        .alert("Name This Preset", isPresented: $showingRename) {
            TextField("Dinner, Party, Late night…", text: $renameText)
                .textInputAutocapitalization(.words)
            Button("Save") {
                if let renaming { store.rename(renaming, to: renameText, for: roomID) }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Leave it blank to show just the volume level.")
        }
        .alert("Change Level", isPresented: $showingLevelEditor) {
            TextField("0–100", text: $levelText)
                .keyboardType(.numberPad)
            Button("Save") { applyTypedLevel() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Enter a volume from 0 to 100\(editingLevel?.name.map { " for “\($0)”" } ?? "").")
        }
        .alert("Couldn't Change Preset",
               isPresented: Binding(get: { levelError != nil }, set: { if !$0 { levelError = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(levelError ?? "")
        }
    }

    private func setLevel(of preset: VolumePreset, to level: Int) {
        if !store.updateLevel(preset, to: level, for: roomID) {
            levelError = "You already have a preset at \(level). Delete that one first, or pick a different level."
        }
    }

    private func applyTypedLevel() {
        guard let preset = editingLevel else { return }
        let digits = levelText.filter(\.isNumber)
        guard let value = Int(digits), (0...100).contains(value) else {
            levelError = "Enter a whole number from 0 to 100."
            return
        }
        setLevel(of: preset, to: value)
    }

    /// Mutes/unmutes the whole room. Red and filled while muted.
    private var muteChip: some View {
        let muted = player.groupMuted
        return Button {
            Task { await player.setGroupMuted(!muted) }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: muted ? "speaker.slash.fill" : "speaker.slash").font(.caption)
                Text(muted ? "Muted" : "Mute").font(.subheadline.weight(.medium))
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(muted ? Color.red : Color.red.opacity(0.12), in: Capsule())
            .foregroundStyle(muted ? Color.white : Color.red)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(muted ? "Unmute this room" : "Mute this room")
    }

    private func presetChip(_ preset: VolumePreset, isCurrent: Bool) -> some View {
        Button {
            if player.groupMuted { Task { await player.setGroupMuted(false) } }
            player.setGroupVolume(Double(preset.level))
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "speaker.wave.2.fill").font(.caption)
                Text(preset.label).font(.subheadline.weight(.medium))
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(isCurrent ? Color.accentColor : Color.accentColor.opacity(0.14), in: Capsule())
            .foregroundStyle(isCurrent ? Color.white : Color.accentColor)
        }
        .buttonStyle(.plain)
        .contextMenu {
            if preset.level != currentLevel {
                Button {
                    setLevel(of: preset, to: currentLevel)
                } label: {
                    Label("Use Current Volume (\(currentLevel))", systemImage: "slider.horizontal.3")
                }
            }
            Button {
                editingLevel = preset
                levelText = "\(preset.level)"
                showingLevelEditor = true
            } label: {
                Label("Change Level…", systemImage: "number")
            }
            Divider()
            Button {
                renaming = preset
                renameText = preset.name ?? ""
                showingRename = true
            } label: {
                Label("Rename", systemImage: "pencil")
            }
            Button(role: .destructive) {
                store.delete(preset, for: roomID)
            } label: {
                Label("Delete Preset", systemImage: "trash")
            }
        }
        .accessibilityLabel("Set volume to \(preset.label)")
    }
}
