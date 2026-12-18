import AppKit

enum UpdateInstaller {
  // Pin the project owner independently of GitHub credentials or asset names.
  private static let requirement = #"anchor apple generic and identifier "app.sidetrack.Simwatch" and certificate leaf[subject.OU] = "FJ8D4G44S8""#

  static func validate(_ app: URL, version: String, testing: Bool) throws {
    let manager = FileManager.default
    guard app.lastPathComponent == "Simwatch.app",
          (try app.resourceValues(forKeys: [.isSymbolicLinkKey])).isSymbolicLink == false,
          let info = AppInspector.plist(app.appending(path: "Contents")),
          info["CFBundleIdentifier"] as? String == "app.sidetrack.Simwatch",
          info["CFBundleShortVersionString"] as? String == version,
          info["CFBundleExecutable"] as? String == "Simwatch",
          manager.isExecutableFile(atPath: app.appending(path: "Contents/MacOS/Simwatch").path) else {
      throw UpdateError("This download isn’t the expected version of Simwatch.")
    }
    guard Command.run(["--verify", "--strict", "--deep", "-R=" + requirement, app.path], tool: "codesign") != nil else {
      throw UpdateError("The update doesn’t have a valid Simwatch team signature. Your app hasn’t changed.")
    }
    if !testing && Command.run(["-a", "-t", "execute", app.path], tool: "spctl", timeout: 45) == nil {
      throw UpdateError("Gatekeeper couldn’t verify the release. Your app hasn’t changed.")
    }
  }

  static func stage(_ data: Data, release: Release, current: URL) throws -> URL {
    let manager = FileManager.default
    let parent = current.deletingLastPathComponent()
    guard current.pathExtension == "app", manager.isWritableFile(atPath: parent.path),
          !current.path.contains("/AppTranslocation/") else {
      throw UpdateError("Move Simwatch to a writable Applications folder, reopen it and try again.")
    }
    let folder = try manager.url(for: .itemReplacementDirectory, in: .userDomainMask,
                                 appropriateFor: current, create: true)
    do {
      try release.verify(data)
      let archive = folder.appending(path: "update.zip")
      try data.write(to: archive, options: .atomic)
      guard Command.run(["-x", "-k", archive.path, folder.path], tool: "ditto", timeout: 60) != nil else {
        throw UpdateError("Couldn’t unpack the update.")
      }
      let app = folder.appending(path: "Simwatch.app")
      try validate(app, version: release.version, testing: release.prerelease)
      return app
    } catch {
      try? manager.removeItem(at: folder)
      throw error
    }
  }

  static func replace(_ current: URL, with staged: URL) throws -> URL {
    let name = ".Simwatch-backup-" + UUID().uuidString + ".app"
    let backup = current.deletingLastPathComponent().appending(path: name)
    _ = try FileManager.default.replaceItemAt(current, withItemAt: staged, backupItemName: name,
                                            options: [.usingNewMetadataOnly, .withoutDeletingBackupItem])
    return backup
  }

  @MainActor static func install(_ release: Release) async throws {
    let current = Bundle.main.bundleURL
    let data = try await ReleaseAccess.download(release)
    let staged = try await Task.detached { try stage(data, release: release, current: current) }.value
    defer { try? FileManager.default.removeItem(at: staged.deletingLastPathComponent()) }
    let backup = try replace(current, with: staged)
    let config = NSWorkspace.OpenConfiguration()
    config.createsNewApplicationInstance = true
    do {
      _ = try await NSWorkspace.shared.openApplication(at: current, configuration: config)
    } catch {
      _ = try FileManager.default.replaceItemAt(current, withItemAt: backup, options: .usingNewMetadataOnly)
      throw UpdateError("The new version couldn’t open. Simwatch restored your previous version.")
    }
    try? FileManager.default.removeItem(at: backup)
    NSApp.terminate(nil)
  }
}
