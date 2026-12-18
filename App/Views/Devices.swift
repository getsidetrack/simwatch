import SwiftUI

struct DeviceCard: View {
  let device: Device
  let monitor: Monitor
  let height: CGFloat
  @State private var hovering = false

  var body: some View {
    VStack(spacing: 0) {
      HStack(spacing: 7) {
        Circle().fill(.green).frame(width: 7, height: 7).accessibilityLabel("Online")
        Text(device.name).font(.headline).lineLimit(1)
        Spacer(minLength: 0)
        Text(device.source.rawValue).font(.caption2.weight(.semibold))
          .foregroundStyle(device.source == .bitrig ? Color.purple : .indigo)
          .padding(.horizontal, 8).padding(.vertical, 4)
          .background((device.source == .bitrig ? Color.purple : .indigo).opacity(0.09), in: .capsule)
          .lineLimit(1)
      }.padding(.horizontal, 13).frame(height: 44)
      Screen(device: device, monitor: monitor).frame(height: height)
        .overlay(alignment: .topTrailing) {
          if hovering {
            Image(systemName: "arrow.up.left.and.arrow.down.right").foregroundStyle(.secondary)
              .padding(6).background(.regularMaterial, in: .circle).padding(6)
          }
        }
      VStack(spacing: 10) {
        ActivitySummary(device: device)
        Divider()
        SessionLine(device: device)
      }.padding(13)
    }
    .background(.background, in: .rect(cornerRadius: 16))
    .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(hovering ? Color.accentColor : .secondary.opacity(0.22), lineWidth: hovering ? 2 : 1))
    .contentShape(.rect(cornerRadius: 16))
    .onHover { hovering = $0 }
  }
}

struct Screen: View {
  let device: Device
  let monitor: Monitor
  var body: some View {
    ZStack {
      Rectangle().fill(.indigo.opacity(0.055))
      Canvas { context, size in
        for y in stride(from: 8.0, to: size.height, by: 16) {
          for x in stride(from: 8.0, to: size.width, by: 16) {
            context.fill(Path(ellipseIn: CGRect(x: x, y: y, width: 1.5, height: 1.5)), with: .color(.secondary.opacity(0.18)))
          }
        }
      }
      if !device.active {
        Label("Offline", systemImage: "moon.fill")
      } else if device.source == .hardware && monitor.channel.remote == nil && !monitor.channel.hosting && !monitor.physical.contains(device.id) {
        Label("Capture off", systemImage: "lock.fill")
      } else if let image = monitor.screens[device.id]?.image {
        Image(nsImage: image).resizable().scaledToFit()
          .clipShape(.rect(cornerRadius: 18))
          .padding(4).background(.black, in: .rect(cornerRadius: 22))
          .overlay(RoundedRectangle(cornerRadius: 22).stroke(.gray, lineWidth: 1))
          .shadow(color: .black.opacity(0.22), radius: 9, y: 6)
          .padding(20).accessibilityLabel("\(device.name) screen")
      } else {
        Label("Waiting for screen", systemImage: "display").foregroundStyle(.secondary)
      }
    }
  }
}

struct DeviceDetail: View {
  let device: Device
  let monitor: Monitor
  var body: some View {
    HStack(spacing: 0) {
      Screen(device: device, monitor: monitor)
      Divider()
      ScrollView {
        VStack(alignment: .leading, spacing: 18) {
          ActivitySummary(device: device, expanded: true)
          if let app = device.app {
            field("Bundle", app.bundleID)
            if !app.versionLabel.isEmpty { field("Version", app.versionLabel) }
            if let date = app.installed { field("Installed", date.formatted(date: .abbreviated, time: .shortened)) }
            if let project = app.project { field("Matching Bitrig build", project) }
          }
          Divider()
          Text("Session").font(.title3.bold())
          if let claim = device.claim {
            field("Agent", claim.owner)
            if let activity = claim.activity { field("Activity", activity) }
            if let session = claim.session { field("Session", session) }
            if let id = claim.conversation { conversation(id, title: "Bitrig conversation") }
            if let commit = claim.commit, !commit.isEmpty { field("Commit", commit) }
            if let build = claim.build { field("Build label", build) }
          } else if let title = device.app?.possibleConversation, let id = device.app?.conversationID {
            field("Possible conversation", title)
            conversation(id, title: "Conversation ID")
            Text("Inferred from a matching build. No agent has claimed this simulator.").font(.caption).foregroundStyle(.secondary)
          } else {
            Text("No active claim").foregroundStyle(.secondary)
          }
          Divider()
          Text("Device").font(.title3.bold())
          field("Source", device.source.rawValue)
          field("Identifier", device.udid)
          if monitor.channel.remote == nil {
            if device.duo {
              Toggle("Inner display", isOn: membership(\.inner))
              Text("Choose the display active in Simulator.").foregroundStyle(.secondary)
            }
            if device.source == .hardware && device.active && !monitor.channel.hosting {
              Toggle("Capture screen", isOn: membership(\.physical))
            }
          }
          if let metrics = monitor.snapshot.metrics[device.id] { field("SimSlim", metrics) }
        }.frame(maxWidth: .infinity, alignment: .leading).padding(20)
      }.frame(width: 256)
    }
  }

  @ViewBuilder private func conversation(_ id: String, title: String) -> some View {
    field(title, id)
    if monitor.channel.remote == nil, UUID(uuidString: id) != nil, let url = URL(string: "bitrig://conversation/" + id) {
      Link("Open in Bitrig", destination: url)
    }
  }

  private func membership(_ path: ReferenceWritableKeyPath<Monitor, Set<String>>) -> Binding<Bool> {
    Binding(get: { monitor[keyPath: path].contains(device.id) }, set: { enabled in
      if enabled { monitor[keyPath: path].insert(device.id) }
      else { monitor[keyPath: path].remove(device.id) }
      monitor.clear(device.id)
    })
  }

  private func field(_ label: String, _ value: String) -> some View {
    VStack(alignment: .leading, spacing: 4) {
      Text(label).font(.caption).foregroundStyle(.secondary)
      Text(value).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
    }
  }
}
