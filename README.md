# USB Printer Relay for Mac

**Print from your iPhone or iPad to the USB printer plugged into your Mac.**

Got a printer with no Wi-Fi, one that only has a USB cable? USB Printer Relay turns it into an
AirPrint printer for your whole home or office. Your Mac shares the USB printer, announces it
on the network, and watches the USB connection. If the cable is pulled or the printer is
switched off, you get a Mac notification and the printer is marked "OFFLINE - check USB" on
your phone, instead of print jobs silently disappearing.

- Made for **USB printers**: it detects when the USB printer is unplugged or powered off.
- Menu bar icon showing the USB printer's status, and a health check that explains problems
  in plain English.
- No Python and no extra software. It uses only tools that ship with macOS.

## My USB printer doesn't print from the Mac at all
USB Printer Relay only shares a printer your Mac can **already print to**. Check first: print a
test page from the Mac (System Settings > Printers & Scanners > your printer > Print Test Page).
`lpinfo -v` lists what macOS can see; a `usb://` line means the printer is found.

If the Mac can't print to it (many old printers have drivers that never moved to Apple Silicon,
and the health check will say so when it sees `Bad CPU type` errors), these separate projects may help:
- [apple-silicon-printer-drivers](https://github.com/theshiver/apple-silicon-printer-drivers): drivers
  for thousands of Canon, Epson, HP, Brother and other models.
- [captppd](https://github.com/darkvision77/captppd): a driver for a few old Canon CAPT laser printers (LBP800/810/1120/1210/3200).

They are not part of this project and are under their own (GPL) licences; we only link to them.
Once the Mac can print, come back and run the installer.

## Which USB printers work?
Any USB printer your Mac can already print to, from any brand, not just HP. The relay doesn't
look at the brand. It uses the printer queue macOS already created for your USB printer.
If it prints from the Mac, it can print from the phone.

Tested so far: **HP Ink Tank 310 (USB)**. If you try another USB printer, please
[report what worked](https://github.com/codenpk/usb-printer-relay/issues/new?template=tested-printer.yml).
See the [list of tested printers](PRINTERS.md). Printers that macOS can't print to over USB, such as some very old "Windows-only"
models, won't work. Printers on the network instead of USB also work for sharing, but the
USB unplug alerts only apply to USB printers.

## Install with Homebrew (optional)
```
brew tap codenpk/usb-printer-relay https://github.com/codenpk/usb-printer-relay
brew trust codenpk/usb-printer-relay      # newer Homebrew asks you to trust third-party taps
brew install usb-printer-relay
usb-printer-relay test        # try it first (nothing is installed)
usb-printer-relay install     # install and start at login
```
Other commands: `usb-printer-relay doctor QUEUE`, `usb-printer-relay uninstall --queue QUEUE`.

## Requirements
- macOS with your USB printer added in **System Settings > Printers & Scanners**
- **Printer Sharing** turned on: System Settings > General > Sharing > Printer Sharing
- Your iPhone and Mac on the same Wi-Fi network
- The Mac awake and logged in. By default the relay runs for your user and stops at logout; see
  [Always-on mode](#always-on-mode-optional) to share from boot, before anyone logs in.

## Install
1. Download and unzip `usb-printer-relay-<version>.zip`. Check the download against the
   published `.sha256` file with `shasum -a 256 usb-printer-relay-<version>.zip`.
2. Open **Terminal**, drag the unzipped folder in after typing `cd `, and press Return.
3. Run:
```
./install.sh
```
Want to try it before installing anything? Run `./install.sh --test`. It advertises your USB
printer in the foreground until you press Ctrl-C, so you can check printing from your phone first.

The installer lists your printer queues and asks which one to share. You can also pass
options: `./install.sh --queue MY_QUEUE --name "Office Printer" --yes`

Several USB printers? `./install.sh --all` sets up every shared USB printer. `./doctor.sh` with no
queue name checks all installed relays.

If the queue isn't shared yet, the installer asks before changing it. It never changes
global CUPS settings. Nothing needs `cupsctl --remote-any`, because macOS already allows
printing from your local subnet.

On the iPhone, open Share > Print > Select Printer.

## When the printer is unplugged or off
The relay checks the USB connection every few seconds, so a dead cable doesn't turn into
silent failures:
- **On the Mac,** a notification says the printer isn't connected, with the likely fixes. A
  second one appears when it's back, including how many waiting jobs will print.
- **On the iPhone,** the printer is renamed **"<name> (OFFLINE - check USB)"**. If someone
  sends a job anyway, it waits in the queue and prints once the printer returns.
  The name goes back to normal on its own.

## Always-on mode (optional)
By default the relay starts when you log in and stops when you log out. For a Mac that restarts
unattended or is shared by several people, always-on mode shares your USB printer from boot,
before anyone logs in:
```
./install-always-on.sh        # or: usb-printer-relay always-on
```
It asks for your password once, for the system part only. What it does:
- Runs a system service as the unprivileged user `nobody` (not root), from files copied to the
  root-owned `/Library/PrinterRelay`. It never runs anything from your home folder.
- Replaces the normal per-user relay for that printer (it never runs both).
- The menu bar icon and unplug alerts still work **while you are logged in**; the app starts at login
  and shows notifications for the always-on printer. Before login there is no icon or alert.
- The Mac still has to be on and awake. Quit in the menu stops only the icon, not the service.

Undo with `./uninstall-always-on.sh --queue QUEUE`, then `./install.sh` to go back to the normal mode.
Check it with `./doctor.sh QUEUE`; the service log is `/var/log/printer-relay-QUEUE.log`.

**Testing status:** the service definition, the status flow and the menu bar behaviour are covered by
automated tests, but the root-only steps (installing and starting the system service) have been
checked by people running them, not by CI. Please report problems.

## When the Mac sleeps
The Mac does the printing, so the safest setup is to keep it awake while you need to print. A
sleeping Mac may stay reachable if "Wake for network access" is on and your network has a
Bonjour sleep proxy (an Apple TV or HomePod, for example). **Tested once:** with the Mac asleep,
printing from a phone worked. That was one setup only, so your result may differ.
`./doctor.sh QUEUE` shows both settings. If you try it, please
[tell us what happened](https://github.com/codenpk/usb-printer-relay/issues), including whether
"Wake for network access" was on and whether you have a sleep proxy.

## Menu bar icon
While the relay runs, a printer icon shows in the menu bar. It turns into a warning triangle
when the printer is offline or the relay stops responding. The menu shows the printer's
status and waiting jobs, plus:
- **Check Printer Health…** runs the doctor in Terminal.
- **Open Log** opens the relay log in Console.
- **Send Test Notification** and **Notification Settings…** check that macOS shows alerts
  (look for "USB Printer Relay" in the list, and make sure Allow Notifications is on).
- **Hide Menu Bar Icon** hides the icon. The relay keeps running and notifications still arrive.
- **Quit USB Printer Relay…** stops everything: the relay and the icon. Your USB printer stops
  appearing on phones. Open **USB Printer Relay** again to start sharing, or log in again.

To show the icon again, open **USB Printer Relay** (Spotlight or
`~/Library/Application Support/PrinterRelay/`), or run
`~/Library/Application Support/PrinterRelay/printer-relay --menubar show`.
The icon disappears by itself when the relay is uninstalled or stopped.

Notifications come from the same small helper app, "USB Printer Relay", which the installer
builds. The first time, macOS may ask to allow its notifications. If none appear, check
System Settings > Notifications > USB Printer Relay.

## Something wrong? Run the doctor
```
./doctor.sh MY_QUEUE
```
It checks the USB connection, queue state, waiting jobs, sharing, user restrictions,
network reachability, the relay service and the Bonjour advertisement. Each problem comes
with a plain-English fix.

## Uninstall
```
./uninstall.sh --queue MY_QUEUE     # one printer
./uninstall.sh --all                # everything
```

## How it works
`bin/printer-relay` asks CUPS what the queue supports (PDF, URF, PWG-Raster, JPEG, PNG,
colour, duplex, raster resolution) and builds the URF line iOS uses from those capabilities. It then registers an `_ipp._tcp` service with the `_universal` subtype,
which is what iOS looks for, through macOS's own `dns-sd`. The advertised formats come from
the queue, not from a fixed list. Because macOS's mDNSResponder publishes the record, it
follows IP and Wi-Fi changes. launchd restarts the relay if it exits.

## Troubleshooting
- **Log:** `~/Library/Logs/PrinterRelay-<queue>.log`
- **Check the advertisement:** `dns-sd -B _ipp._tcp,_universal local.`
- **Status:** `launchctl print gui/$(id -u)/com.printerrelay.<queue-lowercase-with-hyphens>`
- **Printer not shown on the iPhone:**
  - Check that Printer Sharing is on.
  - Check that nothing is listening on port 631 only on localhost: `nc -z <mac-ip> 631`.
  - Restart Wi-Fi on the phone.
  - A network with client isolation (some guest networks and mesh systems) blocks Bonjour.
- **The printer shows up but jobs don't print:** run `./doctor.sh MY_QUEUE`. If the cause is
  an authorization error, check `/var/log/cups/error_log` for
  `client-error-not-authorized`. The queue is restricted to specific users. Run
  `sudo lpadmin -p MY_QUEUE -u allow:all`, or set Printer Sharing > (i) > Users to Everyone.
  The installer offers to do this.
- **No notifications:** macOS may have notifications turned off for the app, and it doesn't
  always ask. Click the menu bar icon > **Send Test Notification**, or open
  System Settings > Notifications > **USB Printer Relay** and turn on Allow Notifications.
  Also check that no Focus mode is on.
- **A duplicate or old entry appears:** Bonjour caches entries for a while. It clears after a
  few minutes.

## Linux (experimental)
**Not yet tested on real Linux hardware**: the Linux code paths are covered by stub-based tests only. Please
[report what happens](https://github.com/codenpk/usb-printer-relay/issues).

Install the packages (Debian/Ubuntu: `sudo apt install cups cups-ipp-utils avahi-daemon avahi-utils`), add your
USB printer in CUPS, then run the same `./install.sh` (or `./install.sh --test` to try it first). It sets up a
systemd **user** service that announces the queue with Avahi. What differs from the Mac version:
- Notifications use `notify-send`; there is no menu bar icon. Check with `./doctor.sh QUEUE`.
- The service starts at login. To start it at boot: `sudo loginctl enable-linger $USER`.
- `--all` and always-on mode are not available.
- CUPS with Avahi may already announce shared printers itself; then phones can list the printer twice.
  The installer and doctor tell you if they see that. The relay then adds the offline rename and unplug alerts.
- Unplug detection uses the CUPS `usb` backend; if your distribution makes it root-only, it reads the kernel's USB list.
- Your firewall needs ports 631/tcp and 5353/udp open on the local network.
- Printers that CUPS reaches as `ippusb://` are usually served by `ipp-usb`, which announces them to phones on its
  own. The installer says so and asks before installing a relay for them.

**The printer shows up for a moment, then vanishes (`usblp` in the log).** The kernel's `usblp` driver and
`ipp-usb` are fighting over the USB port. Install `ipp-usb` (`sudo apt install ipp-usb`), blacklist `usblp`
(`echo 'blacklist usblp' | sudo tee /etc/modprobe.d/blacklist-usblp.conf`), then unplug and replug the printer.
It then appears through CUPS and Avahi as an IPP printer. Do this on the host first, not inside a container:
USB passthrough in Docker is one more thing to break. Trade-off: generic IPP can give duller colours than the
printer's own driver. (Reported by a user on r/selfhosted; not tested here.)

Windows is not supported: it has no CUPS, so it would need its own print server. That is a separate project.

## Status
Tested on macOS 26 with an HP Ink Tank 310 over USB. The relay and installer have been verified
to advertise the right service type, subtype and TXT record. Printing from a real iOS device
hasn't been verified yet, so test it on your own device before relying on it.

## Acknowledgements
[AirPrint Bridge](https://github.com/sapireli/AirPrint_Bridge) (MIT) inspired two ideas here:
advertising the printer's real capabilities to iOS, and a test mode to try the setup before
installing. The code in this project is independently written.

## Trademarks and license
"AirPrint" is a trademark of Apple Inc. This project is independent and is not affiliated
with or endorsed by Apple; it makes a printer shared from your Mac discoverable by
AirPrint-capable devices. Released under the MIT license (see `LICENSE`).
