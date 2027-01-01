# D173: Focus indicators follow movement

[← Decision Index](INDEX.md)

**Date**: 2027-01-01

**Status**: Active

**Research**: [VGS-3016](https://linear.app/vanillagreen/issue/VGS-3016/focus-border-only-after-tab-or-arrow-keys-and-the-docks-all-apps)

**Supersedes**: [D154](D154-focus-ring-follows-real-input.md) for input before the first key, input that clears the indicators, and keyboard tooltips.

**Decision**: The focus border and keyboard tooltip share one rule in `KeyNavLogic`. Tab, Backtab and navigation within a composite show where focus stands. Return, Enter and Space on a control keep the existing cue, including when another control takes its place. Initial focus, typing, submitting a text field and pointer presses leave focus available for keys and assistive technology with its indicators hidden. Pointer hover still opens tooltips. A handoff uses the same rule when it gives focus back.

When a search field keeps the keys for a list, the highlighted result alone marks movement until focus moves to the field itself.

**Why**: Searching and opening a plugin with Enter put focus on Back so the next Tab starts there. Drawing an orange border and opening the tooltip gives search the appearance of moving through controls.

**Rejected**: Change the focus reason on the Plugins back button. Other controls hand off focus the same way and would still produce the indicators after typing.

**Revisit when**: Qt exposes whether focus moved in response to navigation, or a keyboard path cannot report its movement to the shared owner.
