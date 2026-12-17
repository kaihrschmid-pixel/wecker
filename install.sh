#!/bin/zsh
# Baut die App, legt eine Beispiel-Konfiguration an und startet den Wecker automatisch bei jeder Anmeldung.
set -e
cd "${0:A:h}"
./build.sh
CFG=~/Library/Application\ Support/Wecker
mkdir -p "$CFG"
[[ -f "$CFG/config.json" ]] || cp config.example.json "$CFG/config.json"
PL=~/Library/LaunchAgents/local.wecker.plist
mkdir -p ~/Library/LaunchAgents ~/Library/Logs
cat > "$PL" <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>Label</key><string>local.wecker</string>
<key>ProgramArguments</key><array><string>$HOME/Applications/Wecker.app/Contents/MacOS/Wecker</string></array>
<key>RunAtLoad</key><true/>
<key>KeepAlive</key><true/>
<key>StandardErrorPath</key><string>$HOME/Library/Logs/Wecker.log</string>
</dict></plist>
P
launchctl bootout gui/$(id -u)/local.wecker 2>/dev/null || true
launchctl bootstrap gui/$(id -u) "$PL"
echo "Fertig. Weckzeit einstellen in: $CFG/config.json"
