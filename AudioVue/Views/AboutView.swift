import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// About screen: app icon, version/build, developer info and system details.
struct AboutView: View {
    @Environment(SonosSystem.self) private var system
    @Environment(SavedSources.self) private var sources
    @Environment(ProStore.self) private var pro
    @Environment(\.dismiss) private var dismiss
    @State private var proPrompt: ProPrompt?

    @State private var copied = false
    @State private var importing = false
    @State private var importError: String?
    @AppStorage(SampleRoom.showKey) private var showSampleRoom = false

    var body: some View {
        NavigationStack {
            List {
                header

                Section {
                    if pro.isPro {
                        Button { proPrompt = ProPrompt(reason: nil) } label: {
                            LabeledContent {
                                Text("Unlocked").foregroundStyle(.green)
                            } label: {
                                Label("AudioVue Pro", systemImage: "checkmark.seal.fill")
                            }
                        }
                        .tint(.primary)
                    } else {
                        Button { proPrompt = ProPrompt(reason: nil) } label: {
                            Label("Unlock AudioVue Pro · \(pro.priceText)", systemImage: "star.circle.fill")
                        }
                        Button { Task { await pro.restore() } } label: {
                            Label("Restore Purchases", systemImage: "arrow.clockwise.circle")
                        }
                        if let message = pro.message {
                            Text(message).font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                }

                Section {
                    NavigationLink {
                        HelpView()
                    } label: {
                        Label("Help & FAQ", systemImage: "questionmark.circle")
                    }
                    if let url = URL(string: AppInfo.supportURL), !AppInfo.supportURL.isEmpty {
                        Link(destination: url) {
                            Label("Support Website", systemImage: "safari")
                        }
                    }
                }

                Section("App") {
                    LabeledContent("Name", value: AppInfo.appName)
                    LabeledContent("Version", value: AppInfo.version)
                    LabeledContent("Build", value: AppInfo.build)
                    NavigationLink {
                        VersionHistoryView()
                    } label: {
                        Label("Version History", systemImage: "clock.arrow.circlepath")
                    }
                }

                Section("Developer") {
                    LabeledContent("Developer", value: AppInfo.developerName)
                    if let url = URL(string: AppInfo.websiteURL), !AppInfo.websiteURL.isEmpty {
                        Link(destination: url) {
                            Label("Website", systemImage: "safari")
                        }
                    }
                    if !AppInfo.supportEmail.isEmpty,
                       let mail = URL(string: "mailto:\(AppInfo.supportEmail)?subject=\(subjectLine)") {
                        Link(destination: mail) {
                            Label("Contact Support", systemImage: "envelope")
                        }
                    }
                }

                Section {
                    Toggle(isOn: Binding(get: { sources.syncEnabled },
                                         set: { on in
                                             // Turning sync on is a Pro feature; turning it off never is.
                                             if on, !pro.isPro {
                                                 proPrompt = ProPrompt(reason: "iCloud sync is part of AudioVue Pro.")
                                             } else {
                                                 sources.setSyncEnabled(on)
                                             }
                                         })) {
                        Label("Sync Sources with iCloud", systemImage: "icloud")
                    }
                    if sources.syncEnabled {
                        LabeledContent("Status", value: syncStatus)
                        Button {
                            sources.syncNow()
                        } label: {
                            Label("Sync Now", systemImage: "arrow.triangle.2.circlepath")
                        }
                        .disabled(!sources.iCloudAvailable)
                    }
                } header: {
                    Text("iCloud")
                } footer: {
                    Text("Keeps your Sources tiles the same on every iPhone and iPad signed in to your Apple ID. Volume presets and other settings stay on each device.")
                }

                Section {
                    if !pro.isPro {
                        // Pro feature: Free plays only one source, so a shared set would mostly arrive locked.
                        Button {
                            proPrompt = ProPrompt(reason: "Exporting and importing sources is part of AudioVue Pro.")
                        } label: {
                            Label("Export Sources", systemImage: "square.and.arrow.up")
                        }
                    } else if sources.exportableItems.isEmpty {
                        Label("Export Sources", systemImage: "square.and.arrow.up")
                            .foregroundStyle(.secondary)
                    } else if let export = try? sources.exportFile() {
                        ShareLink(item: export,
                                  preview: SharePreview("AudioVue Sources (\(sources.exportableItems.count))",
                                                        image: Image("AboutIcon"))) {
                            Label("Export Sources", systemImage: "square.and.arrow.up")
                        }
                    }
                    Button {
                        if pro.isPro {
                            importing = true
                        } else {
                            proPrompt = ProPrompt(reason: "Exporting and importing sources is part of AudioVue Pro.")
                        }
                    } label: {
                        Label("Import Sources", systemImage: "square.and.arrow.down")
                    }
                } header: {
                    Text("Share Sources")
                } footer: {
                    Text("AudioVue Pro. Export makes an AudioVue Sources file you can send by AirDrop, Messages or Mail. Opening it on another iPhone or iPad adds the tiles to AudioVue there. Sonos Favorites aren't included: they belong to your Sonos system, so add those in the Sonos app.")
                }
                .fileImporter(isPresented: $importing, allowedContentTypes: [.audiovueSources, .json]) { result in
                    guard case .success(let url) = result else { return }
                    do {
                        try sources.prepareImport(from: url)
                        dismiss()   // the confirmation appears on the main screen
                    } catch {
                        importError = "That file couldn't be read as AudioVue sources."
                    }
                }
                .alert("Import Failed", isPresented: Binding(get: { importError != nil },
                                                             set: { if !$0 { importError = nil } })) {
                    Button("OK", role: .cancel) {}
                } message: {
                    Text(importError ?? "")
                }

                Section {
                    Toggle(isOn: $showSampleRoom) {
                        Label("Show Sample Room", systemImage: "sparkles")
                    }
                } footer: {
                    Text("Adds a pretend room to the room list, so you can try every control without playing anything.")
                }

                Section("Privacy") {
                    NavigationLink {
                        PrivacyView()
                    } label: {
                        Label("Privacy Statement", systemImage: "hand.raised")
                    }
                    LabeledContent("Data Collected", value: "None")
                }

                Section("This Device") {
                    LabeledContent("iOS", value: UIDevice.current.systemVersion)
                    LabeledContent("Device", value: UIDevice.current.model)
                    LabeledContent("Rooms Found", value: "\(system.groups.count)")
                    LabeledContent("Speakers Found", value: "\(system.allSpeakers.count)")
                }

                Section {
                    Button {
                        UIPasteboard.general.string = diagnostics
                        copied = true
                    } label: {
                        Label(copied ? "Copied" : "Copy App Info",
                              systemImage: copied ? "checkmark" : "doc.on.doc")
                    }
                } footer: {
                    Text("Copies the version, build and device details, handy when reporting a problem.")
                }

                Section {
                    Text("AudioVue is an independent app and isn't affiliated with or endorsed by Sonos, Inc. Sonos is a trademark of Sonos, Inc. Spotify, Apple Music and Pandora are trademarks of their respective owners.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Text("© \(AppInfo.copyrightYear) \(AppInfo.developerName)")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                builtBy
            }
            .navigationTitle("About")
            .navigationBarTitleDisplayMode(.inline)
            .sheet(item: $proPrompt) { prompt in
                ProPaywallView(reason: prompt.reason)
            }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    /// The "built by Renewed Joy Creative" logo, at the very bottom. It links to the
    /// developer's website when one is set. (Light and dark versions are in the
    /// BuiltByRenewedJoy image set.)
    private var builtBy: some View {
        Section {
            Group {
                if let url = URL(string: AppInfo.websiteURL), !AppInfo.websiteURL.isEmpty {
                    Link(destination: url) { builtByLogo }
                        .accessibilityHint("Opens the developer's website")
                } else {
                    builtByLogo
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
        }
        .listRowBackground(Color.clear)
    }

    private var builtByLogo: some View {
        Image("BuiltByRenewedJoy")
            .resizable()
            .scaledToFit()
            .frame(maxWidth: 220)
            .accessibilityLabel("Built by \(AppInfo.developerName)")
    }

    private var header: some View {
        Section {
            VStack(spacing: 10) {
                AppLogo()
                    .frame(width: 96, height: 96)
                    .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .shadow(radius: 4, y: 2)
                    .accessibilityLabel("\(AppInfo.appName) logo")
                VStack(spacing: 2) {
                    Text(AppInfo.appName)
                        .font(.title2.bold())
                    Text(AppInfo.tagline)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.tint)
                }
                Text(AppInfo.shortDescription)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 8)
                Text("Version \(AppInfo.version) (\(AppInfo.build))")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .listRowBackground(Color.clear)
        }
    }

    private var syncStatus: String {
        guard sources.iCloudAvailable else { return "Not signed in to iCloud" }
        if let last = sources.lastSynced {
            return "Synced \(last.formatted(.relative(presentation: .named)))"
        }
        return "On"
    }

    private var subjectLine: String {
        "\(AppInfo.appName) \(AppInfo.version) (\(AppInfo.build))"
            .addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
    }

    private var diagnostics: String {
        """
        \(AppInfo.appName) \(AppInfo.version) (build \(AppInfo.build))
        iOS \(UIDevice.current.systemVersion) · \(UIDevice.current.model)
        Rooms: \(system.groups.count) · Speakers: \(system.allSpeakers.count)
        """
    }
}

/// Every release and what changed, newest first. The installed version is marked.
struct VersionHistoryView: View {
    var body: some View {
        List(VersionHistory.entries) { entry in
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("Version \(entry.version)").font(.headline)
                    if entry.version == AppInfo.version {
                        Text("Installed")
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 2)
                            .background(Color.accentColor.opacity(0.15), in: Capsule())
                            .foregroundStyle(.tint)
                    }
                }
                Text(entry.notes)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .padding(.vertical, 2)
        }
        .navigationTitle("Version History")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// The app's logo: the "AboutIcon" image if the project has one, otherwise the
/// app's own home-screen icon, otherwise a simple waveform placeholder.
struct AppLogo: View {
    var body: some View {
        if let image = Self.logoImage {
            Image(uiImage: image)
                .resizable()
                .scaledToFit()
        } else {
            ZStack {
                LinearGradient(colors: [.teal, .blue, .purple],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                Image(systemName: "waveform")
                    .font(.system(size: 44, weight: .semibold))
                    .foregroundStyle(.white)
            }
        }
    }

    private static let logoImage: UIImage? = {
        if let image = UIImage(named: "AboutIcon") { return image }
        // Fall back to the compiled app icon.
        if let icons = Bundle.main.object(forInfoDictionaryKey: "CFBundleIcons") as? [String: Any],
           let primary = icons["CFBundlePrimaryIcon"] as? [String: Any],
           let files = primary["CFBundleIconFiles"] as? [String],
           let name = files.last,
           let image = UIImage(named: name) {
            return image
        }
        return UIImage(named: "AppIcon")
    }()
}
