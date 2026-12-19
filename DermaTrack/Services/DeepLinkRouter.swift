import Foundation

enum DeepLinkDestination: Equatable {
    case lesion(UUID)
}

enum DeepLinkRouter {
    static func parse(_ url: URL) -> DeepLinkDestination? {
        guard let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
              parts.scheme?.lowercased() == "dermatrack",
              parts.host?.lowercased() == "lesion",
              parts.user == nil, parts.password == nil, parts.port == nil,
              parts.percentEncodedQuery == nil, parts.percentEncodedFragment == nil else {
            return nil
        }
        let path = parts.percentEncodedPath
        guard path.hasPrefix("/"), path.count == 37,
              let id = UUID(uuidString: String(path.dropFirst())),
              path.lowercased() == "/" + id.uuidString.lowercased() else { return nil }
        return .lesion(id)
    }

    static func isPasswordReset(_ url: URL) -> Bool {
        guard let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
              parts.scheme?.lowercased() == "dermatrack",
              parts.host?.lowercased() == "reset-password",
              parts.user == nil, parts.password == nil, parts.port == nil,
              parts.percentEncodedPath.isEmpty || parts.percentEncodedPath == "/" else {
            return false
        }
        // The Supabase SDK validates the actual recovery credentials.
        // Do not log or forward the query/fragment to another service.
        return true
    }

    static func url(for lesionID: UUID) -> URL? {
        URL(string: "dermatrack://lesion/\(lesionID.uuidString)")
    }
}
