# D162: A named handoff button can confirm an action

[← Decision Index](INDEX.md)

**Date**: 2026-12-30

**Status**: Active

**Research**: [VGS-2973](https://linear.app/vanillagreen/issue/VGS-2973)

**Refines**: [D127](D127-fixed-handoff-target.md) for confirmation of reversible actions.

**Decision**: Pressing a button that names the action can confirm one reversible action owned by the receiving plugin. The receiver does the action only while it is available and uses no sender text as command input. Other action receivers open a draft or confirmation. Tailscale offers its fixed `connect` target only while installed and stopped. Jarvis shows Turn on Tailscale only for `main-unreachable` with that offer available. After the press and withdrawal of the offer, Jarvis refreshes through the existing role read, which reports the watch loop's last reachability check.

**Why**: The button lets the user approve the exact action where they need it. The receiving plugin owns availability and the command arguments.

**Rejected**: Requiring a second confirmation would repeat the same choice for this one reversible action.

**Revisit when**: An action needs sender text as command input, has effects the receiving plugin cannot reverse, or cannot be named clearly on its button.
