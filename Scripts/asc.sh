#!/bin/bash
# Keep Simwatch's ASC credentials separate from other projects and Keychain.
set -euo pipefail
export ASC_BYPASS_KEYCHAIN=1 ASC_CONFIG_PATH="$HOME/.asc/config.json"
export ASC_TELEMETRY_DISABLED=1
exec asc --profile Sidetrack --strict-auth "$@"
