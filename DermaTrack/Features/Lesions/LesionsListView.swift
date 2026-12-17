
import SwiftUI

struct LesionsListView: View {

    @EnvironmentObject private var lesionService: LesionService

    @State private var showingAddLesion = false
    @State private var editMode: EditMode = .inactive
    @State private var showDeleteError = false
    @State private var deleteErrorMessage = ""

    // Zabezpieczenie usuwania
    @State private var isDeleting = false

    private let biometricService = BiometricAuthService()

    var body: some View {
        NavigationStack {
            Group {
                if lesionService.isLoading && lesionService.lesions.isEmpty {
                    ProgressView("Pobieranie znamion...")

                } else if lesionService.lesions.isEmpty {
                    ContentUnavailableView(
                        "Brak zmian",
                        systemImage: "plus.circle",
                        description: Text(
                            "Dodaj pierwszą zmianę przyciskiem +."
                        )
                    )

                } else {
                    List {
                        ForEach(lesionService.lesions) { lesion in
                            NavigationLink {
                                LesionDetailView(lesionID: lesion.id)
                            } label: {
                                VStack(
                                    alignment: .leading,
                                    spacing: 5
                                ) {
                                    Text(lesion.name)
                                        .font(.headline)

                                    Text(lesion.location)
                                        .foregroundStyle(.secondary)

                                    Text(
                                        lesion.createdAt.formatted(
                                            date: .abbreviated,
                                            time: .omitted
                                        )
                                    )
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                }
                                .padding(.vertical, 5)
                            }
                        }
                        .onDelete { offsets in
                            guard !isDeleting else { return }

                            let ids = offsets.compactMap { index in
                                lesionService.lesions.indices.contains(index)
                                    ? lesionService.lesions[index].id
                                    : nil
                            }

                            Task {
                                await deleteLesionsSecurely(ids)
                            }
                        }
                    }
                    .environment(\.editMode, $editMode)
                }
            }
            .navigationTitle("Moje zmiany")
            .refreshable {
                await lesionService.refresh()
            }
            .alert(
                "Nie udało się usunąć znamienia",
                isPresented: $showDeleteError
            ) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(deleteErrorMessage)
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if !lesionService.lesions.isEmpty {
                        Button(
                            editMode == .active
                                ? "Gotowe"
                                : "Edytuj"
                        ) {
                            editMode = editMode == .active
                                ? .inactive
                                : .active
                        }
                        .disabled(isDeleting)
                    }
                }

                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showingAddLesion = true
                    } label: {
                        Image(systemName: "plus")
                    }
                    .disabled(isDeleting)
                }
            }
            .sheet(isPresented: $showingAddLesion) {
                AddLesionView()
            }
        }
    }

    // MARK: - Bezpieczne usuwanie znamion

    @MainActor
    private func deleteLesionsSecurely(_ ids: [UUID]) async {
        guard !isDeleting, !ids.isEmpty,
              let account = AuthService.shared.currentUserID() else { return }

        isDeleting = true
        defer { isDeleting = false }

        do {
            // Uwierzytelnienie jest wymagane niezaleznie
            // od ustawienia blokady aplikacji.

            let authenticated = try await biometricService.authenticate(
                reason: "Potwierdź tożsamość, aby usunąć wybrane znamiona i ich zdjęcia."
            )

            // Anulowanie lub odmowa nie pozwala usunac danych.
            guard authenticated, AuthService.shared.currentUserID() == account else { return }

            for id in ids {
                guard AuthService.shared.currentUserID() == account else { return }
                try await lesionService.delete(id: id)
            }

        } catch {
            // Błąd uwierzytelnienia lub usuwania w Supabase.
            // Nie usuwamy lokalnie znamienia bez potwierdzenia.

            deleteErrorMessage = "Nie udało się potwierdzić tożsamości lub usunąć znamienia."
            showDeleteError = true
        }
    }
}

#Preview {
    LesionsListView()
        .environmentObject(LesionService())
}
