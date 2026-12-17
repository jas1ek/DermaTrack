import SwiftUI

struct ShareLesionView: View {
    let lesionID: UUID

    @State private var dermatologistID = ""
    @State private var durationDays = 7
    @State private var shares: [PatientLesionShare] = []
    @State private var isLoading = false
    @State private var isSaving = false
    @State private var errorMessage: String?
    @State private var successMessage: String?
    @State private var shareToRevoke: PatientLesionShare?

    private let service = LesionSharingService()
    private let biometricService = BiometricAuthService()

    private var parsedDermatologistID: UUID? {
        UUID(uuidString: dermatologistID.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    private var activeShares: [PatientLesionShare] {
        shares.filter(\.isActive)
    }

    var body: some View {
        Form {
            Section("Nowe udostepnienie") {
                Text("Wpisz identyfikator konta dermatologa (UUID). Lekarz znajdzie go w zakladce Konto swojego DermaTrack.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)

                TextField("UUID dermatologa", text: $dermatologistID)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .font(.footnote.monospaced())

                if !dermatologistID.isEmpty && parsedDermatologistID == nil {
                    Label("Nieprawidlowy format UUID", systemImage: "exclamationmark.triangle")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }

                Picker("Czas dostepu", selection: $durationDays) {
                    Text("7 dni").tag(7)
                    Text("30 dni").tag(30)
                    Text("90 dni").tag(90)
                }

                Button {
                    Task { await grantAccess() }
                } label: {
                    if isSaving {
                        ProgressView()
                    } else {
                        Label("Udostepnij znamię", systemImage: "person.crop.circle.badge.checkmark")
                    }
                }
                .disabled(parsedDermatologistID == nil || isSaving || isLoading)

                Text("Udostepnienie obejmuje to jedno znamię i jego zdjecia. Dostep powinien wygasnac po wybranym terminie lub po jego cofnieciu.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            Section("Aktywne udostepnienia") {
                if isLoading {
                    ProgressView("Pobieranie dostepow...")
                } else if activeShares.isEmpty {
                    Text("Nie udostepniono jeszcze tego znamienia.")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(activeShares) { share in
                        VStack(alignment: .leading, spacing: 8) {
                            Label("Dermatolog", systemImage: "stethoscope")
                                .font(.headline)
                            Text(share.dermatologistID.uuidString)
                                .font(.caption.monospaced())
                                .textSelection(.enabled)
                            if let expiresAt = share.expiresAt {
                                Text("Wazne do: \(String(expiresAt.prefix(10)))")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Button("Cofnij dostep", role: .destructive) {
                                shareToRevoke = share
                            }
                            .disabled(isSaving)
                        }
                        .padding(.vertical, 4)
                    }
                }
            }

            Section("Bezpieczenstwo") {
                Text("Widok pokazuje tylko wlasne udostepnienia pacjenta. Reguly dostepu musza byc egzekwowane przez Supabase RLS, nie tylko przez aplikacje.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Udostepnianie")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    Task { await refresh() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .disabled(isLoading || isSaving)
                .accessibilityLabel("Odswiez udostepnienia")
            }
        }
        .task(id: lesionID) { await refresh() }
        .confirmationDialog(
            "Cofnac dostep dermatologa do tego znamienia?",
            isPresented: Binding(
                get: { shareToRevoke != nil },
                set: { if !$0 { shareToRevoke = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Cofnij dostep", role: .destructive) {
                guard let share = shareToRevoke else { return }
                shareToRevoke = nil
                Task { await revoke(share) }
            }
            Button("Anuluj", role: .cancel) { shareToRevoke = nil }
        }
        .alert("Blad udostepniania", isPresented: Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) { errorMessage = nil }
        } message: {
            Text(errorMessage ?? "Nieznany blad")
        }
        .alert("Zapisano", isPresented: Binding(
            get: { successMessage != nil },
            set: { if !$0 { successMessage = nil } }
        )) {
            Button("OK", role: .cancel) { successMessage = nil }
        } message: {
            Text(successMessage ?? "")
        }
    }

    @MainActor
    private func refresh() async {
        guard !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            shares = try await service.getShares(for: lesionID)
        } catch {
            errorMessage = "Nie można pobrać udostępnień."
        }
    }

    @MainActor
    private func grantAccess() async {
        guard let account = AuthService.shared.currentUserID(),
              let id = parsedDermatologistID,
              !isSaving,
              !isLoading else {
            return
        }

        isSaving = true
        defer { isSaving = false }

        let selectedDuration = durationDays

        do {
            let authenticated = try await biometricService.authenticate(
                reason: "Potwierdź tożsamość, aby udostępnić znamię dermatologowi."
            )

            guard authenticated, AuthService.shared.currentUserID() == account else { return }

            try await service.shareLesion(
                lesionID: lesionID,
                dermatologistID: id,
                durationDays: selectedDuration
            )

            dermatologistID = ""

            shares = try await service.getShares(for: lesionID)

            successMessage = "Udostępnienie zostało zapisane."

        } catch {
            errorMessage =
                "Nie udało się potwierdzić tożsamości lub udostępnić znamienia."
        }
    }

    @MainActor
    private func revoke(_ share: PatientLesionShare) async {
        guard !isSaving else { return }
        isSaving = true
        defer { isSaving = false }
        do {
            try await service.revokeShare(shareID: share.id)
            shares = try await service.getShares(for: lesionID)
            successMessage = "Dostep zostal cofniety."
        } catch {
            errorMessage = "Nie udało się cofnąć dostępu."
        }
    }
}
