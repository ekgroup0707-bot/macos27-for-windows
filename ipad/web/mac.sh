#!/bin/sh
# macOS 27 の中で動く補助。iPad から日本語を入れるのと、コピーした文字を iPad へ送るのに使う。
# 消すとき: launchctl bootout gui/$(id -u)/macos27.ipad; rm -r ~/Library/LaunchAgents/macos27.ipad.plist ~/Library/macos27-ipad
set -e
[ "$(uname)" = Darwin ] || { echo "macOS の中で実行して"; exit 1; }
D="$HOME/Library/macos27-ipad"
P="$HOME/Library/LaunchAgents/macos27.ipad.plist"
mkdir -p "$D" "$HOME/Library/LaunchAgents"
chmod 700 "$D"
cat > "$D/agent.sh" <<'AGENT'
#!/bin/sh
export LC_ALL=en_US.UTF-8
cd "$(dirname "$0")" || exit 1
while :; do
  ok=
  for h in {{HOSTS}}; do
    u="http://$h/m/{{KEY}}"
    while curl -fsS --connect-timeout 4 -m 40 -D head -o body "$u/next" 2>/dev/null; do
      ok=1
      case "$(tr -d '\r' < head | sed -n 's/^[Xx]-[Dd][Oo]: //p')" in
        paste) pbcopy < body && curl -fsS -m 10 -X POST "$u/pasted" >/dev/null 2>&1 ;;
        send) pbpaste | curl -fsS -m 20 --data-binary @- "$u/clip" >/dev/null 2>&1 ;;
        none) ;;
        *) sleep 2 ;;
      esac
      rm -f body
    done
  done
  [ -n "$ok" ] || sleep 10
  sleep 1
done
AGENT
chmod 700 "$D/agent.sh"
cat > "$P" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>Label</key><string>macos27.ipad</string>
<key>ProgramArguments</key><array><string>/bin/sh</string><string>$D/agent.sh</string></array>
<key>RunAtLoad</key><true/>
<key>KeepAlive</key><true/>
</dict></plist>
PLIST
launchctl bootout "gui/$(id -u)/macos27.ipad" 2>/dev/null || :
sleep 1
launchctl bootstrap "gui/$(id -u)" "$P"
echo "OK: iPad 用の補助を入れた。このウインドウは閉じていい"
