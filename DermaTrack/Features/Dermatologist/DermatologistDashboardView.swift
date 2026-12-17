import SwiftUI
import UIKit
import Supabase

// Models for read-only access under the current dermatologist session.
// The backend's Row Level Security decides which rows are visible.
nonisolated struct SharedLesionRecord: Decodable, Identifiable, Sendable {
    let id: UUID
    let userID: UUID
    let name: String
    let bodyLocation: String
    let description: String?
    let createdAt: String

    enum CodingKeys: String, CodingKey {
        case id, name, description
        case userID = "user_id"
        case bodyLocation = "body_location"
        case createdAt = "created_at"
    }
}

struct DermatologistDashboardView: View {
    @EnvironmentObject private var auth: AuthViewModel

    @State private var lesions: [SharedLesionRecord] = []
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var selectedTab = 0
    @State private var confirmLogout = false

    private let client = SupabaseManager.shared.client

    var body: some View {
        TabView(selection: $selectedTab) {
            NavigationStack {
                dashboard
                    .navigationTitle("DermaTrack")
                    .toolbar {
                        ToolbarItem(placement: .topBarTrailing) {
                            Button {
                                Task { await loadSharedLesions() }
                            } label: {
                                Image(systemName: "arrow.clockwise")
                            }
                            .disabled(isLoading)
                            .accessibilityLabel("Odśwież udostępnienia")
                        }
                    }
            }
            .tabItem { Label("Start", systemImage: "house") }
            .tag(0)

            NavigationStack {
                sharedLesionsList
                    .navigationTitle("Udostępnione")
            }
            .tabItem { Label("Znamiona", systemImage: "list.bullet.clipboard") }
            .tag(1)

            NavigationStack {
                accountView
                    .navigationTitle("Konto")
            }
            .tabItem { Label("Konto", systemImage: "person.crop.circle") }
            .tag(2)
        }
        .task(id: auth.userId) {
            await loadSharedLesions()
        }
        .confirmationDialog(
            "Wylogować się z DermaTrack?",
            isPresented: $confirmLogout,
            titleVisibility: .visible
        ) {
            Button("Wyloguj", role: .destructive) {
                Task { await auth.logout() }
            }
            Button("Anuluj", role: .cancel) {}
        }
    }

    private var dashboard: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                VStack(alignment: .leading, spacing: 8) {
                    Label("Panel dermatologa", systemImage: "cross.case.fill")
                        .font(.title2.bold())
                    Text("Przegląd dokumentacji udostępnionej przez pacjentów")
                        .foregroundStyle(.secondary)
                }

                HStack {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Aktywne udostępnienia")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        Text("\(lesions.count)")
                            .font(.system(size: 38, weight: .bold))
                    }
                    Spacer()
                    Image(systemName: "person.text.rectangle")
                        .font(.system(size: 36))
                        .foregroundStyle(.teal)
                }
                .padding()
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))

                if let errorMessage {
                    errorBanner(errorMessage)
                } else if isLoading && lesions.isEmpty {
                    ProgressView("Pobieranie udostępnień...")
                        .frame(maxWidth: .infinity)
                        .padding()
                } else if lesions.isEmpty {
                    ContentUnavailableView(
                        "Brak udostępnionych znamion",
                        systemImage: "person.crop.circle.badge.questionmark",
                        description: Text("Pacjent musi najpierw udostępnić znamię Twojemu kontu dermatologa.")
                    )
                } else {
                    HStack {
                        Text("Ostatnio dodane")
                            .font(.headline)
                        Spacer()
                        Button("Zobacz wszystkie") { selectedTab = 1 }
                            .font(.subheadline)
                    }
                    ForEach(Array(lesions.prefix(3))) { lesion in
                        NavigationLink {
                            DermatologistLesionDetailView(lesion: lesion)
                        } label: {
                            lesionRow(lesion)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding()
        }
        .refreshable { await loadSharedLesions() }
    }

    private var sharedLesionsList: some View {
        Group {
            if let errorMessage {
                ContentUnavailableView(
                    "Nie udało się pobrać znamion",
                    systemImage: "wifi.exclamationmark",
                    description: Text(errorMessage)
                )
            } else if isLoading && lesions.isEmpty {
                ProgressView("Pobieranie znamion...")
            } else if lesions.isEmpty {
                ContentUnavailableView(
                    "Brak udostępnień",
                    systemImage: "square.stack.3d.up.slash",
                    description: Text("Tu pojawią się znamiona, do których pacjenci przyznali Ci dostęp.")
                )
            } else {
                List(lesions) { lesion in
                    NavigationLink {
                        DermatologistLesionDetailView(lesion: lesion)
                    } label: {
                        lesionRow(lesion)
                    }
                }
                .refreshable { await loadSharedLesions() }
            }
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    Task { await loadSharedLesions() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .disabled(isLoading)
            }
        }
    }

    private func lesionRow(_ lesion: SharedLesionRecord) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "cross.vial")
                .font(.title2)
                .frame(width: 40, height: 40)
                .background(Color.teal.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
            VStack(alignment: .leading, spacing: 4) {
                Text(lesion.name)
                    .font(.headline)
                Text(lesion.bodyLocation)
                    .foregroundStyle(.secondary)
                    .font(.subheadline)
                Text("Pacjent: …\(lesion.userID.uuidString.suffix(8))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(.vertical, 5)
        .contentShape(Rectangle())
    }

    private var accountView: some View {
        Form {
            Section("Konto dermatologa") {
                LabeledContent("Rola", value: "Dermatolog")
                if let id = auth.userId {
                    LabeledContent("ID konta", value: id.uuidString)
                        .font(.caption)
                        .textSelection(.enabled)
                }
            }
            BiometricSettingsSection()
            Section {
                Text("Widzisz wyłącznie znamiona i zdjęcia, do których masz aktywny dostęp. Odczyt jest kontrolowany przez polityki Supabase RLS.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } header: {
                Text("Bezpieczeństwo danych")
            }
            Section {
                Button(role: .destructive) {
                    confirmLogout = true
                } label: {
                    Label("Wyloguj się", systemImage: "rectangle.portrait.and.arrow.right")
                }
                .disabled(auth.isLoading)
                if let authError = auth.errorMessage {
                    Text(authError).foregroundStyle(.red).font(.footnote)
                }
            }
        }
    }

    private func errorBanner(_ error: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Nie udało się odczytać danych", systemImage: "exclamationmark.triangle")
                .font(.headline)
            Text(error)
                .font(.footnote)
            Button("Spróbuj ponownie") {
                Task { await loadSharedLesions() }
            }
        }
        .foregroundStyle(.red)
        .padding()
    }

    @MainActor
    private func loadSharedLesions() async {
        guard let sessionUserID = auth.userId,
              auth.userRole == .dermatologist,
              AuthService.shared.currentUserID() == sessionUserID else {
            lesions = []
            errorMessage = nil
            return
        }

        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        do {
            // The SELECT has no client-side patient filter on purpose:
            // policies on public.lesions authorize only actively shared rows.
            let records: [SharedLesionRecord] = try await client
                .from("lesions")
                .select("id,user_id,name,body_location,description,created_at")
                .order("created_at", ascending: false)
                .execute()
                .value

            guard auth.userId == sessionUserID,
                  AuthService.shared.currentUserID() == sessionUserID else { return }
            lesions = records
        } catch {
            guard auth.userId == sessionUserID else { return }
            lesions = []
            errorMessage = "Nie udało się pobrać danych. Spróbuj ponownie."
        }
    }
}

private struct DermatologistLesionDetailView: View {
    let lesion: SharedLesionRecord

    @EnvironmentObject private var auth: AuthViewModel
    @State private var photos: [LesionPhotoRecord] = []
    @State private var isLoading = false
    @State private var errorMessage: String?

    private let storage = PhotoStorageService()

    var body: some View {
        List {
            Section("Informacje o znamieniu") {
                LabeledContent("Rodzaj", value: lesion.name)
                LabeledContent("Lokalizacja", value: lesion.bodyLocation)
                LabeledContent("Data dodania", value: String(lesion.createdAt.prefix(10)))
                if let description = lesion.description, !description.isEmpty {
                    LabeledContent("Notatki") {
                        Text(description)
                            .multilineTextAlignment(.trailing)
                    }
                }
            }

            Section("Historia zdjęć") {
                if isLoading {
                    ProgressView("Pobieranie historii...")
                } else if let errorMessage {
                    Text("Błąd: \(errorMessage)")
                        .foregroundStyle(.red)
                } else if photos.isEmpty {
                    Text("Brak zdjęć udostępnionych dla tego znamienia.")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(photos) { photo in
                        DermatologistPhotoRow(photo: photo)
                    }
                }
            }

            Section {
                Label("Dostęp tylko do odczytu", systemImage: "lock.shield")
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Szczegóły znamienia")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: lesion.id) { await loadPhotos() }
        .refreshable { await loadPhotos() }
    }

    @MainActor
    private func loadPhotos() async {
        guard let currentID = auth.userId,
              auth.userRole == .dermatologist else { return }
        isLoading = true
        errorMessage = nil
        photos = []
        defer { isLoading = false }
        do {
            let result = try await storage.getPhotoHistory(for: lesion.id)
            guard auth.userId == currentID,
                  AuthService.shared.currentUserID() == currentID else { return }
            photos = result
        } catch {
            guard auth.userId == currentID else { return }
            errorMessage = "Nie udało się pobrać danych. Spróbuj ponownie."
        }
    }
}

private struct DermatologistPhotoRow: View {
    let photo: LesionPhotoRecord

    @EnvironmentObject private var auth: AuthViewModel
    @State private var image: UIImage?
    @State private var isLoading = false
    @State private var errorMessage: String?

    private let storage = PhotoStorageService()

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .frame(maxHeight: 330)
                    .frame(maxWidth: .infinity)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
            } else if isLoading {
                ProgressView("Pobieranie zdjęcia...")
                    .frame(maxWidth: .infinity, minHeight: 120)
            } else if let errorMessage {
                Label(errorMessage, systemImage: "exclamationmark.triangle")
                    .font(.caption)
                    .foregroundStyle(.red)
            } else {
                Label("Nie pobrano fotografii", systemImage: "photo")
            }
            Text("Wykonano: \(String(photo.capturedAt.prefix(10)))")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 8)
        .task(id: photo.id) { await loadPhoto() }
        .onDisappear { image = nil }
    }

    @MainActor
    private func loadPhoto() async {
        guard let currentID = auth.userId,
              auth.userRole == .dermatologist else { return }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            let data = try await storage.downloadPhoto(storagePath: photo.storagePath)
            guard auth.userId == currentID,
                  AuthService.shared.currentUserID() == currentID else { return }
            guard let image = UIImage(data: data) else {
                errorMessage = "Nie można odczytać obrazu."
                return
            }
            self.image = image
        } catch {
            guard auth.userId == currentID else { return }
            errorMessage = "Nie udało się pobrać danych. Spróbuj ponownie."
        }
    }
}
