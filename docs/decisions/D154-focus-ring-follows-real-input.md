# D154: Focus ring follows real input

[← Decision Index](INDEX.md)

**Date**: 2026-12-10

**Status**: Active (Input before movement, resets and keyboard tooltips → [D173](D173-focus-indicators-follow-movement.md))

**Research**: [VGS-2887](https://linear.app/vanillagreen/issue/VGS-2887)

**Decision**: The focus ring shows only focus that a navigation key moved, as a browser's `:focus-visible` does. `KeyNavLogic` records whether a navigation key or the pointer last moved the focus. `FocusRing` reads the keys from the `Keys.shortcutOverride` of the focused item and of its window's root item, and draws a ring only for a key's focus reason while a key moved the focus last. Code that hands focus back calls `KeyNavLogic.returnFocus`. A click on a control that already holds the focus moves no focus, and Qt hands the press to the control before any ring can read it, so that ring stays until the focus moves.

**Why**: The owner asked for the ring to be fixed once, for every control. More than 60 call sites pass `Qt.TabFocusReason` in code, some after a click, so the focus reason alone cannot tell a Tab from a click. Code that sets keyboard focus in a test or a probe now records a key first.

**Rejected**: Each control or host picks the focus reason it hands back. That puts the rule in every surface, and each new surface repeats it or gets it wrong.

**Revisit when**: Qt exposes the input that moved the focus, or a surface needs the ring after a pointer action.
