import Foundation

/// Developer details shown on the About screen. Edit these to your own information.
/// Leave a value empty ("") to hide that row.
enum AppInfo {
    static let developerName = "Renewed Joy Creative Inc."
    static let websiteURL = "https://www.joyrenewed.com"
    static let supportEmail = ""        // e.g. "you@example.com"
    static let copyrightYear = "2026"

    /// Shown under the logo on the About panel (keep in step with the App Store listing).
    static let tagline = "Whole-home speaker remote"
    static let shortDescription = "A fast, simple remote for the Sonos speakers in your home. See what's playing in every room, switch to TV, start your favorite playlists and stations, set volume presets, and stop the whole house with one tap — all over your home Wi‑Fi, with no account needed."

    /// Sonos account sign-in (Control API). Off for the App Store build: the account icon,
    /// account page and every mention of a Sonos account are hidden. Set to true (and fill
    /// in SonosCredentials.swift) to bring it back.
    static let sonosAccountEnabled = false
    static let privacyPolicyURL = "https://www.joyrenewed.com/audiovue/privacy/"
    static let supportURL = "https://www.joyrenewed.com/audiovue/support/"
    static let privacyEffectiveDate = "November 30, 2026"

    // Read from Info.plist so they always match the build.
    static var appName: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "AudioVue"
    }
    static var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "—"
    }
    static var build: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "—"
    }
}
