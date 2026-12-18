import Foundation

enum Command {
  static func run(_ args: [String], tool: String = "xcrun", timeout: Double = 12) -> Data? {
    let process = Process()
    let paths = ["/usr/bin", "/bin", "/opt/homebrew/bin", "/usr/local/bin"]
    guard let path = paths.map({ $0 + "/" + tool }).first(where: FileManager.default.isExecutableFile) else { return nil }
    process.executableURL = URL(fileURLWithPath: path)
    process.arguments = args
    var env = ProcessInfo.processInfo.environment
    env["PATH"] = paths.joined(separator: ":") + ":/bin:/usr/sbin:/sbin"
    process.environment = env
    let pipe = Pipe()
    process.standardOutput = pipe
    process.standardError = FileHandle.nullDevice
    do { try process.run() } catch { return nil }
    DispatchQueue.global().asyncAfter(deadline: .now() + timeout) {
      if process.isRunning { process.terminate() }
    }
    let output = pipe.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    return process.terminationStatus == 0 ? output : nil
  }
}
