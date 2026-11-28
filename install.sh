#!/bin/bash
# Installs an USB Printer Relay LaunchAgent for one shared CUPS queue.
# Usage: ./install.sh [--queue QUEUE] [--name "Display name"] [--yes] [--test]
#   --test  advertise the printer in the foreground (Ctrl-C to stop) without installing,
#           so you can try printing from your iPhone first.
set -eu

QUEUE=""; NAME=""; YES=0; TEST=0
while [ $# -gt 0 ]; do
  case "$1" in
    --queue) QUEUE="$2"; shift 2 ;;
    --name)  NAME="$2";  shift 2 ;;
    --yes|-y) YES=1; shift ;;
    --test)  TEST=1; shift ;;
    -h|--help) sed -n '2,5p' "$0"; exit 0 ;;
    *) echo "Unknown option: $1" >&2; exit 1 ;;
  esac
done

[ "$(uname)" = "Darwin" ] || { echo "macOS only." >&2; exit 1; }
for t in lpstat lpoptions ipptool dns-sd launchctl; do
  command -v "$t" >/dev/null || { echo "Missing required tool: $t" >&2; exit 1; }
done

SRC="$(cd "$(dirname "$0")" && pwd)"
confirm() { [ "$YES" = 1 ] && return 0; read -r -p "$1 [y/N] " a; [ "$a" = y ] || [ "$a" = Y ]; }
is_shared() { lpoptions -p "$1" 2>/dev/null | grep -q 'printer-is-shared=true'; }

# 1. Pick a queue (shared ones are offered first).
if [ -z "$QUEUE" ]; then
  ALL=(); while IFS= read -r q; do [ -n "$q" ] && ALL+=("$q"); done < <(lpstat -e 2>/dev/null)
  [ ${#ALL[@]} -gt 0 ] || { echo "No printers found. Plug in your USB printer and add it in System Settings > Printers & Scanners first." >&2; exit 1; }
  echo "Printer queues:"
  i=1; for q in "${ALL[@]}"; do
    is_shared "$q" && tag="shared" || tag="not shared"; echo "  $i) $q ($tag)"; i=$((i+1))
  done
  if [ ${#ALL[@]} -eq 1 ]; then QUEUE="${ALL[0]}"
  else read -r -p "Choose a number: " n; QUEUE="${ALL[$((n-1))]:-}"; fi
  [ -n "$QUEUE" ] || { echo "Invalid choice." >&2; exit 1; }
fi
case "$QUEUE" in *[!A-Za-z0-9_.-]*|"") echo "Queue name '$QUEUE' has unsupported characters." >&2; exit 1 ;; esac
lpstat -p "$QUEUE" >/dev/null 2>&1 || { echo "No such queue: $QUEUE" >&2; exit 1; }

# 1b. Network printers that support AirPrint are already visible to phones; relaying one would
#     only add a duplicate. This tool is for printers connected by USB.
QURI="$(lpstat -v "$QUEUE" 2>/dev/null | sed -n 's/^device for [^:]*: //p' | head -1)"
case "$QURI" in
  dnssd://*|ipp://*|ipps://*)
    echo "Queue '$QUEUE' is a network printer (${QURI%%\?*}), not a USB printer."
    echo "If it supports AirPrint, your iPhone already sees it, and this would add a duplicate entry."
    confirm "Continue anyway?" || { echo "Nothing installed."; exit 1; } ;;
esac

# 2. The queue must be shared for other devices to print to it.
if ! is_shared "$QUEUE"; then
  echo "Queue '$QUEUE' is not shared, so iPhones could not print to it."
  if confirm "Share it now (lpadmin -o printer-is-shared=true)?"; then
    lpadmin -p "$QUEUE" -o printer-is-shared=true || sudo lpadmin -p "$QUEUE" -o printer-is-shared=true
  else echo "Aborting: share the queue and re-run." >&2; exit 1; fi
fi

# 2b. iOS prints as an anonymous user. If the queue is restricted to specific users,
#     CUPS answers Create-Job with client-error-not-authorized and nothing prints.
ALLOWED="$(ipptool -tv "ipp://localhost/printers/$QUEUE" get-printer-attributes.test 2>/dev/null \
  | sed -n 's/^ *requesting-user-name-allowed ([^)]*) = //p' | head -1)"
if [ -n "$ALLOWED" ] && [ "$ALLOWED" != "all" ]; then
  echo "Queue '$QUEUE' only accepts jobs from specific users ($ALLOWED)."
  echo "iPhones print anonymously, so their jobs would be rejected."
  echo "(Same as System Settings > General > Sharing > Printer Sharing (i) > Users: Everyone.)"
  if confirm "Allow all users on this queue (lpadmin -u allow:all)?"; then
    lpadmin -p "$QUEUE" -u allow:all 2>/dev/null || sudo lpadmin -p "$QUEUE" -u allow:all
  else
    echo "Continuing, but printing from iOS will fail until this is changed." >&2
  fi
fi

# 3. CUPS must be reachable on the network (macOS does this when Printer Sharing is on).
if ! nc -z -w2 "$(ipconfig getifaddr en0 2>/dev/null || ipconfig getifaddr en1 2>/dev/null || echo 127.0.0.1)" 631 2>/dev/null; then
  echo "Warning: nothing is listening on port 631 on your network address."
  echo "  Turn on Printer Sharing: System Settings > General > Sharing > Printer Sharing."
fi

LABEL="com.printerrelay.$(printf '%s' "$QUEUE" | tr '[:upper:]' '[:lower:]' | tr -c 'a-z0-9.\n-' '-')"

# Test mode: run in the foreground, install nothing.
if [ "$TEST" = 1 ]; then
  if launchctl print "gui/$(id -u)/$LABEL" >/dev/null 2>&1; then
    echo "The relay for '$QUEUE' is already installed and running; try printing from your phone now,"
    echo "or run ./uninstall.sh --queue $QUEUE first to test from scratch." >&2
    exit 1
  fi
  echo "Test mode: advertising '$QUEUE' until you press Ctrl-C. Nothing is installed."
  echo "On your iPhone open Share > Print > Select Printer and print something."
  exec "$SRC/bin/printer-relay" "$QUEUE" "${NAME:-USB Printer Relay (test)}"
fi

# 4. Install files and the LaunchAgent.
APPDIR="$HOME/Library/Application Support/PrinterRelay"
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
LOG="$HOME/Library/Logs/PrinterRelay-$QUEUE.log"
mkdir -p "$APPDIR" "$HOME/Library/LaunchAgents" "$HOME/Library/Logs"
install -m 755 "$SRC/bin/printer-relay" "$APPDIR/printer-relay"
install -m 755 "$SRC/bin/printer-doctor" "$APPDIR/printer-doctor"

# Menu bar app: status icon + notifications under their own name (not Script Editor).
install -m 755 "$SRC/bin/printer-status" "$APPDIR/printer-status"
APP="$APPDIR/USB Printer Relay.app"
if lsappinfo find bundleid=com.printerrelay.app 2>/dev/null | grep -q .; then
  osascript -e 'tell application id "com.printerrelay.app" to quit' >/dev/null 2>&1 || true
  sleep 1
fi
rm -rf "$APP"
if osacompile -s -o "$APP" "$SRC/menubar/menubar.applescript" 2>/dev/null; then
  plutil -replace CFBundleIdentifier -string "com.printerrelay.app" "$APP/Contents/Info.plist"
  plutil -replace CFBundleName -string "USB Printer Relay" "$APP/Contents/Info.plist"
  plutil -replace LSUIElement -bool true "$APP/Contents/Info.plist"
  codesign --force --deep -s - "$APP" >/dev/null 2>&1 || true
else
  echo "Note: could not build the menu bar app; no status icon or notifications."
fi

xml() { printf '%s' "$1" | sed -e 's/&/\&amp;/g' -e 's/</\&lt;/g' -e 's/>/\&gt;/g'; }
{
cat <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>Label</key><string>$(xml "$LABEL")</string>
  <key>ProgramArguments</key><array>
    <string>$(xml "$APPDIR/printer-relay")</string>
    <string>$(xml "$QUEUE")</string>
EOF
[ -n "$NAME" ] && echo "    <string>$(xml "$NAME")</string>"
cat <<EOF
  </array>
  <key>EnvironmentVariables</key><dict>
    <key>PATH</key><string>/usr/bin:/bin:/usr/sbin:/sbin</string>
  </dict>
  <key>RunAtLoad</key><true/>
  <key>KeepAlive</key><true/>
  <key>ThrottleInterval</key><integer>30</integer>
  <key>StandardOutPath</key><string>$(xml "$LOG")</string>
  <key>StandardErrorPath</key><string>$(xml "$LOG")</string>
</dict></plist>
EOF
} > "$PLIST"
plutil -lint "$PLIST" >/dev/null

DOMAIN="gui/$(id -u)"
if launchctl print "$DOMAIN/$LABEL" >/dev/null 2>&1; then
  launchctl bootout "$DOMAIN/$LABEL" 2>/dev/null || true
  for _ in 1 2 3 4 5 6 7 8 9 10; do   # bootout is asynchronous; wait until it is gone
    launchctl print "$DOMAIN/$LABEL" >/dev/null 2>&1 || break
    sleep 1
  done
fi
ok=0
for _ in 1 2 3; do
  if launchctl bootstrap "$DOMAIN" "$PLIST" 2>/dev/null; then ok=1; break; fi
  sleep 2
done
[ "$ok" = 1 ] || { echo "Could not start the service. Try: launchctl bootstrap $DOMAIN \"$PLIST\"" >&2; exit 1; }
launchctl kickstart -k "$DOMAIN/$LABEL" >/dev/null 2>&1 || true

echo
echo "Installed. Your USB printer ('$QUEUE') is now available to iPhones and iPads on this network."
echo "  Label: $LABEL"
echo "  Log:   $LOG"
echo "On your iPhone: Share > Print > Select Printer. Keep this Mac awake and logged in."
echo "If something is wrong, run: \"$APPDIR/printer-doctor\" $QUEUE"
echo "A printer icon appears in the menu bar while the relay runs, and you get a notification"
echo "if the USB printer is unplugged or switched off. Hide the icon from its menu; show it again with:"
echo "  \"$APPDIR/printer-relay\" --menubar show"
echo "The first time, USB Printer Relay sends a test notification. If you do not see it, turn on"
echo "System Settings > Notifications > USB Printer Relay (macOS does not always ask)."
echo "Remove with: ./uninstall.sh --queue $QUEUE"
