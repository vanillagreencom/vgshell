# D130: Nord location changes replace only the saved profile's public peer identity

[← Decision Index](INDEX.md)

**Date**: 2026-11-12

**Status**: Active (profile designation → D150)

**Research**: [VGS-2402](https://linear.app/vanillagreen/issue/VGS-2402/vpn-nordvpn-location-picker-country-then-region-or-state-then-city), owner approval of answer A to ask 1794310584.

**Supersedes**: [D110](D110-tailscale-and-vpn-split.md) and [D129](D129-vpn-kill-switch.md) only where their no-profile-edit rule forbids the Nord peer change below. Other profile changes stay in NetworkManager's editor.

**Decision**: One saved, single-peer WireGuard profile is the Nord profile under [D150](D150-nord-profile-and-city-defaults.md). `vgs.vpn` lists Nord's public countries, then regions or states where supplied, then cities. It fetches the list once per open and uses Nord's recommendation for the selected city's WireGuard server. After validating the public key and numeric address, it changes only the peer's public key and endpoint address through `nmcli` argv, preserving the port and other peer attributes. The account private key stays unread and untouched in NetworkManager. It reconnects only a profile connected when the change began. An armed kill switch must acknowledge the new endpoint allowance before reconnect; intent and the block stay in place throughout. No token access, profile creation, alternate backend, polling or favourites are added.

**Public API evidence (2026-12-03)**: The [country recommendation](https://api.nordvpn.com/v1/servers/recommendations?filters%5Bservers_technologies%5D%5Bidentifier%5D=wireguard_udp&filters%5Bcountry_id%5D=228&limit=1) returned Seattle, Washington (`load: 12`). Adding [subdivision 44](https://api.nordvpn.com/v1/servers/recommendations?filters%5Bservers_technologies%5D%5Bidentifier%5D=wireguard_udp&filters%5Bcountry_id%5D=228&filters%5Bcountry_subdivision_id%5D=44&limit=1) returned Phoenix, Arizona (`load: 9`); [city 8741960](https://api.nordvpn.com/v1/servers/recommendations?filters%5Bservers_technologies%5D%5Bidentifier%5D=wireguard_udp&filters%5Bcountry_city_id%5D=8741960&limit=1) also returned Phoenix. The scope check uses `locations[].country.id`, `subdivision.id` and `city.id`. The peer change uses `station` and the WireGuard technology's `metadata` entry `public_key`. The load values are observations, not thresholds.

**Why**: One saved profile keeps the existing account identity and protection without repeating profile setup for each location. Public discovery supplies the server identity without provisioning credentials or adding a secret store. The kill switch passes the endpoint, so the UUID alone cannot acknowledge its new allowance.

**Rejected**: Requiring NetworkManager's editor or another profile for each location leaves the owner's location changes outside VGS. Moving to Nord's app would replace the saved-profile and protection path with credential provisioning the change does not need.

**Revisit when**: Discovery needs authentication, Nord stops supplying a usable public key and numeric address, preserving the peer requires secret access, or users need multiple Nord profiles or profile creation. Token access or another secret store needs owner approval first.
