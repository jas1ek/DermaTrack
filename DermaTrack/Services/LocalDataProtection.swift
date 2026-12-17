import Foundation

@MainActor
enum LocalDataProtection {
    static var photoCacheRoot: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("DermaTrackPhotos", isDirectory: true)
    }

    static func prepareLocalStorage() {
        URLCache.shared.removeAllCachedResponses()
        // Cloud-backed cache may safely be rebuilt on demand.
        try? clearPhotoCache()
        // Do not delete historical, potentially unsynchronized medical data.
        let legacy = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("LesionPhotos", isDirectory: true)
        guard FileManager.default.fileExists(atPath: legacy.path) else { return }
        try? protect(legacy)
        if let entries = FileManager.default.enumerator(
            at: legacy, includingPropertiesForKeys: [.isSymbolicLinkKey],
            options: [], errorHandler: nil
        ) {
            for case let url as URL in entries {
                let values = try? url.resourceValues(forKeys: [.isSymbolicLinkKey])
                guard values?.isSymbolicLink != true else { continue }
                try? protect(url)
            }
        }
    }

    static func protect(_ url: URL) throws {
        try FileManager.default.setAttributes([.protectionKey: FileProtectionType.complete],
                                              ofItemAtPath: url.path)
        var protectedURL = url
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try protectedURL.setResourceValues(values)
    }

    static func clearPhotoCache() throws {
        let url = photoCacheRoot
        if FileManager.default.fileExists(atPath: url.path) {
            try FileManager.default.removeItem(at: url)
        }
        URLCache.shared.removeAllCachedResponses()
    }
}
