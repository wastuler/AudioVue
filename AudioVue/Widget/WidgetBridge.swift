import Foundation
import WidgetKit

/// Shares what the Home Screen and Lock Screen widgets need through the App Group
/// "group.my.audiovue": the list of rooms (with the address that leads each room's group)
/// and whether AudioVue Pro is unlocked. The widget reads this in AudioVueWidget/WidgetSonos.swift.
enum WidgetBridge {
    static let appGroup = "group.my.audiovue"
    private static let roomsKey = "widget.rooms"
    private static let proKey = "widget.isPro"

    /// Same shape as `WidgetRoom` in the widget.
    private struct Room: Codable, Equatable {
        let id: String
        let name: String
        let host: String
        var groupName: String?
    }

    private static var defaults: UserDefaults? { UserDefaults(suiteName: appGroup) }

    /// Every visible room, each pointing at its group's coordinator.
    static func saveRooms(_ groups: [ZoneGroup]) {
        let rooms = groups.flatMap { group in
            group.members.map { speaker in
                Room(id: speaker.id, name: speaker.name, host: group.coordinator.host,
                     groupName: group.members.count > 1 ? group.name : nil)
            }
        }
        .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        guard let defaults, let data = try? JSONEncoder().encode(rooms),
              defaults.data(forKey: roomsKey) != data else { return }
        defaults.set(data, forKey: roomsKey)
        reload()
    }

    static func savePro(_ isPro: Bool) {
        guard let defaults, defaults.object(forKey: proKey) as? Bool != isPro else { return }
        defaults.set(isPro, forKey: proKey)
        reload()
    }

    /// Asks iOS to refresh the widgets, e.g. after playback changed in the app.
    static func reload() {
        WidgetCenter.shared.reloadAllTimelines()
    }
}
