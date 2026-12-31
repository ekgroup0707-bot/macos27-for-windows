#!/bin/sh
# macos27-ipad.exe を作る。Go 1.27 以降
cd "$(dirname "$0")" && GOOS=windows GOARCH=amd64 CGO_ENABLED=0 go build -trimpath -ldflags "-s -w -H windowsgui" -o "${1:-macos27-ipad.exe}" .
