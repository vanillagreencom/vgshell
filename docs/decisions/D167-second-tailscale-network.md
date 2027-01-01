# D167: A second Tailscale network for terminals

[← Decision Index](INDEX.md)

**Date**: 2026-12-31

**Status**: Active

**Research**: [VGS-2999](https://linear.app/vanillagreen/issue/VGS-2999/tailscale-flyout-the-computers-of-a-second-tailscale-network-while-the)

**Refines**: [D110](D110-tailscale-and-vpn-split.md) for a second network in the Tailscale flyout.

**Decision**: Connect starts one user service with stock Tailscale and pasta. The service survives a shell restart and ends with the graphical session. Its private network has no forwarded ports, no host loopback mapping and no advertised routes. Tailscale starts with incoming connections closed. Peers can reach Tailscale's own protocol endpoints. They cannot reach programs on this computer through the second network. The terminal uses the second service's private socket. The first network keeps its routes and names.

**Why**: The second network needs its own address space, even when both networks use the same names. A separate loopback keeps incoming traffic away from desktop programs. The service's host sockets follow [D129](D129-vpn-kill-switch.md), including its existing allowances. Tailscale keeps its key in a private file in the plugin's state folder so Connect can reuse a sign-in. Remove asks Tailscale to sign out and deletes the local files. The control server can retain the device entry. The browser receives the sign-in page address as a launch argument. Peer addresses, keys and account names stay out of VGS command lines and logs.

**Rejected**: A shared proxy and changes to the user's SSH or browser settings would change how other programs reach their destinations.

**Revisit when**: The second network needs web access, incoming services or routes to other networks.
