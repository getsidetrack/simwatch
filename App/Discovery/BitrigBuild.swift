import Foundation
import CryptoKit

// Best-effort local metadata only. A build match never becomes a lease.
enum BitrigBuild {
  private struct Index: Decodable {
    let projects: [String: Project]
    struct Project: Decodable {
      let name: String?
      let conversations: [Conversation]?
    }
    struct Conversation: Decodable {
      let name: String?
      let customName: String?
      let id: String
      let workingHostRun: String?
    }
  }

  private static let hashes = NSCache<NSString, NSData>()
  private static func fingerprint(_ app: URL, _ executable: String) -> Data? {
    guard !executable.isEmpty, !executable.contains("/"), !executable.hasPrefix(".") else { return nil }
    let debug = app.appending(path: executable + ".debug.dylib")
    let file = FileManager.default.fileExists(atPath: debug.path) ? debug : app.appending(path: executable)
    guard let attrs = try? file.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey, .contentModificationDateKey]),
          attrs.isRegularFile == true, let date = attrs.contentModificationDate, let size = attrs.fileSize else { return nil }
    let key = "\(file.path)-\(size)-\(date.timeIntervalSince1970)" as NSString
    if let cached = hashes.object(forKey: key) { return cached as Data }
    guard let binary = try? Data(contentsOf: file, options: .mappedIfSafe) else { return nil }
    let hash = Data(SHA256.hash(data: binary))
    hashes.setObject(hash as NSData, forKey: key)
    return hash
  }

  static func match(_ activity: inout AppActivity, app: URL, executable: String,
                    users: URL = URL.homeDirectory.appending(path: "Library/Bitrig/Users")) {
    let children = AppInspector.children
    var matches = [(URL, String)]()
    for user in children(users) {
      for folder in children(user.appending(path: "Builds.noindex")) {
        let products = folder.appending(path: "Apps")
        for configuration in children(products) where configuration.lastPathComponent.hasSuffix("-iphonesimulator") {
          let builds = configuration.appending(path: app.lastPathComponent)
          for build in children(builds) {
            let product = build.appending(path: app.lastPathComponent)
            guard let info = AppInspector.plist(product),
                  info["CFBundleIdentifier"] as? String == activity.bundleID,
                  info["CFBundleVersion"] as? String == activity.build,
                  let actual = fingerprint(app, executable),
                  actual == fingerprint(product, executable) else { continue }
            let id = folder.lastPathComponent
            if !matches.contains(where: { $0.0 == user && $0.1 == id }) { matches.append((user, id)) }
            break
          }
        }
      }
    }
    guard matches.count == 1, let (user, id) = matches.first,
          let bytes = try? Data(contentsOf: user.appending(path: "Projects.json")),
          let project = try? JSONDecoder().decode(Index.self, from: bytes).projects[id] else { return }
    activity.project = project.name
    let all = project.conversations ?? []
    let active = all.filter { $0.workingHostRun != nil }
    let candidates = active.isEmpty ? all : active
    if candidates.count == 1, let conversation = candidates.first, UUID(uuidString: conversation.id) != nil {
      activity.conversationID = conversation.id
      activity.possibleConversation = conversation.customName ?? conversation.name
    }
  }
}
