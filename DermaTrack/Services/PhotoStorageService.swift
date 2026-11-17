//
//  PhotoStorageService.swift
//  DermaTrack
//
//  Created by Julia Marek on 04/11/2026.
//

import Foundation
import Supabase

private struct NewBackendPhoto: Encodable {
    let lesion_id: UUID
    let storage_path: String
}

// Model rekordu z tabeli lesion_photos
struct LesionPhotoRecord: Decodable, Identifiable {
    let id: UUID
    let lesionID: UUID
    let storagePath: String
    let capturedAt: String

    enum CodingKeys: String, CodingKey {
        case id
        case lesionID = "lesion_id"
        case storagePath = "storage_path"
        case capturedAt = "captured_at"
    }
}

enum PhotoStorageError: LocalizedError {
    case invalidImage
    case photoNotOwned
    case unexpectedPhotoCount

    var errorDescription: String? {
        switch self {
        case .invalidImage:
            return "Zdjęcie musi być poprawnym plikiem JPEG."

        case .photoNotOwned:
            return "Nie możesz usunąć zdjęcia innego użytkownika."

        case .unexpectedPhotoCount:
            return "Nie znaleziono dokładnie jednego rekordu zdjęcia."
        }
    }
}

struct PhotoStorageService {

    private let client = SupabaseManager.shared.client

    private let bucket = "lesion-photos"

    // MARK: - Dodawanie zdjęcia

    func addPhoto(
        to lesionID: UUID,
        imageData: Data
    ) async throws -> String {

        // Sprawdzenie podstawowej struktury pliku JPEG
        guard imageData.count >= 4,
              imageData.starts(with: [0xFF, 0xD8, 0xFF]),
              imageData.last == 0xD9,
              imageData[imageData.count - 2] == 0xFF else {
            throw PhotoStorageError.invalidImage
        }

        let user = try await client.auth.user()

        let userID = user.id.uuidString.lowercased()
        let lesion = lesionID.uuidString.lowercased()
        let photoID = UUID().uuidString.lowercased()

        let path = "\(userID)/\(lesion)/\(photoID).jpg"

        // 1. Upload do prywatnego bucketu

        try await client.storage
            .from(bucket)
            .upload(
                path,
                data: imageData,
                options: FileOptions(
                    contentType: "image/jpeg",
                    upsert: false
                )
            )

        // 2. Zapis metadanych zdjęcia

        do {
            let photo = NewBackendPhoto(
                lesion_id: lesionID,
                storage_path: path
            )

            try await client
                .from("lesion_photos")
                .insert(photo)
                .execute()

        } catch {
            // Próba usunięcia pliku, jeżeli zapis
            // metadanych w PostgreSQL nie powiódł się.
            do {
                try await client.storage
                    .from(bucket)
                    .remove(paths: [path])
            } catch {
                // Wymagana późniejsza kontrola
                // osieroconych plików w Storage.
            }

            throw error
        }

        return path
    }

    // MARK: - Historia zdjęć

    func getPhotoHistory(
        for lesionID: UUID
    ) async throws -> [LesionPhotoRecord] {

        let photos: [LesionPhotoRecord] = try await client
            .from("lesion_photos")
            .select("""
                id,
                lesion_id,
                storage_path,
                captured_at
                """)
            .eq("lesion_id", value: lesionID.uuidString)
            .order("captured_at", ascending: false)
            .execute()
            .value

        return photos
    }

    // MARK: - Pobieranie zdjęcia

    func downloadPhoto(
        storagePath: String
    ) async throws -> Data {

        return try await client.storage
            .from(bucket)
            .download(path: storagePath)
    }

    // MARK: - Usuwanie zdjęcia

    func deletePhoto(
        photoID: UUID
    ) async throws {

        let user = try await client.auth.user()

        // Pobranie rekordu, którego usunięcie
        // ma zostać wykonane.

        let photos: [LesionPhotoRecord] = try await client
            .from("lesion_photos")
            .select("""
                id,
                lesion_id,
                storage_path,
                captured_at
                """)
            .eq("id", value: photoID.uuidString)
            .execute()
            .value

        guard photos.count == 1,
              let photo = photos.first else {
            throw PhotoStorageError.unexpectedPhotoCount
        }

        // Dodatkowa kontrola właściciela.
        // RLS nadal pozostaje właściwą ochroną.
        let userPrefix =
            user.id.uuidString.lowercased() + "/"

        guard photo.storagePath.hasPrefix(userPrefix) else {
            throw PhotoStorageError.photoNotOwned
        }

        // 1. Usunięcie fizycznego pliku

        try await client.storage
            .from(bucket)
            .remove(paths: [photo.storagePath])

        // 2. Usunięcie metadanych z PostgreSQL

        let deleted: [LesionPhotoRecord] = try await client
            .from("lesion_photos")
            .delete()
            .eq("id", value: photoID.uuidString)
            .select("""
                id,
                lesion_id,
                storage_path,
                captured_at
                """)
            .execute()
            .value

        guard deleted.count == 1 else {
            throw PhotoStorageError.unexpectedPhotoCount
        }
    }
}
