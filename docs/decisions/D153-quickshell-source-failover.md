# D153: Quickshell source failover

[← Decision Index](INDEX.md)

**Date**: 2026-12-10

**Status**: Active

**Research**: [VGS-2877](https://linear.app/vanillagreen/issue/VGS-2877)

**Decision**: Build Quickshell from one pinned commit. Try the upstream Git repository and its official mirror in order. Verify one SHA-256 over a deterministic archive of the commit for all four packaging channels.

**Why**: An outage on the upstream host stopped every package build. The official mirror can serve the same Git object while the upstream host is unavailable. The deterministic archive gives every channel the same content check.

**Rejected**: Use independent web archives, which give each host its own archive bytes and checksum.

**Revisit when**: Either source stops serving the pinned history or a pin needs source material outside the commit.
