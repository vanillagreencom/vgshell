# Printers

Printers adds, changes and removes your printers. It has a Printers section in the System Settings window, under Hardware.

![The Printers section of the System Settings window, with two printers, the default one marked, and Add printer](../../../docs/images/plugins/vgs.printers-pane.webp)

## Features

- Your printers, each with its state: Ready, Printing, Paused, Offline, or Stopped with the printer's own reason. The default printer is marked. The list updates while you have it open.
- A page for each printer, with its waiting jobs and Cancel job for each.
- Paper size, two-sided printing, color and quality on that page. They apply to everyone who uses the computer, and an app can still choose something else.
- Add printer searches your network and adds a printer in one press, or adds one by its name or address, such as `printer.local`.
- Set as default, Resume for a printer that is paused or stopped, and Remove, which asks first.
- Printer changes use the system's permission checks. When a password is needed, type it in the system's prompt. One change asks once.

VGS adds printers that work without a driver, through IPP Everywhere or AirPrint. It lists a printer that needs its maker's driver, but cannot add it.

## Setup

Printers needs CUPS, the printing service. Install printing offers the tools you need. When the service is stopped, Turn on printing starts it in a setup window.

If the service is running but VGS cannot read the list, you can still use Add printer. Try again reads the list again.

Adding or changing printers needs Python and the printer helper. The page offers to install either one when it is missing. Automatic updates need Python and `dbus-monitor`. The optional `ipp-usb` tool finds printers connected by USB.

<details>
<summary>Show command</summary>

```bash
systemctl enable --now cups.service
```

</details>
