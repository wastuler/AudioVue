import SwiftUI

/// The AudioVue Pro upgrade sheet: what Pro adds, one Buy button, and Restore Purchases.
struct ProPaywallView: View {
    @Environment(ProStore.self) private var pro
    @Environment(\.dismiss) private var dismiss
    /// Why it opened, e.g. "Free includes 3 source tiles." Nil when opened from About.
    var reason: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 22) {
                    VStack(spacing: 10) {
                        Image("AboutIcon")
                            .resizable()
                            .frame(width: 84, height: 84)
                            .clipShape(RoundedRectangle(cornerRadius: 19, style: .continuous))
                            .accessibilityHidden(true)
                        Text(pro.isPro ? "You have AudioVue Pro" : "AudioVue Pro")
                            .font(.title.bold())
                        if let reason, !pro.isPro {
                            Text(reason)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                        }
                    }
                    .padding(.top, 8)

                    VStack(alignment: .leading, spacing: 16) {
                        ForEach(ProStore.benefits) { benefit in
                            HStack(alignment: .top, spacing: 14) {
                                Image(systemName: benefit.icon)
                                    .font(.title3)
                                    .foregroundStyle(.tint)
                                    .frame(width: 30)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(benefit.title).font(.headline)
                                    Text(benefit.detail).font(.subheadline).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                    .padding(18)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))

                    if pro.isPro {
                        Label("Thank you for supporting AudioVue!", systemImage: "checkmark.seal.fill")
                            .font(.headline)
                            .foregroundStyle(.green)
                    } else {
                        VStack(spacing: 10) {
                            Button {
                                Task { await pro.purchase() }
                            } label: {
                                Group {
                                    if pro.isPurchasing {
                                        ProgressView().tint(.white)
                                    } else {
                                        Text("Unlock Pro · \(pro.priceText)")
                                    }
                                }
                                .font(.headline)
                                .frame(maxWidth: .infinity, minHeight: 50)
                            }
                            .buttonStyle(.borderedProminent)
                            .buttonBorderShape(.capsule)
                            .disabled(pro.isPurchasing)

                            Text("One-time purchase. No subscription. Everything you've already set up keeps working.")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)

                            Button("Restore Purchases") {
                                Task { await pro.restore() }
                            }
                            .font(.subheadline)
                            .padding(.top, 4)
                        }
                    }

                    if let message = pro.message {
                        Text(message)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                }
                .padding(20)
            }
            .background(Color(.systemGroupedBackground))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .task { await pro.loadProduct() }
        }
    }
}

