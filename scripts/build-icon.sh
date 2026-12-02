#!/bin/bash
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
mkdir -p "$root/.build/icon-cache" "$root/Resources"
xcrun swift -module-cache-path "$root/.build/icon-cache" \
    "$root/scripts/make-icon.swift" "$root/Resources/AppIcon.icns"
