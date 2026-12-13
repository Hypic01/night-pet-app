#!/usr/bin/env bash
set -euo pipefail

preview="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
root="$(cd -- "$preview/../../.." && pwd)"
bundle="$root/build/Night Pet Preview.app"
contents="$bundle/Contents"
installed="$HOME/Applications/Night Pet Preview.app/Contents/Info.plist"

mkdir -p "$contents/MacOS" "$contents/Resources"
swiftc -O "$@" "$preview"/*.swift -o "$contents/MacOS/NightPetPreview"

if [[ -f "$installed" ]]; then
    cp "$installed" "$contents/Info.plist"
else
    cat > "$contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleIdentifier</key><string>me.joon.nightpetpreview</string>
    <key>CFBundleName</key><string>Night Pet Preview</string>
    <key>CFBundleExecutable</key><string>NightPetPreview</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleVersion</key><string>1</string>
    <key>LSUIElement</key><true/>
</dict>
</plist>
PLIST
fi

ditto "$preview/assets" "$contents/Resources/assets"
ditto "$preview/fonts" "$contents/Resources/fonts"
codesign -s - --force "$bundle"
