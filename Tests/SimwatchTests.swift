import Testing
import Foundation
@testable import Simwatch

struct SimwatchTests {
  let phone = Device(source: .bitrig, udid: "A", name: "Phone", os: "iOS 27", active: true)

  @Test func customSetAndRuntime() throws {
    let data = Data(#"{"devices":{"sim.iOS-27-3":[{"name":"Test","udid":"123","state":"Booted","deviceTypeIdentifier":"type.iPhone-Duo"}],"sim.tvOS-27-3":[{}]}}"#.utf8)
    let devices = try #require(AppleDevices(source: .bitrig).parse(data))
    #expect(devices.count == 1)
    #expect(devices.first?.os == "iOS 27.3")
    #expect(devices.first?.duo == true)
    #expect(devices.first?.id == "Bitrig/123")
    #expect(Source.bitrig.arguments == ["--set", NSHomeDirectory() + "/Library/Bitrig/Simulators"])
    #expect(Source.testing.arguments == ["--set", "testing"])
  }

  @Test func deviceHubExcludesSimulators() throws {
    let data = Data(#"{"result":{"devices":[{"identifier":"A","hardwareProperties":{"platform":"iOS","reality":"simulated"},"deviceProperties":{"name":"Phone"}},{"identifier":"B","hardwareProperties":{"platform":"iOS","reality":"physical"},"connectionProperties":{"tunnelState":"connected"},"deviceProperties":{"name":"Phone"}}]}}"#.utf8)
    let result = try #require(AppleDevices(source: .hardware).parse(data))
    #expect(result.map(\.udid) == ["B"])
    #expect(result.first?.active == true)
  }

  @Test func allActiveScreensLeaveHost() {
    let other = Device(source: .xcode, udid: "A", name: "Other", os: "", active: true)
    let off = Device(source: .testing, udid: "B", name: "Off", os: "", active: false)
    let local = Snapshot(devices: [phone, other, off], frames: [phone.id: Data([1]), other.id: Data([2]), off.id: Data([3])],
                         metrics: [off.id: "private"], slots: "private", issues: ["private"])
    let result = local.shared()
    #expect(result.devices.map(\.id) == [phone.id, other.id])
    #expect(result.frames == [phone.id: Data([1]), other.id: Data([2])])
    #expect(result.metrics.isEmpty && result.slots == nil && result.issues.isEmpty)
  }

  @Test func authenticatedFrames() throws {
    let studio = Pairing()
    let laptop = Pairing()
    let host = try studio.derive(peer: laptop.publicKey, pin: "0012", host: true)
    let viewer = try laptop.derive(peer: studio.publicKey, pin: "0012", host: false)
    let wrong = try laptop.derive(peer: studio.publicKey, pin: "0013", host: false)
    #expect(host.accepts(viewer.proof))
    #expect(!host.accepts(wrong.proof))
    #expect(Pairing.valid("0012"))
    #expect(!Pairing.valid("001"))
    #expect(!Pairing.valid("12a3"))
    let context = Data([1])
    var frame = try host.seal(Snapshot(devices: [phone]), context: context)
    #expect(try viewer.open(frame, context: context).devices.first?.id == phone.id)
    #expect(throws: (any Error).self) { try wrong.open(frame, context: context) }
    #expect(throws: (any Error).self) { try viewer.open(frame, context: Data([2])) }
    frame[15] ^= 1
    #expect(throws: (any Error).self) { try viewer.open(frame, context: context) }
  }
}

extension SimwatchTests {
  @Test @MainActor func localTransport() async throws {
    let host = Channel()
    let viewer = Channel()
    defer { viewer.stop(); host.stop() }
    host.host(on: .any, advertise: false)
    for _ in 0..<100 where host.code.isEmpty { try await Task.sleep(for: .milliseconds(25)) }
    try #require(!host.code.isEmpty)
    let port = try #require(host.port)
    viewer.join(host.code, at: .hostPort(host: .ipv4(.loopback), port: port))
    for _ in 0..<100 where !host.connected { try await Task.sleep(for: .milliseconds(25)) }
    try #require(host.connected, "Host \(host.status), viewer \(viewer.status)")
    let bytes = Data(repeating: 12, count: 300_000)
    var received = Data()
    viewer.onFrames = { frames, _ in
      if let frame = frames[phone.id] { received = frame }
    }
    host.publish(Snapshot(devices: [phone], frames: [phone.id: bytes]))
    for _ in 0..<100 where viewer.remote == nil { try await Task.sleep(for: .milliseconds(25)) }
    #expect(received == bytes)
    let newPhone = Device(source: .hardware, udid: "Z", name: "New", os: "iOS", active: true)
    host.publish(Snapshot(devices: [phone, newPhone]))
    for _ in 0..<100 where viewer.remote?.devices.count != 2 { try await Task.sleep(for: .milliseconds(25)) }
    #expect(viewer.remote?.devices.last?.id == newPhone.id)
    viewer.stop()
    for _ in 0..<100 where host.connected { try await Task.sleep(for: .milliseconds(25)) }
    #expect(host.hosting && !host.connected && host.paired)
  }
}

extension SimwatchTests {
  @Test @MainActor func wrongPINEndsSession() async throws {
    let host = Channel()
    let viewer = Channel()
    defer { viewer.stop(); host.stop() }
    host.host(on: .any, advertise: false)
    for _ in 0..<100 where host.code.isEmpty { try await Task.sleep(for: .milliseconds(25)) }
    let port = try #require(host.port)
    viewer.join(host.code == "1111" ? "2222" : "1111", at: .hostPort(host: .ipv4(.loopback), port: port))
    for _ in 0..<100 where host.hosting { try await Task.sleep(for: .milliseconds(25)) }
    #expect(!host.hosting && host.code.isEmpty)
    #expect(viewer.remote == nil)
    #expect(Channel.explain(.posix(.ENETDOWN), denied: true).contains("Privacy"))
  }
}

extension SimwatchTests {
  @Test @MainActor func slowViewerGetsNewestFrameForEachScreen() async throws {
    let host = Channel()
    let viewer = Channel()
    defer { host.stop(); viewer.stop() }
    let second = Device(source: .testing, udid: "B", name: "Two", os: "iOS", active: true)
    host.host(on: .any, advertise: false)
    for _ in 0..<100 where host.port == nil { try await Task.sleep(for: .milliseconds(25)) }
    let port = try #require(host.port)
    var received = [String: Data]()
    var packets = 0
    viewer.onFrames = { frames, _ in
      packets += 1
      received.merge(frames) { _, newest in newest }
    }
    viewer.join(host.code, at: .hostPort(host: .ipv4(.loopback), port: port))
    for _ in 0..<100 where !host.connected { try await Task.sleep(for: .milliseconds(25)) }
    try #require(host.connected)
    for i in 0..<100 {
      let id = i == 1 ? second.id : phone.id
      host.publish(Snapshot(devices: [phone, second], frames: [id: Data([UInt8(i)])]))
    }
    for _ in 0..<100 where received[phone.id] != Data([99]) { try await Task.sleep(for: .milliseconds(25)) }
    #expect(received[phone.id] == Data([99]))
    #expect(received[second.id] == Data([1]))
    #expect(packets == 2)
  }
}
