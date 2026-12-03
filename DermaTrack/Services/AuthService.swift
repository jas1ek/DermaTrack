//
//  AuthService.swift
//  DermaTrack
//
//  Created by Julia Marek on 11/10/2026.
//

import Foundation
import Supabase

final class AuthService {

    static let shared = AuthService()

    private let client = SupabaseManager.shared.client

    private init() {}

    private let installationKey = "dermatrack.installation.initialized.v1"

    func prepareInstallation() async throws {
        guard !UserDefaults.standard.bool(forKey: installationKey) else {
            return
        }

        if (try? await client.auth.session) != nil {
            try await client.auth.signOut(scope: .local)
        }

        UserDefaults.standard.set(true, forKey: installationKey)
    }
    
    func register(
        email: String,
        password: String
    ) async throws {
        _ = try await client.auth.signUp(
            email: email,
            password: password
        )
    }

    func login(
        email: String,
        password: String
    ) async throws {
        _ = try await client.auth.signIn(
            email: email,
            password: password
        )
    }

    func logout() async throws {
        try await client.auth.signOut()
    }

    func currentUserID() -> UUID? {
        client.auth.currentUser?.id
    }

    func isLoggedIn() async -> Bool {
        do {
            _ = try await client.auth.session
            return true
        } catch {
            return false
        }
    }
    
    func sendPasswordReset(email: String) async throws {
        let cleanedEmail = email.trimmingCharacters(
            in: .whitespacesAndNewlines
        )

        guard !cleanedEmail.isEmpty else {
            throw PasswordResetError.emptyEmail
        }

        try await client.auth.resetPasswordForEmail(
            cleanedEmail,
            redirectTo: URL(string: "dermatrack://reset-password")
        )
    }
    
    func updatePassword(_ newPassword: String) async throws {
        try await client.auth.update(
            user: UserAttributes(password: newPassword)
        )
    }


}

enum PasswordResetError: LocalizedError {
    case emptyEmail

    var errorDescription: String? {
        switch self {
        case .emptyEmail:
            return "Podaj adres e-mail."
        }
    }
}

