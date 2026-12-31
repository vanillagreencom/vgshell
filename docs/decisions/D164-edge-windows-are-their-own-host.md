# D164: A small window at a screen edge has its own host

[← Decision Index](INDEX.md)

**Date**: 2026-12-31

**Status**: Active

**Research**: [VGS-3002](https://linear.app/vanillagreen/issue/VGS-3002)

**Refines**: [D026](D026-passive-layers-are-a-capability.md), by a window at one edge on the top layer.

**Decision**: A plugin draws a small window at one screen edge through `shell.layers.showEdge`, beside `show` in the `layers` capability. `EdgeHost` owns one window per screen above the applications and below the passive layers. The window never takes the keyboard. While it is in, a clear strip 2 logical pixels deep can stay at the edge and report a pointer that rests on it for 150 ms. The window is built again each time it comes out. With a fullscreen window on the screen, nothing is mapped there. `LayerHost` moves the content of every passive layer clear of a shown window. Where the window reserves its space, that reservation is the only move. A window at the top never reserves space.

**Why**: A passive layer covers the work area, and [D161](D161-passive-layer-input-parts.md) reads its input parts by matching exactly one window. A second shape under the same name would break that match. One owner of the clearance keeps plugins from reading each other. The strip takes clicks and scrolling on its 2 pixels from the application below, so it stays as shallow as the pointer allows. Hyprland places layers that reserve space in the order they were made, and the bar gets a new surface each time it shows. A reserving window at the top would then stand above the bar.

**Rejected**: A mode of `LayerHost`, for the match above. Watching the pointer's position instead of a strip, which needs a poll. Mapping the window again after the bar to keep its place at the top, which makes it flicker. Keeping the window mapped while it is in, unless that brings its first frame at least one frame (16.7 ms) sooner.

**Revisit when**: An edge window needs the keyboard, Hyprland orders reserving layers by a declared rank, or a measurement shows that a kept window saves a frame.
