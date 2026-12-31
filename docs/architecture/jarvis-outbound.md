# Every byte that leaves the machine passes one release judge and one door

Read before touching Jarvis release, the network door, a key lookup, a presence probe, or any path by which content or a credential could leave the daemon.

## The approach

Release is judged per labelled item against the whole frozen recipient set of the conversation, brain and speech together, and a summary keeps every contributing label ([D073](../decisions/D073-jarvis-release-and-origin-bound-keys.md)). One network door, `shell/plugins/vgs.jarvis/backend/net.js`, opens every socket, attaches a key only to its exact stored origin and refuses every redirect. A key is read in process at first need through `Secrets.lookup`, zeroed after use, and never enters a child, argv, file, log, status value or wire; a presence probe reads no key. A transport error carries no URL, header, secret or provider text. A new recipient set is created on any provider, account or policy change, and old grants fail against it.

## Why

Speech receives what the brain already got, so a per-destination check leaks across providers. A redirect or a custom endpoint can hand a stored key to the wrong origin. `secret-tool search` retrieves secrets even without an unlock request, so presence uses the Secret Service `SearchItems` call. A name that merely starts with a loopback address is not loopback, so `localhost` is pinned to the IPv4 loopback with no DNS.

## Rules

- Do send every request and frame through `net.create`; never open a socket in an adapter or the daemon. `scripts/test-jarvis-net.js` observes every socket creator.
- Do label content with `Tools.refine(...).source` or the speech and context producers, never a model-supplied label, and keep every contributing label on a summary. `scripts/test-jarvis-release.js` pins both.
- Do create a new recipient set on any provider, account or policy change; old grants fail against it. `scripts/test-jarvis-release.js` pins it.
- Do bind a spoken request's answer to the exact recipient set at issue and to one live relay. Keep the request reference and the full answer's SHA-256 in Policy's private record on the immutable item. Only the matching receipt owner can issue it. [Jarvis consent](jarvis.md#consent) governs which requests qualify. `scripts/test-jarvis-release.js` pins the scope.
- Do carry that permission only through the answer's own spoken line, its sentences and each single-input speech frame. Recheck the live receipt, relay and recipient set at every send. Withhold stale frames even under Always allow. A changed recipient before admission needs ordinary release. Never extend a label grant, copy the permission to a summary or combine it with another item. `scripts/test-jarvis-release.js` and `scripts/test-jarvis-live.js` pin these limits.
- Do check the whole answer with `Redact.secret` before clipping or consent. Keep a match or an answer marked `screen_only: true` on the local screen even with a saved grant. Speak only “The answer is on the screen” as desktop text. An absent mark permits ordinary handling. Refuse other values. Review holds this boundary.
- Do audit each send under a spoken request before it leaves, each duplex frame included. Put the forward's own audit reference or the main request's mailbox ID in `forwardRef` on the pending release row. Never store the answer, its hash or an account there. `scripts/test-jarvis-live.js` and `scripts/test-jarvis-engine.js` pin the reference.
- Do release a label without a question when the user saved its Always allow key: the key names the label and the provider, account and origin of each remote recipient, so another provider, account or origin asks again, in any turn and any profile ([D139](../decisions/D139-jarvis-always-allow-standing-grants.md)). `Policy.releaseGrants` matches the key, and the engine records the release as the user's Yes. `scripts/test-jarvis-release.js` and `scripts/test-jarvis-engine.js` pin it.
- Do treat failover to a backup model as a provider change: it creates a new recipient set, and only the refused turn's own words carry.
- Never attach a key whose stored origin differs from the request origin, never follow a redirect, and never let adapter metadata carry a credential header or change `Host`. `scripts/test-jarvis-net.js` pins each.
- Do call `net.assertKeyTarget` before any keyring lookup, and normalise a new endpoint through `net.endpoint` before storing its reference. `scripts/test-jarvis-net.js`, `scripts/test-jarvis-live.js` and `scripts/test-jarvis-release.js` pin them.
- Never let a retrieved key enter a child, argv, file, log, status or shell wire; clear the Buffer after use. `scripts/test-jarvis-secrets.js` scans state, HOME and the runtime files for a synthetic key.
- Never read a key in a presence probe, never pass an inherited credential variable to a helper, and never report helper stdout or stderr; a helper failure is a fixed keyed cause. `scripts/test-jarvis-secrets.js` pins each.
- Never put a URL, header or secret in a transport error. `scripts/test-jarvis-net.js` asserts their absence.
- Do run the release judge before sanitised text leaves the machine, and report an overflow by stopping that output; never fall back to raw brain text. `scripts/test-jarvis-release.js` and `scripts/test-jarvis-speakable.js` pin both.
- Do release each harness turn against the set before the handoff; a harness vendor owns its own sockets. `scripts/test-jarvis-claude.js` pins it.
- Do keep the policy, taint, audit, secret and caller-claim checks on every forward. The package receives the request record through `jarvis-session forward` and owns SSH. The daemon writes no mailbox and keeps no transcript for the forward. Judge release to any other recipient set on its own. The card and grant rules live in [jarvis.md § Consent](jarvis.md#consent).
- Do set `request.ref` to the forward's own audit reference, `vgs-audit:<time>#<gen>:<op>`. Omit `confirmation` when the request needs none. Quote the request text on an individual card and write its confirmation reference, time and method, with no session or scope field. A session-scoped record adds the originating session identity, name, main and live lease. It cites the original accepted session confirmation with its scope. A standing record cites the confirmation its saved Always allow row holds, with scope `standing`, the setting `vgs.jarvis.alwaysAllow` and the key, and no session ([D148](../decisions/D148-standing-forward-consent.md)). `scripts/test-jarvis-router.js` and `scripts/test-jarvis-satellite.js` pin the confirmation and record.
- Do keep the live lease check at the package's send boundary, including retries. After revocation the package closes unsent work with a Stop cause and leaves delivered work at main. [D134](../decisions/D134-live-session-forwarding-consent.md) governs the lease.

### Questions from Jarvis main

- Do use the [live question hold](jarvis.md#questions-from-jarvis-main) for one exact speech item. Check the whole text for secrets and screen-only marks before release. Bind the request reference, question digest and frozen recipients through the same release and audit as a spoken answer. Never summarize, split or pass the question to a model. A route without direct speech leaves the question for Slack.
- Do recheck the live receipt, route, setting, question and deadline before handing the choice to `jarvis-session forward-answer`. Use the package's private record with the request key, question ID, exact text digest, choice and confirmation reference, time and method. Use the directive ID on main and the forward key and original audit reference on a satellite. Record voice or physical as the method, with the caller unproved. Remove the file after the call. The main checks the first answer under its mailbox locks. Never infer approval from a refusal or an uncertain result. Keep waiting for the final notice.

### Screen tasks

- Do check the pinned programs and the presence of the Codex sign-in file before asking for permission and again after Yes. A missing program, a wrong version or a missing sign-in ends the call without a card. The router records the failed action with decision `refuse` and confirmation `none`. Jarvis says the reason once. `scripts/test-jarvis-screen-task.js` pins both checks.
- Do start the `freefall` client for OpenAI's Skydive model only from `backend/ScreenTask.js`. Require the user's Yes on the call's own card at every Safety level. No saved key answers it ([D158](../decisions/D158-screen-tasks-run-through-skydive.md)). The client opens its own sockets, as a harness program does. The card names OpenAI and what it sees. The published `screenTask` names that recipient while the client runs. `scripts/test-jarvis-screen-task.js` pins the card and the value.
- Do use `screen.task` for work inside an application. OpenAI receives the task text and pictures of the focused display until the task ends. Use `screen.show` alone for a location question. Its one card gives the exact question and says that nothing is clicked or typed. The proposal spends the turn's action allowance even if the user declines. `ToolRouter.js` refuses further calls with effects beyond a read in that turn. `scripts/test-jarvis-engine.js` pins the allowance.
- Never start a task while the Screen to cloud setting reads Never send or the Skydive setting is off. Off also withdraws the tool and stops a running task. `scripts/test-jarvis-screen-task.js` pins both.
- Do hide every window that matches Private windows from captures before the first frame, through the shell's `hideFromCapture` dispatch, and read Hyprland's own answer back. A window that cannot be hidden ends the task or keeps it from starting. Read the property again at every reading, since a new window can take a closed one's address. Show each window again at every end while the daemon runs, and leave a window that the user's own rules hide as it is. The windows hidden stand in a file in the runtime directory before each is hidden, so the next daemon shows what the last one left. A new daemon shuts the frames of a client that is still leaving, and offers the tool only once that client is gone. `scripts/test-jarvis-screen-task.js` pins each.
- Do keep the frames shut before the first good reading of the windows, while a reading fails or is late, and while a private window is not yet hidden. A stand-in `grim` in the sandbox is the client's only way to a picture. `scripts/test-jarvis-screen-task.js` pins the gate.
- Do hand the client only the files its start names: the sign-in file of the user's Codex, read-only and never opened by the daemon, the Wayland socket and the system files for TLS and names. It gets no home folder, session bus, Hyprland socket or `DISPLAY`. `scripts/test-jarvis-screen-task.js` reads the whole start.
- Write the task's text to the client's input, never into its arguments, which every program of the computer can read. `scripts/test-jarvis-screen-task.js` pins it.
- Do write [a change the user spoke](jarvis.md#changes-to-a-running-screen-task) as one typed line that starts with "The user's correction:", with its control characters flattened. Never write a bare line: a "yes" answers the client's own permission question and a slash is its command. Keep a text that `Redact.secret` matches on this computer. `scripts/test-jarvis-screen-task.js` pins the lines.
- Do record the audit row with `correction: "sent"` before the line is written, and a row with `late` or `refused` when the task did not take it. Never store the words. `scripts/test-jarvis-router.js` and `scripts/test-jarvis-audit.js` pin the rows.
- Do hold a change until the client is ready, count OpenAI's confirmations against the written lines, and call a change late from the client's report on. A change moves no time limit. `scripts/test-jarvis-screen-task.js` pins the races.
- Do start the client a second time only for `screen.task`, after a clean exit with `BLOCKED:` and no possible input or denied permission. A ready input command or an incomplete command batch rules out a second start. Wait for the first client and its helpers to leave. Write the changes the first one took again after the request. Recheck the programs, sign-in, private windows and authority under the same approval and time limit. Record `repeated=true` on the single final log and audit entry when the second client starts. `scripts/test-jarvis-screen-task.js` and `scripts/test-jarvis-audit.js` pin this rule.
- Do record each task's end key once in the shell log and on the router's final action row. When the client fails to start, keep the matched cause key and its numeric exit status there too. Keep the Problems list on the action's outcome. `scripts/test-jarvis-screen-task.js` and `scripts/test-jarvis-audit.js` pin these boundaries.
- Never log or audit the client's output or the provider's text. The router's audit row holds the confirmed task. Give the brain a fixed result unless the release judge already permits the report for the conversation's recipients. A saved Always allow key for screen content counts once the conversation has used it. A shared screen taints the turn even when the report stays private. `scripts/test-jarvis-screen-task.js` pins the sentences, the labels and the audit.
- Do append the released report to the fixed result for `screen.task`. For `screen.show`, release the explanation alone with `desktop` and `screen` labels. Never ask a second question for release. Withhold the marks too when release fails. See [Jarvis screen marks](jarvis.md#screen-marks) for drawing and speech. `scripts/test-jarvis-screen-task.js` pins the release.

### One picture for screen.show

- Do send OpenAI the question and one picture of the focused display. Keep the client's own overlay off. Never lend the input helper or the acting tool's program tree to this sandbox. Limit its Hyprland stand-in to monitor discovery. Deny any further permission request from the client. `scripts/test-jarvis-screen-task.js` checks the sandbox and the handoff.
- Do wait for [the shell's ready state](jarvis.md#screen-marks) before requesting one blank. Capture only after the shell confirms the blank frame. Restore the layer at once, including on failure. Require the shell's restoration acknowledgment and a fresh check of the window, output and private windows before handing the picture to the client.
- Do keep that picture in the sandbox's temporary memory. Serve repeat requests from the same bytes alone, including during playback. Never take a second picture or restart the client. At the first report, bar any fresh capture and drain any handoff in progress before accepting the report. `scripts/test-jarvis-screen-task.js` pins the gate.
- Do require a mapped, public window on the focused output. End the show on a failed or late reading, a new private window or a change to the window, workspace or output. Recheck through playback. A stale picture can point at a different control even when its coordinates still fit.

These limits are known:

- The client shares the network namespace, so it can reach loopback ports and abstract sockets, the X server's among them.
- When the daemon ends during a task, by a crash or because the user turns Jarvis off, no shell answers it any more. The hidden windows then stay black in every capture, the user's own included, until a daemon starts again or the window closes.
- With `screen.task`, Skydive can click on a hidden window, which it sees as black. It cannot type there.
- A reading runs every 250 ms. A private window that opens between readings can appear in a capture. With `screen.task`, a guarded keyboard focus that appears between readings can receive input until the next reading.
- A click that takes no keyboard focus, such as one on the VGS bar, is not observed.
- A password field of an ordinary window does not end a `screen.task`. The shell learns the kind of the window and nothing about the field. Chromium, its app windows, Slack and Spotify publish nothing on the accessibility bus when they start while `org.a11y.Status` `IsEnabled` is false, and turning it on later does not reach them (read on VGS-3001 with Chromium 159). The card says that Jarvis cannot tell. `scripts/test-jarvis-screen-task.js` pins the line.
- An input helper that hangs is killed with what it holds. A fresh one then clears the modifiers, but a character key can stay held until it is pressed again.
- Skydive gets none of the user's Hyprland shortcuts, so it opens applications by what it sees.

## The canonical example

`shell/plugins/vgs.jarvis/backend/net.js` for the door, and `Realtime.js` for an adapter that sends through it. Copy them.

## Revisit when

A supported provider requires redirects, a new credential placement, or a transport the door cannot mediate.

## Not governed

How an adapter is structured, which is [jarvis.md § Adapters](jarvis.md#adapters); where a secret may sit anywhere else in VGS, which is [secrets.md](secrets.md).
