# D168: Each Skydive task asks for its display scope

[← Decision Index](INDEX.md)

**Date**: 2026-12-31

**Status**: Active

**Research**: [VGS-2993](https://linear.app/vanillagreen/issue/VGS-2993)

**Supersedes**: [D158](D158-screen-tasks-run-through-skydive.md) on display scope for `screen.task` alone

**Decision**: Skydive shares the display in use by default. The user can choose all displays in Settings. Each task's card names the scope OpenAI will see. Yes covers only that scope. When sharing all displays, hide private windows on each one. Stop sending pictures and end the task if the display layout changes.

**Why**: Work can span two displays. A second display can also show unrelated work. A setting can change while the card is open, and a new display can join after Yes. The user needs to know which pictures will leave before the first one goes.

**Rejected**: Reading the current setting again at launch or on a retry could share more than the card offered. Following a change in display layout could add a display the user never saw when answering.

**Revisit when**: The user needs to choose individual displays or continue a task across a change in display layout.
