import CryptoKit
import Foundation

// Use a different key pair for every connection, even on the same two Macs.
// The PIN authenticates the viewer. Screen keys come from ephemeral ECDH.
struct Pairing {
  private let secret = Curve25519.KeyAgreement.PrivateKey()
  var publicKey: Data { secret.publicKey.rawRepresentation }

  static func valid(_ pin: String) -> Bool {
    pin.utf8.count == 4 && pin.utf8.allSatisfy { (48...57).contains($0) }
  }

  func derive(peer: Data, pin: String, host: Bool) throws -> StreamKeys {
    let other = try Curve25519.KeyAgreement.PublicKey(rawRepresentation: peer)
    let shared = try secret.sharedSecretFromKeyAgreement(with: other)
    let transcript = host ? publicKey + peer : peer + publicKey
    let material = shared.hkdfDerivedSymmetricKey(using: SHA256.self,
      salt: Data("Simwatch 4".utf8) + transcript, sharedInfo: Data(pin.utf8), outputByteCount: 64)
    return material.withUnsafeBytes {
      StreamKeys(auth: SymmetricKey(data: $0.prefix(32)), encryption: SymmetricKey(data: $0.suffix(32)))
    }
  }
}

struct StreamKeys {
  let auth: SymmetricKey
  let encryption: SymmetricKey
  private let label = Data("viewer".utf8)
  var resumeSecret: Data { Data(HMAC<SHA256>.authenticationCode(for: Data("resume".utf8), using: auth)) }
  var hostProof: Data { Data(HMAC<SHA256>.authenticationCode(for: Data("host".utf8), using: auth)) }
  func acceptsHost(_ data: Data) -> Bool {
    HMAC<SHA256>.isValidAuthenticationCode(data, authenticating: Data("host".utf8), using: auth)
  }
  var proof: Data { Data(HMAC<SHA256>.authenticationCode(for: label, using: auth)) }
  func accepts(_ proof: Data) -> Bool {
    HMAC<SHA256>.isValidAuthenticationCode(proof, authenticating: label, using: auth)
  }

  // The host resolves this token against its own active inventory. A
  // receiver cannot supply shell arguments or an arbitrary identifier.
  func shutdownToken(for device: Device, index: UInt64) -> Data {
    var message = Data("shutdown".utf8)
    message.append(withUnsafeBytes(of: index.bigEndian) { Data($0) })
    for field in [device.id, device.claim?.owner ?? "", device.claim?.conversation ?? ""] {
      message.append(Data(field.utf8))
      message.append(0)
    }
    return Data(HMAC<SHA256>.authenticationCode(for: message, using: auth))
  }

  func seal(_ snapshot: Snapshot, context: Data) throws -> Data {
    let data = try PropertyListEncoder().encode(snapshot)
    return try AES.GCM.seal(data, using: encryption, authenticating: context).combined!
  }

  func open(_ data: Data, context: Data) throws -> Snapshot {
    let plain = try AES.GCM.open(AES.GCM.SealedBox(combined: data), using: encryption, authenticating: context)
    return try PropertyListDecoder().decode(Snapshot.self, from: plain)
  }
}
