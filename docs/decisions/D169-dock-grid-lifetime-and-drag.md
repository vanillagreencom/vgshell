# D169: The dock grid owns the drag until release

[← Decision Index](INDEX.md)

**Date**: 2026-12-31

**Status**: Active

**Research**: [VGS-3003](https://linear.app/vanillagreen/issue/VGS-3003)

**Decision**: The dock opens All apps as an unanchored overlay. The host destroys it on close, releasing the grid's search results and icons. The grid keeps the pointer grab during a drag. The service passes the release point to the dock on that screen, which chooses the slot.

**Why**: The edge window in [D164](D164-edge-windows-are-their-own-host.md) never takes keyboard focus. The overlay gives the search field focus and keeps receiving pointer events as the drag crosses the dock. The dock knows the current slot positions even if a window opens or closes during the drag.

**Rejected**: Keep a hidden grid for faster reopening. It would hold the app list and icons between uses. Hand the drag to the dock on entry. The overlay receives the pointer events over the dock, including the release.

**Revisit when**: The edge host can receive a drag across windows or rebuilding the grid makes opening it too slow.
