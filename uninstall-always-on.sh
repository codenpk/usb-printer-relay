#!/bin/bash
# Removes always-on mode. Usage: ./uninstall-always-on.sh --queue QUEUE | --all
#   Run it as yourself (NOT with sudo). It asks for your password once.
# Afterwards, ./install.sh --queue QUEUE sets up the normal per-user mode again.
set -eu

QUEUE=""; ALL=0; ROOT_PHASE=0
while [ $# -gt 0 ]; do
  case "$1" in
    --queue) QUEUE="$2"; shift 2 ;;
    --all)   ALL=1; shift ;;
    --root-phase) ROOT_PHASE=1; shift ;;   # internal
    -h|--help) sed -n '2,4p' "$0"; exit 0 ;;
    *) echo "Unknown option: $1" >&2; exit 1 ;;
  esac
done
SYS_DIR="/Library/PrinterRelay"

remove_one() { # $1 = plist path (root phase)
  local plist="$1" label q
  label="$(basename "$plist" .plist)"
  q="$(plutil -extract ProgramArguments.2 raw -o - "$plist" 2>/dev/null || true)"
  launchctl bootout "system/$label" 2>/dev/null || true
  rm -f "$plist"
  [ -n "$q" ] && rm -f "$SYS_DIR/run/status-$q.txt" "/var/log/printer-relay-$q.log"
  echo "Removed $label"
}

if [ "$ROOT_PHASE" = 1 ]; then
  [ "$(id -u)" = 0 ] || { echo "The system part must run as root." >&2; exit 1; }
  if [ "$ALL" = 1 ]; then
    for p in /Library/LaunchDaemons/com.printerrelay.daemon.*.plist; do [ -f "$p" ] && remove_one "$p"; done
  else
    case "$QUEUE" in ""|*[!A-Za-z0-9_.-]*) echo "Invalid queue name." >&2; exit 1 ;; esac
    safe="$(printf '%s' "$QUEUE" | tr '[:upper:]' '[:lower:]' | tr -c 'a-z0-9.\n-' '-')"
    p="/Library/LaunchDaemons/com.printerrelay.daemon.$safe.plist"
    if [ -f "$p" ]; then remove_one "$p"; else echo "No always-on service for '$QUEUE'."; fi
  fi
  # Last one gone: remove the system folder as well.
  if ! ls /Library/LaunchDaemons/com.printerrelay.daemon.*.plist >/dev/null 2>&1; then rm -rf "$SYS_DIR"; fi
  exit 0
fi

[ "$(id -u)" != 0 ] || { echo "Please run this as yourself, not with sudo." >&2; exit 1; }
{ [ "$ALL" = 1 ] || [ -n "$QUEUE" ]; } || { echo "Usage: $0 --queue QUEUE | --all" >&2; exit 1; }
SRC="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=lib/user-files.sh
. "$SRC/lib/user-files.sh"

set -- --root-phase; [ "$ALL" = 1 ] && set -- "$@" --all || set -- "$@" --queue "$QUEUE"
sudo "$SRC/uninstall-always-on.sh" "$@"

# No always-on printers left: the menu bar app no longer needs to start at login.
if ! ls /Library/LaunchDaemons/com.printerrelay.daemon.*.plist >/dev/null 2>&1; then
  remove_menubar_login_item
  if ! ls "$HOME"/Library/LaunchAgents/com.printerrelay.*.plist >/dev/null 2>&1; then
    if lsappinfo find bundleid=com.printerrelay.app 2>/dev/null | grep -q .; then
      osascript -e 'tell application id "com.printerrelay.app" to quit' >/dev/null 2>&1 || true
    fi
  fi
fi
echo "Done. To share it again in the normal per-user mode: ./install.sh${QUEUE:+ --queue $QUEUE}"
