import Foundation
import Supabase

nonisolated struct PatientLesionShare: Decodable, Identifiable, Sendable {
    let id: UUID
    let dermatologistID: UUID
    let createdAt: String
    let expiresAt: String?
    let revokedAt: String?

    enum CodingKeys: String, CodingKey {
        case id
        case dermatologistID = "dermatologist_id"
        case createdAt = "created_at"
        case expiresAt = "expires_at"
        case revokedAt = "revoked_at"
    }

    var isActive: Bool {
        guard revokedAt == nil else { return false }
        guard let expiresAt else { return true }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let fallback = ISO8601DateFormatter()
        fallback.formatOptions = [.withInternetDateTime]
        guard let date = formatter.date(from: expiresAt) ?? fallback.date(from: expiresAt) else {
            return false
        }
        return date > Date()
    }
}

private nonisolated struct NewLesionShare: Encodable, Sendable {
    let lesionID: UUID
    let patientID: UUID
    let dermatologistID: UUID
    let expiresAt: String

    enum CodingKeys: String, CodingKey {
        case lesionID = "lesion_id"
        case patientID = "patient_id"
        case dermatologistID = "dermatologist_id"
        case expiresAt = "expires_at"
    }
}

private nonisolated struct ShareIDResponse: Decodable, Sendable {
    let id: UUID
}

enum LesionSharingError: LocalizedError {
    case invalidDuration
    case sameUser
    case unexpectedResponse

    var errorDescription: String? {
        switch self {
        case .invalidDuration:
            return "Nieprawidlowy okres udostepnienia."
        case .sameUser:
            return "Nie mozna udostepnic znamienia wlasnemu kontu."
        case .unexpectedResponse:
            return "Serwer nie potwierdzil zmiany udostepnienia."
        }
    }
}

struct LesionSharingService {
    private let client = SupabaseManager.shared.client

    // Pacjent odczytuje wlasne wpisy. RLS musi dodatkowo ograniczac SELECT.
    func getShares(for lesionID: UUID) async throws -> [PatientLesionShare] {
        let patient = try await client.auth.user()

        let shares: [PatientLesionShare] = try await client
            .from("lesion_shares")
            .select("id,dermatologist_id,created_at,expires_at,revoked_at")
            .eq("patient_id", value: patient.id.uuidString)
            .eq("lesion_id", value: lesionID.uuidString)
            .order("created_at", ascending: false)
            .execute()
            .value
        return shares
    }

    // Tworzy udostepnienie z terminem waznosci. Backend RLS powinien
    // weryfikowac wlasciciela znamienia i role odbiorcy.
    func shareLesion(
        lesionID: UUID,
        dermatologistID: UUID,
        durationDays: Int
    ) async throws {
        guard [7, 30, 90].contains(durationDays),
              let expiration = Calendar.current.date(
                byAdding: .day, value: durationDays, to: Date()
              ) else {
            throw LesionSharingError.invalidDuration
        }

        let patient = try await client.auth.user()
        guard patient.id != dermatologistID else {
            throw LesionSharingError.sameUser
        }

        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]

        let newShare = NewLesionShare(
            lesionID: lesionID,
            patientID: patient.id,
            dermatologistID: dermatologistID,
            expiresAt: formatter.string(from: expiration)
        )

        let inserted: ShareIDResponse = try await client
            .from("lesion_shares")
            .insert(newShare)
            .select("id")
            .single()
            .execute()
            .value
        _ = inserted.id
    }

    // Zgodne z wczesniejsza implementacja backendu: usuniecie wpisu.
    // Jesli projekt wymaga audytu cofniec, nalezy pozniej zastapic
    // DELETE aktualizacja revoked_at i odpowiednimi zasadami RLS.
    func revokeShare(shareID: UUID) async throws {
        let patient = try await client.auth.user()

        let deleted: [ShareIDResponse] = try await client
            .from("lesion_shares")
            .delete()
            .eq("id", value: shareID.uuidString)
            .eq("patient_id", value: patient.id.uuidString)
            .select("id")
            .execute()
            .value

        guard deleted.count == 1 else {
            throw LesionSharingError.unexpectedResponse
        }
    }
}
