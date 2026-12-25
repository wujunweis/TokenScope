#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
swift build --configuration release
bin="$(swift build --configuration release --show-bin-path)"
target=".build/TokenScope.app"
icons=".build/AppIcon.iconset"
mkdir -p "$icons" "$target/Contents/MacOS" "$target/Contents/Resources"
swift Scripts/Icon.swift "$icons"
iconutil -c icns -o "$target/Contents/Resources/AppIcon.icns" "$icons"
install -m 755 "$bin/TokenScope" "$target/Contents/MacOS/TokenScope"
install -m 644 Windows/rates.json "$target/Contents/Resources/TokenRates.json"
install -m 644 Scripts/Info.plist "$target/Contents/Info.plist"
plutil -lint "$target/Contents/Info.plist"
codesign --force --sign - --identifier app.tokenscope.local-monitor "$target"
codesign --verify --strict --verbose=2 "$target"
if [[ "${1:-}" == "--install" ]]; then
    dest="$HOME/Applications/TokenScope.app"
    if [[ -e "$dest" ]]; then
        [[ "$(plutil -extract CFBundleIdentifier raw "$dest/Contents/Info.plist")" == "app.tokenscope.local-monitor" ]] || {
            echo "A different application already occupies $dest" >&2
            exit 1
        }
    fi
    mkdir -p "$HOME/Applications"
    ditto "$target" "$dest"
    codesign --verify --strict --verbose=2 "$dest"
    echo "Installed $dest"
fi
