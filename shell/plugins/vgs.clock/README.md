# Clock

Clock shows the date and time on the bar. Click it to open the calendar.

![The clock in the center of the bar](../../../docs/images/plugins/vgs.clock-bar.webp)

## Features

- Click a day to open it in your web calendar.
- Use Manage widgets to add or remove the clock. Drag it on the bar to move it.

## Setup

| Setting | What it changes |
| --- | --- |
| Clock format | How the clock shows the date and time. |
| Time zone | Search for a city to change the time zone of the computer, or choose Automatic when you travel. |
| Calendar | The web calendar that opens for a day. Choose Google Calendar, Outlook or your own address with `{year}`, `{month}` and `{day}`. |
| Open with | The browser or browser profile that opens your web calendar. |

## Time zone

Both choices need permission to change the time zone of the computer. Clock keeps the current zone if the computer refuses the change. The bar and calendar update when the computer confirms a new zone.

Automatic checks your location when you choose it, when VGS starts and when your network changes. Clock sends the addresses of Wi-Fi networks around you, and your internet address, to [BeaconDB](https://beacondb.net/privacy). Clock uses the location BeaconDB gives and a local map from KDE. If the map is missing, open Plugins, choose Clock and select Install beside `libKF6I18nLocaleData.so.6`, under Time zone.

Clock keeps the current zone when it cannot get a reliable location. Near a time zone boundary, choose the city yourself if the clock shows the wrong time.
