#!/bin/bash
# Wecktest im iPhone-Simulator (nur CI, auf einem Mac). Aufruf im Ordner app nach "flutter build ios --simulator --debug".
set -o pipefail
mkdir -p bilder
ID=$(xcrun simctl list devices available -j | python3 -c "
import json,sys
d=json.load(sys.stdin)['devices']
k=[(tuple(map(int,r.split('iOS-')[1].split('-'))),x['udid']) for r,l in d.items() if '.iOS-' in r for x in l if x['name'].startswith('iPhone')]
print(max(k)[1])")
xcrun simctl boot "$ID" && xcrun simctl bootstatus "$ID" > /dev/null
bauen=(-workspace ios/Runner.xcworkspace -scheme WeckTest -destination "id=$ID" -parallel-testing-enabled NO -derivedDataPath /tmp/dd)
xcodebuild build-for-testing "${bauen[@]}" > /tmp/bau.log 2>&1 || { tail -60 /tmp/bau.log; exit 1; }

# Zwei Wiederholungen, weil der Simulator beim Weckton abstürzt und der Test dabei die Verbindung verlieren kann
xcodebuild test-without-building "${bauen[@]}" -test-iterations 3 -retry-tests-on-failure -resultBundlePath wecktest.xcresult 2>&1 |
  grep -E "error:|Test Case|\*\* TEST|Aufgabe nach dem Antippen"
ok=${PIPESTATUS[0]}
xcrun xcresulttool export attachments --path wecktest.xcresult --output-path /tmp/anhang > /dev/null && cp /tmp/anhang/*.png bilder/
if [ $ok != 0 ]; then
  xcrun simctl spawn "$ID" log show --last 5m --style compact --predicate '(process == "launchd_sim" AND eventMessage CONTAINS "SpringBoard") OR eventMessage CONTAINS "Wecker:" OR (process == "SpringBoard" AND messageType == fault)' 2>/dev/null | cut -c1-400 | tail -60
  find ~/Library/Logs/DiagnosticReports ~/Library/Logs/CrashReporter ~/Library/Developer/CoreSimulator/Devices/"$ID"/data/Library/Logs -name "*.ips" 2>/dev/null | head -5 | while read -r f; do echo "== $f"; python3 tool/absturz.py "$f"; done
fi
exit $ok
