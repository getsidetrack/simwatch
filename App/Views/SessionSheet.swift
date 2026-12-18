import SwiftUI
import Network

struct SessionSheet: View {
  let monitor: Monitor
  @Binding var viewerOnly: Bool
  @Environment(\.dismiss) private var dismiss
  @State private var discovery = Discovery()
  @State private var name = ""
  @State private var manual = false
  @AppStorage("lastHostAddress") private var address = ""
  @State private var pin = ""
  @State private var allowShutdown = true
  @FocusState private var enteringPIN: Bool
  private var channel: Channel { monitor.channel }
  private var names: [String] { discovery.hosts.keys.sorted() }
  private var endpoint: NWEndpoint? {
    if !manual { return discovery.hosts[name] }
    guard let ip = IPv4Address(address.trimmingCharacters(in: .whitespaces)),
          LocalAddress.allowed(ip) else { return nil }
    return .hostPort(host: .ipv4(ip), port: Discovery.port)
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      if viewerOnly {
        Text("Watch a Mac").font(.title2.bold())
        Text("This Mac will reconnect automatically until you disconnect or forget the pairing.").foregroundStyle(.secondary)
        if manual {
          TextField("Host IPv4 address", text: $address).textFieldStyle(.roundedBorder)
        } else if names.isEmpty {
          HStack {
            ProgressView().controlSize(.small)
            Text(discovery.message)
          }
        } else {
          Picker("Host", selection: $name) {
            ForEach(names, id: \.self) { Text($0).tag($0) }
          }
        }
        Button(manual ? "Find nearby Macs" : "Enter host address manually") { manual.toggle() }
          .buttonStyle(.link)
        SecureField("Four-digit PIN", text: $pin)
          .font(.title2.monospacedDigit()).textFieldStyle(.roundedBorder)
          .focused($enteringPIN)
          .onChange(of: pin) { pin = String(pin.filter { $0.isASCII && $0.isNumber }.prefix(4)) }
        HStack {
          Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
          Spacer()
          Button("Watch") {
            guard let endpoint else { return }
            channel.join(pin, at: endpoint)
            dismiss()
          }.keyboardShortcut(.defaultAction).disabled(!Pairing.valid(pin) || endpoint == nil)
        }
      } else {
        Text(channel.hosting ? "Sharing all devices" : "Share This Mac").font(.title2.bold())
        Text("One viewer can see every online simulator and connected iPhone or iPad, including new devices, app icons, build details and matching Bitrig conversation titles.")
        Text("Sharing resumes when Simwatch reopens. Stop Sharing pauses it. Use Simwatch → Forget Paired Mac to revoke access.").foregroundStyle(.secondary)
        if !channel.hosting {
          Toggle("Allow the viewer to shut down simulators", isOn: $allowShutdown)
        } else {
          Text(channel.allowsShutdown ? "Viewer can shut down simulators" : "View only").foregroundStyle(.secondary)
        }
        if channel.hosting && !channel.connected && !channel.paired {
          Text("On the other Mac, choose Viewer and enter this PIN.")
          Text(channel.code.isEmpty ? "…" : channel.code)
            .font(.system(size: 44, weight: .semibold, design: .rounded)).monospacedDigit().tracking(9)
            .frame(maxWidth: .infinity).padding(12).background(.quaternary, in: .rect(cornerRadius: 12))
            .accessibilityLabel("PIN " + channel.code.map(String.init).joined(separator: " "))
          ForEach(LocalAddress.interfaces(), id: \.self) { item in
            LabeledContent("Manual address · \(item.name)", value: item.ip.debugDescription)
              .font(.callout).textSelection(.enabled)
          }
        }
        if !channel.status.isEmpty { Text(channel.status).foregroundStyle(.secondary) }
        HStack {
          if channel.hosting {
            Button("Stop Sharing", role: .destructive) { channel.stop(); dismiss() }
            Spacer()
            Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
          } else {
            Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
            Spacer()
            Button("Start Sharing") { channel.host(allowShutdown: allowShutdown) }.keyboardShortcut(.defaultAction)
          }
        }
      }
    }
    .padding(24).frame(width: 440)
    .onAppear {
      if viewerOnly { discovery.start(); enteringPIN = true }
      else if channel.paired { allowShutdown = channel.savedShutdown }
    }
    .onChange(of: names) {
      if !names.contains(name) { name = names.first ?? "" }
    }
    .onDisappear { discovery.stop() }
  }
}
