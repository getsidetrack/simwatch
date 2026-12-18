# Contributing

Use Xcode 27.3 or later and macOS 26 or later. Keep domain data in App/Models, providers in App/Discovery, transport in App/Network and reusable SwiftUI views in App/Views. Put reusable extensions in App/Extensions when needed. Use two-space indentation. Include regression tests and update the docs for behavior changes.

## Verify a change

```sh
xcslot xcodebuild -scheme Simwatch -destination 'platform=macOS' test
bash Scripts/test-claims.sh
```

In Bitrig use the following commands. The opt-in checks use local resources. The host check reads the first booted simulator in each discovered set and discards the capture. The LAN and discovery checks exercise direct IP and Bonjour pairing with synthetic data on one Mac.

```sh
bitrig test -scheme Simwatch
TEST_RUNNER_SIMWATCH_DISCOVERY_CHECK=1 TEST_RUNNER_SIMWATCH_HOST_CHECK=1 TEST_RUNNER_SIMWATCH_LAN_CHECK=1 bitrig test -scheme Simwatch
TEST_RUNNER_SIMWATCH_IDLE_CHECK=1 TEST_RUNNER_SIMWATCH_KEYCHAIN_CHECK=1 bitrig test -scheme Simwatch
TEST_RUNNER_SIMWATCH_LIVE_CHECK=1 bitrig test -scheme Simwatch
TEST_RUNNER_SIMWATCH_GALLERY=1 bitrig test -scheme Simwatch
bitrig preview -platform macOS
```

The idle check keeps a paired socket open for 30 seconds after reconnection. The Keychain check creates and deletes a separate temporary test record.

The live check requires a booted standard non-Duo Xcode iPhone. It exercises all booted iOS screens in the ordinary and Bitrig sets, benchmarks 30 forced JPEG encodes and sends frames through encrypted loopback to a local viewer. It prints timings and byte counts, without storing the images. Run it only where those screens can be viewed. Compare timings under the same workload. The decoded image count excludes actual display refresh and off-machine network delays.

Gallery rendering uses deterministic fixtures. Never commit real simulator screenshots, agent sessions, build products, invitation codes or credentials.

For a two-Mac acceptance run, start sharing, enter the four-digit PIN and verify that two simulators started in succession both appear without selection. Rotate or navigate in the host simulator and check the next image. Enlarge it on the laptop and confirm clicks and keys on the image leave the simulator unchanged. Interrupt the network, then restore it and confirm the original viewer reconnects. Relaunch both apps. Confirm Stop Sharing clears the viewer, then resume without a PIN. Forget on both Macs and confirm the old PIN fails. Check the Duo display selector, a paired iPhone with capture disabled and enabled, offline devices, dark appearance and keyboard navigation. Report Xcode, macOS, source and redacted error messages with bugs. Report security issues privately to maintainers.

## Release

The first marketing version is 2026.1. Increment the counter for each release in a year, starting with 1 in a new year. Set MARKETING_VERSION on both targets via xcrun xcodeproj setting set. Scripts/version.sh stamps the built app on relink using elapsed seconds since January 2026 in three numeric components. The cutoff for the four-digit major component should be revisited before 2029. No source change or counter commit is needed per build.

See [Local releases](Docs/Releases.md) for the Studio commands, certificate setup, verification and publishing.
