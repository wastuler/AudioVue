import SwiftUI
import UIKit

/// Details about one source tile, from its long-press menu (Info): its full name, what kind
/// of source it is, which service plays it, where it's saved, what it needs, and the exact
/// links and Sonos addresses behind it.
struct SourceInfoView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(SavedSources.self) private var sources
    @Environment(ProStore.self) private var pro

    let source: SavedSource
    /// "Playing", "Paused", or nil when this room isn't playing it.
    let playState: String?
    let isLocked: Bool

    @State private var copied: String?

    var body: some View {
        NavigationStack {
            List {
                header
                aboutSection
                whereSection
                if let web = webLink { linkSection(web) }
                technicalSection
            }
            .navigationTitle("Source Info")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    // MARK: Header

    private var header: some View {
        Section {
            HStack(spacing: 14) {
                AsyncImage(url: source.artworkURL) { phase in
                    if let image = phase.image {
                        image.resizable().scaledToFill()
                    } else {
                        ZStack {
                            Rectangle().fill(Color.gray.opacity(0.15))
                            Image(systemName: source.systemImage)
                                .font(.title)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .frame(width: 84, height: 84)
                .clipShape(RoundedRectangle(cornerRadius: 10))

                VStack(alignment: .leading, spacing: 4) {
                    Text(source.displayTitle)
                        .font(.headline)
                        .textSelection(.enabled)
                    Text(kindDescription)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    if isLocked {
                        Label("Needs AudioVue Pro", systemImage: "lock.fill")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.orange)
                    } else if let playState {
                        Label("\(playState) in this room", systemImage: "speaker.wave.2.fill")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.green)
                    }
                }
            }
            .padding(.vertical, 4)
        }
    }

    // MARK: About

    private var aboutSection: some View {
        Section("About") {
            InfoRow(label: "Name", value: source.displayTitle)
            InfoRow(label: "Type", value: kindDescription)
            InfoRow(label: "Service", value: serviceName)
            InfoRow(label: "Plays as", value: playsAs)
            if ProStore.requiresPro(source) {
                InfoRow(label: "AudioVue", value: "Needs Pro (\(source.stream != nil ? "radio and audio links" : "TIDAL and Deezer links") are Pro features)")
            }
        }
    }

    // MARK: Where it's saved and what it needs

    private var whereSection: some View {
        Section("Saved and Needed") {
            InfoRow(label: "Saved in", value: savedIn)
            InfoRow(label: "Needs", value: needs)
        }
    }

    // MARK: Link

    private func linkSection(_ web: URL) -> some View {
        Section("Link") {
            InfoRow(label: "Address", value: web.absoluteString, monospaced: true, copied: $copied)
            Link(destination: web) {
                Label(openLabel, systemImage: "arrow.up.right.square")
            }
        }
    }

    // MARK: Technical

    private var technicalSection: some View {
        Section {
            if let sonos = sonosAddress {
                InfoRow(label: "Sonos address", value: sonos, monospaced: true, copied: $copied)
            }
            if let stream = source.stream, let play = stream.playURL, play != stream.url {
                InfoRow(label: "Stream inside the playlist file", value: play, monospaced: true, copied: $copied)
            }
            if let link = source.link {
                InfoRow(label: "Item ID", value: link.itemID, monospaced: true, copied: $copied)
                if let country = link.country {
                    InfoRow(label: "Store country", value: country.uppercased())
                }
                InfoRow(label: "Sonos service number",
                        value: link.service.sonosServiceNumbers.joined(separator: " or "),
                        monospaced: true)
            }
            if let favorite = source.favorite, let account = accountReference(in: favorite.metadata) {
                InfoRow(label: "Sonos account reference", value: account, monospaced: true, copied: $copied)
            }
            if let art = source.artworkURL {
                InfoRow(label: "Artwork", value: art.absoluteString, monospaced: true, copied: $copied)
            }
            InfoRow(label: "Tile ID", value: source.id, monospaced: true, copied: $copied)
        } header: {
            Text("Technical Details")
        } footer: {
            Text("Long-press or tap the copy button to copy a value. The Sonos address is what AudioVue sends to your speakers.")
        }
    }

    // MARK: Wording

    private var kindDescription: String {
        if let link = source.link { return link.summary.capitalizedFirst }
        if let stream = source.stream {
            return stream.isPlaylistFile ? "Radio station playlist file (.pls or .m3u)" : "Internet radio stream or audio file"
        }
        if let favorite = source.favorite {
            return favorite.isQueueable ? "Sonos Favorite (playlist or album)" : "Sonos Favorite (station)"
        }
        return "Source"
    }

    private var serviceName: String {
        if let link = source.link { return link.service.displayName }
        if let stream = source.stream { return "None. Plays straight from \(stream.hostName)" }
        if let name = source.favorite?.serviceName, !name.isEmpty { return name }
        return "Sonos"
    }

    private var playsAs: String {
        source.canQueue
            ? "Through the room's queue, so Shuffle Play and Add to Queue work"
            : "Directly, like radio. It can't be shuffled or queued"
    }

    private var savedIn: String {
        if source.favorite != nil {
            return "Your Sonos Favorites, on your speakers and shared by everyone in your home. This tile points to it, so removing the tile doesn't remove the favorite."
        }
        let cloud = pro.isPro && sources.syncEnabled
        return cloud
            ? "AudioVue on this device, synced to your other devices with iCloud."
            : "AudioVue on this device only."
    }

    private var needs: String {
        if let link = source.link {
            let service = link.service.displayName
            var text = "\(service) added in the Sonos app (Settings ▸ Services & Voice)"
            if link.kind == .playlist { text += ", and the playlist must be public" }
            return text + "."
        }
        if source.stream != nil { return "No account. The stream just has to be online." }
        if let name = source.favorite?.serviceName, !name.isEmpty, name != "Sonos Radio", name != "TuneIn" {
            return "\(name) still set up in the Sonos app."
        }
        return "Nothing extra. It's already set up in Sonos."
    }

    private var openLabel: String {
        if let link = source.link { return "Open in \(link.service.displayName)" }
        return "Open in Safari"
    }

    private var webLink: URL? {
        if let link = source.link { return link.webURL }
        if let stream = source.stream { return URL(string: stream.url) }
        return nil
    }

    /// The address AudioVue hands the speaker for this tile.
    private var sonosAddress: String? {
        if let favorite = source.favorite { return favorite.uri }
        if let stream = source.stream { return stream.streamURL }
        if let link = source.link {
            let encoded = link.serviceURI.replacingOccurrences(of: ":", with: "%3a")
            if link.kind == .station { return "\(link.service.stationFormat.scheme)\(encoded)?sid=\(link.service.sonosServiceID)" }
            return link.kind.sonosPrefix + encoded
        }
        return nil
    }

    private func accountReference(in metadata: String) -> String? {
        guard let range = metadata.range(of: "SA_RINCON[0-9]+_[^<\"]*", options: .regularExpression) else { return nil }
        return String(metadata[range])
    }
}

/// A label with its value below, optionally monospaced and copyable.
private struct InfoRow: View {
    let label: String
    let value: String
    var monospaced = false
    var copied: Binding<String?>? = nil

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(label)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(value)
                    .font(monospaced ? .footnote.monospaced() : .body)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            if let copied {
                Button {
                    UIPasteboard.general.string = value
                    copied.wrappedValue = label
                } label: {
                    Image(systemName: copied.wrappedValue == label ? "checkmark" : "doc.on.doc")
                        .font(.footnote)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Copy \(label)")
            }
        }
        .contextMenu {
            Button {
                UIPasteboard.general.string = value
                copied?.wrappedValue = label
            } label: {
                Label("Copy", systemImage: "doc.on.doc")
            }
        }
    }
}

private extension String {
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}
