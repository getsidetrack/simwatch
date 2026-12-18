import AppKit
import Foundation
import Network
import Testing
@testable import Simwatch

private final class MemoryPair: PairStorage {
  var record: TrustedPair?
  var active = false
  func load() throws -> TrustedPair? { record }
  func save(_ pair: TrustedPair?) throws { record = pair }
}

@MainActor
struct RecoveryTests {
  private func waitFor(_ condition: () -> Bool) async throws {
    for _ in 0..<400 {
      if condition() { return }
      try await Task.sleep(for: .milliseconds(25))
    }
    try #require(condition())
  }

  @Test func resumeAfterLossAndRestart() async throws {
    let a = MemoryPair(), b = MemoryPair()
    let host = Channel(storage: a), viewer = Channel(storage: b)
    defer { host.stop(); viewer.stop() }
    host.onReady = { [weak host] in host?.publish(Snapshot(shutdownNotice: "First inventory")) }
    host.host(on: .any, advertise: false, allowShutdown: true)
    try await waitFor { host.port != nil }
    let port = try #require(host.port)
    viewer.join(host.code, at: .hostPort(host: .ipv4(.loopback), port: port))
    try await waitFor { viewer.connected }
    let bond = try #require(a.record)
    #expect(bond.secret.count == 32 && bond.secret == b.record?.secret)
    #expect(a.active && b.active && host.code.isEmpty)
    #expect(viewer.remote?.allowsShutdown == true)
    host.onReady = { [weak host] in host?.publish(Snapshot(shutdownNotice: "Recovered")) }
    host.repair()
    try await waitFor { viewer.remote?.shutdownNotice == "Recovered" }
    viewer.suspend()
    try await waitFor { !host.connected }
    let reopened = Channel(storage: b)
    defer { reopened.stop() }
    reopened.restore()
    try await waitFor { reopened.connected }
    #expect(b.record?.secret == bond.secret)
    reopened.stop()
    try await waitFor { !host.connected }
    host.suspend()
    host.restore()
    try await waitFor { host.port == port }
    #expect(host.code.isEmpty && host.allowsShutdown)
    #expect(!b.active && b.record != nil)
    reopened.restore()
    #expect(!reopened.joining)
    reopened.resume()
    try await waitFor { reopened.connected }
    if ProcessInfo.processInfo.environment["SIMWATCH_IDLE_CHECK"] == "1" {
      try await Task.sleep(for: .seconds(30))
      #expect(reopened.connected && host.connected)
    }
    reopened.forget()
    #expect(!reopened.paired && b.record == nil && !b.active)
    try await waitFor { !host.connected }
    #expect(host.hosting && host.code.isEmpty)
    host.forget()
    #expect(a.record == nil && !host.hosting)
  }

  @Test func resumptionProofIsBoundToFreshSession() throws {
    let a = Pairing(), b = Pairing(), c = Pairing()
    let first = try a.derive(peer: b.publicKey, pin: "1234", host: true)
    let credential = first.resumeSecret.base64EncodedString()
    let next = try a.derive(peer: c.publicKey, pin: credential, host: true)
    let viewer = try c.derive(peer: a.publicKey, pin: credential, host: false)
    #expect(viewer.acceptsHost(next.hostProof))
    #expect(!viewer.acceptsHost(first.hostProof))
    #expect(!next.accepts(first.proof))
    #expect(!next.accepts(next.hostProof))
  }
}

extension RecoveryTests {
  @Test func fourthLightMatchesWindowControls() throws {
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 920, height: 600),
                          styleMask: [.titled, .resizable, .closable, .miniaturizable, .fullSizeContentView],
                          backing: .buffered, defer: false)
    window.toolbar = NSToolbar(identifier: "test")
    window.toolbarStyle = .unified
    let anchor = UpgradeLight.Anchor()
    window.contentView?.addSubview(anchor)
    window.contentView?.layoutSubtreeIfNeeded()
    let zoom = try #require(window.standardWindowButton(.zoomButton))
    let yellow = try #require(window.standardWindowButton(.miniaturizeButton))
    let green = zoom.convert(zoom.bounds, to: nil)
    let step = green.midX - yellow.convert(yellow.bounds, to: nil).midX
    let point = NSPoint(x: green.midX + step, y: green.midY)
    var root = zoom as NSView
    while let parent = root.superview { root = parent }
    func button() -> NSView? { root.hitTest(point) }
    #expect(button()?.toolTip != "Upgrade to Simwatch 2030.1")
    anchor.version = "2030.1"
    var clicked = false
    anchor.action = { clicked = true }
    anchor.position()
    let light = try #require(button() as? NSButton)
    #expect(light.toolTip == "Upgrade to Simwatch 2030.1")
    #expect(light.convert(light.bounds, to: nil) == green.offsetBy(dx: step, dy: 0))
    light.performClick(nil)
    #expect(clicked)
    anchor.version = nil
    anchor.position()
    #expect(light.superview == nil)
  }
}

extension RecoveryTests {
  @Test(.enabled(if: ProcessInfo.processInfo.environment["SIMWATCH_KEYCHAIN_CHECK"] == "1"))
  func deviceLocalKeychainRoundTrip() throws {
    let account = "test-" + UUID().uuidString
    let store = PairKeychain(account: account)
    defer { try? store.save(nil) }
    let secret = Data(repeating: 7, count: 32)
    var pair = TrustedPair(secret: secret, hosting: true, address: nil, port: 48172, allowsShutdown: false)
    try store.save(pair)
    #expect(try PairKeychain(account: account).load()?.secret == secret)
    pair.allowsShutdown = true
    try store.save(pair)
    #expect(try store.load()?.allowsShutdown == true)
    try store.save(nil)
    #expect(try store.load() == nil)
  }
}
