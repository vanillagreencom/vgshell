# D151: Keep VGS VPN controls independent of the provider

[← Decision Index](INDEX.md)

**Date**: 2026-12-07

**Status**: Active

**Research**: [VGS-2858](https://linear.app/vanillagreen/issue/VGS-2858/vpn-nordvpns-own-app-replaces-vgss-nordvpn-parts-the-kill-switch-leak)

**Supersedes**: [D130](D130-nord-location-peer-change.md) and [D150](D150-nord-profile-and-city-defaults.md).

**Decision**: VGS manages saved NetworkManager VPN profiles regardless of provider. NetworkManager's editor owns changes to their servers and peers. The existing rules still govern connection, automatic connection, reconnect, the kill switch, network sign-in and trusted networks. NordVPN's app manages its own connection and post-quantum protection. [D157](D157-pause-nordvpn-for-network-sign-in.md) permits requests to the app only for the network sign-in pause and its reconnect. The WireGuard leak check uses `api.nordvpn.com` for its public IPv4 reading on any supported profile. It sends the request through the active tunnel when the name lookup stays inside it or the kill switch blocks the other paths. The [D107](D107-format-change-ships-its-migration.md) migration removes the saved Nord profile choice.

**Why**: The owner chooses NordVPN's app for its post-quantum protection. The Nord-specific profile and location controls would carry server discovery and peer-edit logic for a connection the app now manages. The public-address service needs no NordVPN account and works through any active WireGuard tunnel.

**Rejected**: Run NordVPN's app or libtelio under the VGS panel. Either route would need changes to tunnel ownership, blocking and leak checks. The production upgrader's acceptance of a key from a hand-made NetworkManager profile remains unverified.

**Revisit when**: A provider-independent NetworkManager path supplies post-quantum protection with verifiable tunnel state, or the public-address service stops answering for other providers.
