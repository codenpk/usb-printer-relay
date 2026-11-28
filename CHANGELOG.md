# Changelog

All notable changes. Versions follow the release tags.

## Unreleased
- README: sleep behaviour tested once (printing from a phone worked while the Mac was asleep); asks for reports on the setup.
- **Linux support (experimental, untested on real hardware).** `./install.sh` on Linux installs a systemd user
  service that announces the shared CUPS queue through Avahi (`avahi-publish`), with the same offline rename,
  desktop notifications (`notify-send`) and health check (`bin/printer-doctor-linux`). Unplug detection uses the
  CUPS usb backend, or the kernel's USB list when that backend is root-only. Not on Linux yet: `--all`,
  a menu bar icon, an always-on system service (use `loginctl enable-linger`). Windows is not supported.
- Linux: `ippusb://` queues are normally announced by `ipp-usb` already; the installer says so and asks before
  adding a relay. README troubleshooting for the `usblp` / `ipp-usb` conflict.

## 1.3.0
- `PRINTERS.md` (tested printers) and a "connection type" question in the tested-printer form.
- README and website: what to do when the Mac itself can't print to the USB printer (links to
  Apple Silicon driver projects; not bundled).
- Health check warns about printer drivers failing in the CUPS log (`Bad CPU type`, filter errors).
- Installer, `--all`, health check and relay log say when unplug alerts can't watch a connection type
  (`ippusb://`, vendor USB backends).
- Optional **always-on mode** (`install-always-on.sh` / `usb-printer-relay always-on`): shares the USB
  printer from boot, before login, as a system service running as `nobody` from root-owned files.
  The menu bar app notifies for it while you are logged in. Undo with `uninstall-always-on.sh`.
- `./install.sh --all` sets up every shared USB printer; same-model printers get distinct names.
- `doctor.sh` without a queue name checks every installed queue (the menu bar "Check Printer Health…" uses this).
- Health check reports "Wake for network access" and whether a Bonjour sleep proxy exists (information only).
- Installer and health check warn when the chosen queue is a network printer (likely already AirPrint-capable).
- Tests that need no printer (`tests/run.sh`) and CI (shellcheck, syntax, app compile, tests).
- `PRINTER_RELAY_DRY_RUN=1` prints what would be advertised without advertising (used by the tests).
- First launch sends a test notification and offers to open Notification Settings, because
  macOS does not always ask for notification permission.
- Menu: **Send Test Notification** and **Notification Settings…**.

## 1.2.0
- Homebrew formula (`brew tap codenpk/usb-printer-relay https://github.com/codenpk/usb-printer-relay`).
- `./install.sh --test` / `usb-printer-relay test`: try printing from your phone before installing.
- The URF line is built from the queue's real colour support and raster resolutions.
- Health check flags the macOS firewall option "Block all incoming connections".
- One `usb-printer-relay` command: `test`, `install`, `doctor`, `uninstall`, `version`.
- Menu bar **Quit USB Printer Relay…**.

## 1.1.1
- Privacy: the health check no longer prints the local IP address or the printer's USB serial number.
- Issue templates: tested-printer report and bug report.

## 1.1.0
- Menu bar **Quit** option; the uninstaller waits for the menu bar app to exit.

## 1.0.0
- First release: shares a USB printer connected to a Mac with iPhones and iPads, USB unplug alerts
  (notification and "OFFLINE - check USB" name on phones), menu bar icon, health check, launchd installer.
