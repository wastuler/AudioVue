import SwiftUI
import UIKit

/// Details for every speaker in a room: model, serial number, software version,
/// IP and MAC address and more, read directly from each speaker.
struct SpeakerInfoView: View {
    @Environment(\.dismiss) private var dismiss
    let group: ZoneGroup

    @State private var details: [String: SpeakerDetails] = [:]
    @State private var errors: [String: String] = [:]
    @State private var copiedID: String?
    @State private var loading = false

    var body: some View {
        NavigationStack {
            List {
                ForEach(group.members) { speaker in
                    Section {
                        if let info = details[speaker.id] {
                            ForEach(info.rows) { row in
                                LabeledContent(row.label) {
                                    Text(row.value)
                                        .textSelection(.enabled)
                                        .multilineTextAlignment(.trailing)
                                }
                            }
                            Button {
                                UIPasteboard.general.string = "\(speaker.name)\n" + info.summary
                                copiedID = speaker.id
                            } label: {
                                Label(copiedID == speaker.id ? "Copied" : "Copy Info",
                                      systemImage: copiedID == speaker.id ? "checkmark" : "doc.on.doc")
                            }
                        } else if let message = errors[speaker.id] {
                            Text("Couldn't read this speaker's details. \(message)")
                                .foregroundStyle(.red)
                            LabeledContent("IP Address", value: speaker.host)
                        } else {
                            HStack(spacing: 10) {
                                ProgressView()
                                Text("Reading speaker details…").foregroundStyle(.secondary)
                            }
                        }
                    } header: {
                        HStack(spacing: 6) {
                            Image(systemName: "hifispeaker.fill")
                            Text(speaker.name)
                            if group.members.count > 1 && speaker.id == group.coordinator.id {
                                Text("· Group leader").foregroundStyle(.secondary)
                            }
                        }
                        .textCase(nil)
                    }
                }
            }
            .navigationTitle("Speaker Info")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
                ToolbarItem(placement: .topBarLeading) {
                    Button { Task { await load() } } label: {
                        Label("Reload", systemImage: "arrow.clockwise")
                    }
                    .disabled(loading)
                }
            }
            .task { await load() }
        }
    }

    private func load() async {
        loading = true
        defer { loading = false }
        copiedID = nil
        for speaker in group.members {
            do {
                details[speaker.id] = try await SonosDevice(host: speaker.host).details()
                errors[speaker.id] = nil
            } catch {
                errors[speaker.id] = error.localizedDescription
            }
        }
    }
}
