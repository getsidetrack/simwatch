# Working with Simwatch

## Install the session skill

Copy Skills/simwatch-session to ~/.codex/skills/simwatch-session on each host running agents. Start a new agent session for discovery. The same executable is available through Scripts/simwatch in this checkout. The skill requires Python 3 and Git and does not intercept builds globally.

In Bitrig the helper extracts the UUID from BITRIG_CONVERSATION_ID, including the new: prefix format. It automatically uses the first eight characters of CODEX_THREAD_ID when available. Supply --owner to set a public agent name, --activity for the actual current task and --conversation UUID only if the current environment lacks the correct ID.

```sh
WATCH="$HOME/.codex/skills/simwatch-session/scripts/simwatch"
"$WATCH" --set bitrig --owner "UI agent" --activity "Review cart layout" "$UDID" -- bitrig preview -platform iOS
```

Each concurrent task needs its own known destination. Agent tools outside the wrapped command need their own bounded claim. A short preview command may finish between discovery polls. Wrap the full activity whenever possible. Check the session inspector for the conversation UUID. Simwatch will not guess a destination from the active conversation alone.

## Assign a simulator to a session

Choose an available UDID with your team or simulator allocator first. A booted device may belong to another task. Use a distinct device per concurrent run. Never shut down, erase, reconfigure or reuse another task’s device. Simwatch reports advisory ownership. It does not allocate or boot simulators. Its confirmed shutdown action is for the person managing the fleet. Never use that action to resolve a lease conflict.

From the iOS project's checkout, set WATCH to the absolute path of this repository's Scripts/simwatch and UDID to the chosen simulator. Use short, public labels. Owner, commit and build are visible to the viewer. Do not use secrets, private prompts or full chat logs.

```sh
xcrun simctl list devices available
xcslot status --json
simslim doctor --list
"$WATCH" --owner "Agent 07" --build "Checkout UI tests" --requires push,storekit "$UDID" -- \
  xcslot xcodebuild -scheme Shop -destination "platform=iOS Simulator,id=$UDID" \
  -parallel-testing-enabled NO test
```

Replace Shop and the feature list with the actual scheme and requirements. Omit --requires for tests without service dependencies. The helper needs Python 3 and Git. It runs the supplied command as an argument vector, returns its exit status and sets SIMWATCH_UDID and SIMWATCH_SET. Use --commit to override the default short Git revision. To cover build, install and testing together, wrap the whole task script. Long builds waiting for a slot retain the claim.

- The helper takes a nonblocking advisory file lock per UDID under ~/Library/Application Support/Simwatch/Claims. A competing helper exits before starting its command. Other tools do not honor this lock automatically.
- It writes a JSON sidecar atomically, refreshes it every 15 seconds and removes it at exit. Stale labels expire after 60 seconds. Empty .lock files are normal. Never remove a live lock. The display refreshes on the next discovery pass.
- Fields are owner, expires as Unix seconds, and optional commit, build, sourceSet, conversation, session and activity. The filename is the uppercase UUID plus .json. Prefer the wrapper to direct writes. Never infer ownership from the last app, the current branch or a matching device name.

## Bitrig and parallel tests

```sh
xcrun simctl --set "$HOME/Library/Bitrig/Simulators" list devices booted
xcrun simctl --set testing list devices booted
"$WATCH" --set bitrig --owner "Bitrig · cart review" --build "Preview" "$UDID" -- bitrig preview -platform iOS
```

Label only the actual destination selected in that Bitrig conversation. The helper does not redirect Bitrig or switch its simulator. For a longer review, wrap the whole session script or use a bounded command such as sleep 600 while the review is active. Use --set testing for a known parallel clone. A parent device's label does not transfer to clones. Never pass a Bitrig UDID to a default-set command. SimSlim includes default and testing sets automatically. The helper adds the Bitrig set explicitly for doctor.

## Build discipline

Use xcslot xcodebuild for direct Xcode builds, tests and archives, and xcslot run -- swift build or xcslot run -- swift test for standalone packages. Wait for busy slots. This Studio has four permits. Inspect xcslot status if blocked. Keep warm slots when removing worktrees. Export durable products with --products-to. Bitrig manages its own builds and preview destinations. Use bitrig preview -platform macOS and bitrig test -scheme Simwatch here.

The Studio's SimSlim login watcher applies ~/.config/simslim/development.json to ordinary and testing sets. Check actual feature availability before service-dependent tests with simslim doctor UDID --requires IDS. Siri, system search, HealthKit and managed-device tests may need a fuller profile on a task-owned simulator. Coordinate profile changes with its owner. Do not change another session's services. The monitor only reads simslim top --json and xcslot status --json.
