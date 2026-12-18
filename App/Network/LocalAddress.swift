import Foundation
import Network

struct LocalAddress: Hashable {
  let name: String
  let ip: IPv4Address

  static func allowed(_ address: IPv4Address) -> Bool {
    let bytes = Array(address.rawValue)
    return bytes[0] == 10 || (bytes[0] == 172 && (16...31).contains(bytes[1]))
      || (bytes[0] == 192 && bytes[1] == 168) || (bytes[0] == 169 && bytes[1] == 254)
      || address == .loopback
  }

  static func interfaces() -> [Self] {
    var list: UnsafeMutablePointer<ifaddrs>?
    guard getifaddrs(&list) == 0, let first = list else { return [] }
    defer { freeifaddrs(first) }
    var result = [Self]()
    for pointer in sequence(first: first, next: { $0.pointee.ifa_next }) {
      let entry = pointer.pointee
      let name = String(cString: entry.ifa_name)
      guard name.hasPrefix("en") || name.hasPrefix("bridge"),
            entry.ifa_flags & UInt32(IFF_UP) != 0,
            let addr = entry.ifa_addr, addr.pointee.sa_family == AF_INET else { continue }
      var raw = addr.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { $0.pointee.sin_addr }
      if let ip = IPv4Address(Data(bytes: &raw, count: 4)), allowed(ip) {
        result.append(Self(name: name, ip: ip))
      }
    }
    return result.sorted { $0.name.hasPrefix("en") && !$1.name.hasPrefix("en") }
  }
}
