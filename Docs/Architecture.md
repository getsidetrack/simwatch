# Architecture and privacy

## Data flow

```text
 Mac Studio                                               Laptop
 ┌───────────────────────────────┐                        ┌─────────────────┐
 │ simctl · devicectl            │                        │ Viewer mode     │
 │ xcslot · SimSlim · claims     │                        │                 │
 └───────────────┬───────────────┘                        │ Local tools off │
                 ▼                                        │                 │
         Monitor.local ──► active snapshot   ── AES-GCM ──► Channel.remote  │
                 │                                        │       │         │
                 ▼                                        │       ▼         │
         SwiftUI grid + detail                            │ Grid + detail   │
                                                          └─────────────────┘
```

- **App/Discovery** runs fixed command arrays as the logged-in user. The viewer never supplies shell arguments. SimulatorShutdown accepts only a host-resolved UUID in an active simulator set, rechecks state and owner and runs simctl shutdown in that set. AppleDevices discovers each source independently every six seconds. Simulator identity includes the set and UDID. Device Hub results are filtered to physical iOS hardware to avoid duplicates. While sharing, all connected iOS hardware is sampled. Otherwise physical capture requires the local toggle.
- **App/Capture** creates independent workers for active devices. DisplayBridge isolates the private CoreSimulator selectors in Objective-C and contains Objective-C exceptions. LiveDisplay resolves the selected developer directory and device set, matches the UDID and display ID and samples its IOSurface. Current Xcode 27.3 displays use ID 1 or Duo inner ID 3. Surface identity and seed skip idle encodes with a forced check every second. Core Image scales to a maximum edge of 1440 pixels and produces independent JPEGs. The per-device target is 72 divided by the active simulator count, clamped to 5–30 fps.
- **Monitor** starts and cancels workers as devices and display selections change. Each worker pushes changed frames immediately. ScreenBuffer decodes off the main actor with a single latest replacement, updating only the corresponding observed screen. A separate one-second heartbeat propagates inventory changes and keeps idle connections alive.
- **Fallback** uses a private temporary directory per screenshot, removed on return. Forced termination may leave temporary files. Hardware uses devicectl and unavailable simulator surfaces use simctl with periodic retries of live access. Fallback workers never block the next frame on other devices.
- **App/Models** keeps snapshots independent of SwiftUI. All active devices, their frames, claims and available metrics cross the network. Local slot totals and discovery errors stay on the host. Metrics are sampled every 20 seconds. Claims refresh with discovery. Metadata reports what the agent supplied, without attempting to identify arbitrary processes.
- **App/Network** owns one listener and one viewer connection. **App/Views** never sends gestures, clipboard data or accessibility events to a device. The secure field accepts a four-digit PIN.
- **App/ContentView.swift** owns the monitor and its cancellable tasks. Viewer mode removes the local discovery and capture tasks. The role, grid density and last manual address persist. Closing the window ends sharing. App Sandbox is disabled to run the host developer tools and access their device sets. Both roles use the same executable and privileges.

## Attribution and disclosure

The host reads the executable path and elapsed time from ps, excluding arguments and process environments. It matches only direct executables in each simulator’s app bundle containers, excluding widgets and other extensions. A recently started process can be backgrounded. When no process matches, the newest container creation date is a fallback. Info.plist provides the version, build and app name. ImageIO downsamples an available icon PNG. These checks never inspect app data containers.

BitrigBuild looks for a matching simulator product in the current login’s Library/Bitrig/Users build caches. It checks bundle ID, build number and a cached SHA-256 of the debug dylib or main executable. It reads project and conversation metadata in Projects.json only after a unique matching workspace is found. A single working conversation, or a single conversation in a project with no active candidate, can produce a **Possible** label. No transcript, private environment, executable path or compiled binary is sent. These local file formats are not a stable API. Missing caches, multiple plausible candidates or schema changes can leave matches unknown.

An active cooperative claim is authoritative for the display. A claim is an agent report and is not a system-enforced device reservation. Automatic association is subordinate to the report. Public app names, icons, IDs, conversation titles and identifiers can be sensitive. Share only with a trusted viewer.

## Wire format

1. The Studio binds a local-only listener across LAN interfaces on TCP 48172. Bonjour advertises the host name using _simwatch._tcp. The viewer can also connect to a private IPv4 address directly. No PIN or key is advertised.
2. A fresh four-digit PIN allows one pairing attempt. The host sends a 32-byte ephemeral Curve25519 public key. The viewer returns its own 32-byte ephemeral public key and a 32-byte HMAC-SHA256 proof. HKDF-SHA256 derives separate proof and encryption keys from the shared secret, both public keys and the PIN. The host responds with a distinct 32-byte HMAC proof. Both sides derive the same 256-bit resumption credential with a separate HMAC label. Only the credential, role, connection details and shutdown permission are stored in a device-local Keychain entry. The PIN is discarded. A wrong first proof ends the pairing attempt. A wrong reconnect proof leaves the trusted pairing intact. After pairing the viewer sends one receipt (0x06) per authenticated packet. With shutdown enabled it can also send 0x02 and a 32-byte HMAC over the operation, request counter, device identity, reported owner and conversation. The host checks the token against the active inventory and rejects replays or unknown messages. No general shell, tap, text, launch or erase interface exists.
3. Each host message is a four-byte big-endian length followed by CryptoKit’s combined AES-GCM representation of a binary property list. The authenticated context is an increasing 64-bit big-endian frame index starting at zero. A 32 MiB limit bounds each packet. The first packet carries the current screens. Later packets send changed frames and refresh inventory only when metadata changes. An empty frame clears an unavailable screen. The host permits at most two unacknowledged packets, coalescing pending updates by device ID. This prevents a slow link from building a queue of outdated images. The viewer clears stale screens immediately on disconnect. Every new transport starts with a full inventory and fresh sequence numbers.
4. Both Macs need matching protocol versions. Version 2026.6 uses the Simwatch 4 derivation label. Each subsequent handshake uses fresh ephemeral keys and the stored credential in place of a short PIN. A stable Bonjour name derived from a hash of the credential allows recovery across address changes and can identify the same paired service on different networks.
5. TCP keepalives, progress checks and encrypted heartbeat packets detect broken sockets. The viewer retries indefinitely with backoff capped at 15 seconds. The host keeps its listener open between viewers. Explicit stops disable automatic startup without deleting trust. Forget removes the local credential. No shutdown commands are queued for replay.

Use a trusted LAN. Never forward the port. Verify the host name or address before entering the PIN. The initial short-code handshake does not authenticate a permanent host identity or protect against a malicious impersonator collecting proofs for offline PIN guessing. A disruptive peer can interrupt a session. Connected devices may expose notifications, secrets, identifiers and session metadata. A viewer can independently record its screen. Stop sharing before handling sensitive data or attaching a private device.

## Adding providers

Implement DeviceProvider with read-only inventory and image capture. Add a stable source namespace in Device, register the provider in Monitor's discovery and capture paths and supply platform labels and symbols. Keep credentials and platform-specific handles local. Extend parsing, duplicate identity, opt-in and sharing tests for each provider. Android and cloud adapters are future work. The initial implementation supports iOS and iPad simulators on iOS runtimes, plus compatible physical hardware.
