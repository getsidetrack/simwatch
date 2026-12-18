import SwiftUI

struct ContentView: View {
  let monitor: Monitor
  @State private var selection: String? = "all"
  @State private var query = ""
  @State private var showSession = false
  @AppStorage("viewerOnly") private var viewerOnly = !FileManager.default.fileExists(atPath: "/Applications/Xcode.app")
  private var localEnabled: Bool { !viewerOnly && !channel.joining }
  @AppStorage("tileWidth") private var width = 268.0
  private var channel: Channel { monitor.channel }
  private var snapshot: Snapshot { channel.remote ?? (localEnabled ? monitor.local : Snapshot()) }
  private var devices: [Device] { snapshot.devices }
  private var focused: Device? { devices.first { $0.id == selection } }
  private var visible: [Device] {
    devices.filter { device in
      device.active && (query.isEmpty || [device.name, device.os, device.udid, device.source.rawValue,
        device.claim?.owner ?? "", device.claim?.commit ?? "", device.sessionTitle ?? "",
        device.app?.name ?? "", device.app?.bundleID ?? "", device.app?.project ?? "", device.claim?.conversation ?? ""].joined(separator: " ").localizedCaseInsensitiveContains(query))
    }
  }

  var body: some View {
    NavigationSplitView {
      List(selection: $selection) {
        Label("All Devices", systemImage: "square.grid.2x2.fill")
          .badge(devices.filter(\.active).count).tag("all")
        ForEach(Source.allCases, id: \.self) { source in
          let group = devices.filter { $0.source == source }
          if !group.isEmpty {
            Section(isExpanded: expansion(source)) {
              ForEach(group) { device in
                HStack(spacing: 9) {
                  Image(systemName: device.symbol).font(.title3)
                  VStack(alignment: .leading, spacing: 2) {
                    Text(device.name).lineLimit(1)
                    Text(device.claim?.owner ?? device.app?.name ?? device.os).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                  }
                  Spacer()
                  Image(systemName: device.active ? "circle.fill" : "moon.fill")
                    .font(.system(size: device.active ? 7 : 10))
                    .foregroundStyle(device.active ? Color.green : Color.secondary)
                    .accessibilityLabel(device.active ? "Online" : "Offline")
                }
                .padding(.vertical, 3).tag(device.id)
                .contextMenu { SimulatorMenu(device: device, monitor: monitor) }
              }
            } header: { Text("\(source.rawValue)  ·  \(group.count)") }
          }
        }
      }
      .listStyle(.sidebar)
      .navigationSplitViewColumnWidth(min: 195, ideal: 232, max: 330)
      .safeAreaInset(edge: .bottom) {
        Picker("Mac role", selection: $viewerOnly) {
          Text("This Mac").tag(false)
          Text("Viewer").tag(true)
        }
        .labelsHidden().pickerStyle(.segmented)
        .disabled(channel.hosting || channel.joining || channel.paired)
        .help("This Mac discovers local devices. Viewer only receives shared screens.")
        .padding(14)
      }
    } detail: {
      VStack(spacing: 0) {
        if let focused {
          DeviceDetail(device: focused, monitor: monitor)
            .contextMenu { SimulatorMenu(device: focused, monitor: monitor) }
        } else {
          wall
        }
        Divider()
        HStack(spacing: 14) {
          Label("Screen monitor", systemImage: "eye.fill")
          if let slots = snapshot.slots { Label(slots, systemImage: "hammer.fill") }
          if !snapshot.issues.isEmpty {
            Text("Unavailable · " + snapshot.issues.joined(separator: ", ")).help("Check Xcode and its selected developer directory.")
          }
          Spacer()
          if let notice = snapshot.shutdownNotice { Text(notice).lineLimit(1).help(notice) }
          else if !channel.status.isEmpty { Text(channel.status).lineLimit(1).help(channel.status) }
          if focused == nil {
            Slider(value: $width, in: 186...410) { Text("Tile size") }
              .labelsHidden().frame(width: 104)
          }
        }.font(.caption).foregroundStyle(.secondary).padding(.horizontal, 20).frame(height: 34)
      }
      .navigationTitle(focused?.name ?? "All Devices")
      .navigationSubtitle(focused?.os ?? "\(visible.count) online · \(localEnabled ? "This Mac" : "Remote Mac")")
      .toolbar {
        if focused != nil {
          ToolbarItem(placement: .navigation) {
            Button("All Devices", systemImage: "chevron.left") { selection = "all" }.keyboardShortcut("[")
          }
        }
        ToolbarItem {
          Button(channel.hosting ? "Sharing" : channel.joining ? "Disconnect" : viewerOnly ? "Connect" : "Share",
                 systemImage: "antenna.radiowaves.left.and.right") {
            if channel.joining { channel.stop() } else if viewerOnly && channel.paired { channel.resume() } else { showSession = true }
          }.labelStyle(.titleAndIcon)
        }
      }
      .searchable(text: $query, prompt: "Search devices or agents")
      .sheet(isPresented: $showSession) { SessionSheet(monitor: monitor, viewerOnly: $viewerOnly) }
    }
    .background {
      if localEnabled {
        ForEach(Source.allCases, id: \.self) { source in
          Color.clear.task { await monitor.discover(source) }
        }
        Color.clear.task { await monitor.capture() }.task { await monitor.tools() }
      }
    }
    .onChange(of: localEnabled) {
      monitor.screens.removeAll()
      monitor.local = Snapshot()
      monitor.scanning = true
      monitor.physical.removeAll()
      selection = "all"
      query = ""
    }
    .task { await monitor.stream() }
    .onChange(of: channel.remote != nil) {
      monitor.shutdownTarget = nil
      if channel.remote == nil { monitor.screens.removeAll() }
      if !channel.joining || (channel.remote != nil && focused == nil) { selection = "all" }
    }
    .alert("Shut Down Simulator?", isPresented: Binding(
      get: { monitor.shutdownTarget != nil },
      set: { if !$0 { monitor.shutdownTarget = nil } }
    ), presenting: monitor.shutdownTarget) { target in
      Button("Cancel", role: .cancel) {}
      Button("Shut Down", role: .destructive) {
        monitor.confirmShutdown(target)
        selection = "all"
      }
    } message: { target in
      let owner = target.claim?.owner ?? "No reported owner"
      Text("\(target.name) · \(target.source.rawValue) · \(target.udid.prefix(8))\n\(owner)\nThis stops running apps and tests on the host and removes the screen from the viewer. Simulator data is kept.")
    }
    .onAppear {
      guard NSClassFromString("XCTestCase") == nil else { return }
      channel.restore()
      if channel.paired { viewerOnly = !channel.pairedHost }
    }
    .onDisappear { channel.suspend() }
  }

  @State private var collapsed = Set<Source>()
  private func expansion(_ source: Source) -> Binding<Bool> {
    Binding(get: { !collapsed.contains(source) }, set: { open in
      if open { collapsed.remove(source) } else { collapsed.insert(source) }
    })
  }

  @ViewBuilder private var wall: some View {
    if !localEnabled && channel.remote == nil {
      ContentUnavailableView {
        Label(channel.joining ? "Finding host…" : "Watch a Mac", systemImage: "network")
      } description: {
        Text(channel.status.isEmpty ? "On your host Mac, choose Share → Start Sharing." : channel.status)
      } actions: {
        if channel.joining {
          if channel.paired { Button("Repair Connection") { channel.repair() } }
          Button("Cancel") { channel.stop() }
        } else if channel.paired {
          Button("Reconnect") { channel.resume() }.buttonStyle(.borderedProminent)
        }
        else { Button("Enter PIN") { showSession = true }.buttonStyle(.borderedProminent) }
      }
    } else if !visible.isEmpty {
      GeometryReader { proxy in
        let count = min(visible.count, max(1, Int((proxy.size.width - 24) / (width + 14))))
        let height = min(620, max(230, min(proxy.size.height - 198, (proxy.size.width / Double(count) - 64) * 1.52)))
        ScrollView {
          LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 16), count: count), spacing: 16) {
            ForEach(visible) { device in
              Button { selection = device.id } label: {
                DeviceCard(device: device, monitor: monitor, height: height)
              }
              .buttonStyle(.plain)
              .contextMenu { SimulatorMenu(device: device, monitor: monitor) }
              .accessibilityHint("Show device details")
            }
          }.padding(20).frame(maxWidth: .infinity)
        }
      }
    } else if !query.isEmpty {
      ContentUnavailableView.search(text: query)
    } else if monitor.scanning && channel.remote == nil {
      ProgressView("Finding devices…").frame(maxWidth: .infinity, maxHeight: .infinity)
    } else {
      ContentUnavailableView {
        Label("No devices online", systemImage: "rectangle.on.rectangle.angled")
      } description: {
        Text(channel.remote == nil ? "Start an iOS simulator in Xcode or Bitrig, or watch another Mac." : "Waiting for the host’s shared devices.")
      } actions: {
        if channel.remote == nil { Button("Share This Mac") { showSession = true } }
      }
    }
  }
}
