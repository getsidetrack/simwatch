import Foundation
import ImageIO
import UniformTypeIdentifiers

protocol DeviceProvider {
  func list() -> [Device]?
  func capture(_ device: Device, inner: Bool) -> Data?
}

struct AppleDevices: DeviceProvider {
  let source: Source

  func list() -> [Device]? {
    if source == .bitrig && !FileManager.default.fileExists(atPath: Source.bitrigPath) { return [] }
    let args = source == .hardware
      ? ["devicectl", "list", "devices", "-q", "-j", "-", "--timeout", "6"]
      : ["simctl"] + source.arguments + ["list", "devices", "available", "-j"]
    guard let data = Command.run(args) else { return nil }
    return parse(data)
  }

  typealias Fields = [String: Any]
  func parse(_ data: Data) -> [Device]? {
    guard let json = try? JSONSerialization.jsonObject(with: data) as? Fields else { return nil }
    if source == .hardware {
      guard let result = json["result"] as? Fields, let items = result["devices"] as? [Fields] else { return nil }
      return items.compactMap { item in
        guard let hw = item["hardwareProperties"] as? Fields,
              hw["reality"] as? String == "physical", hw["platform"] as? String == "iOS",
              let info = item["deviceProperties"] as? Fields,
              let id = item["identifier"] as? String, let name = info["name"] as? String else { return nil }
        let link = item["connectionProperties"] as? Fields
        return Device(source: source, udid: id, name: name, os: "iOS " + (info["osVersionNumber"] as? String ?? ""),
                      active: link?["tunnelState"] as? String == "connected")
      }
    }
    guard let sets = json["devices"] as? [String: [Fields]] else { return nil }
    return sets.flatMap { runtime, entries -> [Device] in
      guard let version = runtime.components(separatedBy: ".iOS-").dropFirst().first else { return [] }
      return entries.compactMap { entry in
        guard let id = entry["udid"] as? String, let name = entry["name"] as? String else { return nil }
        return Device(source: source, udid: id, name: name, os: "iOS " + version.replacingOccurrences(of: "-", with: "."),
                      active: entry["state"] as? String == "Booted",
                      duo: (entry["deviceTypeIdentifier"] as? String)?.contains("iPhone-Duo") == true)
      }
    }
  }

  func capture(_ device: Device, inner: Bool) -> Data? {
    let hardware = source == .hardware
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    do { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false,
                                                attributes: [.posixPermissions: 0o700]) } catch { return nil }
    defer { try? FileManager.default.removeItem(at: folder) }
    let file = folder.appendingPathComponent(hardware ? "frame.png" : "frame.jpg")
    let display = device.duo ? ["--display=\(inner ? 3 : 1)"] : []
    let args = hardware
      ? ["devicectl", "device", "capture", "screenshot", "--device", device.udid, "--destination", file.path, "--timeout", "5"]
      : ["simctl"] + source.arguments + ["io", device.udid, "screenshot", "--type=jpeg"] + display + [file.path]
    guard Command.run(args, timeout: 6) != nil,
          let input = CGImageSourceCreateWithURL(file as CFURL, nil) else { return nil }
    let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                   kCGImageSourceCreateThumbnailWithTransform: true,
                                   kCGImageSourceThumbnailMaxPixelSize: 1560]
    let bytes = NSMutableData()
    guard let image = CGImageSourceCreateThumbnailAtIndex(input, 0, options as CFDictionary),
          let destination = CGImageDestinationCreateWithData(bytes, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
    CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.74] as CFDictionary)
    return CGImageDestinationFinalize(destination) ? bytes as Data : nil
  }
}
