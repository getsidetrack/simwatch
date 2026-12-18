# Simwatch

Watch iOS simulator screens on a Mac Studio from a laptop on the same network. One native SwiftUI app runs on both Macs. Enlarge a screen and inspect its app, build and agent activity. Screen input stays disabled. The host can separately allow confirmed simulator shutdowns.

![Simwatch cards for Xcode, Bitrig and parallel testing, showing sample screens](Docs/Gallery.png)

*Real SwiftUI cards rendered with synthetic screens and session labels.*

[Download the latest signed release](https://github.com/getsidetrack/simwatch/releases/latest) · [Local setup](#start-watching) · [Agent integration](AGENTS.md)

## Start watching

1. Install the same version on both Macs. On Apple silicon, extract the ZIP into ~/Applications for in-app upgrades, or use the PKG for a system-wide installation. Both need macOS 26 or later. The host needs full Xcode with the desired iOS runtimes. The laptop needs only Simwatch.
2. **Mac Studio** — choose **This Mac** at the bottom of the sidebar. Start your simulators from Xcode, Bitrig or your normal test runner. Click any tile to check the screen. On a Duo, select **Inner display** if the simulator is open.
3. Choose **Share → Start Sharing**. This shares **every online simulator and connected iPhone or iPad**, including devices that join later. Keep the Studio awake and the window open. Clear **Allow the viewer to shut down simulators** for a strictly view-only session. The four-digit PIN is valid for a single pairing attempt.
4. **Laptop** — choose **Viewer → Enter PIN**. Check the discovered Mac name, type the four digits and choose **Watch**. If discovery is blocked, choose **Enter host address manually** and use a private IPv4 address displayed below the Studio PIN. Allow Local Network on both Macs and incoming connections on the host. The role and last manual address are remembered. Viewer mode skips local device discovery, capture and developer tools.
5. Click a tile or sidebar row to enlarge it. Use the back button or ⌘[ to return. Search by device, source, runtime, identifier, owner or commit. The slider adjusts grid density.
6. **Pair once.** Simwatch remembers one trusted Mac in the local Keychain. Active sharing and watching resume automatically when you reopen the app. If a connection drops, the viewer keeps retrying. A paired host accepts only its trusted viewer.

### Pause, recover or forget

- **Sharing → Stop Sharing** on the Studio or **Disconnect** on the viewer pauses that Mac until you resume. You can reconnect without a PIN.
- **Simwatch → Repair Connection** immediately restarts the connection using the saved pairing. Keep both windows open and both Macs on the same trusted LAN. Bonjour can find the host after an address change. If Bonjour is blocked, keep the manual IP stable.
- **Simwatch → Forget Paired Mac** removes trust on this Mac. Forget on both sides before changing roles or pairing again. An incorrect first PIN requires a fresh sharing attempt.
- Update both Macs to 2026.6 or later before pairing. Older sessions need one new pairing because the handshake changed.

The app defaults to **This Mac** if Xcode is at /Applications/Xcode.app. With a custom Xcode path, select **This Mac** manually. Local viewing works without starting a network session.

## Updates

Simwatch checks [GitHub Releases](https://github.com/getsidetrack/simwatch/releases) on launch and every four hours while open. No account or token is needed. Choose **Simwatch → Check for Upgrades…** to check manually.

A purple fourth light beside the green window control appears only when a newer release is available. **Later** dismisses the prompt. **Upgrade & Relaunch** downloads the ZIP, checks its digest, bundle ID, version, Apple signing team and Gatekeeper assessment, then relaunches. Update each Mac separately. With the current stable version installed, **Repair & Relaunch** reinstalls that same release and keeps your preferences and pairing.

Use a user-writable Applications folder. If the app is managed by an administrator, run the latest signed PKG instead. **Include signed test releases** opts into prereleases that may lack notarisation. The updater skips drafts and attempts rollback if the replacement fails to launch.

## What appears

| Source | Discovery and capture |
| --- | --- |
| Xcode | Available iOS devices in the default CoreSimulator set |
| Bitrig | Separate set at ~/Library/Bitrig/Simulators, passed to both list and capture |
| Parallel Tests | Xcode’s testing set, including live parallel-testing clones |
| Device Hub | Physical iOS devices reported by devicectl. Capture starts automatically when sharing. Outside a session, local capture is optional. Requires a paired, connected device and Xcode with screenshot support. |

Online devices appear in the grid. Offline devices remain in collapsible sidebar groups. No audio or video recording.

## Apps and sessions

- **Running** identifies the most recently started installed user app still running. It can be in the background. When no user app process matches, **Last install** shows the newest installed bundle. App icons come from packaged PNG resources when available.
- **Reported activity** comes from [the agent skill](Skills/simwatch-session/SKILL.md). This gives the exact conversation ID when an agent reports the assigned destination, plus a public activity, build label and Git revision. See [setup and examples](AGENTS.md).
- **Possible** means Simwatch matched the app binary to a Bitrig project with one plausible conversation. It is a lead, never proof of ownership. When the match is ambiguous, the card stays unassigned. Open the inspector to see the evidence and IDs. The host can open the conversation in Bitrig.
- **Shut Down Simulator** appears when you right-click an active simulator card, sidebar row or expanded screen. Confirm the exact destination and check with the owner first. This stops running apps and tests, keeps simulator data and removes the screen from the viewer. It never targets physical devices. An offline entry can remain in the host sidebar.

## Live streaming

Simulators use direct in-memory capture when Xcode exposes a compatible display. Simwatch targets up to 30 fps each for one or two active simulators, 24 fps each for three and 6 fps each for twelve. Static screens skip duplicate frames. Actual performance depends on the simulators, host load, image complexity and network. A still image during inactivity is normal.

Each update contains just the changed JPEGs. When the connection slows down, the host keeps the latest frame per device and skips obsolete frames. For example, a 200 KB JPEG at 30 fps uses roughly 48 Mbit/s before overhead. Ethernet or a strong Wi-Fi connection helps when several devices are animating.

The fast path uses private CoreSimulator interfaces on the host, verified with Xcode 27.3. Changes to Xcode may require adapter updates. Simwatch falls back to slower command-line screenshots when a surface is unavailable. Physical iPhones and iPads still use screenshots. The viewer needs no Xcode installation.

[Agent guide](AGENTS.md) · [Architecture and privacy](Docs/Architecture.md) · [Contributing and releases](CONTRIBUTING.md) · [MIT license](LICENSE)

## Build from source

Use Xcode 27.3 or newer with support for the JSON Xcode project format. No third-party Swift packages. With [xcslot](https://github.com/ertembiyik/xcslot) installed, run from the Git checkout

```sh
xcslot xcodebuild --products-to build/Products -scheme Simwatch -configuration Release -destination 'generic/platform=macOS' build
open "$(find build/Products -name Simwatch.app -type d -print -quit)"
```

In Bitrig, open the project and use the Mac preview and Run button. Test, sign and package on the Studio using the [local release guide](Docs/Releases.md). GitHub Releases hosts the downloads. A local ad-hoc build has no Developer ID notarization.

## Troubleshooting

- **No devices** — verify `xcode-select -p` and `xcrun simctl list devices available` on the Studio. For Bitrig, run `xcrun simctl --set "$HOME/Library/Bitrig/Simulators" list devices booted` under the same login as Bitrig.
- **Waiting for screen** — check the active Duo display, simulator boot status or hardware pairing in Device Hub. Hardware must report a connected tunnel. Simwatch never boots, unlocks or pairs devices.
- **Code 50 or no network path** — open System Settings → Privacy & Security → Local Network on both Macs and allow Simwatch. Check that Wi-Fi or Ethernet is active. If you replaced an ad-hoc build, quit and reopen the same signed copy on both machines. See [Apple’s network privacy guidance](https://developer.apple.com/documentation/technotes/tn3179-understanding-local-network-privacy).
- **Cannot find host** — check that the Studio is sharing and accepts incoming connections to Simwatch on TCP 48172. Bonjour uses _simwatch._tcp. Try the manual address on the same subnet as the laptop. Guest isolation, VPNs and separate subnets can block peer traffic. There is no relay.
- **Unassigned** — use the agent helper for a confirmed owner. Build slots alone cannot reliably identify a simulator. [SimSlim](https://github.com/mobai-app/simslim) and xcslot are optional at runtime. Simwatch searches /opt/homebrew/bin and /usr/local/bin for them.
