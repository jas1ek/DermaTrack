import SwiftUI
import LocalAuthentication

struct SettingsView: View {
    @EnvironmentObject private var auth: AuthViewModel

    @AppStorage("bodySilhouetteStyle")
    private var silhouetteStyle = BodySilhouetteStyle.male.rawValue

    @AppStorage("biometricLockEnabled")
    private var biometricLockEnabled = false

    @State private var isAuthenticating = false
    @State private var showAuthError = false
    @State private var authErrorMessage = ""
    @State private var showLogoutConfirmation = false

    private let biometricService = BiometricAuthService()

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

                Section {
                    Toggle(isOn: Binding(
                        get: { biometricLockEnabled },
                        set: { changeBiometricLock(to: $0) }
                    )) {
                        Label("Blokada biometryczna", systemImage: "faceid")
                    }
                    .disabled(isAuthenticating)

                    if isAuthenticating {
                        HStack(spacing: 12) {
                            ProgressView()
                            Text("Weryfikowanie tożsamości...")
                                .foregroundStyle(.secondary)
                        }
                    }
                    LabeledContent("Metoda odblokowania", value: biometricService.biometricName)
                } header: {
                    Text("Bezpieczeństwo")
                } footer: {
                    Text("Blokada biometryczna nie zastępuje logowania do konta Supabase.")
                }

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
            .alert("Nie udało się zmienić blokady", isPresented: $showAuthError) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(authErrorMessage)
            }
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

    private func changeBiometricLock(to newValue: Bool) {
        guard !isAuthenticating else { return }
        isAuthenticating = true
        Task { @MainActor in
            defer { isAuthenticating = false }
            do {
                let authenticated = try await biometricService.authenticate()
                if authenticated {
                    biometricLockEnabled = newValue
                } else {
                    authErrorMessage = "Nie udało się potwierdzić tożsamości."
                    showAuthError = true
                }
            } catch {
                authErrorMessage = "Uwierzytelnianie nie powiodło się: \(error.localizedDescription)"
                showAuthError = true
            }
        }
    }
}

#Preview {
    SettingsView()
        .environmentObject(AuthViewModel())
}
