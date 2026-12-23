#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
dest="$HOME/Library/Caches/io.github.gilwilliams520-hash.codex-focus-bar/Codex 专注栏.app"
mkdir -p "$dest/Contents/MacOS"
cat > "$dest/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>io.github.gilwilliams520-hash.codex-focus-bar</string>
<key>CFBundleExecutable</key><string>CodexFocus</string>
<key>CFBundleName</key><string>Codex 专注栏</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.4.0</string>
<key>CFBundleVersion</key><string>10</string>
<key>LSMinimumSystemVersion</key><string>26.0</string>
<key>LSUIElement</key><true/>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
swiftc -swift-version 5 -target arm64-apple-macos26.0 Sources/*.swift -o "$dest/Contents/MacOS/CodexFocus"
swiftc -swift-version 5 -target arm64-apple-macos26.0 Helper/main.swift -o "$dest/Contents/MacOS/focusbar"
codesign -s - --force "$dest/Contents/MacOS/focusbar"
codesign -s - --force "$dest"
codesign --verify --strict "$dest"
