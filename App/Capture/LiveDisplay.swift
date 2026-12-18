import CoreImage
import Foundation
import IOSurface

// Confined to one capture worker per device. CIContext supports concurrent use.
final class LiveDisplay {
  private static let renderer = CIContext(options: [.cacheIntermediates: false])
  private static let color = CGColorSpace(name: CGColorSpace.sRGB)!
  private static let developer: String? = {
    guard let data = Command.run(["-p"], tool: "xcode-select") else { return nil }
    return String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
  }()

  private let display: SWDisplay
  private var previous: (id: UInt32, seed: UInt32)?
  private var lastRefresh = ContinuousClock.now

  init?(_ device: Device, inner: Bool) {
    let path: String
    switch device.source {
    case .xcode: path = NSHomeDirectory() + "/Library/Developer/CoreSimulator/Devices"
    case .testing: path = NSHomeDirectory() + "/Library/Developer/XCTestDevices"
    case .bitrig: path = Source.bitrigPath
    case .hardware: return nil
    }
    guard let developer = Self.developer,
          let display = SWDisplay.openDevice(device.udid, set: path, developer: developer,
                                             screen: device.duo && inner ? 3 : 1) else { return nil }
    self.display = display
  }

  enum Sample {
    case frame(Data), unchanged, unavailable
  }

  func sample(force: Bool = false) -> Sample {
    guard let surface = display.surface() else { return .unavailable }
    let current = (IOSurfaceGetID(surface), IOSurfaceGetSeed(surface))
    let now = ContinuousClock.now
    if !force, let previous, previous == current, now - lastRefresh < .seconds(1) { return .unchanged }
    let image = CIImage(ioSurface: surface)
    let ratio = min(1, 1440 / max(image.extent.width, image.extent.height))
    let scaled = image.transformed(by: CGAffineTransform(scaleX: ratio, y: ratio))
    let quality = CIImageRepresentationOption(rawValue: kCGImageDestinationLossyCompressionQuality as String)
    guard let data = Self.renderer.jpegRepresentation(of: scaled, colorSpace: Self.color,
                                                      options: [quality: 0.68]) else { return .unavailable }
    previous = current
    lastRefresh = now
    return .frame(data)
  }
}
