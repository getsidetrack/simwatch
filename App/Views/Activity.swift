import SwiftUI

struct ActivityIcon: View {
  let activity: AppActivity?
  let size: CGFloat

  var body: some View {
    Group {
      if let data = activity?.icon, let image = NSImage(data: data) {
        Image(nsImage: image).resizable().scaledToFit()
      } else {
        Image(systemName: activity == nil ? "app.dashed" : "app.fill")
          .font(.system(size: size * 0.56)).foregroundStyle(.secondary)
          .frame(width: size, height: size).background(.quaternary)
      }
    }
    .frame(width: size, height: size)
    .clipShape(.rect(cornerRadius: size * 0.225))
    .overlay(RoundedRectangle(cornerRadius: size * 0.225).strokeBorder(.secondary.opacity(0.16)))
    .accessibilityHidden(true)
  }
}

struct ActivitySummary: View {
  let device: Device
  var expanded = false

  var body: some View {
    HStack(spacing: 10) {
      ActivityIcon(activity: device.app, size: expanded ? 44 : 35)
      VStack(alignment: .leading, spacing: 3) {
        Text(device.app?.name ?? (device.source == .hardware ? "Physical device" : "No app detected"))
          .font(expanded ? .title3.bold() : .headline).lineLimit(expanded ? 2 : 1)
        if let app = device.app {
          HStack(spacing: 4) {
            Image(systemName: app.running ? "play.fill" : "clock").imageScale(.small)
            Text(app.running ? "Running" : "Last install")
            if !app.build.isEmpty { Text("·  Build \(app.build)").monospacedDigit() }
          }.font(.caption).foregroundStyle(.secondary).lineLimit(1)
        } else {
          Text(device.os).font(.caption).foregroundStyle(.secondary)
        }
      }
      Spacer(minLength: 0)
      if !expanded, device.app != nil {
        Text(device.os).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }
}

struct SessionLine: View {
  let device: Device
  var body: some View {
    HStack(spacing: 6) {
      if let claim = device.claim {
        Image(systemName: "person.fill").foregroundStyle(.indigo)
        Text(claim.activity.map { claim.owner + " · " + $0 } ?? claim.owner).fontWeight(.medium)
        Spacer(minLength: 0)
        if let revision = claim.commit, !revision.isEmpty {
          Text(revision.prefix(7)).monospaced().foregroundStyle(.secondary)
        }
      } else if let title = device.app?.possibleConversation {
        Image(systemName: "bubble.left.fill").foregroundStyle(.secondary)
        Text("Possible · \(title)")
        Spacer(minLength: 0)
      } else {
        Image(systemName: "person.crop.circle")
        Text("Unassigned")
        Spacer(minLength: 0)
        Text(device.udid.prefix(8)).monospaced()
      }
    }
    .font(.caption).lineLimit(1)
    .foregroundStyle(device.claim == nil ? Color.secondary : .primary)
    .help(device.claim?.owner ?? device.app?.possibleConversation ?? "No active agent claim")
  }
}

struct SimulatorMenu: View {
  let device: Device
  let monitor: Monitor

  var body: some View {
    if device.canShutdown {
      Button("Shut Down Simulator…", systemImage: "power", role: .destructive) {
        monitor.shutdownTarget = device
      }
      .disabled(monitor.shuttingDown.contains(device.id) || monitor.channel.remote?.allowsShutdown == false)
    }
    Button("Copy Identifier") {
      NSPasteboard.general.clearContents()
      NSPasteboard.general.setString(device.udid, forType: .string)
    }
  }
}
