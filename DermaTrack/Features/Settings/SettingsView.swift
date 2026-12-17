import SwiftUI
import LocalAuthentication

struct SettingsView: View {
    @EnvironmentObject private var auth: AuthViewModel

    @AppStorage("bodySilhouetteStyle")
    private var silhouetteStyle = BodySilhouetteStyle.male.rawValue

    @State private var showLogoutConfirmation = false

    var body: some View {
        NavigationStack {
            Form {
                Section("Mapa ciała") {
                    Picker("Rodzaj sylwetki", selection: $silhouetteStyle) {
                        ForEach(BodySilhouetteStyle.allCases) { style in
                            Text(style.title).tag(style.rawValue)
                        }
                    }
                    .pickerStyle(.segmented)
                    Text("Wybrana sylwetka będzie używana na mapie ciała.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                BiometricSettingsSection()

                Section("Konto") {
                    Button(role: .destructive) {
                        showLogoutConfirmation = true
                    } label: {
                        Label("Wyloguj się", systemImage: "rectangle.portrait.and.arrow.right")
                    }
                    .disabled(auth.isLoading)

                    if let message = auth.errorMessage {
                        Text(message)
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }
                }

                Section("Informacje") {
                    LabeledContent("Aplikacja", value: "DermaTrack")
                    LabeledContent("Wersja", value: "0.1")
                }
            }
            .navigationTitle("Ustawienia")
            .confirmationDialog(
                "Wylogować się z DermaTrack?",
                isPresented: $showLogoutConfirmation,
                titleVisibility: .visible
            ) {
                Button("Wyloguj", role: .destructive) {
                    Task { await auth.logout() }
                }
                Button("Anuluj", role: .cancel) {}
            }
        }
    }

}

// Shared preference on this device for both roles.
struct BiometricSettingsSection: View {
    @AppStorage("biometricLockEnabled") private var biometricLockEnabled = false
    @State private var isAuthenticating = false
    @State private var showAuthError = false
    private let biometricService = BiometricAuthService()

    var body: some View {
        Section {
            Toggle(isOn: Binding(
                get: { biometricLockEnabled },
                set: { changeBiometricLock(to: $0) }
            )) {
                Label("Blokada biometryczna", systemImage: "faceid")
            }
            .disabled(isAuthenticating)
            if isAuthenticating { ProgressView("Weryfikowanie tożsamości...") }
            LabeledContent("Metoda odblokowania", value: biometricService.biometricName)
        } header: {
            Text("Bezpieczeństwo")
        } footer: {
            Text("Ustawienie dotyczy obu ról na tym urządzeniu. Nie zastępuje logowania do Supabase.")
        }
        .alert("Nie udało się zmienić blokady", isPresented: $showAuthError) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Potwierdź tożsamość i spróbuj ponownie.")
        }
    }

    private func changeBiometricLock(to newValue: Bool) {
        guard !isAuthenticating else { return }
        isAuthenticating = true
        Task { @MainActor in
            defer { isAuthenticating = false }
            do {
                let confirmed = try await biometricService.authenticate(
                    reason: "Potwierdź zmianę ustawienia blokady DermaTrack."
                )
                if confirmed { biometricLockEnabled = newValue }
                else { showAuthError = true }
            } catch { showAuthError = true }
        }
    }
}

#Preview {
    SettingsView()
        .environmentObject(AuthViewModel())
}
