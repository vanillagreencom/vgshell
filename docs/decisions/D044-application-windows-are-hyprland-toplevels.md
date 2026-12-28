# D044: Application windows are Hyprland toplevels, and transient overlays close on an outside click

[← Decision Index](INDEX.md)

**Date**: 2026-09-29
**Status**: Active
**Research**: [VGS-582](https://linear.app/vanillagreen/issue/VGS-582)
**Refines**: [D032](D032-settings-plugin-and-manifest-settings-convention.md)

**Decision**: Kind `window` is a Hyprland toplevel built as a Quickshell `FloatingWindow` under the shell's one app class. The manifest chooses whether it opens tiled or floating. One core rule floats and centres windows by default, with their top at `size.window.topShare` of the output's height. The host caps the requested height at `size.window.tallHeightShare` of that height or the room below the top when smaller (`OverlayState.windowRoom`). Every other surface is a transient overlay that closes on an outside click.

**Why**: A toplevel gets Hyprland's border, focus, keybinds and rules. A window the user keeps open can share the layout with other apps. One core rule keeps placement in the generated layer ([D028](D028-one-generated-hyprland-layer.md)) and leaves floating TUIs to [D033](D033-floating-tuis-are-core.md).

**Rejected**: One app-id per window. Quickshell 0.3.1 and Qt 6.11.2 expose no per-window app-id, so the title names the window instead.

**Revisit when**: Quickshell gives a window its own app-id, or two windows need different placement under the same title.
