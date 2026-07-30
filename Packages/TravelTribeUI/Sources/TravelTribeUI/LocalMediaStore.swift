import Foundation
import TTDomain
import UIKit

/// Saves photos picked for a suggestion to local disk, addressed purely by `MediaID`.
///
/// `MediaRef` (defined in the pure core) deliberately carries no local file path — only an
/// optional `remoteURL` for once an asset has been uploaded — so the domain layer never
/// touches `UIImage`/`Data`. This store supplies the other half: a fixed naming convention
/// (`<MediaID>.jpg` inside one app-owned folder) that lets any `MediaRef` be resolved back
/// to a file with no extra stored state. Nothing here is synced yet; it is exactly the
/// same "local-first, sync-ready" shape as the rest of the app's storage.
enum LocalMediaStore {
    private static var directory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let dir = base.appendingPathComponent("TravelTribeMedia", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    static func url(for id: MediaID) -> URL {
        directory.appendingPathComponent("\(id.uuidString).jpg")
    }

    /// Saves JPEG data for a freshly picked photo and returns its `MediaRef`.
    @discardableResult
    static func save(_ data: Data) throws -> MediaRef {
        let id = MediaID.generate()
        try data.write(to: url(for: id), options: .atomic)
        return MediaRef(id: id, remoteURL: nil, contentType: "image/jpeg")
    }

    static func image(for ref: MediaRef) -> UIImage? {
        guard let data = try? Data(contentsOf: url(for: ref.id)) else { return nil }
        return UIImage(data: data)
    }

    static func delete(_ ref: MediaRef) {
        try? FileManager.default.removeItem(at: url(for: ref.id))
    }
}
