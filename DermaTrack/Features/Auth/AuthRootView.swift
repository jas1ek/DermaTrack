
import SwiftUI
import Supabase

struct AuthRootView: View {

    @ObservedObject var auth: AuthViewModel
    @StateObject private var privacyGate = AppPrivacyGate()
    @AppStorage("biometricLockEnabled") private var biometricLockEnabled = false

    private var protectedAccountID: UUID? {
        auth.isLoggedIn ? auth.userId : nil
    }

    @State private var showPasswordReset = false
    @State private var showResetError = false
    @State private var isProcessingResetLink = false
    @State private var pendingResetURL: URL?

    var body: some View {

        Group {

            if auth.isLoading {

                ProgressView("Sprawdzanie sesji...")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

            } else if auth.isLoggedIn {

                switch auth.userRole {

                case .patient:

                    ContentView()
                        .id(auth.userId)
                        .environmentObject(auth)

                case .dermatologist:

                    DermatologistDashboardView()
                        .id(auth.userId)
                        .environmentObject(auth)

                case nil:

                    roleErrorView

                }

            } else {

                LoginView(auth: auth)

            }
        }
        .environmentObject(privacyGate)
        .allowsHitTesting(!privacyGate.isBlocked)
        .accessibilityHidden(privacyGate.isBlocked)
        .background(PrivacyWindowHost(gate: privacyGate).frame(width: 0, height: 0))
        .onChange(of: protectedAccountID, initial: true) { _, id in
            privacyGate.configure(accountID: id, enabled: biometricLockEnabled)
        }
        .onChange(of: biometricLockEnabled) { _, enabled in
            privacyGate.configure(accountID: protectedAccountID, enabled: enabled)
        }
        .task {
            LocalDataProtection.prepareLocalStorage()
            await auth.restoreSession()
        }
        .onOpenURL { url in
            guard DeepLinkRouter.isPasswordReset(url) else { return }
            if auth.isLoading {
                pendingResetURL = url
            } else {
                Task { await handlePasswordResetLink(url) }
            }
        }
        .onChange(of: auth.isLoading) { _, loading in
            guard !loading, let url = pendingResetURL else { return }
            pendingResetURL = nil
            Task { await handlePasswordResetLink(url) }
        }
        .sheet(isPresented: $showPasswordReset) {
            NavigationStack {
                ResetPasswordView()
            }
            .interactiveDismissDisabled()
        }
        .alert(
            "Nieprawidłowy link",
            isPresented: $showResetError
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(
                "Nie udało się potwierdzić linku resetującego. " +
                "Wyloguj się, jeśli masz aktywną sesję, i poproś o nową wiadomość e-mail."
            )
        }

    }

    private func handlePasswordResetLink(_ url: URL) async {

        guard DeepLinkRouter.isPasswordReset(url) else {
            return
        }

        // Recovery links are handled only from the signed-out flow.
        guard !auth.isLoggedIn, !auth.isLoading else {
            showResetError = true
            return
        }

        guard !isProcessingResetLink, !showPasswordReset else {
            return
        }

        isProcessingResetLink = true
        defer {
            isProcessingResetLink = false
        }

        do {
            _ = try await SupabaseManager.shared.client.auth.session(
                from: url
            )

            showPasswordReset = true

        } catch {
            showResetError = true
        }
    }

    private var roleErrorView: some View {

        NavigationStack {

            VStack(spacing: 18) {

                Image(systemName: "exclamationmark.shield.fill")
                    .font(.system(size: 48))
                    .foregroundStyle(.orange)

                Text("Nie można odczytać roli konta")
                    .font(.headline)

                Text(
                    auth.errorMessage ??
                    "Sprawdź połączenie z Supabase i spróbuj ponownie."
                )
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)

                Button("Ponów odczyt roli") {
                    Task {
                        await auth.loadUserRole()
                    }
                }
                .buttonStyle(.borderedProminent)

                Button("Wyloguj się") {
                    Task {
                        await auth.logout()
                    }
                }
                .disabled(auth.isLoading)

            }
            .padding()
            .navigationTitle("Dostęp do konta")

        }

    }
}
