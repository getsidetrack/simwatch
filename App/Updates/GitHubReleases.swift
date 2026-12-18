import Foundation
import CryptoKit

struct UpdateError: LocalizedError {
  let errorDescription: String?
  init(_ text: String) { errorDescription = text }
}

struct Release: Decodable, Equatable {
  struct Asset: Decodable, Equatable {
    let id: Int
    let name: String
    let digest: String?
    let size: Int
  }
  let tag_name: String
  let draft: Bool
  let prerelease: Bool
  let assets: [Asset]

  var version: String { String(tag_name.dropFirst()) }
  var zip: Asset? { assets.first { $0.name == "Simwatch-\(version).zip" } }

  static func latest(in releases: [Release], after installed: String, testing: Bool) -> Release? {
    releases.filter {
      !$0.draft && (testing || !$0.prerelease) &&
      $0.tag_name.wholeMatch(of: /v[0-9]{4}\.[1-9][0-9]*/) != nil &&
      $0.version.compare(installed, options: .numeric) == .orderedDescending && $0.zip != nil
    }.max { $0.version.compare($1.version, options: .numeric) == .orderedAscending }
  }

  func verify(_ bytes: Data) throws {
    let hash = SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
    guard let zip, bytes.count == zip.size, zip.digest == "sha256:" + hash else {
      throw UpdateError("The ZIP failed GitHub’s checksum or size check. The installed app was left untouched.")
    }
  }
}

enum ReleaseAccess {
  private static let path = "repos/getsidetrack/simwatch/releases"
  // Only fixed GitHub API paths and numeric asset IDs are accepted.
  private static func request(asset: Int? = nil) async throws -> Data {
    let route = path + (asset.map { "/assets/\($0)" } ?? "?per_page=50")
    let accept = asset == nil ? "application/vnd.github+json" : "application/octet-stream"
    var request = URLRequest(url: URL(string: "https://api.github.com/" + route)!)
    request.timeoutInterval = 60
    request.setValue(accept, forHTTPHeaderField: "Accept")
    request.setValue("Simwatch-macOS", forHTTPHeaderField: "User-Agent")
    let session = URLSession(configuration: .ephemeral, delegate: AssetRedirect(), delegateQueue: nil)
    defer { session.finishTasksAndInvalidate() }
    let (data, response) = try await session.data(for: request)
    guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
      throw UpdateError("GitHub couldn’t provide the release. Check your connection and try again later.")
    }
    return data
  }

  static func releases() async throws -> [Release] {
    try JSONDecoder().decode([Release].self, from: await request())
  }

  static func download(_ release: Release) async throws -> Data {
    guard let asset = release.zip, (1...100_000_000).contains(asset.size) else {
      throw UpdateError("Missing or oversized update ZIP.")
    }
    let data = try await request(asset: asset.id)
    try release.verify(data)
    return data
  }
}

private final class AssetRedirect: NSObject, URLSessionTaskDelegate {
  func urlSession(_ session: URLSession, task: URLSessionTask,
                  willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                  completionHandler: @escaping (URLRequest?) -> Void) {
    guard request.url?.scheme == "https" else { completionHandler(nil); return }
    var clean = request
    clean.setValue(nil, forHTTPHeaderField: "Authorization")
    completionHandler(clean)
  }
}
