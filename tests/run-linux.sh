#!/bin/bash
# Linux-path tests; need no printer, no root and no Linux (PRINTER_RELAY_OS=Linux selects the code paths).
# Run with: bash tests/run-linux.sh
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"; ROOT="$(dirname "$HERE")"
export PATH="$HERE/stubs:$PATH"
export STUB_FIXTURE_DIR="$HERE/fixtures" STUB_FIXTURE=color300
export PRINTER_RELAY_OS=Linux PRINTER_RELAY_DRY_RUN=1
export PRINTER_RELAY_USB_BACKEND=/nonexistent/usb     # simulates a root-only CUPS usb backend
PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); echo "  ok   - $1"; }
bad() { FAIL=$((FAIL+1)); echo "  FAIL - $1"; [ -n "${2:-}" ] && echo "         $2"; }
has() { case "$2" in *"$1"*) return 0 ;; *) return 1 ;; esac; }

SYS="$(mktemp -d)"; export PRINTER_RELAY_SYSFS_USB="$SYS"
dev() { mkdir -p "$SYS/$1"; printf '%s\n' "$2" > "$SYS/$1/product"; [ -n "${3:-}" ] && printf '%s\n' "$3" > "$SYS/$1/serial"; }
probe() { STUB_DEVICE_URI="$1" "$ROOT/bin/printer-relay" Q 2>&1 | sed -n 's/^probe: //p'; }

echo "Linux USB probe (kernel USB list, no root backend)"
URI='usb://HP/Ink%20Tank%20310%20series?serial=ABC123'
[ "$(probe "$URI")" = offline ] && ok "no USB devices -> offline" || bad "no USB devices -> offline" "$(probe "$URI")"
dev 1-1 "USB Hub" ""
dev 1-2 "Ink Tank 310 series" "OTHER"
[ "$(probe "$URI")" = offline ] && ok "same model, different serial -> offline" || bad "serial mismatch -> offline"
dev 1-3 "Ink Tank 310 series" "ABC123"
[ "$(probe "$URI")" = online ] && ok "model and serial match -> online" || bad "serial match -> online"
rm -rf "$SYS/1-3"
[ "$(probe 'usb://HP/Ink%20Tank%20310%20series')" = online ] && ok "no serial in URI: model match -> online" || bad "model match without serial"
[ "$(probe 'usb://Canon/LBP6030')" = offline ] && ok "different model -> offline" || bad "different model -> offline"
[ "$(probe 'ipp://p.local/ipp/print')" = online ] && ok "network queue -> online (skipped)" || bad "network queue skipped"

echo "Advertising with avahi"
L="$(mktemp)"; S="$(mktemp -d)"; echo online > "$S/state"
( PRINTER_RELAY_DRY_RUN=0 PRINTER_RELAY_STATUS_DIR="$S" PRINTER_RELAY_TEST_STATE_FILE="$S/state" STUB_AVAHI_LOG="$L" \
  STUB_DEVICE_URI="$URI" PRINTER_RELAY_POLL_SECONDS=1 "$ROOT/bin/printer-relay" Q "Office" >/dev/null 2>&1 & echo $! > "$S/pid" )
sleep 2; A="$(cat "$L")"
has "-s" "$A" && has "--subtype=_universal._sub._ipp._tcp" "$A" && has "Office _ipp._tcp 631" "$A" && ok "avahi-publish gets the AirPrint subtype, name and port" || bad "avahi args" "$A"
has "rp=printers/Q" "$A" && has "pdl=" "$A" && ok "TXT record is passed through" || bad "TXT record" "$A"
echo offline > "$S/state"; sleep 5
has "(OFFLINE - check USB)" "$(cat "$L")" && ok "unplugged -> re-advertised as OFFLINE" || bad "offline rename" "$(cat "$L")"
st="$(cat "$S/status-Q.txt" 2>/dev/null)"; has "state=offline" "$st" && ok "status file written to the state dir" || bad "status file" "$st"
pkill -TERM -P "$(cat "$S/pid")" 2>/dev/null; kill -TERM "$(cat "$S/pid")" 2>/dev/null; sleep 1
[ ! -e "$HOME/Library/Application Support/PrinterRelay/status-Q.txt" ] || bad "no macOS folders touched"
rm -rf "$L" "$S" "$SYS"

echo "Entry points on Linux"
out="$("$ROOT/install.sh" --all 2>&1 || true)"
has "not available on Linux" "$out" && ok "install.sh hands over to the Linux installer" || bad "install dispatch" "$out"
out="$("$ROOT/uninstall.sh" 2>&1 || true)"; has "Usage" "$out" && ok "uninstall.sh dispatches on Linux" || bad "uninstall dispatch" "$out"
out="$("$ROOT/usb-printer-relay" always-on 2>&1 || true)"; has "enable-linger" "$out" && ok "always-on explains linger on Linux" || bad "always-on message" "$out"
out="$("$ROOT/bin/printer-relay" --menubar show 2>&1)"; has "no menu bar app on Linux" "$out" && ok "--menubar is explained on Linux" || bad "--menubar" "$out"

echo "ipp-usb printers"
out="$(STUB_DEVICE_URI='ippusb://HP/ipp/print?uuid=1' "$ROOT/install-linux.sh" --test --queue Q </dev/null 2>&1 || true)"
has "ipp-usb" "$out" && has "Nothing installed" "$out" && ok "ippusb:// queue: explains ipp-usb and installs nothing by default" || bad "ippusb:// installer message" "$out"

echo; echo "$PASS passed, $FAIL failed"; [ "$FAIL" -eq 0 ]
