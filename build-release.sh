#!/bin/bash
# Builds dist/usb-printer-relay-<version>.zip (+ SHA-256) from this folder.
set -eu
cd "$(dirname "$0")"
V="$(cat VERSION)"; OUT="dist/usb-printer-relay-$V"
rm -rf dist; mkdir -p "$OUT"
for f in README.md VERSION install.sh uninstall.sh install-linux.sh uninstall-linux.sh install-always-on.sh uninstall-always-on.sh doctor.sh usb-printer-relay bin lib menubar; do cp -R "$f" "$OUT/"; done
[ -f LICENSE ] && cp LICENSE "$OUT/"
chmod 755 "$OUT"/*.sh "$OUT"/usb-printer-relay "$OUT"/bin/*
for f in "$OUT"/*.sh "$OUT"/usb-printer-relay "$OUT"/bin/*; do bash -n "$f"; done
osacompile -s -o /tmp/printer-build-check.app "$OUT/menubar/menubar.applescript" && rm -rf /tmp/printer-build-check.app
( cd dist && zip -qr "usb-printer-relay-$V.zip" "usb-printer-relay-$V" && shasum -a 256 "usb-printer-relay-$V.zip" > "usb-printer-relay-$V.zip.sha256" )
echo "Built dist/usb-printer-relay-$V.zip"; cat "dist/usb-printer-relay-$V.zip.sha256"
