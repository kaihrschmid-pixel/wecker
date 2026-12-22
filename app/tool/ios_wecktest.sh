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

xcodebuild test-without-building "${bauen[@]}" -resultBundlePath wecktest.xcresult 2>&1 | grep -E "error:|Test Case|\*\* TEST"
ok=${PIPESTATUS[0]}
xcrun xcresulttool export attachments --path wecktest.xcresult --output-path /tmp/anhang > /dev/null && cp /tmp/anhang/*.png bilder/
[ "$ok" = 0 ] || exit "$ok"
python3 tool/wecktest_beobachten.py "$ID" bilder
