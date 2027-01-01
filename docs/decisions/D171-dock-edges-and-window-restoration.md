# D171: Dock edges and window restoration

[← Decision Index](INDEX.md)

**Date**: 2026-12-31

**Status**: Active

**Research**: [VGS-3002](https://linear.app/vanillagreen/issue/VGS-3002)

**Supersedes**: The bottom-only reservation in [D164](D164-edge-windows-are-their-own-host.md).

**Decision**: Let an edge window reserve space on any edge. Give the bar priority with Hyprland's layer rule `order = 1`. The core owns `special:vgs-away` for minimized windows. A reveal brings a minimized window to the current workspace and focuses it in one request. If Hyprland opens the hidden workspace, the core moves the window that has focus when the request runs. The core restores all minimized windows when the last plugin with that capability turns off or when none is enabled at startup. A Hyprland tag records which windows to pin again after a shell restart.

**Why**: The bar gets a new surface each time it shows. Without priority it can move or narrow beside a dock. With priority it recovers its full width, though it was narrower for 20 to 31 ms on return beside a left or right dock. A direct focus request can open the hidden workspace and name a sibling first. The focus at dispatch time identifies the requested window. Hyprland leaves a pinned window in place until the core unpins it. In the nested test the hidden workspace was visible for 2.9 to 6.0 ms. Another minimized window drew one frame.

**Rejected**: Remap the dock after the bar, which makes it flicker. Move the first window named by the Lua event, which brought both windows back in the two-window focus test. A silent move left the hidden workspace open.

**Revisit when**: Hyprland changes layer ordering or can focus a minimized window without showing its workspace.
