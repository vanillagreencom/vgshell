# D157: Pause NordVPN for network sign-in

[← Decision Index](INDEX.md)

**Date**: 2026-12-27

**Status**: Active

**Research**: [VGS-2917](https://linear.app/vanillagreen/issue/VGS-2917/vpn-with-nordvpns-app-connected-a-hotel-or-airport-sign-in-page-still)

**Refines**: [D151](D151-keep-vpn-provider-independent.md) for the network sign-in pause and its reconnect.

**Decision**: The existing network sign-in flow may ask NordVPN's app to pause a connected tunnel once on a newly joined Wi-Fi when a fresh NetworkManager check reports Limited or Portal and NordVPN's kill switch is off. The first check after pausing must confirm a portal to keep the pause open. Use NordVPN's own timed pause and request early reconnect only for a pause VGS started and can still identify. NordVPN's app owns its timer, connection settings and protection.

**Why**: A NordVPN tunnel can keep NetworkManager from finding a hotel sign-in page. NordVPN's timer attempts to reconnect if VGS exits. The CLI has no conditional resume. VGS checks the live pause immediately before asking to reconnect. If the user changes NordVPN between that check and the request, the request can still turn the VPN back on.

**Rejected**: Disconnect the app through NetworkManager or change its firewall. NetworkManager has no profile for this tunnel, and NordVPN owns its kill switch.

**Revisit when**: NordVPN handles network sign-in itself or offers a conditional resume that identifies the pause.
