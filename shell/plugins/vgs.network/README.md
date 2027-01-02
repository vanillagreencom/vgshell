# Network

Network joins Wi-Fi and shows your Wi-Fi and Ethernet connections. It has a bar icon with a dropdown, and a Network section in System Settings.

![Network in System Settings](../../../docs/images/plugins/vgs.network-pane.webp)

## Features

- A dropdown under the bar icon with the Wi-Fi switch, the current connection, the networks to join and your Ethernet devices.
- Joins Wi-Fi with a saved password, or asks for one in a masked field.
- Forgets a saved network.
- Turns Wi-Fi and automatic joining on or off.
- Shares the computer's connection over a Wi-Fi hotspot. Set the name and password in Network settings, then turn the hotspot on or off from the dropdown.
- Shows a Wi-Fi network's status, security and signal strength under its row, from Details in its menu. The network you are connected to also shows its addresses, gateways and DNS servers.
- Shows the same addresses for an Ethernet device when you open its row.
- Chooses Cloudflare, Google, the network default or your own DNS servers in System Settings. Each change opens a terminal for review and confirmation. On NixOS, the terminal shows the system configuration instructions.
- Sign in opens a network's sign-in page, such as on hotel or airport Wi-Fi.
- If a Wi-Fi network is connected but this computer does not use it for the internet, **Use it for the internet** adds a route for this visit and keeps your saved settings. If the network supplies a new default route during the same visit, both routes can stay active until you disconnect.
- Share QR code joins another device to a saved network. VGS does not keep the QR code.
- Says why when the network service is missing, stopped or refuses access.

## Setup

**Show icon when not connected** keeps the network icon in the bar without a connection. When the tool for details or for sharing is missing, Network offers to install it.
