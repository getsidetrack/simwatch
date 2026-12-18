import Testing
import Foundation
@testable import Simwatch

struct ActivityTests {
  @Test func processMatchingIgnoresExtensionsAndPreservesSpaces() {
    let app = "/tmp/A/data/Containers/Bundle/Application/B/My App.app"
    let processes = AppInspector.runningApps("""
      00:14 \(app)/My App
      00:01 \(app)/PlugIns/Glance.appex/Glance
      00:04 /Applications/Another.app/Another
      """)
    #expect(processes == [app + "/My App": 14])
  }

  @Test func sameBuildInParallelConversationsIsAmbiguous() throws {
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let user = root.appending(path: "user")
    let app = user.appending(path: "Builds.noindex/sample/Apps/Debug-iphonesimulator/Demo.app/v1/Demo.app")
    try FileManager.default.createDirectory(at: app, withIntermediateDirectories: true)
    let info = ["CFBundleIdentifier": "app.demo", "CFBundleVersion": "2"]
    try PropertyListEncoder().encode(info).write(to: app.appending(path: "Info.plist"))
    try Data([1,2,3]).write(to: app.appending(path: "Demo"))
    let conversations = (0...1).map { ["id": UUID().uuidString, "name": "Review \($0)"] }
    let metadata = ["projects": ["sample": ["name": "Demo", "conversations": conversations] as [String: Any]]]
    try JSONSerialization.data(withJSONObject: metadata).write(to: user.appending(path: "Projects.json"))
    var activity = AppActivity(name: "Demo", bundleID: "app.demo", version: "1", build: "2", running: true, installed: nil, icon: nil)
    BitrigBuild.match(&activity, app: app, executable: "Demo", users: root)
    #expect(activity.project == "Demo")
    #expect(activity.conversationID == nil)
  }

  @Test func shutdownOnlyUsesValidatedSimulatorDestinations() {
    let uuid = UUID().uuidString
    for source in Source.allCases {
      let device = Device(source: source, udid: uuid, name: "Phone", os: "", active: true)
      let args = SimulatorShutdown.arguments(for: device)
      if source == .hardware { #expect(args == nil) }
      else { #expect(args == ["simctl"] + source.arguments + ["shutdown", uuid]) }
    }
    #expect(SimulatorShutdown.arguments(for: Device(source: .bitrig, udid: "all", name: "", os: "", active: true)) == nil)
    #expect(SimulatorShutdown.arguments(for: Device(source: .xcode, udid: uuid, name: "", os: "", active: false)) == nil)
  }

  @Test @MainActor func authenticatedShutdownUsesOnlySharedDevice() async throws {
    for allow in [false, true] {
      let host = Channel()
      let viewer = Channel()
      defer { host.stop(); viewer.stop() }
      var requested: [String] = []
      host.onShutdown = { requested.append($0.id) }
      host.host(on: .any, advertise: false, allowShutdown: allow)
      for _ in 0..<100 where host.port == nil { try await Task.sleep(for: .milliseconds(25)) }
      let port = try #require(host.port)
      viewer.join(host.code, at: .hostPort(host: .ipv4(.loopback), port: port))
      let device = Device(source: .bitrig, udid: UUID().uuidString, name: "Test", os: "", active: true)
      for _ in 0..<100 where !host.connected { try await Task.sleep(for: .milliseconds(25)) }
      host.publish(Snapshot(devices: [device]))
      for _ in 0..<100 where viewer.remote == nil { try await Task.sleep(for: .milliseconds(25)) }
      try #require(viewer.remote?.allowsShutdown == allow)
      viewer.requestShutdown(device)
      try await Task.sleep(for: .milliseconds(150))
      #expect(requested == (allow ? [device.id] : []))
    }
  }
}
