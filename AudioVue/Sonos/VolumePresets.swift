import Foundation
import Observation

/// A saved volume level for quick recall.
struct VolumePreset: Codable, Identifiable, Hashable {
    var id = UUID()
    var level: Int            // 0–100
    var name: String?

    var label: String {
        if let name, !name.isEmpty { return "\(name) · \(level)" }
        return "\(level)"
    }
}

/// Volume presets per room (keyed by the room's group ID), saved on this device.
@Observable
@MainActor
final class VolumePresets {
    static let maxPerRoom = 6

    private(set) var presetsByRoom: [String: [VolumePreset]] = [:]
    @ObservationIgnored private let storageKey = "volumePresets"

    init() {
        if let data = UserDefaults.standard.data(forKey: storageKey),
           let saved = try? JSONDecoder().decode([String: [VolumePreset]].self, from: data) {
            presetsByRoom = saved
        }
        WidgetBridge.savePresets(presetsByRoom)
    }

    func presets(for roomID: String) -> [VolumePreset] {
        presetsByRoom[roomID] ?? []
    }

    func canAdd(for roomID: String) -> Bool {
        presets(for: roomID).count < Self.maxPerRoom
    }

    /// Saves a level for this room. Returns false if that level is already saved or the room is full.
    @discardableResult
    func save(level: Int, for roomID: String) -> Bool {
        let level = min(100, max(0, level))
        var list = presets(for: roomID)
        guard !list.contains(where: { $0.level == level }), list.count < Self.maxPerRoom else { return false }
        list.append(VolumePreset(level: level))
        list.sort { $0.level < $1.level }
        presetsByRoom[roomID] = list
        persist()
        return true
    }

    func rename(_ preset: VolumePreset, to name: String, for roomID: String) {
        guard var list = presetsByRoom[roomID],
              let index = list.firstIndex(where: { $0.id == preset.id }) else { return }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        list[index].name = trimmed.isEmpty ? nil : String(trimmed.prefix(14))
        presetsByRoom[roomID] = list
        persist()
    }

    /// Changes a preset's level, keeping its name. Returns false if another preset
    /// in this room already uses that level.
    @discardableResult
    func updateLevel(_ preset: VolumePreset, to level: Int, for roomID: String) -> Bool {
        let level = min(100, max(0, level))
        guard var list = presetsByRoom[roomID],
              let index = list.firstIndex(where: { $0.id == preset.id }) else { return false }
        if list.contains(where: { $0.level == level && $0.id != preset.id }) { return false }
        list[index].level = level
        list.sort { $0.level < $1.level }
        presetsByRoom[roomID] = list
        persist()
        return true
    }

    func delete(_ preset: VolumePreset, for roomID: String) {
        presetsByRoom[roomID]?.removeAll { $0.id == preset.id }
        persist()
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(presetsByRoom) {
            UserDefaults.standard.set(data, forKey: storageKey)
        }
        WidgetBridge.savePresets(presetsByRoom)
    }
}
