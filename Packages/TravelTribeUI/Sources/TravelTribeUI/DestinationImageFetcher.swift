import Foundation
import TTDomain

/// Looks up a representative photo for a destination via Wikipedia's key-free REST
/// summary API. Returns `nil` on any error, timeout, or missing image — callers fall back
/// to the existing placeholder tile, no special-casing needed.
enum DestinationImageFetcher {
    private struct Summary: Decodable {
        struct Image: Decodable { let source: String }
        let originalimage: Image?
        let thumbnail: Image?
    }

    static func fetch(for name: String) async -> MediaRef? {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty,
              let encoded = trimmed.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
              let url = URL(string: "https://en.wikipedia.org/api/rest_v1/page/summary/\(encoded)")
        else { return nil }

        var request = URLRequest(url: url, timeoutInterval: 5)
        request.httpMethod = "GET"

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200 else { return nil }
            let summary = try JSONDecoder().decode(Summary.self, from: data)
            guard let source = summary.originalimage?.source ?? summary.thumbnail?.source else { return nil }
            return MediaRef(id: MediaID.generate(), remoteURL: source, contentType: "image/jpeg")
        } catch {
            return nil
        }
    }
}
