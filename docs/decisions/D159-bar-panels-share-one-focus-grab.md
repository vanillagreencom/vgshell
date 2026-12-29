# D159: Bar panels share one focus grab with the bars

[← Decision Index](INDEX.md)

**Date**: 2026-12-28

**Status**: Active

**Research**: [VGS-2941](https://linear.app/vanillagreen/issue/VGS-2941)

**Refines**: [D018](D018-overlays-are-quickshell-popups.md) for the grab of a popup opened from a bar.

**Decision**: A popup anchored in a bar, or in such a popup, takes no `xdg_popup` grab. It joins one `HyprlandFocusGrab` that lists the open popups and every bar on every output. The press on a bar closes the open popups and its own click opens the next panel. With a tray menu open, one click on the tray's arrow closes the menu and holds the drawer open, and a second click lets the drawer go. `PopupGrab` in `qs.Ui` owns the grab. Every other popup keeps the `xdg_popup` grab. The remove question of a bar drag also keeps its own.

**Why**: Hyprland 0.57.2 admits only a popup and its xdg parent to an `xdg_popup` grab. A bar is a layer, so a press on it ended the grab and reached no icon: every second panel took two clicks. A grab that ends while a button is held can make Hyprland release that button early, so the bars stay in the grab until the release. They hold the keyboard for that time. A lock and a bar that goes away end the grab. Qt can hold back or drop the release of a removed mouse, so the grab also ends after the platform's press-and-hold interval. Known limit: the launcher and a centred panel opened by shortcut cover the bar, and the remove question holds its own grab, so the first click on an icon then only closes them. With a panel open, the first press on a widget closes the panel. Hyprland can release the button as that press starts a drag, so the drag can be cut short; the next press drags the widget. A button held on the open panel's icon as the session locks can open that panel again, because Hyprland releases the button and the click finishes. The lock keeps the keyboard.

**Rejected**: Replay the lost click, or open the panel from the press. Both add a second click path beside each control's own, and a replay cannot tell a lost press from a delivered one.

**Revisit when**: Hyprland admits a popup's parent layer to its `xdg_popup` grab, or Quickshell offers a grab that lists both.
