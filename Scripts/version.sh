set -eu
cp "$SCRIPT_INPUT_FILE_0" "$SCRIPT_OUTPUT_FILE_0"
# Seconds since 2026, split into bundle version components.
n=$(( $(date +%s) - 1767225600 ))
plutil -replace CFBundleVersion -string "$((n/10000)).$((n/100%100)).$((n%100))" "$SCRIPT_OUTPUT_FILE_0"
