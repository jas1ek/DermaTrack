import SwiftUI

struct AuthRootView: View {
    @ObservedObject var auth: AuthViewModel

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
    }

    private var roleErrorView: some View {
        NavigationStack {
            VStack(spacing: 18) {
                Image(systemName: "exclamationmark.shield.fill")
                    .font(.system(size: 48))
                    .foregroundStyle(.orange)
                Text("Nie można odczytać roli konta")
                    .font(.headline)
                Text(auth.errorMessage ?? "Sprawdź połączenie z Supabase i spróbuj ponownie.")
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
                Button("Ponów odczyt roli") {
                    Task { await auth.loadUserRole() }
                }
                .buttonStyle(.borderedProminent)
                Button("Wyloguj się") {
                    Task { await auth.logout() }
                }
                .disabled(auth.isLoading)
            }
            .padding()
            .navigationTitle("Dostęp do konta")
        }
    }
}
