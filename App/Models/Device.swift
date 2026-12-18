import Foundation

enum Source: String, Codable, CaseIterable {
  case xcode = "Xcode", bitrig = "Bitrig", testing = "Parallel Tests", hardware = "Device Hub"
  var setName: String {
    switch self {
    case .xcode: "default"
    case .testing: "testing"
    case .bitrig: "bitrig"
    case .hardware: "hardware"
    }
  }
  var arguments: [String] {
    switch self {
    case .xcode, .hardware: []
    case .testing: ["--set", "testing"]
    case .bitrig: ["--set", Self.bitrigPath]
    }
  }
  static let bitrigPath = NSHomeDirectory() + "/Library/Bitrig/Simulators"
}

struct Claim: Codable, Equatable {
  let owner: String
  let commit: String?
  let build: String?
  let expires: Double
  var conversation: String?
  var activity: String?
  var session: String?
  var sourceSet: String?

  static func current(_ udid: String) -> Claim? {
    guard UUID(uuidString: udid) != nil else { return nil }
    let file = URL.homeDirectory.appending(path: "Library/Application Support/Simwatch/Claims/\(udid.uppercased()).json")
    guard let data = try? Data(contentsOf: file),
          let claim = try? JSONDecoder().decode(Self.self, from: data),
          claim.expires > Date().timeIntervalSince1970 else { return nil }
    return claim
  }
}

struct Device: Codable, Identifiable, Equatable {
  let source: Source
  let udid: String
  let name: String
  let os: String
  let active: Bool
  var duo = false
  var claim: Claim?
  var app: AppActivity?
  var sessionTitle: String? { claim?.activity ?? claim?.owner ?? app?.possibleConversation }
  var canShutdown: Bool { active && source != .hardware && UUID(uuidString: udid) != nil }
  var id: String { source.rawValue + "/" + udid }
  var symbol: String { name.contains("iPad") ? "ipad" : "iphone.gen3" }
}

struct Snapshot: Codable, Equatable {
  var devices: [Device] = []
  var frames: [String: Data] = [:]
  var metrics: [String: String] = [:]
  var slots: String?
  var issues: [String] = []
  var allowsShutdown = false
  var shutdownNotice: String?
  var changesOnly = false

  func shared() -> Self {
    let selected = devices.filter(\.active)
    let keys = Set(selected.map(\.id))
    return Self(devices: selected, frames: frames.filter { keys.contains($0.key) },
                metrics: metrics.filter { keys.contains($0.key) }, allowsShutdown: allowsShutdown,
                shutdownNotice: shutdownNotice)
  }
}
