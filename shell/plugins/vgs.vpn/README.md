# VPN

VPN connects your saved NetworkManager VPN and WireGuard profiles. It has its own bar icon, flyout and VPN section in System Settings.

![The VPN section of System Settings with saved VPN and WireGuard profiles](../../../docs/images/plugins/vgs.vpn-pane.webp)

![The VPN section continued, with the kill switch, Connect automatically, Trusted networks and Updates](../../../docs/images/plugins/vgs.vpn-pane-end.webp)

## Features

- A shield in the bar that shows whether a profile is connected or needs you.
- A connection switch for each profile, in the flyout and in System Settings. When a profile cannot connect here, its switch says why.
- A password prompt for a profile that asks for its password.
- A profile's type, server and, while connected, its tunnel address.
- For a connected WireGuard profile, the public address, country and city that sites see, and a leak check for IPv4, IPv6 and name lookups.
- Import a VPN file imports WireGuard (.conf) and OpenVPN (.ovpn) files.
- NetworkManager's connection editor to add or edit a profile.
- NordVPN locations, by country, region or state, then city, for one saved WireGuard profile.
- Remove profile deletes a profile after you confirm.
- A kill switch that blocks traffic outside the VPN when the VPN drops and lets you sign in to hotel and airport Wi-Fi.
- Reconnect: a WireGuard VPN you turned on comes back by itself after a drop and after this computer wakes.
- Connect automatically: on a network not on your trusted list, the chosen profile connects by itself.

## What VGS can connect

- **Import:** WireGuard (.conf) files, and OpenVPN (.ovpn) files, which need NetworkManager's OpenVPN plugin.
- **Connect:** WireGuard profiles; NetworkManager VPN profiles other than OpenConnect whose plugin is installed and whose passwords NetworkManager holds; and OpenVPN, L2TP, PPTP, SSTP or Fortinet SSL profiles that ask for their password.
- **Not supported:** OpenConnect profiles (Cisco AnyConnect, GlobalProtect, Pulse or Ivanti), a VPN that signs in through a web page, and a profile that asks for anything other than its password when it connects, such as a one-time code or a smart card. These profiles still show, with Edit in connection editor and Remove profile.

## Setup

System Settings › VPN lists your saved profiles. Import a VPN file adds a WireGuard or OpenVPN file. Add with connection editor makes a profile, including a VPN with no file to import. Edit in connection editor, in an open profile, changes it or saves the sign-in details it needs. VGS offers to install the editor when it is missing.

OpenVPN profiles need NetworkManager's OpenVPN plugin. Use Install plugin on an OpenVPN profile, or Optional tools on the plugin's Setup tab.

VGS gives the password you type to NetworkManager for that one connect and keeps no copy. NetworkManager keeps it only where the profile's own password setting says to. Remove profile deletes the passwords and keys saved in the profile; the key and certificate files it uses stay on this computer.

Check every, in the Updates section, sets how often VGS reads your profiles while the flyout and the section are closed.

## Public address and leak check

An open connected WireGuard profile shows the public IPv4 address that sites see, with its country and city, and a leak check. VGS checks once after you connect the profile here, and again each time you press Check. It never checks on a timer. Other VPN profiles have no check: NetworkManager does not tell VGS which network their tunnel uses.

The leak check asks no outside service. It reads this computer's own settings first:

- **IPv4 and IPv6:** which network traffic to the internet leaves by. In the VPN passes. A route out of another network is a leak, unless the kill switch blocks it.
- **DNS:** where systemd-resolved sends name lookups and which networks reach any DNS servers that programs ask directly through `/etc/resolv.conf`. Lookups that stay in the VPN pass. A lookup that can go outside the VPN is a leak unless the kill switch blocks it. Tailscale's own names, its MagicDNS names and the reverse names of its addresses can go to Tailscale. Other domains sent to Tailscale's DNS server count as leaks. DNS reads Could not check if VGS cannot read the DNS settings or a listed server's route.
- **Kill switch:** while it is on, how many times it refused traffic. When the VPN drops while the kill switch is on, Check on the dropped profile reads Holding with the count, and the count at the last check when it rose since then.

Then, for the public address, VGS asks one outside service, `api.nordvpn.com`, NordVPN's own. It asks through the VPN only, and only when the lookup of the service's own name stays in the VPN or the kill switch blocks it everywhere else. It never asks while no profile is connected. The service learns the address the question comes from, which is the address every site you open sees. When VGS does not ask, the row reads Not checked and says why. When the service does not answer or sends an answer VGS cannot read, the row reads Could not check and says why.

A reading VGS cannot take reads Could not check, never a pass. A connection that ends during a check stops its question to the service. A connection that ends after a check clears its result.

## NordVPN locations

In System Settings › VPN, set Profile under NordVPN to your saved Nord WireGuard profile. Change location lists Nord's countries, regions or states where available, then cities. Change saves the recommended server and reconnects the profile if it was connected. Other profiles stay as they were.

The profile's account key stays in NetworkManager. VGS reads no private key or Nord access token and creates no profile. The list is fetched once each time the location window opens. With the kill switch armed for this profile, VGS confirms the new server is allowed before it reconnects; the block stays in place if that confirmation fails.

## Connect automatically

Connect automatically, in the VPN section of System Settings, connects one profile by itself. Choose the profile, then turn on the networks you trust under Trusted networks. The list shows the wired network this computer is on, the Wi-Fi networks it has saved, and Connected beside the ones it is on.

When this computer joins a network that is not on the list, or VGS starts on one, VGS connects the profile. On a trusted network VGS does nothing. When a VPN profile is already connected, VGS leaves it.

Trusting a saved Wi-Fi network trusts every network with the same name and password, or the same name when it has no password.

A wired network is trusted by its router and its address range. Turning on the wired network saves the router's hardware address and the address range this computer has on it. A hotel or office cable has another router, so the VPN connects on it. A network that copies both the router's hardware address and the address range is trusted too. When VGS cannot read the router, for example just after the cable connects, the wired network is not trusted and the VPN connects.

A Bluetooth or mobile network is never trusted, because its saved profile matches any phone or carrier, so the VPN connects on it.

VGS connects the profile as its switch does. With the kill switch on, the block is in place before the profile connects.

When you turn the VPN off in VGS, it stays off until this computer changes networks.

When VGS cannot read which networks this computer is on, or cannot connect the profile, it connects nothing and says why under the profile.

## Kill switch

Block traffic if the VPN drops, in the flyout and in the VPN section, turns the kill switch on. When a VPN you turned on in VGS drops, the kill switch blocks traffic outside it until the VPN connects again or you turn the VPN off in VGS. The block stays in place while VGS is not running and after a restart. It works with WireGuard profiles.

The first time, Set up in the kill switch row opens a terminal that shows the setup and asks for your password once. The setup installs a firewall service that holds the block.

With the kill switch on, VGS connects a profile only after the block is in place. When the block does not start within two seconds, VGS does not connect the profile and says why. VGS also does not connect a profile the kill switch cannot use, such as one that is not WireGuard.

Local network keeps printers, shared folders and other devices on your network reachable while the block holds. Name lookups still go through the VPN only.

Containers and virtual machines on this computer work only with Local network on. Without it, the block also refuses the traffic between this computer and its own containers and virtual machines, so a virtual machine on libvirt's default NAT network gets no address and no name lookups.

The block also covers a virtual machine or container attached at layer 2: on macvtap, macvlan or ipvlan, or on a bridge that holds this computer's network connection. The network card refuses its traffic. Traffic that is not IPv4 or IPv6, such as ARP, still passes.

When the kill switch cannot check a network device, the kill switch row says so in red: traffic can go out through that device without the VPN. On Linux before 6.16, the kill switch cannot check network devices, so the row always shows this. There the block covers this computer's own traffic and the traffic it routes for its containers and virtual machines, but not traffic at layer 2.

The kill switch does not cover a network card that a container moves into its own network namespace. While the block holds, it also refuses the replies to containers on netkit devices, as Cilium sets up for Kubernetes pods, when this computer masquerades their traffic.

While the block holds after a drop, the flyout and the VPN section show a red notice at their top, and the profile reads Dropped with its switch on. The notice's Turn VPN off button, or that switch, turns the VPN off on purpose and ends the block. The kill switch row then shows how many times the kill switch refused traffic since it last started.

Reconnect, in the dropped profile's opened row, connects the profile again and keeps the block in place while it retries. Turn VPN off or the profile's switch ends the block.

When your network asks you to sign in, the VPN pauses. Use **Sign in** in Network to open the network's page. The kill switch allows DNS, HTTP and HTTPS outside the VPN for up to five minutes. The VPN reconnects when NetworkManager confirms internet access or the five minutes end, whichever comes first. On a network that asks you to sign in and then reports Limited, the VPN does not pause: turn the VPN off with its switch, sign in, then turn it back on.

Only the profile's switch in VGS, Turn VPN off in that notice and the kill switch's own off command turn the VPN off on purpose. A drop, nmcli in a terminal or nm-applet's switch leaves the block in place. So does a connect that NetworkManager does not complete: the block holds until the VPN connects or you turn it off in VGS.

The off command turns the VPN off on purpose while VGS is not running, and needs no password while the firewall service runs. When that service is broken, NetworkManager is not running or VGS is removed, the same command as root clears the block.

<details><summary>Show command</summary>

```sh
# Set up
vgshell system apply vpn-kill-switch
# VPN off on purpose while VGS is not running
vgs-kill-switch off
# Clear the block: service broken, NetworkManager not running or VGS removed
sudo vgs-kill-switch off
```

</details>

## Reconnect

Once the kill switch is set up, on or off, a WireGuard VPN you turned on in VGS reconnects by itself after it drops and after this computer wakes. NetworkManager does the reconnecting: turning a profile on in VGS sets it to connect automatically in NetworkManager, and turning it off in VGS clears that. NetworkManager tries four times, then again after a pause. While the VPN is down, the kill switch, if on, blocks traffic until it is back.

A VPN you turn off in VGS stays off. One you turn off with nmcli or nm-applet stays off until this computer restarts or you change its NordVPN location in VGS, when NetworkManager connects it again; the kill switch holds the block meanwhile.

Without the kill switch set up, turning a profile on in VGS does not set it to connect automatically, so a VPN that drops stays off until you turn it on again. Turning it off in VGS still clears the setting. VPN profiles other than WireGuard never reconnect by themselves, because NetworkManager does not connect them automatically.

VGS does not restart a WireGuard VPN whose server stops answering. NetworkManager still reads it as connected, and its own connection check only reports what it finds.

The kill switch's off command, run while VGS is not running, leaves the profile set to connect automatically. NetworkManager can then connect it again, for example when this computer wakes, and the kill switch does not block traffic if it drops.
