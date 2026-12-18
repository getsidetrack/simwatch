import SwiftUI

@MainActor @Observable final class Monitor {
  var local = Snapshot()
  let channel: Channel
  var scanning = true
  var shutdownTarget: Device?
  var shuttingDown = Set<String>()
  private var inventoryRevision = 0
  var inner = Set<String>()
  var physical = Set<String>()
  var screens: [String: ScreenBuffer] = [:]
  @ObservationIgnored private var latest: [String: Data] = [:]

  init(storage: PairStorage? = nil) {
    channel = Channel(storage: storage)
    channel.onShutdown = { [weak self] device in
      guard let self, self.channel.allowsShutdown else { return }
      self.shutdownLocal(device)
    }
    channel.onFrames = { [weak self] frames, ids in
      guard let self else { return }
      self.trim(to: ids)
      for (id, data) in frames { self.display(data, id: id) }
    }
    channel.onReady = { [weak self] in
      guard let self else { return }
      self.publish(self.latest)
    }
  }

  func confirmShutdown(_ device: Device) {
    if channel.remote != nil { channel.requestShutdown(device) }
    else { shutdownLocal(device) }
  }

  private func shutdownLocal(_ device: Device) {
    guard device.canShutdown, !shuttingDown.contains(device.id),
          local.devices.contains(where: { $0.id == device.id && $0.active }) else { return }
    shuttingDown.insert(device.id)
    local.shutdownNotice = "Stopping " + device.name + "…"
    publish([:])
    Task {
      let success = await Task.detached { SimulatorShutdown.perform(device) }.value
      shuttingDown.remove(device.id)
      if success {
        inventoryRevision += 1
        local.devices.removeAll { $0.id == device.id }
        latest[device.id] = nil
        screens[device.id] = nil
        local.shutdownNotice = device.name + " shut down"
      } else {
        local.shutdownNotice = "Couldn’t stop " + device.name + ". Check its status and owner."
      }
      publish([:])
      let notice = local.shutdownNotice
      try? await Task.sleep(for: .seconds(6))
      if local.shutdownNotice == notice {
        local.shutdownNotice = nil
        publish([:])
      }
    }
  }

  private func display(_ data: Data, id: String) {
    if screens[id] == nil { screens[id] = ScreenBuffer() }
    screens[id]?.submit(data)
  }

  private func trim(to ids: Set<String>) {
    if screens.keys.contains(where: { !ids.contains($0) }) {
      screens = screens.filter { ids.contains($0.key) }
    }
  }

  func clear(_ id: String) {
    latest[id] = nil
    screens[id]?.submit(Data())
    publish([id: Data()])
  }

  private func publish(_ frames: [String: Data]) {
    guard channel.hosting && channel.connected else { return }
    var packet = local
    packet.frames = frames
    channel.publish(packet)
  }

  var snapshot: Snapshot { channel.remote ?? local }

  func discover(_ source: Source) async {
    while !Task.isCancelled {
      let revision = inventoryRevision
      let results = await Task.detached(priority: .utility) { AppleDevices(source: source).list() }.value
      guard !Task.isCancelled else { return }
      let activities = await Task.detached(priority: .utility) {
        AppInspector.inspect(results ?? [])
      }.value
      guard !Task.isCancelled else { return }
      if revision != inventoryRevision { continue }
      local.devices.removeAll { $0.source == source }
      local.issues.removeAll { $0 == source.rawValue }
      if let results {
        local.devices += results
        local.devices.sort {
          if $0.active != $1.active { return $0.active }
          if $0.name == $1.name { return $0.id < $1.id }
          return $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
      } else { local.issues.append(source.rawValue) }
      if source == .xcode { scanning = false }
      for index in local.devices.indices where local.devices[index].source == source {
        let device = local.devices[index]
        local.devices[index].app = activities[device.id]
        if let claim = Claim.current(device.udid), claim.sourceSet == nil || claim.sourceSet == source.setName {
          local.devices[index].claim = claim
        }
      }
      try? await Task.sleep(for: .seconds(6))
    }
  }

  func capture() async {
    var workers: [String: (inner: Bool, fps: Int, task: Task<Void, Never>)] = [:]
    defer {
      for worker in workers.values { worker.task.cancel() }
      latest.removeAll()
    }
    while !Task.isCancelled {
      let targets = local.devices.filter {
        $0.active && ($0.source != .hardware || channel.hosting || physical.contains($0.id))
      }
      let ids = Set(targets.map(\.id))
      let fps = min(30, max(5, 72 / max(1, targets.filter { $0.source != .hardware }.count)))
      for id in workers.keys where !ids.contains(id) {
        workers.removeValue(forKey: id)?.task.cancel()
        latest[id] = nil
      }
      trim(to: ids)
      for device in targets {
        let id = device.id
        let useInner = inner.contains(id)
        if let current = workers[id], current.inner == useInner && current.fps == fps { continue }
        workers[id]?.task.cancel()
        let worker = CaptureWorker(device: device, inner: useInner, fps: fps)
        let task = Task.detached(priority: .userInitiated) { [weak self] in
          await worker.run { [weak self] bytes in
            guard let self, !Task.isCancelled, self.inner.contains(id) == useInner,
                  self.channel.remote == nil else { return }
            self.latest[id] = bytes
            self.display(bytes, id: id)
            self.publish([id: bytes])
          }
        }
        workers[id] = (useInner, fps, task)
      }
      try? await Task.sleep(for: .milliseconds(200))
    }
  }

  // Metadata and idle keepalive only. Image updates are pushed by workers.
  func stream() async {
    while !Task.isCancelled {
      publish([:])
      try? await Task.sleep(for: .seconds(1))
    }
  }

  func tools() async {
    while !Task.isCancelled {
      let stats = await Task.detached(priority: .background) { Integrations.sample() }.value
      guard !Task.isCancelled else { return }
      local.slots = stats.0
      var metrics = [String: String]()
      for device in local.devices {
        metrics[device.id] = stats.1[device.udid]
      }
      local.metrics = metrics
      try? await Task.sleep(for: .seconds(20))
    }
  }
}

enum Integrations {
  private struct Slots: Decodable {
    struct State: Decodable {
      struct Permits: Decodable {
        struct Holder: Decodable {}
        let max: Int
        let holders: [Holder]
      }
      let permits: Permits
    }
    let data: State
  }
  private struct Fleet: Decodable {
    struct Sim: Decodable {
      struct Memory: Decodable { let bytes: Int64 }
      let udid: String
      let memory: Memory?
      let managedDisabled: Int?
    }
    let sims: [Sim]
  }

  static func sample() -> (String?, [String: String]) {
    let decoder = JSONDecoder()
    let slots = Command.run(["status", "--json"], tool: "xcslot")
      .flatMap { try? decoder.decode(Slots.self, from: $0).data.permits }
    let args = FileManager.default.fileExists(atPath: Source.bitrigPath) ? ["--set", Source.bitrigPath] : []
    let fleet = Command.run(args + ["top", "--json"], tool: "simslim", timeout: 30)
      .flatMap { try? decoder.decode(Fleet.self, from: $0) }
    var metrics = [String: String]()
    for item in fleet?.sims ?? [] {
      if let bytes = item.memory?.bytes {
        metrics[item.udid] = ByteCountFormatter.string(fromByteCount: bytes, countStyle: .memory)
          + " RAM · \(item.managedDisabled ?? 0) disabled"
      }
    }
    return (slots.map { "\($0.holders.count)/\($0.max) build slots" }, metrics)
  }
}
