# D161: Protect the input parts of passive layers

[← Decision Index](INDEX.md)

**Date**: 2026-12-29

**Status**: Active

**Research**: [VGS-2955](https://linear.app/vanillagreen/issue/VGS-2955)

**Supersedes**: [D090](D090-core-input-facts.md) for pass-through gaps in the shell's own passive layers.

**Decision**: At each pointer observation, use the live rectangles that make up the passive layer's mask. A new part protects its point as soon as the shell adds it, before the compositor sees the change. Keep each removed, moved or shrunk part's old rectangle protected for 250 ms from that change. A point outside both sets can reach the application. A hidden window loses its record. Keep the whole rectangle protected for `inputAll`, empty or unread geometry, or any mismatch between live records and listed layers. Each layer of the same namespace on one output must match exactly one record by shell process, output, namespace and geometry. Keep the full protection of other surfaces and the keyboard rule.

**Why**: Hyprland lists layer rectangles without their input regions. The shell sets its own passive masks under [D026](D026-passive-layers-are-a-capability.md). The orb's layer fills the work area, so protecting every gap blocks scrolling over the application during a call. A removed part can still receive events while the compositor has the old mask and a handler remains enabled. The mask goes with the next frame. Input follows a second observation and the start of the input program. The short hold covers that interval without waiting for presentation feedback. A delayed frame can outlast the hold.

**Rejected**: Protecting the whole window on each shrink would block spoken scrolling as the listening card closes. Waiting for presentation could hold it indefinitely when no further frame draws.

**Revisit when**: Hyprland exposes input regions or a mask change can remain pending past the hold.
