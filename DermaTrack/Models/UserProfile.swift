//
//  UserProfile.swift
//  DermaTrack
//
//  Created by Julia Marek on 29/10/2026.
//

import Foundation

nonisolated enum UserRole: String, Codable, Sendable {
    case patient
    case dermatologist
}

nonisolated struct UserProfile: Decodable, Sendable {

    let id: UUID
    let displayName: String?
    let role: UserRole

    enum CodingKeys: String, CodingKey {
        case id
        case displayName = "display_name"
        case role
    }
}
