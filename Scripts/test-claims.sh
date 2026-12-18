#!/bin/bash
set -eu
export HOME=$(mktemp -d)
id=00000000-0000-0000-0000-000000000001
claim="$HOME/Library/Application Support/Simwatch/Claims/$id.json"
export BITRIG_CONVERSATION_ID=new:00000000-0000-0000-0000-000000000003
Scripts/simwatch --set bitrig --activity "Gallery check" --commit abc123 "$id" -- sleep 2 &
pid=$!
for i in {1..40}; do test -f "$claim" && break; sleep .03; done
grep -q abc123 "$claim"
grep -q 'Gallery check' "$claim"
grep -q '"conversation": "00000000-0000-0000-0000-000000000003"' "$claim"
grep -q '"sourceSet": "bitrig"' "$claim"
if Scripts/simwatch --owner second "$id" -- true; then exit 1; fi
wait "$pid"
test ! -f "$claim"
Scripts/simwatch --owner second "$id" -- true
test ! -f "$claim"
unlink "${claim%.json}.lock"
rmdir "$HOME/Library/Application Support/Simwatch/Claims" "$HOME/Library/Application Support/Simwatch" "$HOME/Library/Application Support" "$HOME/Library" "$HOME"
echo 'Claim contention, cleanup and reuse passed'
