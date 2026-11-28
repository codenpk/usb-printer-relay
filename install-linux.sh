#!/bin/bash
# Linux installer: runs USB Printer Relay as a systemd *user* service for one shared CUPS queue.
# Usage: ./install.sh [--queue QUEUE] [--name "Display name"] [--yes] [--test]
#   --test  advertise in the foreground (Ctrl-C to stop) without installing.
# Needs: cups (lpstat, lpoptions, lpadmin), ipptool (Debian/Ubuntu: cups-ipp-utils),
#        avahi-publish (Debian/Ubuntu: avahi-utils), a running avahi-daemon, systemd.
set -eu
QUEUE=""; NAME=""; YES=0; TEST=0
while [ $# -gt 0 ]; do
  case "$1" in
    --queue) QUEUE="$2"; shift 2 ;;
    --name)  NAME="$2";  shift 2 ;;
    --yes|-y) YES=1; shift ;;
    --test)  TEST=1; shift ;;
    --all)   echo "--all is not available on Linux yet; run once per queue with --queue." >&2; exit 1 ;;
    -h|--help) sed -n '2,6p' "$0"; exit 0 ;;
    *) echo "Unknown option: $1" >&2; exit 1 ;;
  esac
done

missing=""
for t in lpstat lpoptions ipptool avahi-publish; do command -v "$t" >/dev/null || missing="$missing $t"; done
if [ -n "$missing" ]; then
  echo "Missing required tools:$missing" >&2
  echo "  Debian/Ubuntu: sudo apt install cups cups-ipp-utils avahi-daemon avahi-utils" >&2
  echo "  Fedora:        sudo dnf install cups avahi avahi-tools" >&2
  exit 1
fi
[ "$TEST" = 1 ] || command -v systemctl >/dev/null || { echo "systemd (systemctl) is required to install; use --test without it." >&2; exit 1; }

SRC="$(cd "$(dirname "$0")" && pwd)"
confirm() { [ "$YES" = 1 ] && return 0; read -r -p "$1 [y/N] " a; [ "$a" = y ] || [ "$a" = Y ]; }
is_shared() { lpoptions -p "$1" 2>/dev/null | grep -q 'printer-is-shared=true'; }

if [ -z "$QUEUE" ]; then
  Q=(); while IFS= read -r q; do [ -n "$q" ] && Q+=("$q"); done < <(lpstat -e 2>/dev/null)
  [ ${#Q[@]} -gt 0 ] || { echo "No printers found. Add your USB printer in your system's printer settings (or http://localhost:631) first." >&2; exit 1; }
  echo "Printer queues:"
  i=1; for q in "${Q[@]}"; do is_shared "$q" && tag="shared" || tag="not shared"; echo "  $i) $q ($tag)"; i=$((i+1)); done
  if [ ${#Q[@]} -eq 1 ]; then QUEUE="${Q[0]}"; else read -r -p "Choose a number: " n; QUEUE="${Q[$((n-1))]:-}"; fi
  [ -n "$QUEUE" ] || { echo "Invalid choice." >&2; exit 1; }
fi
case "$QUEUE" in *[!A-Za-z0-9_.-]*|"") echo "Queue name '$QUEUE' has unsupported characters." >&2; exit 1 ;; esac
lpstat -p "$QUEUE" >/dev/null 2>&1 || { echo "No such queue: $QUEUE" >&2; exit 1; }

QURI="$(lpstat -v "$QUEUE" 2>/dev/null | sed -n 's/^device for [^:]*: //p' | head -1)"
case "$QURI" in
  dnssd://*|ipp://*|ipps://*)
    echo "Queue '$QUEUE' is a network printer, not a USB printer. If it supports AirPrint your phone already sees it."
    confirm "Continue anyway?" || { echo "Nothing installed."; exit 1; } ;;
  ippusb://*)
    echo "'$QUEUE' is an IPP-over-USB printer (ippusb://). On Linux this is normally handled by ipp-usb, which already"
    echo "announces the printer to phones over Avahi, so you most likely do not need this relay for it."
    echo "(Check: avahi-browse -rt _ipp._tcp. If the printer disappears right after plugging in, see the README:"
    echo " the 'usblp' kernel driver and ipp-usb can fight over the port.)"
    confirm "Install the relay anyway? Phones may then list the printer twice, and unplug alerts won't work." \
      || { echo "Nothing installed."; exit 1; } ;;
  *usb://*|*:/usb/*)
    echo "Note: '$QUEUE' uses the '${QURI%%:*}' connection. Sharing works, but unplug alerts only cover plain usb://." ;;
esac

if ! is_shared "$QUEUE"; then
  echo "Queue '$QUEUE' is not shared, so phones could not print to it."
  if confirm "Share it now (lpadmin -o printer-is-shared=true)?"; then
    lpadmin -p "$QUEUE" -o printer-is-shared=true 2>/dev/null || sudo lpadmin -p "$QUEUE" -o printer-is-shared=true
  else echo "Aborting: share the queue and re-run." >&2; exit 1; fi
fi
ALLOWED="$(ipptool -tv "ipp://localhost/printers/$QUEUE" get-printer-attributes.test 2>/dev/null \
  | sed -n 's/^ *requesting-user-name-allowed ([^)]*) = //p' | head -1)"
if [ -n "$ALLOWED" ] && [ "$ALLOWED" != "all" ]; then
  echo "Queue '$QUEUE' only accepts jobs from specific users ($ALLOWED); phones print anonymously."
  if confirm "Allow all users on this queue (lpadmin -u allow:all)?"; then
    lpadmin -p "$QUEUE" -u allow:all 2>/dev/null || sudo lpadmin -p "$QUEUE" -u allow:all
  else echo "Continuing, but printing from phones will fail until this is changed." >&2; fi
fi
# CUPS must listen on the network, and avahi must be running to announce the printer.
IP="$(hostname -I 2>/dev/null | awk '{print $1}')"
if ! nc -z -w2 "${IP:-127.0.0.1}" 631 2>/dev/null; then
  echo "Warning: nothing is listening on port 631 on your network address."
  echo "  Enable sharing:  sudo cupsctl --share-printers   (and check Listen/Port in /etc/cups/cupsd.conf)"
fi
if command -v systemctl >/dev/null && ! systemctl is-active --quiet avahi-daemon 2>/dev/null; then
  echo "Warning: avahi-daemon is not running, so the printer can't be announced. Try: sudo systemctl enable --now avahi-daemon"
fi
# CUPS itself may already announce shared printers over Avahi. A second announcement shows up as a duplicate.
if command -v avahi-browse >/dev/null; then
  if timeout 4 avahi-browse -rtp _ipp._tcp 2>/dev/null | grep -q "rp=printers/$QUEUE"; then
    echo "Note: '$QUEUE' is already being announced on this network (probably by CUPS/cups-browsed itself)."
    echo "  Phones may then list it twice. The relay's value on top is the offline rename and unplug alerts."
  fi
fi

if [ "$TEST" = 1 ]; then
  echo "Test mode: advertising '$QUEUE' until you press Ctrl-C. Nothing is installed."
  echo "On your phone open Share > Print > Select Printer and print something."
  exec "$SRC/bin/printer-relay" "$QUEUE" "${NAME:-USB Printer Relay (test)}"
fi

BIN="${XDG_DATA_HOME:-$HOME/.local/share}/usb-printer-relay"
UNITDIR="${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user"
UNIT="usb-printer-relay-$QUEUE.service"
mkdir -p "$BIN" "$UNITDIR"
install -m 755 "$SRC/bin/printer-relay" "$BIN/printer-relay"
install -m 755 "$SRC/bin/printer-doctor" "$BIN/printer-doctor"
install -m 755 "$SRC/bin/printer-doctor-linux" "$BIN/printer-doctor-linux"
{
  echo "[Unit]"
  echo "Description=USB Printer Relay for $QUEUE"
  echo "After=network-online.target avahi-daemon.service cups.service"
  echo "[Service]"
  echo "ExecStart=$BIN/printer-relay $QUEUE${NAME:+ \"$(printf '%s' "$NAME" | sed -e 's/[\\"]/\\&/g' -e 's/%/%%/g' -e 's/\$/$$/g')\"}"
  echo "Restart=always"
  echo "RestartSec=30"
  echo "[Install]"
  echo "WantedBy=default.target"
} > "$UNITDIR/$UNIT"
systemctl --user daemon-reload
systemctl --user enable --now "$UNIT"

echo
echo "Installed. '$QUEUE' is now announced to phones and tablets on this network."
echo "  Service: $UNIT   (journalctl --user -u $UNIT)"
echo "On your phone: Share > Print > Select Printer."
echo "The service starts when you log in. To start it at boot without logging in:  sudo loginctl enable-linger $USER"
echo "Health check: $BIN/printer-doctor $QUEUE      Remove: ./uninstall.sh --queue $QUEUE"
