import SwiftUI
import AuthenticationServices

/// "Sign in to Sonos" page. Sign-in happens on Sonos's own secure login page (OAuth);
/// this app never sees the user's Sonos password.
struct AccountView: View {
    @Environment(SonosAccount.self) private var account
    @Environment(\.webAuthenticationSession) private var webAuthenticationSession
    @Environment(\.dismiss) private var dismiss

    @State private var working = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    if account.isSignedIn {
                        signedInContent
                    } else {
                        signInContent
                    }

                    if let error = account.errorMessage {
                        Text(error)
                            .font(.footnote)
                            .foregroundStyle(.red)
                            .multilineTextAlignment(.center)
                    }

                }
                .padding(24)
            }
            .navigationTitle("Sonos Account")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    // MARK: Signed out

    private var signInContent: some View {
        VStack(spacing: 20) {
            Image(systemName: "hifispeaker.2.fill")
                .font(.system(size: 56))
                .foregroundStyle(.tint)
                .padding(.top, 24)

            VStack(spacing: 8) {
                Text("Sign in to Sonos").font(.title2.bold())
                Text("Connect your Sonos account to use cloud features. Local control keeps working without an account.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }

            Button {
                Task { await signIn() }
            } label: {
                Group {
                    if working { ProgressView().tint(.white) } else { Text("Sign In").bold() }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(working || !account.isConfigured)

            Label("You'll sign in on Sonos's secure page. AudioVue never sees your password.",
                  systemImage: "lock.fill")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            if !account.isConfigured {
                Text("Sonos account sign-in isn't available in this version. Everything else in AudioVue works without it.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
        }
    }

    // MARK: Signed in

    private var signedInContent: some View {
        VStack(spacing: 20) {
            Image(systemName: "checkmark.seal.fill")
                .font(.system(size: 56))
                .foregroundStyle(.green)
                .padding(.top, 24)

            VStack(spacing: 6) {
                Text("You're signed in").font(.title2.bold())
                if let expiry = account.tokenExpiry {
                    Text("Session renews automatically · current token expires \(expiry.formatted(.relative(presentation: .named)))")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
            }

            VStack(alignment: .leading, spacing: 10) {
                Text("Households").font(.headline)
                if account.households.isEmpty {
                    Text("No households loaded").foregroundStyle(.secondary)
                }
                ForEach(account.households) { household in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(household.name ?? "Household")
                        Text(household.id)
                            .font(.caption.monospaced())
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    }
                }
                Button("Reload Households") { Task { await reloadHouseholds() } }
                    .font(.subheadline)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
            .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 12))

            Button("Sign Out", role: .destructive) { account.signOut() }
                .buttonStyle(.bordered)
        }
    }

    // MARK: Actions

    @MainActor
    private func signIn() async {
        let state = UUID().uuidString
        guard let url = account.makeAuthorizationURL(state: state) else { return }
        working = true
        defer { working = false }
        do {
            let callbackURL = try await webAuthenticationSession.authenticate(
                using: url,
                callbackURLScheme: SonosAccount.callbackScheme,
                preferredBrowserSession: .ephemeral
            )
            try await account.completeSignIn(callbackURL: callbackURL, expectedState: state)
        } catch let error as ASWebAuthenticationSessionError where error.code == .canceledLogin {
            // User closed the sign-in sheet.
        } catch {
            account.errorMessage = error.localizedDescription
        }
    }

    @MainActor
    private func reloadHouseholds() async {
        do {
            try await account.loadHouseholds()
            account.errorMessage = nil
        } catch {
            account.errorMessage = error.localizedDescription
        }
    }
}
