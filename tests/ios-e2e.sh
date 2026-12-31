#!/bin/bash
# iPad アプリを、シミュレーターと本物の QEMU で試す。Mac で動かす (Xcode 27、go、qemu が要る)
set -euo pipefail
cd "$(dirname "$0")/.."
D=/tmp/vm27-e2e; mkdir -p $D
(cd ipad && go build -o $D/server .)
qemu-system-x86_64 -accel tcg -m 128 -display none -vga none -device virtio-vga,id=gfx -device qemu-xhci -device usb-kbd -device usb-tablet \
  -nic none -qmp unix:$D/q.sock,server=on,wait=off -trace 'input_event_*' -D $D/trace &
$D/server -qmp $D/q.sock -dir $D/state -port 27127 &
trap 'kill $(jobs -p) 2>/dev/null || :' EXIT
sleep 3
K=$(python3 -c "import json;print(json.load(open('$D/state/state.json'))['IPad'])")
F=$(openssl x509 -in $D/state/cert.pem -outform der | shasum -a 256 | cut -d' ' -f1)
printf 'http://127.0.0.1:27127/?k=%s#f=%s&h=' "$K" "$F" > $D/link
ID=$(xcrun simctl list devices available -j | python3 -c "
import json,sys
d=[(r,x) for r,l in json.load(sys.stdin)['devices'].items() if 'iOS' in r for x in l if 'iPad' in x['name']]
print(sorted(d,key=lambda t:(t[0],t[1]['name']))[-1][1]['udid'])")
xcodebuild test -project ios/VM27Remote.xcodeproj -scheme VM27Remote -destination "id=$ID" -derivedDataPath $D/dd -resultBundlePath $D/result.xcresult CODE_SIGNING_ALLOWED=NO -quiet
