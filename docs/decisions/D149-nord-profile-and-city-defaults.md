# D149: Default the Nord profile and city from public server data

[← Decision Index](INDEX.md)

**Date**: 2026-12-03

**Status**: Active

**Research**: [VGS-2822](https://linear.app/vanillagreen/issue/VGS-2822), owner request relayed in Jarvis note 1796272145.

**Supersedes**: [D130](D130-nord-location-peer-change.md) only where it requires manual profile designation. Its single-profile and peer-only write rules still apply.

**Decision**: When no manual choice is saved, the service uses a profile only if it can read every saved WireGuard profile and exactly one has a single peer whose endpoint appears in [Nord's public inventory](https://api.nordvpn.com/v2/servers?limit=20000&fields%5Bstation%5D=1&fields%5Bipv6_station%5D=1&fields%5Bhostname%5D=1&fields%5Blocation_ids%5D=1&fields%5Blocations%5D=1). A saved profile or None wins. The inventory supplies public endpoint addresses, hostnames and location IDs; the shell sends no profile details. After a country or subdivision choice, the picker suggests the first WireGuard recommendation in that scope if the city is in the location catalog. The user can choose another city. [D130](D130-nord-location-peer-change.md) records the verified request shapes.

**Why**: A unique match removes setup without guessing which saved profile to edit. Nord ranks its own recommendations, so the shell does not probe servers or add a ranking rule.

**Rejected**: Profile names do not establish peer identity. Choosing one of several matches can change the wrong tunnel. Shell-measured ping adds traffic and does not account for server load.

**Revisit when**: Nord stops publishing a complete public inventory or scoped recommendations, or users need more than one designated profile.
