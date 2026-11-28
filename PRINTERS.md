# Tested printers

USB printers people have tried with USB Printer Relay for Mac. Any USB printer your Mac can already
print to should work; this list shows what has actually been checked.

| Brand | Model | Connection | Result | macOS | What was checked | Relay |
|---|---|---|---|---|---|---|
| HP | Ink Tank 310 series | `usb://` | Works | 26.3.1 | Printing from an iPhone, unplug and replug alerts, menu bar status | 1.2.x |

**Result key:** *Works* = printing from an iPhone or iPad works. *Works, with problems* = see notes in the report.
*Does not work* = reported so others know.

## Add your printer
[Fill in the tested-printer form](https://github.com/codenpk/usb-printer-relay/issues/new?template=tested-printer.yml). Reports
are added to this table. Please don't include serial numbers or IP addresses.

## Printer won't print from the Mac at all?
That is a driver problem, not a sharing problem; see "My USB printer doesn't print from the Mac at all" in the
[README](README.md#my-usb-printer-doesnt-print-from-the-mac-at-all). To check whether macOS has a driver for your model,
see the [supported-printers list of the Apple Silicon driver project](https://macprinterdrivers.com/supported-printers.txt)
(a separate project; we link to it and don't copy it).
