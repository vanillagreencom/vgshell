# D165: A first-party plugin can start off

[← Decision Index](INDEX.md)

**Date**: 2026-12-31

**Status**: Active

**Research**: [VGS-3002](https://linear.app/vanillagreen/issue/VGS-3002)

**Decision**: A first-party manifest that sets `startsOff` follows the rule for third-party plugins: it is on only with its own `plugins[]` row, which turning it on writes. Without that row the core builds none of it, and its key binds and blur rules stay out of the Hyprland layer.

**Why**: An update must not put a dock on the screen of a user who did not ask for one.

**Rejected**: Listing the plugin in the shipped `disabledPlugins`. A user's own list replaces the shipped one whole ([D006](D006-two-configuration-layers.md)), so every user who has turned a plugin off would get the dock. A setting inside the plugin would keep its service loaded.

**Revisit when**: The two configuration layers merge lists by member, or a plugin that starts off must be on for some users without their asking.
