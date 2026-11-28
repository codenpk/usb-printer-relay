#!/bin/bash
# Removes the USB Printer Relay systemd user service. Usage: ./uninstall.sh --queue QUEUE | --all
set -u
BIN="${XDG_DATA_HOME:-$HOME/.local/share}/usb-printer-relay"
UNITDIR="${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user"
remove() {
  local u; u="$(basename "$1")"
  systemctl --user disable --now "$u" 2>/dev/null || true
  rm -f "$1"; echo "Removed $u"
}
case "${1:-}" in
  --queue)
    [ -n "${2:-}" ] || { echo "Usage: $0 --queue QUEUE | --all" >&2; exit 1; }
    f="$UNITDIR/usb-printer-relay-$2.service"
    [ -f "$f" ] && remove "$f" || echo "Nothing installed for queue '$2'." ;;
  --all)
    for f in "$UNITDIR"/usb-printer-relay-*.service; do [ -f "$f" ] && remove "$f"; done
    rm -rf "$BIN" ;;
  *) echo "Usage: $0 --queue QUEUE | --all" >&2; exit 1 ;;
esac
systemctl --user daemon-reload 2>/dev/null || true
rm -f "${XDG_STATE_HOME:-$HOME/.local/state}"/usb-printer-relay/status-*.txt.tmp
