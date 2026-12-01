# D148: A forward card's Always allow saves a standing sending grant

[← Decision Index](INDEX.md)

**Date**: 2026-11-30

**Status**: Active

**Research**: [VGS-2770](https://linear.app/vanillagreen/issue/VGS-2770), following the Jarvis package's standing forward record (KEN-5559, vanillagreencom/kendex#6998) and the owner's decision recorded in [D139](D139-jarvis-always-allow-standing-grants.md) (Slack 1795391848.147359)

**Supersedes**: [D139](D139-jarvis-always-allow-standing-grants.md), only its rule that `fleet.forward` takes no key; [D147](D147-package-setting-decides-forward-consent.md), only its rule that `fleet.forward` takes no Always allow key

**Refines**: [D134](D134-live-session-forwarding-consent.md), by a sending grant beyond one live session; its session grant, lease, Stop forwarding and approval at Jarvis main keep their purposes

**Decision**: In the package's `on` mode, a forward card offers Always allow when `jarvis-session status --main` reports `standing` true for both the forward and the watch-loop drain. A Yes with the box checked saves the key `fleet.forward:` plus the SHA-256 of the canonical satellite home, LF and the package's `JARVIS_MAIN_HOST`, in `alwaysAllow`, with that Yes's reference, time and method. A later forward under the saved key from a clean turn sends with no card. A turn tainted by outside content still asks for the exact request; its card may offer the box. Its record cites that saved confirmation with scope `standing`, the setting and the key, and no session. A live-session grant's card offers no box, since its text says Stop forwarding ends that permission. Stop forwarding ends only the conversation's permission, and its result says when a saved key still covers the route and where it is removed. A changed home or main gives another key and asks again. Removing the row ends the grant, including for a queued retry, because the package checks the saved row before each send. The saved key survives the setting leaving `on` and returning: it is used again once `on` returns, while the package refuses standing records in `off`. A package without that support, or `off` mode, offers no box. The grant approves sending only. Jarvis main still decides every operation a forwarded request asks for.

**Why**: The owner asked for Always allow on every permission question, and a forward card was the only one left without it. The package accepts a standing record only against the saved row and confirmation, so the setting VGS already writes is the one consent store. An older drain ignores a removed grant and keeps retrying, so VGS reads both entry points' support from the package itself, never from a version.

**Rejected**: A second consent store for forwards, or a box offered on any `on`-mode package. The first would let the package and Settings disagree about the grant. The second would save a grant that an older drain could not end.

**Revisit when**: The package changes the standing record or the key, moves the setting it reads, or the owner narrows standing grants.
