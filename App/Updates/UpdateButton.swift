import SwiftUI

struct UpdateButton: View {
  @AppStorage("includeTestReleases") private var testing = false
  @State private var showing = false
  @State private var release: Release?
  @State private var repair: Release?
  @State private var message = ""
  @State private var checking = false
  @State private var installing = false
  let request: Int
  let channel: Channel
  @State private var prompted: String?
  private var installed: String {
    Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
  }

  var body: some View {
    UpgradeLight(version: release?.version) { showing = true }
    .frame(width: 0, height: 0)
    .onChange(of: request) {
      showing = true
      Task { await check() }
    }
    .sheet(isPresented: $showing) {
      VStack(alignment: .leading, spacing: 16) {
        HStack(spacing: 14) {
          Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 56, height: 56)
          VStack(alignment: .leading, spacing: 3) {
            Text(release.map { "Simwatch " + $0.version + " is available" } ?? "Software Upgrade").font(.title2.bold())
            Text("Installed version " + installed).foregroundStyle(.secondary)
          }
        }
        if checking || installing {
          HStack {
            ProgressView().controlSize(.small)
            Text(installing ? "Downloading and verifying…" : "Checking GitHub…")
          }
        } else if !message.isEmpty {
          Text(message).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
        }
        if let release {
          Text(release.prerelease
            ? "This is a test build. Simwatch relaunches and resumes active connections."
            : "Simwatch relaunches and resumes active connections.")
        }
        if release == nil && repair != nil {
          Text("Repair reinstalls this signed version and relaunches Simwatch. Pairing and preferences are kept.")
            .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        Toggle("Include signed test releases", isOn: $testing)
          .disabled(checking || installing)
          .onChange(of: testing) { release = nil; repair = nil; Task { await check() } }
        if channel.paired {
          HStack {
            Button("Repair Connection") { channel.repair() }.disabled(installing)
            Text(channel.status).foregroundStyle(.secondary).lineLimit(2)
          }
        }
        Divider()
        HStack {
          Button("Check Again") { Task { await check() } }.disabled(installing || checking)
          Spacer()
          Button(release == nil ? "Done" : "Later") { showing = false }
            .keyboardShortcut(.cancelAction).disabled(installing)
          if let target = release ?? repair {
            Button(release == nil ? "Repair & Relaunch" : "Upgrade & Relaunch") {
              installing = true
              Task {
                do { try await UpdateInstaller.install(target) }
                catch { message = error.localizedDescription; installing = false }
              }
            }
            .buttonStyle(.borderedProminent).tint(.purple)
            .disabled(installing || checking)
          }
        }
      }
      .padding(24).frame(width: 460).interactiveDismissDisabled(installing)
    }
    .task {
      guard !ProcessInfo.processInfo.arguments.contains("-XCTest"),
            NSClassFromString("XCTestCase") == nil else { return }
      while !Task.isCancelled {
        await check(automatic: true)
        try? await Task.sleep(for: .seconds(4 * 60 * 60))
      }
    }
  }

  private func check(automatic: Bool = false) async {
    guard !installing, !checking else { return }
    checking = true
    defer { checking = false }
    do {
      let releases = try await ReleaseAccess.releases()
      release = Release.latest(in: releases, after: installed, testing: testing)
      repair = releases.first { !$0.draft && !$0.prerelease && $0.tag_name == "v" + installed && $0.zip != nil }
      message = release == nil ? "Simwatch is up to date." : ""
      if let release, prompted != release.version, automatic || showing {
        prompted = release.version
        showing = true
      }
    } catch {
      message = error.localizedDescription
    }
  }
}
