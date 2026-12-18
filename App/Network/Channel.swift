import Foundation
import Network

@MainActor @Observable final class Channel {
  private var listener: NWListener?
  private var connection: NWConnection?
  private var keys: StreamKeys?
  private var sequence: UInt64 = 0
  @ObservationIgnored private var inFlight = 0
  @ObservationIgnored private var busy = false
  @ObservationIgnored private var pending: Snapshot?
  @ObservationIgnored private var sentCatalog: Snapshot?
  @ObservationIgnored private var commandIndex: UInt64 = 0
  @ObservationIgnored var onShutdown: ((Device) -> Void)?
  private(set) var allowsShutdown = false
  @ObservationIgnored var onFrames: (([String: Data], Set<String>) -> Void)?
  @ObservationIgnored var onReady: (() -> Void)?

  private static func parameters() -> NWParameters {
    let tcp = NWProtocolTCP.Options()
    tcp.noDelay = true
    tcp.enableKeepalive = true
    tcp.keepaliveIdle = 8
    tcp.keepaliveInterval = 3
    tcp.keepaliveCount = 3
    return NWParameters(tls: nil, tcp: tcp)
  }
  private var deadline: Task<Void, Never>?
  private(set) var joining = false
  private(set) var status = ""
  private(set) var remote: Snapshot?
  private(set) var code = ""
  private(set) var port: NWEndpoint.Port?
  private(set) var hosting = false
  private let storage: PairStorage?
  private var trusted: TrustedPair?
  private var retry: Task<Void, Never>?
  private var attempt = 0
  private var requestedPort = Discovery.port
  private var advertise = true
  private var manualAddress: String?
  private var manualPort = Discovery.port
  @ObservationIgnored private var lastProgress = ContinuousClock.now
  var paired: Bool { trusted != nil }
  var savedShutdown: Bool { trusted?.allowsShutdown == true }
  var pairedHost: Bool { trusted?.hosting == true }

  init(storage: PairStorage? = nil) {
    self.storage = storage
  }

  func restore() {
    guard !joining, !hosting, let storage else { return }
    do {
      trusted = try storage.load()
      if storage.active { resume() }
    } catch { status = "Unlock Keychain and choose Repair Connection." }
  }

  func resume() {
    guard let trusted else { return }
    suspend()
    storage?.active = true
    if trusted.hosting {
      if let savedPort = NWEndpoint.Port(rawValue: trusted.port) { requestedPort = savedPort }
      hosting = true
      allowsShutdown = trusted.allowsShutdown
      listen()
    } else {
      joining = true
      reconnect()
    }
  }

  func repair() {
    if hosting && paired && listener != nil && port != nil {
      recover("Reconnecting…")
    } else if paired { resume() }
    else if hosting { host(on: requestedPort, advertise: advertise, allowShutdown: allowsShutdown) }
    else { restore() }
  }

  func forget() {
    stop()
    do {
      try storage?.save(nil)
      trusted = nil
      status = "Pairing removed"
    } catch { status = "Couldn’t remove pairing. Unlock Keychain and try again." }
  }

  private func remember(_ keys: StreamKeys, host: Bool) -> Bool {
    guard trusted == nil else { return true }
    let record = TrustedPair(secret: keys.resumeSecret, hosting: host,
      address: host ? nil : manualAddress, port: (host ? port ?? requestedPort : manualPort).rawValue,
      allowsShutdown: host && allowsShutdown)
    do {
      try storage?.save(record)
      trusted = record
      storage?.active = true
      return true
    } catch {
      stop("Couldn’t save pairing. Unlock Keychain and pair again.")
      return false
    }
  }
  var connected: Bool { keys != nil && (hosting || remote != nil) }

  func stop(_ message: String = "") {
    storage?.active = false
    suspend()
    status = message
  }

  func suspend() {
    retry?.cancel()
    retry = nil
    attempt = 0
    listener?.cancel()
    listener = nil
    joining = false
    hosting = false
    resetPeer()
    allowsShutdown = false
    code = ""
    port = nil
    status = ""
  }

  private func resetPeer() {
    deadline?.cancel()
    connection?.cancel()
    connection = nil
    keys = nil
    remote = nil
    busy = false
    inFlight = 0
    pending = nil
    sentCatalog = nil
    commandIndex = 0
  }

  private func recover(_ message: String) {
    resetPeer()
    if hosting && listener != nil {
      status = paired ? "Waiting for paired viewer" : message
      return
    }
    guard hosting || (joining && paired) else { stop(message); return }
    status = message + " Retrying…"
    retry?.cancel()
    let delay = min(1 << min(attempt, 4), 15)
    attempt += 1
    retry = Task { [weak self] in
      do { try await Task.sleep(for: .seconds(delay)) } catch { return }
      guard let self else { return }
      if self.hosting { self.listen() }
      else if self.joining { self.reconnect() }
    }
  }

  private func reconnect() {
    guard let trusted, !trusted.hosting else { return }
    status = "Reconnecting to paired Mac…"
    attach(NWConnection(to: trusted.endpoint(attempt: attempt), using: Self.parameters()),
           pin: trusted.secret.base64EncodedString(), host: false)
  }

  func host(on requested: NWEndpoint.Port = Discovery.port, advertise: Bool = true, allowShutdown: Bool = false) {
    if var record = trusted {
      guard record.hosting else { return }
      record.allowsShutdown = allowShutdown
      do { try storage?.save(record) }
      catch { status = "Unlock Keychain to change sharing permissions."; return }
      trusted = record
      resume()
      return
    }
    stop()
    requestedPort = requested
    self.advertise = advertise
    hosting = true
    allowsShutdown = allowShutdown
    listen()
  }

  private func listen() {
    do {
      // Listen on every LAN interface, including Wi-Fi and Ethernet.
      let parameters = Self.parameters()
      parameters.acceptLocalOnly = true
      parameters.allowLocalEndpointReuse = true
      let server = try NWListener(using: parameters, on: requestedPort)
      listener = server
      status = "Starting…"
      if advertise {
        server.service = .init(name: trusted?.serviceName ?? Host.current().localizedName, type: Discovery.service)
      }
      server.stateUpdateHandler = { [weak self, weak server] state in
        MainActor.assumeIsolated {
          guard let self, let server, self.listener === server else { return }
          switch state {
          case .ready:
            guard let port = server.port, port != .any else { self.stop("No port available"); return }
            self.port = port
            if self.paired {
              self.status = self.connected ? "Sharing all screens" : "Waiting for paired viewer"
            } else if self.code.isEmpty && self.connection == nil {
              self.code = String(format: "%04d", Int.random(in: 0...9999))
              self.status = "Waiting for viewer"
            }
          case .failed(let error):
            server.cancel()
            self.listener = nil
            self.port = nil
            self.recover(Self.explain(error))
          case .waiting(let error):
            if case .posix(.EADDRINUSE) = error {
              server.cancel()
              self.listener = nil
              self.port = nil
              self.recover(Self.explain(error))
            } else { self.status = Self.explain(error) }
          default: break
          }
        }
      }
      server.newConnectionHandler = { [weak self, weak server] peer in
        MainActor.assumeIsolated {
          guard let self, let server, self.listener === server, self.connection == nil,
                self.paired || !self.code.isEmpty else { peer.cancel(); return }
          self.attach(peer, pin: self.trusted?.secret.base64EncodedString() ?? self.code, host: true)
        }
      }
      server.start(queue: .main)
    } catch { recover(error.localizedDescription) }
  }

  func join(_ pin: String, at endpoint: NWEndpoint) {
    guard !paired else { resume(); return }
    stop()
    manualAddress = nil
    if case .hostPort(let address, let port) = endpoint {
      manualAddress = String(describing: address)
      manualPort = port
    }
    guard Pairing.valid(pin) else { status = "Enter the four-digit PIN."; return }
    joining = true
    status = "Connecting…"
    attach(NWConnection(to: endpoint, using: Self.parameters()), pin: pin, host: false)
  }

  static func explain(_ error: NWError, denied: Bool = false) -> String {
    if denied { return "Allow Simwatch in System Settings → Privacy & Security → Local Network on this Mac." }
    switch error {
    case .posix(.ENETDOWN), .posix(.ENETUNREACH), .posix(.EHOSTUNREACH):
      return "No network path. Check Wi-Fi or Ethernet, allow Local Network on both Macs, then try the host’s LAN address."
    case .posix(.EADDRINUSE): return "Port 48172 is busy. Close other copies of Simwatch and try again."
    case .posix(.ECONNREFUSED): return "Check that the host is sharing and its firewall allows Simwatch."
    default: return error.localizedDescription
    }
  }

  // Bound a single stalled socket, never the lifetime of a trusted pairing.
  private func attach(_ peer: NWConnection, pin: String, host: Bool) {
    connection = peer
    sequence = 0
    lastProgress = .now
    deadline = Task { [weak self, weak peer] in
      while !Task.isCancelled {
        do { try await Task.sleep(for: .seconds(4)) } catch { return }
        guard let self, let peer, self.connection === peer else { return }
        let idle = self.lastProgress.duration(to: .now)
        if host, self.keys != nil, self.inFlight == 0 {
          // A static display should stay connected even without a capture loop.
          if idle > .seconds(4), let catalog = self.sentCatalog { self.publish(catalog) }
          continue
        }
        if idle > .seconds(16) {
          self.recover("No response from the other Mac.")
          return
        }
      }
    }
    peer.stateUpdateHandler = { [weak self, weak peer] state in
      MainActor.assumeIsolated {
        guard let self, let peer, self.connection === peer else { return }
        let denied = peer.currentPath?.unsatisfiedReason == .localNetworkDenied
        switch state {
        case .ready:
          self.status = "Pairing…"
          self.pair(peer, pin: pin, host: host)
        case .failed(let error): self.recover(Self.explain(error, denied: denied))
        case .waiting(let error):
          if self.keys != nil { self.recover(Self.explain(error, denied: denied)) }
          else { self.status = Self.explain(error, denied: denied) }
        case .cancelled: self.recover("Disconnected.")
        default: break
        }
      }
    }
    peer.start(queue: .main)
  }

  private func pair(_ peer: NWConnection, pin: String, host: Bool) {
    let pairing = Pairing()
    if host {
      peer.send(content: pairing.publicKey, completion: .contentProcessed { _ in })
      read(64) { data in
        guard let keys = try? pairing.derive(peer: data.prefix(32), pin: pin, host: true),
              keys.accepts(data.suffix(32)) else {
          if self.paired { self.recover("Unrecognised viewer.") }
          else { self.stop("Incorrect PIN. Start sharing again for a new PIN.") }
          return
        }
        guard self.remember(keys, host: true) else { return }
        peer.send(content: keys.hostProof, completion: .contentProcessed { _ in })
        self.attempt = 0
        self.lastProgress = .now
        self.keys = keys
        self.code = ""
        self.status = "Sharing all screens"
        if self.advertise && self.listener?.service?.name != self.trusted?.serviceName {
          self.listener?.service = .init(name: self.trusted?.serviceName, type: Discovery.service)
        }
        self.readReceipt()
        self.onReady?()
      }
    } else {
      read(32) { data in
        guard let keys = try? pairing.derive(peer: data, pin: pin, host: false) else {
          self.recover("Invalid host response.")
          return
        }
        peer.send(content: pairing.publicKey + keys.proof, completion: .contentProcessed { _ in })
        self.read(32) { proof in
          guard keys.acceptsHost(proof) else { self.recover("Host authentication failed."); return }
          guard self.remember(keys, host: false) else { return }
          self.keys = keys
          self.lastProgress = .now
          self.receive()
        }
      }
    }
  }

  func requestShutdown(_ device: Device) {
    guard let remote, remote.allowsShutdown, device.canShutdown, let keys,
          let peer = connection, remote.devices.contains(where: { $0.id == device.id }) else { return }
    let token = keys.shutdownToken(for: device, index: commandIndex)
    commandIndex += 1
    peer.send(content: Data([0x02]) + token, completion: .contentProcessed { _ in })
  }

  private func readReceipt() {
    read(1) { marker in
      switch marker.first {
      case 0x06 where self.inFlight > 0:
        self.lastProgress = .now
        self.inFlight -= 1
        self.drain()
        self.readReceipt()
      case 0x02 where self.allowsShutdown:
        self.read(32) { token in
          guard let keys = self.keys, let device = self.sentCatalog?.devices.first(where: {
            $0.canShutdown && keys.shutdownToken(for: $0, index: self.commandIndex) == token
          }) else { self.recover("Invalid shutdown request"); return }
          self.commandIndex += 1
          self.onShutdown?(device)
          self.readReceipt()
        }
      default: self.recover("Invalid viewer message")
      }
    }
  }

  private func read(_ count: Int, then: @escaping (Data) -> Void) {
    guard let peer = connection else { return }
    peer.receive(minimumIncompleteLength: count, maximumLength: count) { [weak self, weak peer] data, _, _, error in
      MainActor.assumeIsolated {
        guard let self, let peer, self.connection === peer else { return }
        guard error == nil, let data, data.count == count else {
          let pairing = self.joining && self.remote == nil
          self.recover(pairing && !self.paired ? "Pairing failed. Check the PIN and restart sharing on the host." : "Disconnected")
          return
        }
        then(data)
      }
    }
  }

  private var context: Data { withUnsafeBytes(of: sequence.bigEndian) { Data($0) } }
  private let maximum = 32 * 1024 * 1024

  // Coalesce by device while the socket is busy. A fast screen cannot
  // evict another screen’s last update, and stale frames never form a queue.
  func publish(_ local: Snapshot) {
    guard hosting, connected else { return }
    var packet = local
    packet.allowsShutdown = allowsShutdown
    if let queued = pending {
      packet.frames = queued.frames.merging(packet.frames) { _, newest in newest }
    }
    pending = packet.shared()
    drain()
  }

  private func drain() {
    guard !busy, inFlight < 2, let packet = pending, let keys, let peer = connection else { return }
    pending = nil
    busy = true
    var catalog = packet
    catalog.frames = [:]
    let update = sentCatalog == catalog ? Snapshot(frames: packet.frames, changesOnly: true) : packet
    sentCatalog = catalog
    let context = context
    Task { [weak self, weak peer] in
      let sealed = await Task.detached(priority: .userInitiated) {
        try? keys.seal(update, context: context)
      }.value
      guard let self, let peer, self.connection === peer else { return }
      guard let bytes = sealed, bytes.count <= self.maximum else {
        self.stop("Could not encode the screen update within 32 MB.")
        return
      }
      self.sequence += 1
      if self.inFlight == 0 { self.lastProgress = .now }
      self.inFlight += 1
      let header = withUnsafeBytes(of: UInt32(bytes.count).bigEndian) { Data($0) }
      peer.send(content: header + bytes, completion: .contentProcessed { [weak self, weak peer] error in
        MainActor.assumeIsolated {
          guard let self, let peer, self.connection === peer else { return }
          self.busy = false
          if error != nil { self.recover("Viewer disconnected.") }
          else { self.drain() }
        }
      })
    }
  }

  private func receive() {
    read(4) { header in
      let length = header.reduce(0) { ($0 << 8) | Int($1) }
      guard (28...self.maximum).contains(length) else { self.recover("Invalid packet"); return }
      self.read(length) { data in self.decode(data) }
    }
  }

  private func decode(_ data: Data) {
    guard let keys, let peer = connection else { return }
    let context = context
    Task { [weak self, weak peer] in
      let packet = await Task.detached(priority: .userInitiated) {
        try? keys.open(data, context: context)
      }.value
      guard let self, let peer, self.connection === peer else { return }
      guard var next = packet else { self.recover("Invalid stream"); return }
      if next.changesOnly {
        guard var catalog = self.remote else { self.recover("Missing initial inventory"); return }
        catalog.frames = next.frames
        next = catalog
      }
      let ids = Set(next.devices.map(\.id))
      guard ids.count == next.devices.count, ids.isSuperset(of: next.frames.keys) else {
        self.recover("Invalid device list")
        return
      }
      self.sequence += 1
      let frames = next.frames
      next.frames = [:]
      if self.remote != next { self.remote = next }
      self.onFrames?(frames, ids)
      peer.send(content: Data([0x06]), completion: .contentProcessed { _ in })
      if self.status != "Watching" { self.status = "Watching" }
      self.lastProgress = .now
      self.attempt = 0
      self.receive()
    }
  }
}
