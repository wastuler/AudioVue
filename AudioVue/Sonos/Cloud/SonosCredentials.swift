import Foundation

/// Built-in Control API integration credentials.
///
/// Fill these in once (from developer.sonos.com ▸ Integration manager) so the account screen
/// is a simple "Sign in to Sonos" page. Users then sign in with their normal Sonos email and
/// password on Sonos's own secure page — the app never sees their password.
///
/// Don't commit real values to a public repository.
enum SonosCredentials {
    static let clientKey = ""
    static let clientSecret = ""
    /// HTTPS page that forwards to audiovue://oauth (see oauth-redirect/index.html).
    static let redirectURI = ""
}
