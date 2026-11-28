#!/bin/bash
# Tests that need no printer: stubs stand in for CUPS and the USB backend.
# Run with: /bin/bash tests/run.sh   (macOS ships bash 3.2; this is the version users have)
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"; ROOT="$(dirname "$HERE")"
export PATH="$HERE/stubs:$PATH"
export STUB_FIXTURE_DIR="$HERE/fixtures"
export PRINTER_RELAY_USB_BACKEND="$HERE/stubs/usb-backend"
export PRINTER_RELAY_DRY_RUN=1
URI='usb://Test/Printer?serial=ABC123'
PASS=0; FAIL=0
ok()   { PASS=$((PASS+1)); echo "  ok   - $1"; }
bad()  { FAIL=$((FAIL+1)); echo "  FAIL - $1"; [ -n "${2:-}" ] && echo "         $2"; }
has()  { case "$2" in *"$1"*) return 0 ;; *) return 1 ;; esac; }

run() { # fixture uri usb_lines [extra args...]
  local fx="$1" uri="$2" lines="$3"; shift 3
  STUB_FIXTURE="$fx" STUB_DEVICE_URI="$uri" STUB_USB_LINES="$lines" "$ROOT/bin/printer-relay" Q "$@" 2>&1
}
expect() { # description fixture uri usb_lines needle
  local out; out="$(run "$2" "$3" "$4")"
  if has "$5" "$out"; then ok "$1"; else bad "$1" "wanted: $5"$'\n'"         got:    $(echo "$out" | tr '\n' ' ' | cut -c1-200)"; fi
}
refuse() { # description fixture uri usb_lines needle
  local out; out="$(run "$2" "$3" "$4")"
  if has "$5" "$out"; then bad "$1" "did not want: $5"; else ok "$1"; fi
}
LISTED="direct $URI \"Test\" \"Test\" \"MFG:Test\" \"\""

echo "URF and capabilities"
expect "colour, 300 dpi  -> CP1,W8,SRGB24,RS300,V1.4" color300 "$URI" "$LISTED" "URF=CP1,W8,SRGB24,RS300,V1.4"
expect "mono, 300-600 dpi -> no SRGB24, RS300-600"    mono_multi "$URI" "$LISTED" "URF=CP1,W8,RS300-600,V1.4"
refuse "mono printer is not advertised as colour"     mono_multi "$URI" "$LISTED" "SRGB24"
expect "mono printer -> Color=F"                      mono_multi "$URI" "$LISTED" "Color=F"
expect "duplex printer -> Duplex=T"                   duplex "$URI" "$LISTED" "Duplex=T"
expect "one-sided printer -> Duplex=F"                color300 "$URI" "$LISTED" "Duplex=F"
expect "600 dpi only -> RS600"                        duplex "$URI" "$LISTED" "RS600"

echo "Formats (pdl)"
expect "pdl lists only formats CUPS accepts"          nourf "$URI" "$LISTED" "pdl=application/pdf,image/jpeg"
expect "no image/urf -> URF=none"                     nourf "$URI" "$LISTED" "URF=none"
out="$(run noformats "$URI" "$LISTED")"
if has "accepts none of PDF" "$out"; then ok "queue with no usable formats is refused"; else bad "queue with no usable formats is refused" "$out"; fi

echo "Names"
expect "default name is '<model> (Relay)'"           color300 "$URI" "$LISTED" "name: Test Color 300 (Relay)"
out="$(run color300 "$URI" "$LISTED" "Office Printer")"
if has "name: Office Printer" "$out"; then ok "custom name is used as given"; else bad "custom name is used as given" "$out"; fi

echo "USB connection probe"
expect "listed on USB            -> online"           color300 "$URI" "$LISTED" "probe: online"
expect "not listed (unplugged)   -> offline"          color300 "$URI" "" "probe: offline"
expect "other USB printer only   -> offline"          color300 "$URI" 'direct usb://Other/Thing?serial=ZZZ "x" "x" "" ""' "probe: offline"
expect "network queue (ipp://)   -> online (skipped)" color300 "ipp://printer.local/ipp/print" "" "probe: online"
out="$(STUB_PRINTING=1 run color300 "$URI" "")"
if has "probe: online" "$out"; then ok "busy printing but not listed -> online"; else bad "busy printing but not listed -> online" "$out"; fi

echo "Status summary for the menu bar"
H="$(mktemp -d)"; D="$H/Library/Application Support/PrinterRelay"; mkdir -p "$D"
st() { HOME="$H" PRINTER_RELAY_EXTRA_STATUS_DIR="$H/no-such-dir" "$ROOT/bin/printer-status" | grep '^overall' ; }
w() { printf 'state=%s\nmodel=M\njobs=%s\nqueue=%s\n' "$2" "${3:-0}" "$1" > "$D/status-$1.txt"; }
[ "$(st)" = "overall|none" ] && ok "no relay -> none" || bad "no relay -> none" "$(st)"
w A online;   [ "$(st)" = "overall|online" ]  && ok "online relay -> online" || bad "online relay -> online" "$(st)"
w A offline;  [ "$(st)" = "overall|offline" ] && ok "offline relay -> offline" || bad "offline relay -> offline" "$(st)"
w A stopped;  [ "$(st)" = "overall|none" ]    && ok "stopped relay is ignored -> none" || bad "stopped relay is ignored" "$(st)"
w A online; touch -t 200001010000 "$D/status-A.txt"
[ "$(st)" = "overall|problem" ] && ok "stale status file -> problem (not responding)" || bad "stale status file -> problem" "$(st)"
w A online; w B offline; [ "$(st)" = "overall|offline" ] && ok "one online + one offline -> offline" || bad "mixed -> offline" "$(st)"
rm -rf "$H"

echo "--all (which queues get a relay)"
all() { # fixture queues -> what install.sh --all would set up
  STUB_FIXTURE="$1" STUB_QUEUES="$2" PRINTER_RELAY_LIST_ONLY=1 "$ROOT/install.sh" --all 2>&1
}
Q1="A|usb://T/One?serial=1|true"; Q2="B|usb://T/Two?serial=2|true"
Q_UNSHARED="C|usb://T/Three?serial=3|false"; Q_NET="D|ipp://p.local/ipp|true"
out="$(all color300 "$Q1")";                         [ "$out" = "A|" ] && ok "one shared USB queue -> set up" || bad "one shared USB queue" "$out"
out="$(all color300 "$Q1"$'\n'"$Q_UNSHARED")";       [ "$out" = "A|" ] && ok "unshared USB queue is left out" || bad "unshared USB queue is left out" "$out"
out="$(all color300 "$Q1"$'\n'"$Q_NET")";            [ "$out" = "A|" ] && ok "network queue is left out" || bad "network queue is left out" "$out"
out="$(all color300 "$Q1"$'\n'"$Q2")"
has "A|Test Color 300 (Relay: A)" "$out" && has "B|Test Color 300 (Relay: B)" "$out" && ok "same-model printers get distinct names" || bad "same-model printers get distinct names" "$out"
out="$(all color300 "$Q_UNSHARED"$'\n'"$Q_NET" 2>&1)"
has "No shared USB printers found" "$out" && ok "nothing eligible -> clear message" || bad "nothing eligible -> clear message" "$out"
all color300 "$Q_NET" >/dev/null 2>&1; [ $? -ne 0 ] && ok "nothing eligible -> non-zero exit" || bad "nothing eligible -> non-zero exit"

echo "Always-on (daemon) mode"
# status helper reads the system status folder and reports the mode
H="$(mktemp -d)"; X="$(mktemp -d)"; mkdir -p "$H/Library/Application Support/PrinterRelay"
printf 'state=offline\nmodel=M\njobs=2\nqueue=Z\nmode=daemon\n' > "$X/status-Z.txt"
out="$(HOME="$H" PRINTER_RELAY_EXTRA_STATUS_DIR="$X" "$ROOT/bin/printer-status")"
has "overall|offline" "$out" && has "queue|Z|offline|2|M|daemon" "$out" && ok "status helper reads always-on status and mode" || bad "status helper reads always-on status and mode" "$out"
rm -rf "$H" "$X"
# relay in daemon mode: writes status to PRINTER_RELAY_STATUS_DIR, touches nothing under HOME, sends no notification
H="$(mktemp -d)"; X="$(mktemp -d)"; echo online > "$H/state"
( HOME="$H" PRINTER_RELAY_DRY_RUN=0 PRINTER_RELAY_MODE=daemon PRINTER_RELAY_STATUS_DIR="$X" PRINTER_RELAY_TEST_STATE_FILE="$H/state" \
  PRINTER_RELAY_POLL_SECONDS=1 STUB_FIXTURE=color300 STUB_DEVICE_URI="$URI" "$ROOT/bin/printer-relay" Q >/dev/null 2>&1 & echo $! > "$H/pid" )
sleep 2; kill -TERM "$(cat "$H/pid")" 2>/dev/null; sleep 1
st="$(cat "$X/status-Q.txt" 2>/dev/null)"
has "mode=daemon" "$st" && ok "daemon relay writes status with mode=daemon" || bad "daemon relay writes status with mode=daemon" "$st"
has "state=stopped" "$st" && ok "daemon relay marks itself stopped on TERM" || bad "daemon relay marks itself stopped on TERM" "$st"
[ ! -e "$H/Library" ] && ok "daemon relay creates nothing under HOME" || bad "daemon relay creates nothing under HOME" "$(ls -R "$H/Library" | head -3)"
rm -rf "$H" "$X"

echo "Always-on installer (the parts that need no root)"
PL="$("$ROOT/install-always-on.sh" --print-plist --queue My_Printer --name "Office Printer")"
P="$(mktemp)"; printf '%s\n' "$PL" > "$P"
plutil -lint "$P" >/dev/null 2>&1 && ok "service definition is a valid plist" || bad "service definition is a valid plist"
has "<key>UserName</key><string>nobody</string>" "$PL" && ok "service runs as 'nobody', not root" || bad "service runs as 'nobody', not root"
has "/Library/PrinterRelay/printer-relay" "$PL" && ok "service runs the root-owned copy" || bad "service runs the root-owned copy"
has "PRINTER_RELAY_MODE</key><string>daemon" "$PL" && ok "service runs in daemon mode" || bad "service runs in daemon mode"
case "$PL" in *"/Users/"*|*"/opt/homebrew"*) bad "service never points at user-writable folders" "$(echo "$PL" | grep -E '/Users/|/opt/homebrew')" ;; *) ok "service never points at user-writable folders" ;; esac
has "com.printerrelay.daemon.my-printer" "$PL" && has "<string>Office Printer</string>" "$PL" && ok "label and display name are in the definition" || bad "label and display name are in the definition"
rm -f "$P"
out="$("$ROOT/install-always-on.sh" --root-phase --queue Q 2>&1 || true)"
has "must run as root" "$out" && ok "the system part refuses to run without root" || bad "the system part refuses to run without root" "$out"
out="$("$ROOT/install-always-on.sh" --queue 'bad;name' 2>&1 || true)"
has "unsupported characters" "$out" && ok "unsafe queue names are rejected" || bad "unsafe queue names are rejected" "$out"
out="$("$ROOT/uninstall-always-on.sh" 2>&1 || true)"
has "Usage" "$out" && ok "uninstaller without arguments shows usage" || bad "uninstaller without arguments shows usage" "$out"

echo "USB-like connection types without unplug alerts"
expect "ippusb:// queue -> says detection is unavailable" color300 "ippusb://HP/ipp/print?uuid=1" "" "detection: unavailable (ippusb"
expect "captusb:// queue -> says detection is unavailable" color300 "captusb://Canon/LBP3200?drv=capt&serial=1" "" "detection: unavailable (captusb"
expect "plain usb:// queue -> detection works"            color300 "$URI" "$LISTED" "detection: usb"
expect "network queue -> not applicable"                  color300 "ipp://p.local/ipp" "" "detection: not applicable"
Q_IPPUSB="E|ippusb://HP/ipp/print?uuid=1|true"
out="$(all color300 "$Q1"$'\n'"$Q_IPPUSB" 2>&1)"
has "Skipping 'E'" "$out" && has "A|" "$out" && ok "--all explains why an ippusb:// queue is skipped" || bad "--all explains why an ippusb:// queue is skipped" "$out"
doc() { # fixture uri cupslog -> doctor output (stubs; takes ~3s because of the Bonjour browse)
  STUB_FIXTURE="$1" STUB_DEVICE_URI="$2" STUB_USB_LINES="direct $URI x" PRINTER_RELAY_CUPS_LOG="$3" PRINTER_RELAY_EXTRA_STATUS_DIR=/nonexistent "$ROOT/bin/printer-doctor" Q 2>&1
}
LOGBAD="$(mktemp)"; LOGOK="$(mktemp)"
printf 'E [28/Nov/2026:10:00:00 +0530] [Job 9] Bad CPU type in executable\n' > "$LOGBAD"
printf 'I [28/Nov/2026:10:00:00 +0530] [Job 9] Job completed.\n' > "$LOGOK"
out="$(doc color300 "$URI" "$LOGBAD")"
has "Bad CPU type" "$out" && has "apple-silicon-printer-drivers" "$out" && ok "doctor flags driver failures and points to Apple Silicon drivers" || bad "doctor flags driver failures" "$(echo "$out" | head -8)"
out="$(doc color300 "$URI" "$LOGOK")"
has "No printer-driver failures" "$out" && ok "doctor is quiet when the CUPS log is clean" || bad "doctor is quiet when the CUPS log is clean"
out="$(doc color300 "ippusb://HP/ipp/print?uuid=1" "$LOGOK")"
has "'ippusb' connection, which unplug alerts cannot watch" "$out" && ok "doctor warns for ippusb:// queues" || bad "doctor warns for ippusb:// queues" "$(echo "$out" | head -6)"
rm -f "$LOGBAD" "$LOGOK"

echo
echo "$PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
