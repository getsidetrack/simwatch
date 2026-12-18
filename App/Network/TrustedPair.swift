import Foundation
import Network
import Security
import CryptoKit

struct TrustedPair: Codable {
  let secret: Data
  let hosting: Bool
  let address: String?
  let port: UInt16
  var allowsShutdown: Bool

  // Stable across DHCP changes. No host name, PIN or credential in the advertisement.
  var serviceName: String {
    "Simwatch-" + SHA256.hash(data: secret).prefix(10).map { String(format: "%02x", $0) }.joined()
  }

  func endpoint(attempt: Int) -> NWEndpoint {
    if attempt == 0 || !attempt.isMultiple(of: 2), let address, let port = NWEndpoint.Port(rawValue: port) {
      return .hostPort(host: .init(address), port: port)
    }
    return .service(name: serviceName, type: Discovery.service, domain: "local.", interface: nil)
  }
}

protocol PairStorage {
  func load() throws -> TrustedPair?
  func save(_ pair: TrustedPair?) throws
  var active: Bool { get nonmutating set }
}

struct PairKeychain: PairStorage {
  private let account: String
  init(account: String = "trusted-mac") { self.account = account }

  private var item: [String: Any] { [
    kSecClass as String: kSecClassGenericPassword,
    kSecAttrService as String: "app.sidetrack.Simwatch.pair",
    kSecAttrAccount as String: account
  ] }
  var active: Bool {
    get { UserDefaults.standard.bool(forKey: "resumePair") }
    nonmutating set { UserDefaults.standard.set(newValue, forKey: "resumePair") }
  }

  func load() throws -> TrustedPair? {
    var query = item
    query[kSecReturnData as String] = true
    var result: CFTypeRef?
    let status = SecItemCopyMatching(query as CFDictionary, &result)
    if status == errSecItemNotFound { return nil }
    guard status == errSecSuccess, let data = result as? Data else { throw CocoaError(.fileReadNoPermission) }
    let pair = try JSONDecoder().decode(TrustedPair.self, from: data)
    guard pair.secret.count == 32 else { throw CocoaError(.fileReadCorruptFile) }
    return pair
  }

  func save(_ pair: TrustedPair?) throws {
    var status: OSStatus
    if let pair {
      let fields: [String: Any] = [
        kSecValueData as String: try JSONEncoder().encode(pair),
        kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
      ]
      status = SecItemUpdate(item as CFDictionary, fields as CFDictionary)
      if status == errSecItemNotFound {
        status = SecItemAdd(item.merging(fields) { _, new in new } as CFDictionary, nil)
      }
    } else {
      status = SecItemDelete(item as CFDictionary)
      if status == errSecItemNotFound { return }
    }
    guard status == errSecSuccess else { throw CocoaError(.fileWriteNoPermission) }
  }
}
