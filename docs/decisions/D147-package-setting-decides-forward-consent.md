# D147: The package's setting decides whether a forward asks

[← Decision Index](INDEX.md)

**Date**: 2026-11-30

**Status**: Active (`fleet.forward` takes no Always allow key → [D148](D148-standing-forward-consent.md))

**Research**: [VGS-2665](https://linear.app/vanillagreen/issue/VGS-2665), following KEN-5339, which moved the forward consent rule into the Jarvis package

**Supersedes**: [D134](D134-live-session-forwarding-consent.md), only its rule that every other forward confirms separately; its live-session grant, lease and revocation rules remain active in `on` mode; [D120](D120-satellite-forward-through-the-package.md), only its rule that every forward carries a confirmation; [D139](D139-jarvis-always-allow-standing-grants.md), only its reason that `fleet.forward` takes no key

**Decision**: The Jarvis package's `JARVIS_FORWARD_CONFIRM` decides whether a forward asks, and VGS reads its resolved mode from `forward_confirm` in `jarvis-session status --main`. In `on` mode a forward asks unless a matching D134 grant covers a clean request. In `off` mode, the package default, a clean request forwards with no card and no confirmation, and VGS refuses a tainted one. A missing or invalid mode refuses. Leaving `on` retires every D134 grant, so a later `on` needs a new confirmation. `fleet.forward` takes no Always allow key: an `on` record must cite an accepted confirmation, either the request's own or the D134 grant's, and `off` shows no card.

**Why**: The package owns the satellite contract and requires a confirmation in a forward record only in `on` mode, so a second consent rule in VGS would drift from it. In `off` mode no one approves the exact request, so VGS lets no tainted turn start a forward.

**Rejected**: Keeping VGS's own rule that every forward confirms. It would ask the question that the package's `off` mode, its default, removes.

**Revisit when**: The package moves the consent decision again or adds a mode beyond `off` and `on`.
