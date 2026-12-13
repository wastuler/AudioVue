import SwiftUI

/// One "Add Source" panel: the Sonos Favorites saved in the Sonos app (Pandora stations,
/// radio, Apple Music, Amazon Music, playlists…) to add or remove as Sources tiles, plus a
/// box pinned at the bottom for pasting a Spotify or Apple Music share link.
struct AddSourceView: View {
    @Environment(SavedSources.self) private var sources
    @Environment(\.dismiss) private var dismiss
    let host: String

    @State private var favorites: [SonosFavoriteItem] = []
    @State private var loading = true
    @State private var errorText: String?

    // Link entry
    @State private var linkText = ""
    @State private var linkMessage: String?
    @State private var linkFailed = false
    @FocusState private var linkFocused: Bool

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
            }
            .overlay {
                if loading {
                    ProgressView("Loading Sonos Favorites…")
                } else if let errorText {
                    ContentUnavailableView("Couldn't Load Favorites",
                                           systemImage: "exclamationmark.triangle",
                                           description: Text(errorText))
                } else if favorites.isEmpty {
                    ContentUnavailableView("No Sonos Favorites",
                                           systemImage: "star",
                                           description: Text("In the Sonos app, open a Pandora station, playlist or album and tap ••• ▸ Add to Sonos Favorites. Then come back here."))
                }
            }
            .safeAreaInset(edge: .bottom) { linkEntry }
            .navigationTitle("Add Source")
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

    private func row(for favorite: SonosFavoriteItem) -> some View {
        let added = sources.contains(favoriteURI: favorite.uri)
        return Button {
            if added {
                sources.removeFavorite(uri: favorite.uri)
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

    // MARK: Link entry (pinned at the bottom)

    private var linkEntry: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Add from a URL link")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.secondary)
            HStack(spacing: 8) {
                // Link box with a clear (x) button inside it, like a search field.
                HStack(spacing: 4) {
                    TextField("Spotify or Apple Music link", text: $linkText)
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
            Text(linkMessage ?? "In Spotify or Apple Music, tap Share ▸ Copy Link, then tap Paste and Add.")
                .font(.caption)
                .foregroundStyle(linkMessage == nil ? Color.secondary : (linkFailed ? Color.red : Color.green))
        }
        .padding()
        .background(.bar)
    }

    /// Validates clipboard text before showing it: only a supported link goes into the box.
    private func handlePaste(_ pasted: String) {
        linkFocused = false
        guard let found = MusicLink.firstValid(in: pasted) else {
            linkFailed = true
            linkMessage = MusicLink.youTubeHint(for: pasted)
                ?? "The clipboard doesn't contain a Spotify or Apple Music playlist, album or song link."
            return
        }
        linkText = found.text
        let alreadyAdded = sources.items.contains { $0.link?.serviceURI == found.link.serviceURI && $0.link?.service == found.link.service }
        linkFailed = false
        linkMessage = alreadyAdded
            ? "That \(found.link.summary) is already in your Sources."
            : "Ready to add: \(found.link.summary). Tap Add."
    }

    private func addLink() {
        let text = linkText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        if sources.addLink(text) {
            linkFailed = false
            linkMessage = "Added. It's now a tile under Sources."
            linkText = ""
            linkFocused = false
        } else {
            linkFailed = true
            linkMessage = MusicLink.youTubeHint(for: text)
                ?? "That isn't a Spotify or Apple Music playlist, album or song link."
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
