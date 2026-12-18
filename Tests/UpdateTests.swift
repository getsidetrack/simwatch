import CryptoKit
import Foundation
import Testing
@testable import Simwatch

struct UpdateTests {
  private func release(_ version: String, draft: Bool = false, testing: Bool = false) -> Release {
    let asset = Release.Asset(id: 1, name: "Simwatch-\(version).zip",
      digest: "sha256:ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad", size: 3)
    return Release(tag_name: "v" + version, draft: draft, prerelease: testing, assets: [asset])
  }

  @Test func checksNumericVersionAndChannel() {
    let choices = [release("2026.9"), release("2026.10"), release("2026.11", draft: true),
                   release("2027.1", testing: true), release("2027.2-dev"), release("2027.03")]
    #expect(Release.latest(in: choices, after: "2026.8", testing: false)?.version == "2026.10")
    #expect(Release.latest(in: choices, after: "2026.10", testing: false) == nil)
    #expect(Release.latest(in: choices, after: "2026.10", testing: true)?.version == "2027.1")
    #expect(Release.latest(in: choices, after: "2028.1", testing: true) == nil)
  }

  @Test func detectsAlteredBytes() throws {
    let item = release("2026.4")
    try item.verify(Data("abc".utf8))
    #expect(throws: UpdateError.self) { try item.verify(Data("abd".utf8)) }
    #expect(throws: UpdateError.self) { try item.verify(Data()) }
  }

  @Test func replacementPreservesPreviousBundle() throws {
    let fm = FileManager.default
    let directory = fm.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? fm.removeItem(at: directory) }
    let current = directory.appending(path: "Simwatch.app")
    let staged = directory.appending(path: "new/Simwatch.app")
    for url in [current, staged] { try fm.createDirectory(at: url, withIntermediateDirectories: true) }
    try Data([0]).write(to: current.appending(path: "version"))
    try Data([1]).write(to: staged.appending(path: "version"))
    let backup = try UpdateInstaller.replace(current, with: staged)
    #expect(try Data(contentsOf: current.appending(path: "version")) == Data([1]))
    #expect(try Data(contentsOf: backup.appending(path: "version")) == Data([0]))
    _ = try fm.replaceItemAt(current, withItemAt: backup, options: .usingNewMetadataOnly)
    #expect(try Data(contentsOf: current.appending(path: "version")) == Data([0]))
  }

  @Test(.enabled(if: ProcessInfo.processInfo.environment["SIMWATCH_SIGNED_ZIP"] != nil))
  func localReleaseSignatures() throws {
    let env = ProcessInfo.processInfo.environment
    let version = try #require(env["SIMWATCH_VERSION"])
    for key in ["SIMWATCH_SIGNED_ZIP", "SIMWATCH_ADHOC_ZIP"] {
      let archive = URL(filePath: try #require(env[key]))
      let bytes = try Data(contentsOf: archive)
      let hash = SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
      let release = Release(tag_name: "v" + version, draft: false, prerelease: true, assets: [
        .init(id: 1, name: "Simwatch-\(version).zip", digest: "sha256:" + hash, size: bytes.count)
      ])
      let current = FileManager.default.temporaryDirectory.appending(path: "Simwatch.app")
      do {
        let staged = try UpdateInstaller.stage(bytes, release: release, current: current)
        defer { try? FileManager.default.removeItem(at: staged.deletingLastPathComponent()) }
        #expect(key == "SIMWATCH_SIGNED_ZIP")
        #expect(FileManager.default.isExecutableFile(atPath: staged.appending(path: "Contents/MacOS/Simwatch").path))
      } catch let failure as UpdateError {
        #expect(key == "SIMWATCH_ADHOC_ZIP")
        #expect(failure.localizedDescription.contains("signature"))
      }
    }
  }
}
