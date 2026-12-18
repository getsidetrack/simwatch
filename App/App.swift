import SwiftUI

@main
struct SimwatchApp: App {
  @State private var monitor = Monitor(storage: PairKeychain())
  @State private var checkRequest = 0
  @State private var forgetting = false

  var body: some Scene {
    Window("Simwatch", id: "monitor") {
      ContentView(monitor: monitor)
        .background { UpdateButton(request: checkRequest, channel: monitor.channel) }
        .confirmationDialog("Forget this paired Mac?", isPresented: $forgetting) {
          Button("Forget Paired Mac", role: .destructive) { monitor.channel.forget() }
        } message: {
          Text("This stops the connection and removes trust on this Mac. Forget the pairing on the other Mac too before pairing again.")
        }
        .frame(minWidth: 800, minHeight: 560)
    }
    .defaultSize(width: 1200, height: 790)
    .commands {
      CommandGroup(after: .appInfo) {
        Button("Check for Upgrades…") { checkRequest += 1 }
        Button("Repair Connection") { monitor.channel.repair() }
          .disabled(!monitor.channel.paired && !monitor.channel.hosting && monitor.channel.status.isEmpty)
        Button("Forget Paired Mac…") { forgetting = true }
          .disabled(!monitor.channel.paired)
      }
    }
  }
}
