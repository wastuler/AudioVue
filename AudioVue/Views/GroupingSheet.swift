import SwiftUI

/// Add or remove rooms from the group led by `coordinatorID`.
struct GroupingSheet: View {
    @Environment(SonosSystem.self) private var system
    @Environment(\.dismiss) private var dismiss
    let coordinatorID: String

    @State private var busy: Set<String> = []
    @State private var errorText: String?

    private var group: ZoneGroup? { system.groups.first { $0.id == coordinatorID } }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(system.allSpeakers) { speaker in
                        row(for: speaker)
                    }
                } footer: {
                    Text("Rooms switched on play in sync with \(group?.coordinator.name ?? "this room").")
                }
                if let errorText {
                    Section { Text(errorText).foregroundStyle(.red) }
                }
            }
            .navigationTitle("Group Rooms")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    @ViewBuilder
    private func row(for speaker: Speaker) -> some View {
        let isMember = group?.members.contains { $0.id == speaker.id } ?? false
        let isCoordinator = speaker.id == coordinatorID
        HStack {
            Toggle(speaker.name, isOn: Binding(
                get: { isMember },
                set: { join in Task { await setMembership(of: speaker, join: join) } }
            ))
            .disabled(isCoordinator || busy.contains(speaker.id))
            if busy.contains(speaker.id) {
                ProgressView().padding(.leading, 8)
            }
        }
    }

    @MainActor
    private func setMembership(of speaker: Speaker, join: Bool) async {
        busy.insert(speaker.id)
        defer { busy.remove(speaker.id) }
        do {
            let device = SonosDevice(host: speaker.host)
            if join {
                try await device.join(coordinatorID: coordinatorID)
            } else {
                try await device.leaveGroup()
            }
            try? await Task.sleep(for: .milliseconds(500)) // let the topology settle
            await system.refresh()
            errorText = nil
        } catch {
            errorText = error.localizedDescription
        }
    }
}
