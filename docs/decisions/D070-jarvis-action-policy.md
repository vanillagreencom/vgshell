# D070: Jarvis actions pass one typed policy gate

[← Decision Index](INDEX.md)

**Date**: 2026-09-30

**Status**: Active (tainted memory-write confirmation → [D131](D131-outside-memory-consent.md); the audit write before a Stop forwarding start → [D134](D134-live-session-forwarding-consent.md); a confirm a saved Always allow key covers → [D139](D139-jarvis-always-allow-standing-grants.md); tainted browser input → [D176](D176-jarvis-browser-site-consent.md))

**Research**: the Jarvis plan attached to [VGS-623](https://linear.app/vanillagreen/issue/VGS-623)

**Refines**: [D010](D010-facade-scope-not-sandbox.md)

**Decision**: `Policy.decide` is the one action judge: typed tool schemas, refined arguments, real resolved paths for denial, and turn taint that raises a changing action to confirmation and never lowers a physical approval. The router holds one immutable typed call behind a random id and a canonical digest. Session owns confirmation identity, timing and expiry. Policy rejudges fresh facts, and Audit must succeed before the action starts. The model has no confirmation API, and the serial action slot stays held while consent is pending.

**Direct speech**: On a clean turn, the user's final speech transcript can authorize one step of “scroll up” or “scroll down” under the pointer, “next tab”, “previous tab” or “go back” in the focused application. The local matcher must propose the exact typed action in the phrase table. “Open NAME” uses the existing reversible launch action when exactly one installed application matches. Typed text, IPC, model calls and assistant captions carry no speech authority.

**Questions from Jarvis main**: [D163](D163-one-question-approval.md) uses the same serial hold for a decision on a live spoken request. Only the held card or its own fresh answer recording can submit a choice to the package.

The gate still refuses input to the lock screen, a permission window, VGS surfaces and terminals. A pointer in a pass-through gap of a matched passive layer can reach the application beneath it ([D161](D161-passive-layer-input-parts.md)). The gate checks the target and shortcuts again before delivery and audits the action. A tainted turn follows the usual consent rule. The microphone can hear an echo of Jarvis's own words as user speech.

**Why**: A whole spoken command asks for one navigation step the user can usually reverse. The fixed actions give no authority to type, click or choose another key. A model can pick an action from untrusted file, page or screen content, and a prose description gives no authority. Logical path prefixes cannot protect credentials once aliases and absent targets are considered. A confirmation the model could reach would let untrusted output release its own hold. Binding consent to one immutable call prevents substitution, and a serial slot stops a held action from starting a tool that presses its own approval key.

**Rejected**: Deny and confirmation regexes over prose, model-supplied approval prose and a confirmation tool. Text matching grants no authority, and untrusted output could release its own hold.

**Revisit when**: An executor cannot supply typed arguments or trusted target facts, kernel confinement cannot mediate an operation, an action cannot fit a typed call, or an action must run while another waits for consent.
