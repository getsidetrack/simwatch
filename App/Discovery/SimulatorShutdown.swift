import Foundation

enum SimulatorShutdown {
  static func arguments(for device: Device) -> [String]? {
    guard device.canShutdown else { return nil }
    return ["simctl"] + device.source.arguments + ["shutdown", device.udid]
  }

  static func perform(_ device: Device) -> Bool {
    guard let args = arguments(for: device),
          let current = AppleDevices(source: device.source).list()?.first(where: { $0.id == device.id }),
          current.active, current.canShutdown else { return false }
    let claim = Claim.current(current.udid)
    guard claim?.owner == device.claim?.owner,
          claim?.conversation == device.claim?.conversation else { return false }
    return Command.run(args, timeout: 30) != nil
  }
}
