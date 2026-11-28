#!/bin/bash
# Removes the USB Printer Relay LaunchAgent. Usage: ./uninstall.sh --queue QUEUE | --all
set -u
[ "${PRINTER_RELAY_OS:-$(uname -s)}" = Linux ] && exec "$(cd "$(dirname "$0")" && pwd)/uninstall-linux.sh" "$@"
APPDIR="$HOME/Library/Application Support/PrinterRelay"
DOMAIN="gui/$(id -u)"

remove() {
  local plist="$1" label
  label="$(basename "$plist" .plist)"
  launchctl bootout "$DOMAIN/$label" 2>/dev/null || true
  rm -f "$plist"
  echo "Removed $label"
}

case "${1:-}" in
  --queue)
    [ -n "${2:-}" ] || { echo "Usage: $0 --queue QUEUE | --all" >&2; exit 1; }
    label="com.printerrelay.$(printf '%s' "$2" | tr '[:upper:]' '[:lower:]' | tr -c 'a-z0-9.\n-' '-')"
    p="$HOME/Library/LaunchAgents/$label.plist"
    [ -f "$p" ] && remove "$p" || echo "Nothing installed for queue '$2'." ;;
  --all)
    for p in "$HOME"/Library/LaunchAgents/com.printerrelay.*.plist; do [ -f "$p" ] && remove "$p"; done
    rm -rf "$APPDIR" ;;
  *) echo "Usage: $0 --queue QUEUE | --all" >&2; exit 1 ;;
esac
rm -f "$APPDIR"/status-*.txt.tmp
if ! ls "$HOME"/Library/LaunchAgents/com.printerrelay.*.plist >/dev/null 2>&1; then
  # Last relay removed: make sure the menu bar app is really gone (a running app does not
  # quit just because its files were deleted).
  if lsappinfo find bundleid=com.printerrelay.app 2>/dev/null | grep -q .; then
    osascript -e 'tell application id "com.printerrelay.app" to quit' >/dev/null 2>&1 || true
    for _ in 1 2 3 4 5 6 7 8; do
      lsappinfo find bundleid=com.printerrelay.app 2>/dev/null | grep -q . || break
      sleep 1
    done
    pid="$(lsappinfo info -only pid "$(lsappinfo find bundleid=com.printerrelay.app 2>/dev/null)" 2>/dev/null | sed -n 's/.*"pid"=\([0-9]*\).*/\1/p')"
    [ -n "$pid" ] && kill "$pid" 2>/dev/null
  fi
  defaults delete com.printerrelay.app 2>/dev/null || true
fi
# Logs in ~/Library/Logs/PrinterRelay-*.log are left in place.
