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
print(sorted(d,key=lambda t:(t[0],'Pro' in t[1]['name'],t[1]['name']))[-1][1]['udid'])")
xcrun simctl bootstatus "$ID" -b
# 鍵をしまうキーチェーンは署名が無いと使えないので、シミュレーター用の署名は切らない
code=0
xcodebuild test -project ios/VM27Remote.xcodeproj -scheme VM27Remote -destination "id=$ID" -derivedDataPath $D/dd -resultBundlePath $D/result.xcresult -parallel-testing-enabled NO -quiet || code=$?
xcrun xcresulttool get test-results tests --path $D/result.xcresult | python3 -c "
import json,sys
def go(n):
    if n.get('nodeType') in ('Test Case','Failure Message'): print(n['nodeType'],'|',n.get('result',''),'|',n['name'][:1800])
    for c in n.get('children',[]): go(c)
for n in json.load(sys.stdin)['testNodes']: go(n)"
echo "---- 届くまでの時間"; cat $D/times || :
echo "---- PC 側の記録"; cat $D/state/ipad.log
for f in $D/*.png; do    # 記録だけで画面を見られるように、小さくして文字で出す
  [ -e "$f" ] || continue
  sips -Z 900 -s format jpeg -s formatOptions 60 "$f" --out "$f.jpg" >/dev/null && echo "SHOT $(basename "$f") $(base64 -i "$f.jpg" | tr -d '\n')"
done
exit $code
