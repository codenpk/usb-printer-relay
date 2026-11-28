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
st() { HOME="$H" "$ROOT/bin/printer-status" | grep '^overall' ; }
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

echo
echo "$PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
