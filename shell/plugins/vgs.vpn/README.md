# VPN

VPN connects to your saved VPNs, by hand or by itself. It has its own bar icon, flyout and VPN section in System Settings.

![The VPN section of System Settings with your VPNs](../../../docs/images/plugins/vgs.vpn-pane.webp)

![The VPN section continued, with the kill switch, Connect automatically, Trusted networks and Bar icon](../../../docs/images/plugins/vgs.vpn-pane-end.webp)

## Features

- A shield in the bar that shows whether a VPN is connected or needs you.
- A connection switch for each VPN, in the flyout and in System Settings. When a VPN cannot connect here, its switch says why.
- A password prompt for a VPN that asks for its password.
- A VPN's type, server and, while connected, this computer's address in the VPN.
- For a connected WireGuard VPN, the address, country and city that websites see, and a leak check for IPv4, IPv6 and DNS.
- Import a VPN file imports WireGuard (.conf) and OpenVPN (.ovpn) files.
- NetworkManager's connection editor to add or edit a VPN.
- Remove VPN deletes a VPN after you confirm.
- A kill switch that blocks traffic outside the VPN when the VPN drops and lets you sign in to hotel and airport Wi-Fi.
- Reconnect: a WireGuard VPN you turned on comes back by itself after a drop and after this computer wakes.
- Connect automatically: on a network not on your trusted list, the chosen VPN connects by itself.

## Which VPNs work

- **Import:** WireGuard (.conf) files, and OpenVPN (.ovpn) files, which need NetworkManager's OpenVPN plugin.
- **Connect:** WireGuard; the other VPN types of NetworkManager except OpenConnect, when their plugin is installed and NetworkManager holds their passwords; and OpenVPN, L2TP, PPTP, SSTP or Fortinet SSL when they ask for their password.
- **Not supported:** OpenConnect (Cisco AnyConnect, GlobalProtect, Pulse or Ivanti), a VPN that signs in through a web page, and a VPN that asks for anything other than its password when it connects, such as a one-time code or a smart card. These VPNs still show, with Edit and Remove VPN.

## Setup

System Settings › VPN lists your saved VPNs. Import a VPN file adds a WireGuard or OpenVPN file. Add one yourself opens NetworkManager's connection editor, also for a VPN with no file to import. Edit, in an open VPN, changes it or saves the sign-in details it needs. VGS offers to install the editor when it is missing.

OpenVPN needs NetworkManager's OpenVPN plugin. Use Install plugin on an OpenVPN entry, or Install beside OpenVPN plugin, under Extras on the plugin's Settings tab.

VGS gives the password you type to NetworkManager for that one connect and keeps no copy. NetworkManager keeps it only where the VPN's own password setting says to. Remove VPN deletes the passwords and keys saved in the VPN; the key and certificate files it uses stay on this computer.

Delay, in the Bar icon section, sets how long the icon in the bar can take to show a change while the flyout and the section are closed.

## Address that websites see and leak check

An open connected WireGuard VPN shows the IPv4 address that websites see, with its country and city, and a leak check. VGS checks each time it connects the VPN, also when it connects automatically, and each time you press Check. It never checks on a timer. Other VPN types have no check: NetworkManager does not tell VGS which network their tunnel uses.

The leak check starts with this computer's own settings.

- **IPv4 and IPv6:** which network traffic to the internet leaves by. In the VPN passes. A route out of another network is a leak, unless the kill switch blocks it.
- **DNS:** where systemd-resolved sends name lookups and which networks reach any DNS servers that programs ask directly through `/etc/resolv.conf`. Lookups that stay in the VPN pass. A lookup that can go outside the VPN is a leak unless the kill switch blocks it. Tailscale's own names, its MagicDNS names and the reverse names of its addresses can go to Tailscale. Other domains sent to Tailscale's DNS server count as leaks. DNS reads Could not check if VGS cannot read the DNS settings or a listed server's route.
- **Kill switch:** while it is on, how many times it refused traffic. When the VPN drops while the kill switch is on, Check on the dropped profile reads Holding with the count, and the count at the last check when it rose since then.

VGS uses `api.nordvpn.com`, a NordVPN server, as the source of this address for any connected WireGuard VPN. It asks through the VPN when the service's name lookup stays in the tunnel or the kill switch blocks lookups on other connections. The service sees the same public address as the sites you open. When VGS skips the request, the row reads Not checked and says why. When a request fails or the answer is unreadable, the row reads Could not check and says why.

A reading VGS cannot take reads Could not check, never a pass. A connection that ends during a check stops its question to the service. A connection that ends after a check clears its result.

## Connect automatically

In System Settings, the VPN page shows Connect automatically when it lists a VPN or you have a saved choice or trusted entry. Choose a VPN, then turn on the networks you trust under Trusted networks. VGS hides this list only when it finds no saved Wi-Fi networks, active wired connection or trusted entries. The list marks the networks you use now as Connected.

When this computer joins a network that is not on the list, or VGS starts on one, VGS connects the VPN. On a trusted network VGS does nothing. When a VPN is already connected, VGS leaves it.

Trusting a saved Wi-Fi network trusts every network with the same name and password, or the same name when it has no password.

A wired network is trusted by its router and its address range. Turning on the wired network saves the router's hardware address and the address range this computer has on it. A hotel or office cable has another router, so the VPN connects on it. A network that copies both the router's hardware address and the address range is trusted too. When VGS cannot read the router, for example just after the cable connects, the wired network is not trusted and the VPN connects.

A Bluetooth or mobile network is never trusted, because its saved profile matches any phone or carrier, so the VPN connects on it.

VGS connects the VPN as its switch does. With the kill switch on, the block is in place before the profile connects.

When you turn the VPN off in VGS, it stays off until this computer changes networks.

When VGS cannot read which networks this computer is on, or cannot connect the VPN, it connects nothing and says why under the VPN.

## Kill switch

Block traffic if the VPN drops, in the flyout and in the VPN section, turns the kill switch on. When a VPN you turned on in VGS drops, the kill switch blocks traffic outside it until the VPN connects again or you turn the VPN off in VGS. The block stays in place while VGS is not running and after a restart. It works with WireGuard profiles.

The first time, Set up in the kill switch row opens a terminal that shows the setup and asks for your password once. The setup installs a firewall service that holds the block.

To end the block, turn off the switch in VPN or use **Turn off the VPN kill switch** in Network. Network offers this even when VPN is off, the service fails or there are no saved VPNs. VGS hides the action when it finds no trace of a setup and sees no block. Programs can then use the internet without the VPN. Confirm the change in VGS and again in the terminal. The terminal asks for your password and checks the firewall. The result describes that check. You can use the action again if the block returns. If the block clears but VGS cannot save the change, the block can return. Try again to save it. The setup stays installed.

With the kill switch on, VGS connects a profile only after the block is in place. When the block does not start within two seconds, VGS does not connect the profile and says why. VGS also does not connect a profile the kill switch cannot use, such as one that is not WireGuard.

Local network keeps printers, shared folders and other devices on your network reachable while the block holds. Name lookups still go through the VPN only.

Containers and virtual machines on this computer work only with Local network on. Without it, the block also refuses the traffic between this computer and its own containers and virtual machines, so a virtual machine on libvirt's default NAT network gets no address and no name lookups.

The block also covers a virtual machine or container attached at layer 2: on macvtap, macvlan or ipvlan, or on a bridge that holds this computer's network connection. The network card refuses its traffic. Traffic that is not IPv4 or IPv6, such as ARP, still passes.

When the kill switch cannot check a network device, the kill switch row says so in red: traffic can go out through that device without the VPN. On Linux before 6.16, the kill switch cannot check network devices, so the row always shows this. There the block covers this computer's own traffic and the traffic it routes for its containers and virtual machines, but not traffic at layer 2.

The kill switch does not cover a network card that a container moves into its own network namespace. While the block holds, it also refuses the replies to containers on netkit devices, as Cilium sets up for Kubernetes pods, when this computer masquerades their traffic.

While the block holds after a drop, the flyout and the VPN section show a red notice at their top, and the profile reads Dropped with its switch on. The notice's Turn VPN off button, or that switch, turns the VPN off on purpose and ends the block. The kill switch row then shows how many times the kill switch refused traffic since it last started.

Reconnect, in the dropped profile's opened row, connects the profile again and keeps the block in place while it retries. Turn VPN off or the profile's switch asks before ending the block for that VPN. The kill switch stays set for the next connection.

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

## Network sign-in with NordVPN

If NordVPN is connected when you join Wi-Fi and the internet check fails, VGS can pause NordVPN once to check for a sign-in page. Use **Sign in** in Network when it appears.

VGS asks NordVPN to reconnect early when internet access returns, when you leave the Wi-Fi or when the check after pausing finds no sign-in page. VGS makes this request only if it can still identify the pause it started. NordVPN's own five-minute timer triggers a separate reconnect attempt. The timer keeps running if VGS closes while the NordVPN service is running.

If NordVPN's kill switch is on, VGS leaves it on and the VPN section explains why sign-in is blocked. The section also tells you when VGS cannot reconnect NordVPN.

## Reconnect

Once the kill switch is set up, on or off, a WireGuard VPN you turned on in VGS reconnects by itself after it drops and after this computer wakes. NetworkManager does the reconnecting: turning a profile on in VGS sets it to connect automatically in NetworkManager, and turning it off in VGS clears that. NetworkManager tries four times, then again after a pause. While the VPN is down, the kill switch, if on, blocks traffic until it is back.

Turning a WireGuard VPN off in VGS clears its reconnect setting. Turning it off with NetworkManager pauses reconnect until you activate or edit the profile, or restart the computer. The kill switch holds the block meanwhile.

Without the kill switch set up, turning a profile on in VGS does not set it to connect automatically, so a VPN that drops stays off until you turn it on again. Turning it off in VGS still clears the setting. VPN profiles other than WireGuard never reconnect by themselves, because NetworkManager does not connect them automatically.

VGS does not restart a WireGuard VPN whose server stops answering. NetworkManager still reads it as connected, and its own connection check only reports what it finds.

The kill switch's off command, run while VGS is not running, leaves the profile set to connect automatically. NetworkManager can then connect it again, for example when this computer wakes, and the kill switch does not block traffic if it drops.
