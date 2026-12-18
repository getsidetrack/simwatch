import SwiftUI
import Testing
@testable import Simwatch

// Render the real card components with synthetic screens, never developer data.
struct Gallery {
  @Test @MainActor func renderCards() throws {
    let monitor = Monitor()
    let names = ["iPhone 17", "iPhone 18 Pro", "iPhone 17 Pro"]
    let owners = ["Checkout", "Onboarding", "Search"]
    let colors: [Color] = [.indigo, .teal, .orange]
    for index in names.indices {
      let symbol = ["bolt.fill", "rectangle.stack.fill", "waveform.path.ecg"][index]
      let tile = Image(systemName: symbol).font(.system(size: 38, weight: .semibold))
        .foregroundStyle(.white).frame(width: 80, height: 80).background(colors[index].gradient)
      let icon = try #require(ImageRenderer(content: tile).cgImage)
      let png = NSBitmapImageRep(cgImage: icon).representation(using: .png, properties: [:])
      var device = Device(source: [Source.xcode, .bitrig, .testing][index], udid: String(index),
        name: names[index], os: "iOS 27.3", active: true,
        claim: Claim(owner: owners[index], commit: ["36c1de2", "0ad296e", "c268bf1"][index], build: nil, expires: 0))
      device.app = AppActivity(name: ["Pace", "Ledger", "Signals"][index], bundleID: "sample.app",
        version: "2026.3", build: ["284", "119", "76"][index], running: index < 2, installed: nil, icon: png)
      if index == 2 {
        device.claim = nil
        device.app?.possibleConversation = "Trend filters"
      }
      monitor.local.devices.append(device)
      let content = VStack(alignment: .leading, spacing: 16) {
        Capsule().fill(.black).frame(width: 62, height: 15).frame(maxWidth: .infinity)
        Spacer()
        Text(["Activity", "Balance", "Trends"][index]).font(.title.bold())
        Text(["8,204", "£342", "+48%"][index]).font(.system(size: 48, weight: .bold, design: .rounded))
        HStack(alignment: .bottom, spacing: 6) {
          ForEach(0..<12) { n in
            Capsule().fill(.white.opacity(n < 9 ? 0.5 : 1))
              .frame(height: CGFloat(28 + ((n + index) * 31 % 45) + n * 6))
          }
        }
        Spacer()
        ForEach(["Today", "This week", "This month"], id: \.self) { title in
          Text(title).font(.headline).padding(12).frame(maxWidth: .infinity, alignment: .leading)
            .background(.white.opacity(0.16), in: .rect(cornerRadius: 14))
        }
        Spacer()
      }.padding(18).foregroundStyle(.white).frame(width: 270, height: 565)
        .background(LinearGradient(colors: [colors[index], .black], startPoint: .topLeading, endPoint: .bottomTrailing))
      monitor.screens[device.id] = ScreenBuffer()
      monitor.screens[device.id]?.image = ImageRenderer(content: content).nsImage
    }
    let gallery = HStack(spacing: 16) {
      ForEach(monitor.local.devices) { device in
        DeviceCard(device: device, monitor: monitor, height: 390).frame(width: 280)
      }
    }.padding(24).background(Color(nsColor: .windowBackgroundColor)).environment(\.colorScheme, .light)
    let renderer = ImageRenderer(content: gallery)
    renderer.scale = 2
    let image = try #require(renderer.cgImage)
    #expect(image.width == 1840)
    if ProcessInfo.processInfo.environment["SIMWATCH_GALLERY"] == "1" {
      let url = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appending(path: "Docs/Gallery.png")
      try NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: url)
    }
  }
}
