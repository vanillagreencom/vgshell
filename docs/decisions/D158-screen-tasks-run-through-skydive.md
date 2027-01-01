# D158: Work inside an application's window runs through Skydive

[← Decision Index](INDEX.md)

**Date**: 2026-12-28

**Status**: Active (display scope → [D168](D168-skydive-display-scope.md))

**Research**: [VGS-2948](https://linear.app/vanillagreen/issue/VGS-2948)

**Refines**: [D070](D070-jarvis-action-policy.md), by one confirmed call that covers many clicks and keys, [D073](D073-jarvis-release-and-origin-bound-keys.md), by a client that sends pictures through its own connection, [D074](D074-jarvis-kernel-sandbox.md), by a second sandbox that holds the Wayland socket, and [D139](D139-jarvis-always-allow-standing-grants.md), by a card that offers no Always allow

**Decision**: Jarvis hands work inside an application's window to OpenAI's Skydive model through one tool, `screen.task`, and the pinned `freefall` client. Every task asks on its own card at every Safety level, and no saved key covers it. `ScreenTask.js` starts the client in its own sandbox, hides private windows and ends the task on Stop, a lock or a keyboard focus that Jarvis's own typing may not reach. [D168](D168-skydive-display-scope.md) governs which displays the client shares. The user installs the client from the Jarvis page's Settings tab. Jarvis ships no copy of it.

**Why**: Skydive sees the display and acts at its speed, where a brain that asks for a picture before each click takes one model call a step. One Yes covers a whole task, so no gate judges the single click: the card names the whole task, and the guards act on what the display and the keyboard focus show. A saved key would let a later task start with no such look. The client has no library and no documented protocol, so its printed lines are the interface, and a hash pins the version they were read from.

**Rejected**: Jarvis's own picture and click tools for this work, which stop or take long at it. The client's AUR package was rejected as the install route: it follows the newest release and cannot hold a tested one.

**Revisit when**: OpenAI documents an interface for Skydive or withdraws the one the client uses, the client gains a structured output, or Hyprland can hold input to one window.
