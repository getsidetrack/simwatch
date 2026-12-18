import Foundation
import Testing
@testable import Simwatch

@Suite(.serialized) struct HostSmoke {
  @Test(.enabled(if: ProcessInfo.processInfo.environment["SIMWATCH_HOST_CHECK"] == "1"))
  func captureBootedSimulators() throws {
    for source in [Source.xcode, .bitrig, .testing, .hardware] {
      let provider = AppleDevices(source: source)
      let devices = try #require(provider.list(), "Cannot read \(source.rawValue)")
      print("\(source.rawValue) · \(devices.count) devices")
      guard source != .hardware, let device = devices.first(where: \.active) else { continue }
      let frame = provider.capture(device, inner: false) ?? (device.duo ? provider.capture(device, inner: true) : nil)
      #expect(frame?.prefix(2) == Data([0xff, 0xd8]))
    }
    let sample = Integrations.sample()
    print("xcslot available: \(sample.0 != nil), SimSlim metrics: \(sample.1.count)")
  }
}

extension HostSmoke {
  // Bind to a real LAN interface and send a synthetic fixture to this Mac.
  @Test(.enabled(if: ProcessInfo.processInfo.environment["SIMWATCH_LAN_CHECK"] == "1"))
  @MainActor func lanRoundTrip() async throws {
    let host = Channel()
    let viewer = Channel()
    defer { viewer.stop(); host.stop() }
    let fixture = Device(source: .testing, udid: "test", name: "Test", os: "iOS", active: true)
    let address = try #require(LocalAddress.interfaces().first)
    host.host(on: .any, advertise: false)
    for _ in 0..<100 where host.code.isEmpty { try await Task.sleep(for: .milliseconds(25)) }
    let port = try #require(host.port)
    viewer.join(host.code, at: .hostPort(host: .ipv4(address.ip), port: port))
    for _ in 0..<120 where viewer.remote == nil {
      host.publish(Snapshot(devices: [fixture]))
      try await Task.sleep(for: .milliseconds(100))
    }
    #expect(viewer.remote?.devices.first?.id == fixture.id, "Host \(host.status), viewer \(viewer.status)")
  }
}

extension HostSmoke {
  @Test(.enabled(if: ProcessInfo.processInfo.environment["SIMWATCH_DISCOVERY_CHECK"] == "1"))
  @MainActor func discoveredHost() async throws {
    let host = Channel()
    let viewer = Channel()
    let discovery = Discovery()
    defer { viewer.stop(); host.stop(); discovery.stop() }
    host.host(on: .any)
    discovery.start()
    let name = try #require(Host.current().localizedName)
    for _ in 0..<100 where discovery.hosts[name] == nil { try await Task.sleep(for: .milliseconds(100)) }
    let endpoint = try #require(discovery.hosts[name], "\(discovery.message) · \(host.status)")
    viewer.join(host.code, at: endpoint)
    for _ in 0..<60 where viewer.remote == nil {
      host.publish(Snapshot())
      try await Task.sleep(for: .milliseconds(100))
    }
    try #require(viewer.remote != nil, "\(host.status) · \(viewer.status)")
    viewer.repair()
    for _ in 0..<120 where viewer.remote == nil {
      host.publish(Snapshot(shutdownNotice: "Reconnected"))
      try await Task.sleep(for: .milliseconds(100))
    }
    #expect(viewer.remote?.shutdownNotice == "Reconnected", "\(host.status) · \(viewer.status)")
  }
}

extension HostSmoke {
  @Test(.enabled(if: ProcessInfo.processInfo.environment["SIMWATCH_LIVE_CHECK"] == "1"))
  func displayThroughput() throws {
    for source in [Source.xcode, .bitrig] {
      let provider = AppleDevices(source: source)
      let devices = try #require(provider.list())
      for device in devices.filter(\.active) {
        let display = try #require(LiveDisplay(device, inner: false), "No display in \(source.rawValue)")
        let screenshotTime = ContinuousClock().measure { _ = provider.capture(device, inner: false) }
        guard case .frame = display.sample() else {
          Issue.record("No surface in \(source.rawValue)")
          continue
        }
        var samples = 0
        var bytes = 0
        let elapsed = ContinuousClock().measure {
          for _ in 0..<30 {
            autoreleasepool {
              if case .frame(let data) = display.sample(force: true) {
                bytes += data.count
                samples += 1
              }
            }
          }
        }
        #expect(samples == 30)
        #expect(bytes > 0)
        print("Capture benchmark \(source.rawValue): screenshot \(screenshotTime), 30 JPEGs \(elapsed), total bytes \(bytes)")
      }
    }
  }
}

extension HostSmoke {
  // Force encoding even on a motionless home screen so the local benchmark
  // measures the entire pipeline independently of the device's activity.
  @Test(.enabled(if: ProcessInfo.processInfo.environment["SIMWATCH_LIVE_CHECK"] == "1"))
  @MainActor func streamThroughput() async throws {
    let host = Channel()
    let monitor = Monitor()
    let viewer = monitor.channel
    defer { viewer.stop(); host.stop() }
    let devices = try #require(AppleDevices(source: .xcode).list())
    let device = try #require(devices.first(where: { $0.active && !$0.duo }))
    let display = try #require(LiveDisplay(device, inner: false))
    host.host(on: .any, advertise: false)
    for _ in 0..<100 where host.port == nil { try await Task.sleep(for: .milliseconds(25)) }
    let port = try #require(host.port)
    viewer.join(host.code, at: .hostPort(host: .ipv4(.loopback), port: port))
    for _ in 0..<100 where !host.connected { try await Task.sleep(for: .milliseconds(25)) }
    try #require(host.connected)
    let clock = ContinuousClock()
    var previous = monitor.screens[device.id]?.image
    var count = 0
    let start = clock.now
    for index in 1...90 {
      let sample = await Task.detached { display.sample(force: true) }.value
      if case .frame(let bytes) = sample {
        host.publish(Snapshot(devices: [device], frames: [device.id: bytes]))
      }
      try await clock.sleep(until: start + Duration.seconds(index) / 30)
      let next = monitor.screens[device.id]?.image
      if previous !== next { count += 1 }
      previous = next
    }
    print("Decode benchmark: \(count) distinct viewer images sampled over \(clock.now - start)")
    #expect(count > 0)
  }
}

extension HostSmoke {
  @Test(.enabled(if: ProcessInfo.processInfo.environment["SIMWATCH_LIVE_CHECK"] == "1"))
  @MainActor func activeSetDelivery() async throws {
    let host = Monitor()
    let viewer = Monitor()
    for source in [Source.xcode, .bitrig] {
      let devices = try #require(AppleDevices(source: source).list())
      host.local.devices += devices.filter(\.active)
    }
    let ids = Set(host.local.devices.map(\.id))
    try #require(!ids.isEmpty)
    let capture = Task { await host.capture() }
    defer {
      capture.cancel()
      host.channel.stop()
      viewer.channel.stop()
    }
    host.channel.host(on: .any, advertise: false)
    for _ in 0..<100 where host.channel.port == nil { try await Task.sleep(for: .milliseconds(25)) }
    let port = try #require(host.channel.port)
    viewer.channel.join(host.channel.code, at: .hostPort(host: .ipv4(.loopback), port: port))
    for _ in 0..<100 {
      if ids.allSatisfy({ viewer.screens[$0]?.image != nil }) { break }
      try await Task.sleep(for: .milliseconds(50))
    }
    #expect(ids.allSatisfy { viewer.screens[$0]?.image != nil })
    host.local.devices = []
    host.channel.publish(host.local)
    for _ in 0..<100 where !viewer.screens.isEmpty { try await Task.sleep(for: .milliseconds(25)) }
    #expect(viewer.screens.isEmpty)
  }
}

extension HostSmoke {
  @Test(.enabled(if: ProcessInfo.processInfo.environment["SIMWATCH_HOST_CHECK"] == "1"))
  func installedApps() throws {
    for source in [Source.xcode, .bitrig] {
      let results = AppInspector.inspect(try #require(AppleDevices(source: source).list()))
      for item in results.values {
        print("Activity check \(source.rawValue) · running \(item.running) · icon \(item.icon != nil) · project \(item.project != nil) · candidate \(item.conversationID != nil)")
        #expect(!item.bundleID.isEmpty)
      }
    }
  }
}
