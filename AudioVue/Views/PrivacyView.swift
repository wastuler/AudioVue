import SwiftUI

/// In-app privacy statement, shown from the About panel.
/// Keep it in sync with the App Store privacy answers ("Data Not Collected")
/// and with the hosted policy page, if you set AppInfo.privacyPolicyURL.
struct PrivacyView: View {
    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    Label("Data Not Collected", systemImage: "hand.raised.fill")
                        .font(.headline)
                        .foregroundStyle(.green)
                    Text("\(AppInfo.appName) doesn't collect, store on a server, sell or share any of your personal data. There are no ads, no analytics and no tracking.")
                        .font(.subheadline)
                }
                .padding(.vertical, 4)
            }

            section("Your speakers, on your network",
                    icon: "wifi",
                    text: "\(AppInfo.appName) finds and controls your speakers by talking to them directly over your home Wi‑Fi. That's why iOS asks for Local Network access. These commands stay on your local network and never pass through our servers. We don't operate any servers.")

            section("What's saved on this device",
                    icon: "iphone",
                    text: "Your settings are kept only on this device: speaker addresses you add by hand, your Sources tiles, volume presets, your system name and your refresh interval. The Home Screen widget and Lock Screen card read your room list, volume presets and whether Pro is unlocked from a shared space on this device. Deleting the app removes all of it.")

            section("iCloud sync",
                    icon: "icloud",
                    text: "If iCloud sync is on (About ▸ iCloud), your Sources tiles are also stored in your own iCloud account so they appear on your other devices. This uses Apple's iCloud service under your Apple ID. \(AppInfo.appName) has no access to your iCloud account beyond its own tile list, and the data never passes through our servers. Turn sync off at any time.")

            section("When the app uses the internet",
                    icon: "globe",
                    text: "To show names and artwork for the sources you add, the app may contact Spotify (oEmbed), Apple (iTunes Lookup and public Apple Music pages) and Deezer (public API) for links from those services, public web pages for TIDAL, SiriusXM and Pandora links and for radio stations, and radio stream addresses you add. Only the link or address you added is sent. Artwork for what's playing is loaded from your speakers or the music service. These requests contain no personal information from \(AppInfo.appName).")

            section("Purchases",
                    icon: "creditcard",
                    text: "AudioVue Pro is bought through Apple's App Store. Apple handles the payment, and \(AppInfo.appName) only learns whether Pro is unlocked. We never see your name, Apple Account or payment details.")

            section("Children",
                    icon: "figure.and.child.holdinghands",
                    text: "\(AppInfo.appName) doesn't knowingly collect any information from anyone, including children.")

            section("Changes",
                    icon: "clock.arrow.circlepath",
                    text: "If this statement changes, the updated version will appear here with a new effective date.")

            Section {
                LabeledContent("Effective", value: AppInfo.privacyEffectiveDate)
                if let url = URL(string: AppInfo.privacyPolicyURL), !AppInfo.privacyPolicyURL.isEmpty {
                    Link(destination: url) {
                        Label("Full Privacy Policy Online", systemImage: "safari")
                    }
                }
                if !AppInfo.supportEmail.isEmpty, let mail = URL(string: "mailto:\(AppInfo.supportEmail)") {
                    Link(destination: mail) {
                        Label("Privacy Questions", systemImage: "envelope")
                    }
                }
            } footer: {
                Text("Questions about privacy? Contact \(AppInfo.developerName)\(AppInfo.supportEmail.isEmpty ? "" : " at \(AppInfo.supportEmail)").")
            }
        }
        .navigationTitle("Privacy")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func section(_ title: String, icon: String, text: String) -> some View {
        Section {
            Text(text)
                .font(.subheadline)
                .foregroundStyle(.secondary)
        } header: {
            Label(title, systemImage: icon)
                .textCase(nil)
        }
    }
}
