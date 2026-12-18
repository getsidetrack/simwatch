import AppKit
import Observation
import ImageIO

// Each SwiftUI screen observes its own image. At most one decode and one
// replacement are retained, even when a viewer falls behind.
@MainActor @Observable final class ScreenBuffer {
  var image: NSImage?
  @ObservationIgnored private var pending: Data?
  @ObservationIgnored private var decoding = false
  @ObservationIgnored private var generation = 0

  func submit(_ bytes: Data) {
    if bytes.isEmpty {
      generation += 1
      pending = nil
      image = nil
      return
    }
    pending = bytes
    guard !decoding else { return }
    decoding = true
    Task {
      while let data = pending {
        pending = nil
        let version = generation
        let decoded = await Task.detached(priority: .userInitiated) { () -> CGImage? in
          guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
          return CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
        }.value
        if version == generation, let decoded {
          image = NSImage(cgImage: decoded, size: .zero)
        }
      }
      decoding = false
    }
  }
}
