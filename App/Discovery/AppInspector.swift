import Foundation
import ImageIO
import UniformTypeIdentifiers

// Only the executable path and elapsed time are used. A running process is
// evidence of a launch, not a guarantee that its app has foreground focus.
enum AppInspector {
  static func runningApps(_ listing: String) -> [String: Int] {
    var result = [String: Int]()
    for line in listing.split(separator: "\n") where line.contains("/Containers/Bundle/Application/") {
      let fields = line.split(maxSplits: 1, whereSeparator: \.isWhitespace)
      guard fields.count == 2 else { continue }
      let command = fields[1].trimmingCharacters(in: .whitespaces)
      let directory = (command as NSString).deletingLastPathComponent
      guard directory.hasSuffix(".app") else { continue }
      let elapsed = fields[0].split(separator: "-")
      let days = elapsed.count == 2 ? Int(elapsed[0]) ?? 0 : 0
      let seconds = elapsed.last?.split(separator: ":").reduce(0) { $0 * 60 + (Int($1) ?? 0) } ?? 0
      result[command] = days * 86400 + seconds
    }
    return result
  }

  static func inspect(_ devices: [Device]) -> [String: AppActivity] {
    let listing = Command.run(["-ww", "-axo", "etime=,comm="], tool: "ps") ?? Data()
    let running = runningApps(String(decoding: listing, as: UTF8.self))
    var results = [String: AppActivity]()
    for device in devices where device.active && device.source != .hardware {
      guard UUID(uuidString: device.udid) != nil else { continue }
      let directory: String
      switch device.source {
      case .xcode: directory = "Developer/CoreSimulator/Devices"
      case .bitrig: directory = "Bitrig/Simulators"
      case .testing: directory = "Developer/XCTestDevices"
      case .hardware: continue
      }
      let root = URL.homeDirectory.appending(path: "Library/\(directory)/\(device.udid)/data/Containers/Bundle/Application")
      results[device.id] = latest(root, running: running)
    }
    return results
  }

  static func children(_ root: URL) -> [URL] {
    let items = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: [.isSymbolicLinkKey],
                                                            options: [.skipsHiddenFiles])) ?? []
    return items.filter { (try? $0.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == false }
  }

  static func latest(_ root: URL, running: [String: Int]) -> AppActivity? {
    var candidates: [(url: URL, info: [String: Any], age: Int, date: Date)] = []
    for folder in children(root) where UUID(uuidString: folder.lastPathComponent) != nil {
      for app in children(folder) where app.pathExtension == "app" {
        guard let info = plist(app), let executable = info["CFBundleExecutable"] as? String,
              !executable.contains("/"), info["CFBundleIdentifier"] is String else { continue }
        let age = running[app.appending(path: executable).path] ?? Int.max
        let date = (try? folder.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast
        candidates.append((app, info, age, date))
      }
    }
    guard let best = candidates.min(by: { $0.age == $1.age ? $0.date > $1.date : $0.age < $1.age }) else { return nil }
    let info = best.info
    let name = (info["CFBundleDisplayName"] ?? info["CFBundleName"]) as? String
    var result = AppActivity(name: name ?? best.url.deletingPathExtension().lastPathComponent,
      bundleID: info["CFBundleIdentifier"] as? String ?? "",
      version: info["CFBundleShortVersionString"] as? String ?? "",
      build: info["CFBundleVersion"] as? String ?? "", running: best.age != Int.max,
      installed: best.date == .distantPast ? nil : best.date, icon: icon(best.url, info))
    BitrigBuild.match(&result, app: best.url, executable: info["CFBundleExecutable"] as? String ?? "")
    return result
  }

  static func plist(_ app: URL) -> [String: Any]? {
    guard let bytes = try? Data(contentsOf: app.appending(path: "Info.plist")) else { return nil }
    return try? PropertyListSerialization.propertyList(from: bytes, format: nil) as? [String: Any]
  }

  private static func icon(_ app: URL, _ info: [String: Any]) -> Data? {
    let icons = info["CFBundleIcons"] as? [String: Any]
    let primary = icons?["CFBundlePrimaryIcon"] as? [String: Any]
    let names = primary?["CFBundleIconFiles"] as? [String] ?? []
    let files = children(app).filter { file in
      let stem = file.deletingPathExtension().lastPathComponent
      return file.pathExtension == "png" && (stem.hasPrefix("AppIcon") || names.contains { stem.hasPrefix($0) })
    }
    for file in files.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
      let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                     kCGImageSourceThumbnailMaxPixelSize: 80]
      let bytes = NSMutableData()
      guard let source = CGImageSourceCreateWithURL(file as CFURL, nil),
            let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
            let dest = CGImageDestinationCreateWithData(bytes, UTType.png.identifier as CFString, 1, nil) else { continue }
      CGImageDestinationAddImage(dest, image, nil)
      if CGImageDestinationFinalize(dest) { return bytes as Data }
    }
    return nil
  }
}
