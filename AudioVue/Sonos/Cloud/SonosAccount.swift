import Foundation
import Observation

/// Sonos cloud account (Control API) sign-in using OAuth 2.0 authorization code flow.
/// See https://docs.sonos.com/docs/authorize
///
/// Flow:
/// 1. Open https://api.sonos.com/login/v3/oauth?client_id&response_type=code&state&scope&redirect_uri
/// 2. Sonos redirects to your HTTPS redirect URL, which forwards to audiovue://oauth?code=…&state=…
///    (see oauth-redirect/index.html in this project).
/// 3. Exchange the code at https://api.sonos.com/login/v3/oauth/access (Basic auth: key:secret).
/// 4. Use the Bearer access token; refresh it with the refresh token before it expires (24 h).
@Observable
@MainActor
final class SonosAccount {
    static let callbackScheme = "audiovue"
    static let scope = "playback-control-all"
    static let authorizeURL = URL(string: "https://api.sonos.com/login/v3/oauth")!
    static let tokenURL = URL(string: "https://api.sonos.com/login/v3/oauth/access")!
    static let controlAPI = URL(string: "https://api.ws.sonos.com/control/api/v1")!

    struct Household: Identifiable, Decodable, Hashable {
        let id: String
        let name: String?
    }

    // MARK: Integration settings (built in at compile time; see SonosCredentials.swift)

    var clientKey: String { SonosCredentials.clientKey }
    var redirectURI: String { SonosCredentials.redirectURI }
    var clientSecret: String { SonosCredentials.clientSecret }

    var isConfigured: Bool {
        !clientKey.isEmpty && !clientSecret.isEmpty && URL(string: redirectURI)?.scheme == "https"
    }

    // MARK: Session state

    private(set) var isSignedIn = false
    private(set) var tokenExpiry: Date?
    private(set) var households: [Household] = []
    var errorMessage: String?

    @ObservationIgnored private var accessToken: String? {
        didSet { Keychain.set(accessToken, for: "accessToken") }
    }
    @ObservationIgnored private var refreshToken: String? {
        didSet { Keychain.set(refreshToken, for: "refreshToken") }
    }

    init() {
        // Remove integration overrides saved by the old Developer Settings (before 1.0.38).
        UserDefaults.standard.removeObject(forKey: "sonosClientKey")
        UserDefaults.standard.removeObject(forKey: "sonosRedirectURI")
        Keychain.set(nil, for: "clientSecret")
        accessToken = Keychain.get("accessToken")
        refreshToken = Keychain.get("refreshToken")
        let expiry = UserDefaults.standard.double(forKey: "sonosTokenExpiry")
        tokenExpiry = expiry > 0 ? Date(timeIntervalSince1970: expiry) : nil
        isSignedIn = refreshToken != nil
    }

    // MARK: Step 1 — authorization URL

    func makeAuthorizationURL(state: String) -> URL? {
        var components = URLComponents(url: Self.authorizeURL, resolvingAgainstBaseURL: false)
        // Encode every value strictly (Sonos requires redirect_uri to be URL-encoded).
        components?.percentEncodedQueryItems = [
            ("client_id", clientKey),
            ("response_type", "code"),
            ("state", state),
            ("scope", Self.scope),
            ("redirect_uri", redirectURI),
        ].map { URLQueryItem(name: $0.0, value: Self.formEncode($0.1)) }
        return components?.url
    }

    // MARK: Steps 2–3 — handle callback and exchange code

    func completeSignIn(callbackURL: URL, expectedState: String) async throws {
        let items = URLComponents(url: callbackURL, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func value(_ name: String) -> String? { items.first { $0.name == name }?.value }

        if let error = value("error") {
            throw AccountError.authorization(value("error_description") ?? error)
        }
        guard value("state") == expectedState else { throw AccountError.stateMismatch }
        guard let code = value("code"), !code.isEmpty else { throw AccountError.missingCode }

        let tokens = try await requestToken([
            "grant_type": "authorization_code",
            "code": code,
            "redirect_uri": redirectURI,
        ])
        store(tokens)
        errorMessage = nil
        try? await loadHouseholds()
    }

    func signOut() {
        accessToken = nil
        refreshToken = nil
        tokenExpiry = nil
        UserDefaults.standard.removeObject(forKey: "sonosTokenExpiry")
        households = []
        isSignedIn = false
    }

    // MARK: Step 4 — authenticated calls

    /// Returns a valid access token, refreshing it if it expires within 5 minutes.
    func validAccessToken() async throws -> String {
        if let accessToken, let tokenExpiry, tokenExpiry.timeIntervalSinceNow > 300 {
            return accessToken
        }
        return try await refresh()
    }

    @discardableResult
    func refresh() async throws -> String {
        guard let refreshToken else { throw AccountError.notSignedIn }
        do {
            let tokens = try await requestToken(["grant_type": "refresh_token", "refresh_token": refreshToken])
            store(tokens)
            return tokens.accessToken
        } catch AccountError.server(let status, _) where status == 400 || status == 401 {
            signOut() // refresh token revoked or expired
            throw AccountError.sessionExpired
        }
    }

    /// Verifies the sign-in by listing the households this account can control.
    func loadHouseholds() async throws {
        struct Response: Decodable { let households: [Household] }
        let data = try await authorizedGET("households")
        households = try JSONDecoder().decode(Response.self, from: data).households
    }

    /// GET against the Control API with automatic token refresh and one retry on 401.
    func authorizedGET(_ path: String) async throws -> Data {
        var token = try await validAccessToken()
        for attempt in 0..<2 {
            var request = URLRequest(url: Self.controlAPI.appendingPathComponent(path))
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            let (data, response) = try await URLSession.shared.data(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            if status == 401 && attempt == 0 {
                token = try await refresh()
                continue
            }
            guard (200..<300).contains(status) else {
                throw AccountError.server(status, String(decoding: data, as: UTF8.self))
            }
            return data
        }
        throw AccountError.sessionExpired
    }

    // MARK: Token endpoint

    private struct TokenResponse: Decodable {
        let accessToken: String
        let tokenType: String?
        let expiresIn: Int
        let refreshToken: String?
        let scope: String?
    }

    private func requestToken(_ form: [String: String]) async throws -> TokenResponse {
        guard isConfigured else { throw AccountError.notConfigured }
        var request = URLRequest(url: Self.tokenURL)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded;charset=utf-8", forHTTPHeaderField: "Content-Type")
        let credentials = Data("\(clientKey):\(clientSecret)".utf8).base64EncodedString()
        request.setValue("Basic \(credentials)", forHTTPHeaderField: "Authorization")
        request.httpBody = Data(form.map { "\($0.key)=\(Self.formEncode($0.value))" }
            .joined(separator: "&").utf8)

        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else {
            throw AccountError.server(status, String(decoding: data, as: UTF8.self))
        }
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(TokenResponse.self, from: data)
    }

    private func store(_ tokens: TokenResponse) {
        accessToken = tokens.accessToken
        if let newRefresh = tokens.refreshToken { refreshToken = newRefresh }
        let expiry = Date().addingTimeInterval(TimeInterval(tokens.expiresIn))
        tokenExpiry = expiry
        UserDefaults.standard.set(expiry.timeIntervalSince1970, forKey: "sonosTokenExpiry")
        isSignedIn = refreshToken != nil
    }

    private static func formEncode(_ s: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return s.addingPercentEncoding(withAllowedCharacters: allowed) ?? s
    }
}

enum AccountError: LocalizedError {
    case notConfigured, notSignedIn, stateMismatch, missingCode, sessionExpired
    case authorization(String)
    case server(Int, String)

    var errorDescription: String? {
        switch self {
        case .notConfigured:  return "Enter your client key, secret and HTTPS redirect URL first."
        case .notSignedIn:    return "You're not signed in."
        case .stateMismatch:  return "Sign-in response didn't match this request. Try again."
        case .missingCode:    return "Sonos didn't return an authorization code."
        case .sessionExpired: return "Your Sonos session expired. Sign in again."
        case .authorization(let message): return "Sonos sign-in failed: \(message)"
        case .server(let status, let body):
            return "Sonos returned HTTP \(status)." + (body.isEmpty ? "" : " \(body.prefix(200))")
        }
    }
}
