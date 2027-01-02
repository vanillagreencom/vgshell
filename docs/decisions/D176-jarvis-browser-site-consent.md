# D176: One Yes covers browser input on one website

[← Decision Index](INDEX.md)

**Date**: 2027-01-01

**Status**: Active

**Research**: [VGS-3025](https://linear.app/vanillagreen/issue/VGS-3025/one-yes-for-a-website-covers-it-until-the-conversation-ends-in-the)

**Supersedes**: [D070](D070-jarvis-action-policy.md) for browser input after a turn reads outside text.

**Decision**: In Standard and Trusted, a Yes to click or type in Jarvis Voice’s browser covers that website until the conversation ends, even after another read. Use the browser’s current origin (scheme, host and port) and show it whole. Recheck the target before delivery and keep the grant only after acknowledged input. Cautious asks each time. A form asks again after every plain Yes, and its own saved Always allow still applies under [D139](D139-jarvis-always-allow-standing-grants.md). Refuse password fields.

**Why**: Jarvis reads the page to find the next control. The owner approved one Yes for the website. Outside text can influence which controls Jarvis uses there, including links that change state.

**Rejected**: Asking again after every read interrupts the task. A grant for the whole browser would follow a page to another website.

**Revisit when**: A page can direct input to another origin or the owner narrows the permission.
