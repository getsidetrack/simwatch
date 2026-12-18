import Foundation

struct AppActivity: Codable, Equatable {
  let name: String
  let bundleID: String
  let version: String
  let build: String
  let running: Bool
  let installed: Date?
  let icon: Data?
  var project: String?
  var possibleConversation: String?
  var conversationID: String?

  var versionLabel: String {
    [version, build.isEmpty ? "" : "Build " + build].filter { !$0.isEmpty }.joined(separator: " · ")
  }
}
