
import SwiftUI
import Supabase

struct AuthRootView: View {

    @ObservedObject var auth: AuthViewModel

    @State private var showPasswordReset = false
    @State private var showResetError = false
    @State private var isProcessingResetLink = false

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
        .task {
            await auth.restoreSession()
        }
        .onOpenURL { url in
            Task {
                await handlePasswordResetLink(url)
            }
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
                "Poproś o nową wiadomość e-mail."
            )
        }

    }

    private func handlePasswordResetLink(_ url: URL) async {

        guard url.scheme == "dermatrack",
              url.host == "reset-password" else {
            return
        }

        guard !isProcessingResetLink else {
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
