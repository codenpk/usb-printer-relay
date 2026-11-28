#!/bin/bash
# Optional "always-on" mode: shares your USB printer from the moment the Mac boots, even before
# anyone logs in and after logging out, using a system service (LaunchDaemon).
# Usage: ./install-always-on.sh [--queue QUEUE] [--name "Display name"] [--yes]
#   Run it as yourself (NOT with sudo). It asks for your password once, only for the system part.
# Needs: the queue already shared (./install.sh does that). Undo with ./uninstall-always-on.sh.
set -eu

QUEUE=""; NAME=""; YES=0; ROOT_PHASE=0; PRINT_PLIST=0
while [ $# -gt 0 ]; do
  case "$1" in
    --queue) QUEUE="$2"; shift 2 ;;
    --name)  NAME="$2";  shift 2 ;;
    --yes|-y) YES=1; shift ;;
    --root-phase) ROOT_PHASE=1; shift ;;   # internal: the part that runs as root
    --print-plist) PRINT_PLIST=1; shift ;; # internal: show the service definition and exit (tests)
    -h|--help) sed -n '2,6p' "$0"; exit 0 ;;
    *) echo "Unknown option: $1" >&2; exit 1 ;;
  esac
done

SRC="$(cd "$(dirname "$0")" && pwd)"
SYS_DIR="/Library/PrinterRelay"            # root-owned: the service never runs anything user-writable
RUN_DIR="$SYS_DIR/run"                     # status the menu bar app reads
DAEMON_USER="nobody"                       # least privilege: the relay needs no root rights

case "$QUEUE" in *[!A-Za-z0-9_.-]*) echo "Queue name '$QUEUE' has unsupported characters." >&2; exit 1 ;; esac
SAFE="$(printf '%s' "$QUEUE" | tr '[:upper:]' '[:lower:]' | tr -c 'a-z0-9.\n-' '-')"
DLABEL="com.printerrelay.daemon.$SAFE"
DPLIST="/Library/LaunchDaemons/$DLABEL.plist"
DLOG="/var/log/printer-relay-$QUEUE.log"

xml() { printf '%s' "$1" | sed -e 's/&/\&amp;/g' -e 's/</\&lt;/g' -e 's/>/\&gt;/g'; }
write_plist() {
  cat <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>Label</key><string>$(xml "$DLABEL")</string>
  <key>UserName</key><string>$DAEMON_USER</string>
  <key>ProgramArguments</key><array>
    <string>/bin/bash</string>
    <string>$SYS_DIR/printer-relay</string>
    <string>$(xml "$QUEUE")</string>
EOF
  [ -n "$NAME" ] && echo "    <string>$(xml "$NAME")</string>"
  cat <<EOF
  </array>
  <key>EnvironmentVariables</key><dict>
    <key>PATH</key><string>/usr/bin:/bin:/usr/sbin:/sbin</string>
    <key>PRINTER_RELAY_MODE</key><string>daemon</string>
    <key>PRINTER_RELAY_STATUS_DIR</key><string>$RUN_DIR</string>
    <key>HOME</key><string>/var/empty</string>
  </dict>
  <key>RunAtLoad</key><true/>
  <key>KeepAlive</key><true/>
  <key>ThrottleInterval</key><integer>30</integer>
  <key>StandardOutPath</key><string>$DLOG</string>
  <key>StandardErrorPath</key><string>$DLOG</string>
</dict></plist>
EOF
}

if [ "$PRINT_PLIST" = 1 ]; then write_plist; exit 0; fi

# ---------------------------------------------------------------- root phase
if [ "$ROOT_PHASE" = 1 ]; then
  [ "$(id -u)" = 0 ] || { echo "The system part must run as root (use the script without --root-phase)." >&2; exit 1; }
  [ -n "$QUEUE" ] || { echo "No queue given." >&2; exit 1; }
  [ -f "$SRC/bin/printer-relay" ] || { echo "Cannot find bin/printer-relay next to this script." >&2; exit 1; }
  id "$DAEMON_USER" >/dev/null 2>&1 || { echo "User '$DAEMON_USER' does not exist on this Mac." >&2; exit 1; }

  mkdir -p "$SYS_DIR" "$RUN_DIR"
  chown root:wheel "$SYS_DIR"; chmod 755 "$SYS_DIR"
  install -o root -g wheel -m 755 "$SRC/bin/printer-relay" "$SYS_DIR/printer-relay"
  chown "$DAEMON_USER" "$RUN_DIR"; chmod 755 "$RUN_DIR"        # world-readable status, writable by the service only
  : > "$DLOG"; chown "$DAEMON_USER" "$DLOG"; chmod 644 "$DLOG"

  write_plist > "$DPLIST"
  chown root:wheel "$DPLIST"; chmod 644 "$DPLIST"
  plutil -lint "$DPLIST" >/dev/null

  launchctl bootout "system/$DLABEL" 2>/dev/null || true
  for _ in 1 2 3 4 5 6 7 8 9 10; do launchctl print "system/$DLABEL" >/dev/null 2>&1 || break; sleep 1; done
  launchctl bootstrap system "$DPLIST"
  launchctl kickstart -k "system/$DLABEL" >/dev/null 2>&1 || true
  exit 0
fi

# ---------------------------------------------------------------- user phase
[ "$(uname)" = "Darwin" ] || { echo "macOS only." >&2; exit 1; }
if [ "$(id -u)" = 0 ]; then
  echo "Please run this script as yourself, not with sudo. It asks for your password only when needed." >&2
  exit 1
fi
for t in lpstat lpoptions ipptool dns-sd launchctl sudo; do
  command -v "$t" >/dev/null || { echo "Missing required tool: $t" >&2; exit 1; }
done
# shellcheck source=lib/user-files.sh
. "$SRC/lib/user-files.sh"
confirm() { [ "$YES" = 1 ] && return 0; read -r -p "$1 [y/N] " a; [ "$a" = y ] || [ "$a" = Y ]; }
is_shared() { lpoptions -p "$1" 2>/dev/null | grep -q 'printer-is-shared=true'; }
uri_of() { lpstat -v "$1" 2>/dev/null | sed -n 's/^device for [^:]*: //p' | head -1; }

# 1. Pick a shared USB queue.
if [ -z "$QUEUE" ]; then
  CAND=""
  while IFS= read -r q; do
    [ -n "$q" ] || continue
    is_shared "$q" || continue
    case "$(uri_of "$q")" in usb://*) CAND="$CAND$q"$'\n' ;; esac
  done < <(lpstat -e 2>/dev/null)
  [ -n "$CAND" ] || { echo "No shared USB printer found. Run ./install.sh first (it shares the printer), then re-run this." >&2; exit 1; }
  if [ "$(printf '%s' "$CAND" | grep -c .)" -eq 1 ]; then
    QUEUE="$(printf '%s' "$CAND" | head -1)"
  else
    echo "Shared USB printers:"; printf '%s' "$CAND" | awk '{print "  " NR ") " $0}'
    read -r -p "Choose a number: " n; QUEUE="$(printf '%s' "$CAND" | sed -n "${n:-0}p")"
  fi
  [ -n "$QUEUE" ] || { echo "Invalid choice." >&2; exit 1; }
  set -- --queue "$QUEUE"; [ -n "$NAME" ] && set -- "$@" --name "$NAME"; [ "$YES" = 1 ] && set -- "$@" --yes
  exec "$0" "$@"
fi
lpstat -p "$QUEUE" >/dev/null 2>&1 || { echo "No such queue: $QUEUE" >&2; exit 1; }
case "$(uri_of "$QUEUE")" in
  usb://*) ;;
  *) echo "Queue '$QUEUE' is not a USB printer; always-on mode is made for USB printers." >&2; exit 1 ;;
esac
if ! is_shared "$QUEUE"; then
  echo "Queue '$QUEUE' is not shared. Run ./install.sh --queue $QUEUE first, which shares it, then re-run this." >&2; exit 1
fi
ALLOWED="$(ipptool -tv "ipp://localhost/printers/$QUEUE" get-printer-attributes.test 2>/dev/null \
  | sed -n 's/^ *requesting-user-name-allowed ([^)]*) = //p' | head -1)"
if [ -n "$ALLOWED" ] && [ "$ALLOWED" != "all" ]; then
  echo "Queue '$QUEUE' only accepts specific users, so phones could not print. Run ./install.sh --queue $QUEUE first." >&2; exit 1
fi

# 2. Explain, then confirm.
cat <<EOF
Always-on mode for '$QUEUE'

  What changes:
    - A system service (runs as the unprivileged user '$DAEMON_USER', not root) shares the printer
      from boot, even before login and after logout.
    - Its files live in $SYS_DIR (owned by root) and $DPLIST.
    - The normal per-user relay for this printer is stopped and replaced.
    - The menu bar icon and unplug alerts still work while you are logged in (the app starts at login).
  Needs your password once (sudo) for the system part. Undo: ./uninstall-always-on.sh --queue $QUEUE
EOF
confirm "Continue?" || { echo "Nothing changed."; exit 1; }

# 3. Per-user parts: helper files, the menu bar app (it also notifies for always-on printers).
install_user_files
install_menubar_login_item

# 4. Stop the normal per-user relay for this queue (kept on disk so it can be restored on failure).
LABEL="com.printerrelay.$SAFE"
AGENT_PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
GUI="gui/$(id -u)"
if launchctl print "$GUI/$LABEL" >/dev/null 2>&1; then
  launchctl bootout "$GUI/$LABEL" 2>/dev/null || true
  for _ in 1 2 3 4 5 6 7 8 9 10; do launchctl print "$GUI/$LABEL" >/dev/null 2>&1 || break; sleep 1; done
fi

# 5. The system part, as root.
set -- --root-phase --queue "$QUEUE"; [ -n "$NAME" ] && set -- "$@" --name "$NAME"
if ! sudo "$SRC/install-always-on.sh" "$@"; then
  echo "The system part failed; restoring the normal per-user relay." >&2
  [ -f "$AGENT_PLIST" ] && launchctl bootstrap "$GUI" "$AGENT_PLIST" 2>/dev/null || true
  exit 1
fi
rm -f "$AGENT_PLIST"

# 6. Check that it really started (status appears in the run folder when the service is up).
STATUS="$RUN_DIR/status-$QUEUE.txt"
up=0
for _ in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15; do
  if [ -f "$STATUS" ] && grep -q '^mode=daemon' "$STATUS" 2>/dev/null && ! grep -q '^state=stopped' "$STATUS"; then up=1; break; fi
  sleep 1
done
echo
if [ "$up" = 1 ]; then
  echo "Always-on mode is running for '$QUEUE' ($(sed -n 's/^state=//p' "$STATUS"))."
  echo "  It now starts at boot, before login. Health check: ./doctor.sh $QUEUE"
else
  echo "The service was installed but did not report in within 15 seconds." >&2
  echo "  Log: $DLOG" >&2
  echo "  Try: sudo launchctl kickstart -k system/$DLABEL   or undo: ./uninstall-always-on.sh --queue $QUEUE" >&2
  exit 1
fi
