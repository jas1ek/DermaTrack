import Foundation
import Combine
import UIKit

@MainActor
final class LesionService: ObservableObject {

    @Published private(set) var lesions: [Lesion] = []
    @Published private(set) var photoVersion = 0
    @Published private(set) var isLoading = false
    @Published private(set) var errorMessage: String?

    private let backend = LesionBackendService()
    private let photoBackend = PhotoStorageService()

    // Metadane fotografii pobrane z Supabase - nigdy ze wspolnego UserDefaults.
    private var photoRecords: [UUID: [LesionPhotoRecord]] = [:]
    private var activeUserID: UUID?
    // Legacy UserDefaults data is deliberately NOT imported automatically.
    // Historical key: dermatrack.lesions.v1 - leave untouched for migration.

    func refresh() async {
        guard let userID = AuthService.shared.currentUserID() else {
            clearSession()
            errorMessage = "Brak sesji użytkownika. Zaloguj się ponownie."
            return
        }

        if activeUserID != userID {
            if let oldUser = activeUserID {
                try? FileManager.default.removeItem(at: remoteCacheRoot(for: oldUser))
            }
            lesions = []
            photoRecords = [:]
            photoVersion += 1
            activeUserID = userID
        }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        do {
            let remote = try await backend.fetchLesions()
            guard activeUserID == userID,
                  AuthService.shared.currentUserID() == userID else { return }
            lesions = remote
        } catch {
            guard activeUserID == userID else { return }
            errorMessage = "Nie udało się pobrać znamion. Spróbuj ponownie."
        }
    }

    func clearSession() {
        if let oldUser = activeUserID {
            // Czyscimy tylko cache zdalnych zdjec. Legacy pozostaje do migracji.
            try? FileManager.default.removeItem(at: remoteCacheRoot(for: oldUser))
        }
        photoRecords = [:]
        activeUserID = nil
        lesions = []
        errorMessage = nil
        isLoading = false
        photoVersion += 1
    }

    private func requireUser() throws -> UUID {
        guard let id = AuthService.shared.currentUserID(),
              activeUserID == id else { throw LesionError.missingSession }
        return id
    }

    func add(_ lesion: Lesion) async throws {
        let userID = try requireUser()
        try await backend.createLesion(lesion)
        guard activeUserID == userID,
              AuthService.shared.currentUserID() == userID else {
            throw LesionError.sessionChanged
        }
        // Update view only after successful remote insertion.
        lesions.append(lesion)
    }

    func update(_ lesion: Lesion) async throws {
        let userID = try requireUser()
        try await backend.updateLesion(lesion)
        guard activeUserID == userID,
              AuthService.shared.currentUserID() == userID else {
            throw LesionError.sessionChanged
        }
        guard let index = lesions.firstIndex(where: { $0.id == lesion.id }) else {
            return
        }
        lesions[index] = lesion
    }

    func delete(id: UUID) async throws {
        let userID = try requireUser()

        // Pobierz zdjecia przypisane do znamienia.
        let linkedPhotos = try await photoBackend.getPhotoHistory(for: id)

        // Usuwaj zdjecia pojedynczo, razem z metadanymi.
        for photo in linkedPhotos {
            try ensureSession(userID)
            try await photoBackend.deletePhoto(photoID: photo.id)
        }

        try ensureSession(userID)

        // Potwierdz, ze w bazie nie zostaly zdjecia.
        let remainingPhotos = try await photoBackend.getPhotoHistory(for: id)

        guard remainingPhotos.isEmpty else {
            throw PhotoError.photosMustBeRemoved
        }

        // Usun znamię dopiero po usunieciu jego zdjec.
        try await backend.deleteLesion(id: id)

        try ensureSession(userID)

        // Aktualizacja lokalnego stanu po usunieciu w Supabase.
        lesions.removeAll { $0.id == id }
        photoRecords.removeValue(forKey: id)

        // Czyszczenie lokalnego cache fotografii.
        try? FileManager.default.removeItem(
            at: remotePhotoDirectory(for: id, userID: userID)
        )

        try? FileManager.default.removeItem(
            at: photoDirectory(for: id, userID: userID)
        )

        photoVersion += 1
    }

    func delete(at offsets: IndexSet) async throws {
        let ids = offsets.compactMap { index in
            lesions.indices.contains(index) ? lesions[index].id : nil
        }
        for id in ids { try await delete(id: id) }
    }

    // MARK: - Fotografie z Supabase Storage

    // Historyczne pliki Documents/LesionPhotos pozostaja nietkniete.
    // Nowe zdjecia sa w Supabase; lokalnie tylko cache do wyswietlania.

    func refreshPhotos(for lesionID: UUID) async throws {
        let userID = try requireUser()
        guard lesions.contains(where: { $0.id == lesionID }) else {
            throw PhotoError.invalidLesion
        }

        let records = try await photoBackend.getPhotoHistory(for: lesionID)
        try ensureSession(userID)
        let dir = remotePhotoDirectory(for: lesionID, userID: userID)
        try FileManager.default.createDirectory(
            at: dir, withIntermediateDirectories: true,
            attributes: [.protectionKey: FileProtectionType.complete]
        )
        try LocalDataProtection.protect(LocalDataProtection.photoCacheRoot)
        try LocalDataProtection.protect(remoteCacheRoot(for: userID))
        try LocalDataProtection.protect(dir)
        // Brak czesci zdjec w cache? Pobierz je pojedynczo.
        for record in records {
            try ensureSession(userID)
            let file = dir.appendingPathComponent("\(record.id.uuidString).jpg")
            if !FileManager.default.fileExists(atPath: file.path) {
                let data = try await photoBackend.downloadPhoto(storagePath: record.storagePath)
                try ensureSession(userID)
                guard UIImage(data: data) != nil else {
                    throw PhotoError.invalidImage
                }
                try data.write(to: file, options: [.atomic, .completeFileProtection])
                try LocalDataProtection.protect(file)
            }
        }
        try ensureSession(userID)

        // Serwer jest zrodlem prawdy. Usun stare elementy tylko z cache Supabase.
        let validFiles = Set(records.map { "\($0.id.uuidString).jpg" })
        let local = (try? FileManager.default.contentsOfDirectory(
            at: dir, includingPropertiesForKeys: nil
        )) ?? []
        for file in local where file.pathExtension == "jpg" &&
            !validFiles.contains(file.lastPathComponent) {
            try? FileManager.default.removeItem(at: file)
        }

        photoRecords[lesionID] = records
        photoVersion += 1
    }

    func addPhoto(_ data: Data, to lesionID: UUID) async throws {
        let userID = try requireUser()
        guard lesions.contains(where: { $0.id == lesionID }) else {
            throw PhotoError.invalidLesion
        }
        // UIImage obsluguje HEIC/PNG z PhotosPicker. Storage przyjmuje JPEG.
        guard let image = UIImage(data: data),
              let jpeg = image.jpegData(compressionQuality: 0.85) else {
            throw PhotoError.invalidImage
        }
        _ = try await photoBackend.addPhoto(to: lesionID, imageData: jpeg)
        try ensureSession(userID)
        // Upload i metadane sa juz zapisane. Nie wymuszamy ponownego uploadu,
        // jesli chwilowo nie udalo sie pobrac podgladu z chmury.
        do {
            try await refreshPhotos(for: lesionID)
        } catch {
            errorMessage = "Zdjecie zapisano w Supabase, ale odswiezenie historii nie powiodlo sie."
        }
    }

    func photoURLs(for lesionID: UUID) -> [URL] {
        guard let userID = activeUserID,
              AuthService.shared.currentUserID() == userID,
              lesions.contains(where: { $0.id == lesionID }) else { return [] }
        let dir = remotePhotoDirectory(for: lesionID, userID: userID)
        // Backend zwraca od najnowszych, UI oczekuje od najstarszych.
        return (photoRecords[lesionID] ?? []).reversed().compactMap { record in
            let file = dir.appendingPathComponent("\(record.id.uuidString).jpg")
            return FileManager.default.fileExists(atPath: file.path) ? file : nil
        }
    }

    func deletePhoto(at url: URL, for lesionID: UUID) async throws {
        let userID = try requireUser()
        let dir = remotePhotoDirectory(for: lesionID, userID: userID)
        guard url.deletingLastPathComponent().standardizedFileURL
                == dir.standardizedFileURL,
              let photoID = UUID(uuidString: url.deletingPathExtension().lastPathComponent),
              photoRecords[lesionID]?.contains(where: { $0.id == photoID }) == true else {
            throw PhotoError.invalidPhoto
        }
        try await photoBackend.deletePhoto(photoID: photoID)
        try ensureSession(userID)
        try? FileManager.default.removeItem(at: url)
        photoRecords[lesionID]?.removeAll(where: { $0.id == photoID })
        photoVersion += 1
    }

    private func ensureSession(_ expected: UUID) throws {
        guard activeUserID == expected,
              AuthService.shared.currentUserID() == expected else {
            throw LesionError.sessionChanged
        }
    }

    private func remoteCacheRoot(for userID: UUID) -> URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("DermaTrackPhotos", isDirectory: true)
            .appendingPathComponent(userID.uuidString, isDirectory: true)
    }

    private func remotePhotoDirectory(for id: UUID, userID: UUID) -> URL {
        remoteCacheRoot(for: userID)
            .appendingPathComponent(id.uuidString, isDirectory: true)
    }

    private func photoDirectory(for id: UUID, userID: UUID) -> URL {
        // Stara lokalizacja - tylko do zachowania starszych danych.
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("LesionPhotos", isDirectory: true)
            .appendingPathComponent(userID.uuidString, isDirectory: true)
            .appendingPathComponent(id.uuidString, isDirectory: true)
    }

    enum PhotoError: LocalizedError {
        case invalidLesion, invalidImage, invalidPhoto, photosMustBeRemoved
        var errorDescription: String? {
            switch self {
            case .invalidLesion: return "Nie znaleziono znamienia."
            case .invalidImage: return "Nieprawidlowy obraz."
            case .invalidPhoto: return "Nie znaleziono zdjecia w historii tego pacjenta."
            case .photosMustBeRemoved:
                return "Przed usunieciem znamienia usun jego zdjecia z historii Supabase."
            }
        }
    }

    enum LesionError: LocalizedError {
        case missingSession, sessionChanged
        var errorDescription: String? {
            switch self {
            case .missingSession: return "Sesja pacjenta jest niedostępna."
            case .sessionChanged: return "Konto zmieniło się podczas operacji. Odśwież listę."
            }
        }
    }
}
