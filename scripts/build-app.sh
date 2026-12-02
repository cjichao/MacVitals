#!/bin/bash
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"

# Use the installed Command Line Tools directly, so full Xcode is optional.
mkdir -p .build/module-cache
xcrun swiftc -O -target "$(uname -m)-apple-macosx14.0" \
    -module-cache-path .build/module-cache \
    Sources/MacVitals/*.swift -o .build/MacVitals

app="$root/dist/MacVitals.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
install -m 755 .build/MacVitals "$app/Contents/MacOS/MacVitals"
install -m 644 Info.plist "$app/Contents/Info.plist"
install -m 644 Resources/AppIcon.icns "$app/Contents/Resources/AppIcon.icns"
codesign --force --sign - "$app"
printf '%s\n' "$app"

if [[ "${1:-}" == --open ]]; then
    open "$app"
fi
