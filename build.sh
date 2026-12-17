#!/bin/zsh
set -e
cd "${0:A:h}"
A=~/Applications/Wecker.app
mkdir -p "$A/Contents/MacOS" "$A/Contents/Resources"
cp morgenstimmung.m4a sprueche.txt "$A/Contents/Resources/"
swiftc -O -swift-version 5 main.swift -o "$A/Contents/MacOS/Wecker"
cat > "$A/Contents/Info.plist" <<P
<?xml version="1.0" encoding="UTF-8"?><plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>local.wecker</string><key>CFBundleName</key><string>Wecker</string>
<key>CFBundleExecutable</key><string>Wecker</string><key>CFBundlePackageType</key><string>APPL</string>
<key>LSUIElement</key><true/></dict></plist>
P
codesign --force -s - "$A"
