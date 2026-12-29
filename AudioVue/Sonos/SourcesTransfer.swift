import Foundation
import SwiftUI
import UniformTypeIdentifiers

// Export and import of source tiles as an .audiovue file, for sending a set of sources to
// someone else (AirDrop, Messages, Mail) or keeping a copy. Sonos Favorites are left out:
// they live on your speakers and are tied to your accounts, so they can't work on another
// Sonos system.

extension UTType {
    /// An AudioVue sources file (.audiovue): a small JSON list of tiles.
    /// Declared in Info.plist (UTExportedTypeDeclarations / CFBundleDocumentTypes).
    static let audiovueSources = UTType(exportedAs: "my.audiovue.sources", conformingTo: .json)
}

/// What's inside an .audiovue file.
struct SourcesFile: Codable {
    var app = "AudioVue"
    var formatVersion = 1
    var exported = Date()
    var sources: [SavedSource]
}

/// Hands the share sheet the export as a file named "AudioVue Sources.audiovue".
/// (The file's contents are prepared up front, so this type needs nothing from the app.)
nonisolated struct SourcesExport: Transferable {
    let data: Data

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .audiovueSources) { export in
            let url = FileManager.default.temporaryDirectory
                .appendingPathComponent("AudioVue Sources.audiovue")
            try export.data.write(to: url, options: .atomic)
            return SentTransferredFile(url)
        }
    }
}

/// An import waiting for the user to confirm.
struct SourcesImportOffer: Identifiable {
    let id = UUID()
    let sources: [SavedSource]       // new tiles that can be added
    let alreadyHave: Int             // in the file but already in Sources
    let leftOut: Int                 // Sonos Favorites or tiles this version can't play

    var title: String {
        sources.isEmpty ? "Nothing New to Add" : "Add \(sources.count) Source\(sources.count == 1 ? "" : "s")?"
    }

    var message: String {
        var parts: [String] = []
        if !sources.isEmpty {
            let names = sources.prefix(4).map(\.displayTitle).joined(separator: ", ")
            parts.append(sources.count > 4 ? "\(names) and \(sources.count - 4) more." : "\(names).")
        }
        if alreadyHave > 0 { parts.append("\(alreadyHave) already in your Sources.") }
        if leftOut > 0 { parts.append("\(leftOut) Sonos Favorite\(leftOut == 1 ? " was" : "s were") left out. Add those in the Sonos app.") }
        if !sources.isEmpty { parts.append("Each service must be added in your Sonos app to play.") }
        return parts.joined(separator: " ")
    }
}

extension SavedSources {
    /// Tiles that work on any Sonos system: pasted links and radio streams. The account
    /// details a station remembered from your speakers are removed.
    var exportableItems: [SavedSource] {
        items.filter { $0.favorite == nil && $0.isPlayable }.map { source in
            var copy = source
            copy.playedURI = nil
            return copy
        }
    }

    func exportFile() throws -> SourcesExport {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return SourcesExport(data: try encoder.encode(SourcesFile(sources: exportableItems)))
    }

    /// Reads an .audiovue file and prepares the confirmation (see `pendingImport`).
    func prepareImport(from url: URL) throws {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let file = try decoder.decode(SourcesFile.self, from: Data(contentsOf: url))

        let have = Set(items.map(\.id))
        var seen = Set<String>()
        var new: [SavedSource] = []
        var already = 0
        var leftOut = 0
        for var source in file.sources {
            guard source.favorite == nil, source.isPlayable else { leftOut += 1; continue }
            guard !have.contains(source.id) else { already += 1; continue }
            guard seen.insert(source.id).inserted else { continue }
            source.playedURI = nil
            new.append(source)
        }
        pendingImport = SourcesImportOffer(sources: new, alreadyHave: already, leftOut: leftOut)
    }
}

/// Shows the "Add N Sources?" confirmation for an .audiovue file opened from Messages,
/// Mail, AirDrop or Files, or picked in About ▸ Import Sources.
struct SourcesImportModifier: ViewModifier {
    @Environment(SavedSources.self) private var sources
    @Environment(ProStore.self) private var pro
    @State private var failure: String?
    @State private var proPrompt: ProPrompt?

    func body(content: Content) -> some View {
        content
            .onOpenURL { url in
                guard url.isFileURL else { return }
                // Import is part of Pro (Free plays only one source).
                guard pro.isPro else {
                    proPrompt = ProPrompt(reason: "Importing sources is part of AudioVue Pro. Unlock Pro, then open the file again.")
                    return
                }
                do {
                    try sources.prepareImport(from: url)
                } catch {
                    failure = "That file couldn't be read as AudioVue sources."
                }
            }
            .alert(sources.pendingImport?.title ?? "",
                   isPresented: Binding(get: { sources.pendingImport != nil },
                                        set: { if !$0 { sources.pendingImport = nil } }),
                   presenting: sources.pendingImport) { offer in
                if offer.sources.isEmpty {
                    Button("OK", role: .cancel) {}
                } else {
                    Button("Add") { sources.addImported(offer.sources) }
                    Button("Cancel", role: .cancel) {}
                }
            } message: { offer in
                Text(offer.message)
            }
            .sheet(item: $proPrompt) { prompt in
                ProPaywallView(reason: prompt.reason)
            }
            .alert("Import Failed", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(failure ?? "")
            }
    }
}
