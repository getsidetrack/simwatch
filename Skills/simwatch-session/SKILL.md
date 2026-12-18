---
name: simwatch-session
description: Identify the agent, Bitrig conversation and current activity in Simwatch when working with an assigned iOS Simulator on a Simwatch host. Use for simulator previews, builds, tests and agent-driven inspection when the destination UDID is known.
---

# Identify the current session

Use the bundled scripts/simwatch helper from this skill's folder. Run it from the working repository so it records the correct commit. It wraps a command, publishes a temporary claim and cleans up on exit. It does not reserve a simulator from Bitrig or change build destinations.

1. Establish the exact destination from the task or Bitrig preview result. Match its UUID against the right set. For Bitrig, use `xcrun simctl --set "$HOME/Library/Bitrig/Simulators" list devices booted`. Simwatch also recognizes default and testing sets. Never choose a device based only on model, recency or the fact that it is booted. Skip attribution when unsure.
2. Set WATCH to this skill's absolute scripts/simwatch path. Give --activity a short, public task label. BITRIG_CONVERSATION_ID and a short Codex thread identifier are picked up automatically. Outside Bitrig or Codex, pass --owner. Never copy private conversation text into labels. Use --build for a public build identifier.
3. Wrap only already-authorized work, retaining its normal build tool and arguments. Examples assume the matching simulator is assigned to this task.

```sh
"$WATCH" --set bitrig --activity "Cart layout" "$UDID" -- bitrig preview -platform iOS
"$WATCH" --activity "Checkout tests" "$UDID" -- xcslot xcodebuild -scheme Shop -destination "platform=iOS Simulator,id=$UDID" -parallel-testing-enabled NO test
```

For a series of UI tool calls, start the helper with a bounded sleep in an agent-managed background command, using the actual assigned UDID and a duration matching the review. End that command when the review ends. Do not leave an unbounded lease running. If an existing claim blocks the command, choose another assigned simulator or wait. Never replace a live claim, shut down another agent’s simulator or bypass a service check.
