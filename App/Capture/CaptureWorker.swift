import Foundation

struct CaptureWorker {
  let device: Device
  let inner: Bool
  let fps: Int

  // Each screen has its own cadence. A slow Device Hub screenshot cannot
  // hold up another simulator. Sleep only for the unused part of a frame.
  func run(deliver: @escaping @MainActor (Data) -> Void) async {
    let clock = ContinuousClock()
    let period = Duration.seconds(1) / fps
    var display: LiveDisplay?
    var retry = clock.now
    var last: Data?
    while !Task.isCancelled {
      let start = clock.now
      if device.source != .hardware && display == nil && start >= retry {
        display = LiveDisplay(device, inner: inner)
        retry = start + .seconds(8)
      }
      let sample = autoreleasepool { display?.sample() ?? .unavailable }
      var delay = period
      switch sample {
      case .frame(let bytes):
        if bytes != last {
          last = bytes
          await deliver(bytes)
        }
      case .unchanged: break
      case .unavailable:
        display = nil
        let data = AppleDevices(source: device.source).capture(device, inner: inner)
        if data != last {
          last = data
          await deliver(data ?? Data())
        }
        delay = clock.now - start + .milliseconds(250)
      }
      do { try await clock.sleep(until: start + delay) } catch { break }
    }
  }
}
