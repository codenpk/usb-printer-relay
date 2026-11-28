# shellcheck shell=bash
# Shared by install.sh and install-always-on.sh: the per-user pieces (helper scripts, the menu bar
# app). Expects SRC (the package folder) to be set. Sets APPDIR.

APPDIR="$HOME/Library/Application Support/PrinterRelay"

install_user_files() {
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
}

# Always-on printers have no per-user relay to start the menu bar app, so start it at login.
# (The label has no dot after "printerrelay" on purpose: the relay/uninstall globs must not match it.)
MENUBAR_LOGIN_LABEL="com.printerrelaymenubar.login"
install_menubar_login_item() {
  local plist="$HOME/Library/LaunchAgents/$MENUBAR_LOGIN_LABEL.plist"
  cat > "$plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>Label</key><string>$MENUBAR_LOGIN_LABEL</string>
  <key>ProgramArguments</key><array>
    <string>/usr/bin/open</string><string>-g</string><string>-a</string>
    <string>$APPDIR/USB Printer Relay.app</string>
  </array>
  <key>RunAtLoad</key><true/>
</dict></plist>
PLIST
  plutil -lint "$plist" >/dev/null
  launchctl bootout "gui/$(id -u)/$MENUBAR_LOGIN_LABEL" 2>/dev/null || true
  launchctl bootstrap "gui/$(id -u)" "$plist" 2>/dev/null || true
}
remove_menubar_login_item() {
  launchctl bootout "gui/$(id -u)/$MENUBAR_LOGIN_LABEL" 2>/dev/null || true
  rm -f "$HOME/Library/LaunchAgents/$MENUBAR_LOGIN_LABEL.plist"
}
