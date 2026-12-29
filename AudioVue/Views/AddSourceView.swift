import SwiftUI

/// One "Add Source" panel: the Sonos Favorites saved in the Sonos app (Pandora stations,
/// radio, Apple Music, Amazon Music, playlists…) to add or remove as Sources tiles, example
/// links, and a box pinned at the bottom for pasting a Spotify, Apple Music, TIDAL or Deezer
/// share link, or an internet radio / audio link.
struct AddSourceView: View {
    @Environment(SavedSources.self) private var sources
    @Environment(ProStore.self) private var pro
    @Environment(\.dismiss) private var dismiss
    @State private var proPrompt: ProPrompt?
    let host: String

    @State private var favorites: [SonosFavoriteItem] = []
    @State private var loading = true
    @State private var errorText: String?

    // Link entry
    @State private var linkText = ""
    @State private var linkMessage: String?
    @State private var linkFailed = false
    @FocusState private var linkFocused: Bool

    // Apple TV shortcut entry
    @State private var shortcutName = ""
    @State private var shortcutSwitchesTV = true
    @State private var shortcutMessage: String?
    /// Both start collapsed to keep the list short.
    @State private var showShortcut = false
    @State private var showExamples = false

    var body: some View {
        NavigationStack {
            List {
                if !favorites.isEmpty {
                    Section {
                        ForEach(favorites) { favorite in
                            row(for: favorite)
                        }
                    } header: {
                        Text("Sonos Favorites")
                    } footer: {
                        Text("Tap to add or remove a tile. To add more here, star a station, playlist or album in the Sonos app.")
                    }
                }
                if !loading, let errorText {
                    Section("Sonos Favorites") {
                        Label {
                            Text("Couldn't load your Sonos Favorites. \(errorText)")
                        } icon: {
                            Image(systemName: "exclamationmark.triangle").foregroundStyle(.orange)
                        }
                        .font(.subheadline)
                    }
                } else if !loading, favorites.isEmpty {
                    Section("Sonos Favorites") {
                        Text("No Sonos Favorites yet. In the Sonos app, open a Pandora station, playlist or album and tap ••• ▸ Add to Sonos Favorites. Then come back here.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
                if !loading { shortcutSection }
                if !loading { exampleLinksSection }
            }
            .overlay {
                if loading {
                    ProgressView("Loading Sonos Favorites…")
                }
            }
            .safeAreaInset(edge: .bottom) { linkEntry }
            .navigationTitle("Add Source")
            .navigationBarTitleDisplayMode(.inline)
            .sheet(item: $proPrompt) { prompt in
                ProPaywallView(reason: prompt.reason)
            }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
                ToolbarItem(placement: .topBarLeading) {
                    NavigationLink {
                        HelpView()
                    } label: {
                        Label("Help", systemImage: "questionmark.circle")
                    }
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

    private func row(for favorite: SonosFavoriteItem) -> some View {
        let added = sources.contains(favoriteURI: favorite.uri)
        return Button {
            if added {
                sources.removeFavorite(uri: favorite.uri)
            } else if let reason = tileLimitReason() {
                proPrompt = ProPrompt(reason: reason)
            } else {
                sources.addFavorite(favorite)
            }
        } label: {
            HStack(spacing: 12) {
                AsyncImage(url: favorite.artURL) { phase in
                    if let image = phase.image {
                        image.resizable().scaledToFill()
                    } else {
                        ZStack {
                            Rectangle().fill(.quaternary)
                            Image(systemName: "star.fill").foregroundStyle(.secondary)
                        }
                    }
                }
                .frame(width: 48, height: 48)
                .clipShape(RoundedRectangle(cornerRadius: 6))

                VStack(alignment: .leading, spacing: 2) {
                    Text(favorite.title)
                        .foregroundStyle(.primary)
                        .lineLimit(2)
                    if let service = favorite.serviceName, !service.isEmpty {
                        Text(service)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Image(systemName: added ? "checkmark.circle.fill" : "plus.circle")
                    .font(.title3)
                    .foregroundStyle(added ? Color.green : Color.accentColor)
            }
        }
        .accessibilityLabel(added ? "Remove \(favorite.title)" : "Add \(favorite.title)")
    }

    // MARK: Example links

    /// Kinds of links that work, with an example of each. Tap a real example to put it in the box.
    // MARK: Apple TV shortcut

    private var shortcutSection: some View {
        Section {
            Toggle(isOn: $showShortcut.animation()) {
                Label("Apple TV Shortcut", systemImage: "appletv")
            }
            if showShortcut {
                Text("AudioVue can't control an Apple TV directly, but Apple's Shortcuts app can. In Shortcuts, make a shortcut with **Wake Apple TV** and **Open App on Apple TV** (for example, YouTube TV), then type its exact name here. The tile switches the soundbar to TV and runs the shortcut. You choose the channel with the Apple TV remote.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                TextField("Shortcut name, e.g. YouTube TV", text: $shortcutName)
                    .textInputAutocapitalization(.words)
                    .autocorrectionDisabled()
                    .submitLabel(.done)
                    .onSubmit(addShortcut)
                Toggle("Switch soundbar to TV", isOn: $shortcutSwitchesTV)
                Button("Add Shortcut Tile", action: addShortcut)
                    .disabled(shortcutName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                if let shortcutMessage {
                    Text(shortcutMessage).font(.footnote).foregroundStyle(.secondary)
                }
                if let url = URL(string: "shortcuts://") {
                    Link(destination: url) {
                        Label("Open the Shortcuts App", systemImage: "arrow.up.right.square")
                    }
                }
            }
        }
    }

    private func addShortcut() {
        let name = shortcutName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        if !sources.items.contains(where: { $0.shortcut?.name == name }), let reason = tileLimitReason() {
            proPrompt = ProPrompt(reason: reason)
            return
        }
        sources.addShortcut(named: name, switchToTV: shortcutSwitchesTV)
        shortcutMessage = "Added. Tap the \"\(name)\" tile under Sources to run it."
        shortcutName = ""
    }

    private var exampleLinksSection: some View {
        Section {
            DisclosureGroup(isExpanded: $showExamples) {
                ForEach(ExampleLink.all) { example in
                    Button {
                        guard let text = example.fillText else { return }
                        linkText = text
                        linkFailed = false
                        linkMessage = "Example ready. Tap Add to make it a tile."
                        withAnimation { showExamples = false }
                } label: {
                    HStack(alignment: .top, spacing: 12) {
                        Image(systemName: example.systemImage)
                            .font(.body)
                            .foregroundStyle(.tint)
                            .frame(width: 24)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(example.service).font(.subheadline.weight(.medium))
                            Text(example.display)
                                .font(.caption.monospaced())
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                                .truncationMode(.middle)
                            if let note = example.note {
                                Text(note).font(.caption2).foregroundStyle(.secondary)
                            }
                        }
                        Spacer(minLength: 0)
                        if example.fillText != nil {
                            Image(systemName: "arrow.down.to.line")
                                .font(.caption)
                                .foregroundStyle(.tint)
                        }
                    }
                }
                .buttonStyle(.plain)
                .disabled(example.fillText == nil)
                .accessibilityHint(example.fillText == nil ? "Example format" : "Puts this link in the box")
            }
            Text("Music services must be added in the Sonos app. Radio and audio links need no account. Amazon Music, Pandora, YouTube Music and SoundCloud work through Sonos Favorites instead.")
                .font(.footnote)
                .foregroundStyle(.secondary)
            } label: {
                Label("Example Links", systemImage: "lightbulb")
            }
        }
    }

    // MARK: Link entry (pinned at the bottom)

    private var linkEntry: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Add from a URL link")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.secondary)
            HStack(spacing: 8) {
                // Link box with a clear (x) button inside it, like a search field.
                HStack(spacing: 4) {
                    TextField("Music service or radio link", text: $linkText)
                        .textFieldStyle(.plain)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .submitLabel(.done)
                        .focused($linkFocused)
                        .onSubmit(addLink)
                        .onChange(of: linkText) { oldValue, newValue in
                            // Clear old messages when the user types; keep "Added"/paste results visible.
                            if !newValue.isEmpty, !linkFocused { return }
                            if !newValue.isEmpty, oldValue != newValue { linkMessage = nil }
                        }
                    if !linkText.isEmpty {
                        Button {
                            linkText = ""
                            linkMessage = nil
                            linkFailed = false
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.secondary)
                                .imageScale(.medium)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Clear link")
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 7)
                .background(Color(.systemBackground), in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color(.separator), lineWidth: 0.5))
                // System paste button: no "Allow Paste" prompt.
                PasteButton(payloadType: String.self) { strings in
                    let pasted = strings.first ?? ""
                    DispatchQueue.main.async { handlePaste(pasted) }
                }
                .labelStyle(.titleOnly)
                .buttonBorderShape(.capsule)
                .tint(.accentColor)
                .fixedSize()
                Button("Add", action: addLink)
                    .buttonStyle(.borderedProminent)
                    .buttonBorderShape(.capsule)
                    .disabled(linkText.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            Text(linkMessage ?? "In Spotify, Apple Music, TIDAL or Deezer, tap Share ▸ Copy Link, then tap Paste and Add. Radio stream links work too.")
                .font(.caption)
                .foregroundStyle(linkMessage == nil ? Color.secondary : (linkFailed ? Color.red : Color.green))
        }
        .padding()
        .background(.bar)
    }

    /// Validates clipboard text before showing it: only a supported link goes into the box.
    private func handlePaste(_ pasted: String) {
        linkFocused = false
        if let found = MusicLink.firstValid(in: pasted) {
            linkText = found.text
            let alreadyAdded = sources.items.contains { $0.link?.serviceURI == found.link.serviceURI && $0.link?.service == found.link.service }
            linkFailed = false
            linkMessage = alreadyAdded
                ? "That \(found.link.summary) is already in your Sources."
                : "Ready to add: \(found.link.summary). Tap Add."
        } else if let hint = MusicLink.youTubeHint(for: pasted) {
            linkFailed = true
            linkMessage = hint
        } else if let found = StreamLink.firstValid(in: pasted) {
            linkText = found.text
            let alreadyAdded = sources.items.contains { $0.stream?.url == found.link.url }
            linkFailed = false
            linkMessage = alreadyAdded
                ? "That radio link is already in your Sources."
                : "Ready to add: radio link from \(found.link.hostName). Tap Add."
        } else {
            linkFailed = true
            linkMessage = "The clipboard doesn't contain a music service link or a radio stream link."
        }
    }

    /// Free includes `ProStore.freeTileLimit` source tile (TV and None don't count).
    private func tileLimitReason() -> String? {
        guard !pro.isPro, sources.items.count >= ProStore.freeTileLimit else { return nil }
        return "Free includes the TV tile and \(ProStore.freeTileLimit) source tile. Unlock Pro to add as many as you like."
    }

    /// Radio / audio links and TIDAL / Deezer links are Pro; Spotify, Apple Music and Sonos
    /// Favorites are free (up to the tile limit).
    private func proReason(forLink text: String) -> String? {
        guard !pro.isPro else { return nil }
        if let link = MusicLink(string: text) {
            if link.service == .tidal || link.service == .deezer {
                return "\(link.service.displayName) links are part of AudioVue Pro."
            }
        } else if StreamLink(string: text) != nil {
            return "Internet radio and audio links are part of AudioVue Pro."
        }
        return tileLimitReason()
    }

    private func addLink() {
        let text = linkText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        if MusicLink(string: text) != nil || StreamLink(string: text) != nil,
           let reason = proReason(forLink: text) {
            proPrompt = ProPrompt(reason: reason)
            return
        }
        if sources.addLink(text) {
            linkFailed = false
            linkMessage = "Added. It's now a tile under Sources."
            linkText = ""
            linkFocused = false
        } else {
            linkFailed = true
            linkMessage = MusicLink.youTubeHint(for: text)
                ?? "That isn't a music service link or a radio stream link. See Example Links for what works."
        }
    }

    @MainActor
    private func load() async {
        loading = true
        errorText = nil
        defer { loading = false }
        do {
            favorites = try await SonosDevice(host: host).favorites()
        } catch {
            errorText = error.localizedDescription
        }
    }
}

/// One row in Add Source ▸ Example Links.
private struct ExampleLink: Identifiable {
    let service: String
    let display: String
    let fillText: String?      // a real link to try, or nil for a format-only example
    let systemImage: String
    var note: String? = nil
    var id: String { service + display }

    static let all: [ExampleLink] = [
        ExampleLink(service: "Spotify playlist",
                    display: "https://open.spotify.com/playlist/37i9dQZF1DXcBWIGoYBM5M",
                    fillText: "https://open.spotify.com/playlist/37i9dQZF1DXcBWIGoYBM5M",
                    systemImage: "music.note.list",
                    note: "Today's Top Hits"),
        ExampleLink(service: "Apple Music",
                    display: "https://music.apple.com/us/playlist/name/pl.…",
                    fillText: nil,
                    systemImage: "music.note.list",
                    note: "Playlists, albums and songs"),
        ExampleLink(service: "TIDAL",
                    display: "https://tidal.com/browse/playlist/…",
                    fillText: nil,
                    systemImage: "music.note.list",
                    note: "Playlists, albums and tracks"),
        ExampleLink(service: "Deezer",
                    display: "https://www.deezer.com/us/playlist/…",
                    fillText: nil,
                    systemImage: "music.note.list",
                    note: "Use the full deezer.com link, not a short link"),
        ExampleLink(service: "Internet radio stream",
                    display: "https://ice1.somafm.com/groovesalad-128-mp3",
                    fillText: "https://ice1.somafm.com/groovesalad-128-mp3",
                    systemImage: "antenna.radiowaves.left.and.right",
                    note: "SomaFM Groove Salad, no account needed"),
        ExampleLink(service: "Station playlist file",
                    display: "https://somafm.com/groovesalad.pls",
                    fillText: "https://somafm.com/groovesalad.pls",
                    systemImage: "antenna.radiowaves.left.and.right",
                    note: ".pls and .m3u files work too"),
        ExampleLink(service: "Audio file",
                    display: "https://example.com/podcast/episode.mp3",
                    fillText: nil,
                    systemImage: "waveform",
                    note: "Direct .mp3, .aac or .m4a links, such as podcast episodes"),
    ]
}
