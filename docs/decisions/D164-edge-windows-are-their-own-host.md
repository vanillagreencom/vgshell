# D164: A small window at a screen edge has its own host

[← Decision Index](INDEX.md)

**Date**: 2026-12-31

**Status**: Active (Edge reservations → D171)

**Research**: [VGS-3002](https://linear.app/vanillagreen/issue/VGS-3002)

**Refines**: [D026](D026-passive-layers-are-a-capability.md), by a window at one edge on the top layer.

**Decision**: A plugin draws a small window at one screen edge through `shell.layers.showEdge`, beside `show` in the `layers` capability. `EdgeHost` owns one window per screen above the applications and below the passive layers. The window never takes the keyboard. While it is in, a clear strip 2 logical pixels deep can stay at the edge and report a pointer that rests on it for a short wait, `restMs` in `EdgeHost.qml`. The window is built again each time it comes out. With a fullscreen window on the screen, nothing is mapped there. `LayerHost` moves the content of every passive layer clear of a shown window. Where the window reserves its space, that reservation is the only move. [D171](D171-dock-edges-and-window-restoration.md) sets the order for reservations on all four edges.

**Why**: A passive layer covers the work area, and [D161](D161-passive-layer-input-parts.md) reads its input parts by matching exactly one window. A second shape under the same name would break that match. One owner of the clearance keeps plugins from reading each other. The strip takes clicks and scrolling on its 2 pixels from the application below, so it stays as shallow as the pointer allows.

A kept window was faster: its first frame came after 11.5 ms in the median of 20 openings, against 41.5 ms for a rebuilt one. Rebuilt ships because a dock stays in nearly all day. Only the strip then stands at the edge, with no window's memory and no entry for it in Hyprland's list of layers. The shorter wait on the strip makes up the time to the first frame.

Hyprland gives each layer that reserves space the area the earlier ones left. It sorts them by the layer rule `order`, then by when they were made.

**Rejected**: A mode of `LayerHost`, for the match above. Watching the pointer's position instead of a strip, which needs a poll.

**Revisit when**: An edge window needs the keyboard or a rebuilt window's first frame comes later than 60 ms in the median with a plugin's real content.
