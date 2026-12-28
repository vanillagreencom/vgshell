---
name: orch
description: "PRIMARY AGENT ONLY. Load to orchestrate a Linear or GitHub work item from preparation through merge."
license: MIT
user-invocable: true
metadata:
  author: "vanillagreen"
  source: "kendex"
  repository: "https://github.com/vanillagreencom/kendex"
  bugs: "https://github.com/vanillagreencom/kendex/issues"
---

<!-- kendex:project-instructions:start -->
## Project Instructions

Problems with a kendex-owned skill go through `kendex report`; check ownership in the file first.

Work targets main. Direct pushes and immediate PR merges are allowed. Do not wait for CI or a merge queue, request bot review, or arm commit/push guards. Run one internal review, the orch review panel, only for a change where a defect would affect performance, stability, races, leaks or lifetimes. Layout, copy, styling, tokens, docs and settings-field-only changes run no review round. Run no UI review round. Google Drive lanes run no review round. The lane checks changed views with its dark/light before-and-after sandbox screenshots under docs/architecture/validation.md § Screenshot baselines. Name the applicable review choice and screenshot check in the done line. Run scripts/validate once on the final relevant diff. Reuse passing results while inputs are unchanged.
For a fix round, use --changed <round-base>, the commit the round started from that a passing run validated. A failed run inside the round does not change that base. Do not rerun a full battery at commit, push or submission. Use --full only for an explicit full sweep or an unmapped dependency. Keep the live-session safety rules.

Kendex workflow policy VGS keeps (KEN-3470):

- Linear, orch and project-management share one state-role map: the VGS team's live state names and lifecycle roles (Backlog, Todo, In Progress, In Review, Verifying, Done and Canceled where the team uses those names) in planning, audit, cycle, roadmap, activation, completion and research-completion operations. Read the live issue and its team's states before a transition. Verifying is post-merge evidence work. (LIN-027, ORCH-M09, PM-038)
- In implementation, planned and review-created issues and review findings, the numeric estimate is the project-management package's relative size class, and the time beside an item is one nonstop-hours-to-merge figure, as the project-management package sets out. Reassess the estimate when implementation changes the scope. (DV17, ORCH-M22, RV20)
- A worktree or Pi session in an explicitly recorded orch lane leaves kendex refresh and apply to the overseer in the base checkout after merge; an ordinary linked worktree keeps its own project resolution and complete drift repair guidance, and a linked Git directory alone is not a lane record. After an authorized documentation rewrite changes kendex-owned inputs, use that refresh and verification route and respect a launched lane's refresh restriction. (hook-session-drift-check-04, pi-hooks-M01, DW22)

## VGS orchestration policy (KEN-3470)

- Before selecting work or setting the lane target, follow the project-management package's work priority.
- Use the configured owner communication routes. Send a decision request or critical notice to Slack and chat. Keep a voice reply on its call. Send progress reports to open text media, not the phone. Reply in the owner message thread. Route questions from an unattended lane through lane-mail. (ORCH-D22)
- Owner reports link each item to its live tracker issue URL, taken from the tracker response for the VGS workspace. Do not build a URL from another workspace or show an unlinked issue identifier. (ORCH-D25)
- Keep exact Claude model names where the fleet measures capacity by release. On this fleet, fable and opus names, claude-sonnet-5 and claude-sonnet-5-5 use 1000000 tokens. claude-haiku-4-5 and claude-haiku-4-5-20251001 use 200000 tokens. A different provider or model needs its own declared or measured capacity. (ORCH-M07)
- If no overseer mailbox is registered, use the organization owner-note fallback to reach the owner or master. Keep the work held until that route returns the required answer. A missing mailbox is never approval. (ORCH-M08)
- Organization cycle targets in seconds: render=300, trivial=300, micro=1200, small=1800, standard=5400. Review-round targets: micro=1, small=1, standard=2, with 600 seconds per round. A micro task aims for about eight minutes in its lane and three in the overseer. Report measured time against these targets, and request a process issue on the third qualifying miss of the same cycle phase, with the miss evidence and the phase. (ORCH-M12, ORCH-M13)
- For the organization review-cap experiment, compare escape counts with the week beginning 2026-09-28. Count an escape only from recorded regression provenance. (ORCH-M14)
- This fleet keeps its shared Claude transcript store at HOME/.claude-shared/projects. Read relaunch evidence from the selected account and that store. (ORCH-M17)
- Preserve the fleet account selection when launching Copilot. Retain GitHub token environment values only where the supplied tokens are GitHub App tokens that the selected Copilot authentication path skips; never replace the chosen Copilot account with an inherited personal token. (ORCH-M18)
- VGS selects the full-bypass permission mode for its Claude handoff lanes explicitly; carry it through the existing launch arguments. Do not infer it from the use of orchestration alone. (ORCH-M21)
- For an outside contribution, maintainers supply missing version, changelog and generated-render bookkeeping during takeover; never send the contributor back only for those steps. (ORCH-M27)

## VGS worker account on Home

At the lane launch **Choose** step, confirm the overseer is on `home` and the ordinary VGS worker will run on that same machine. For that local launch, judge scodex before the ordinary account choice.

```bash
.agents/skills/orch/scripts/orch-runtime lane pick --fleet --harness codex --native-model "$(kendex tier-model codex --model standard --selector-hint)" --lane "$HOME/.scodex" --projected
```

If the command succeeds with `.result.exit` equal to `0` and `.result.record.config_dir` matches the named directory, launch the worker with that account and the standard Codex model, carrying the selected effort. On any other reading, including a held account or unread capacity, continue with the ordinary walk or pick. Use the ordinary routes directly for controller, succession and off-host launches.

## VGS dependency pin check

On its first pass of each UTC day, the overseer runs the upstream check command of every row in `docs/dep-radar/inventory.md`, reading the rows from that file in the base checkout at main that day. It runs each row's check alone, never a whole sweep. The row's Upstream check cell says what each exit means:

- Behind: file that row's pin-move item in team vgs the same day, through the project-management filing route. The item's work is the dep-radar sweep for that one surface, under that row's owner rules. While an open item already moves that surface's pin, add the newer reading to it instead of filing another.
- Exit 77: report the row to the owner as unreadable, never as current.
- An exit the cell says needs the owner: report the row and its output line to the owner.
<!-- kendex:project-instructions:end -->

# Orchestration

Load `github`, `worktree` and `linear` before their first use.

> **MODE SWITCH**: you are the orchestrator. Delegate every implementation, review and QA task to a specialist sub-agent. Never edit code, unless the user explicitly asks or the item runs the [`micro`](workflows/micro.md) tier, whose runner makes the edit itself.

## The Cycle

Get the issue → dev implements → publication, review and fixes in the order `orch-runtime pr order` answers → required CI and review gate → merge.

- **Bounded loops.**
  - A fix round addresses blockers only.
  - The same pass declines or tracks every `fix` suggestion ([review-pr](workflows/review-pr.md) § 4).
  - A re-review narrows to the fix diff, the domains it touched and the class of every defect it fixed ([reviewer](../reviewer/SKILL.md) § Re-Review Rounds).
  - Two consecutive rounds with no new blocker end the review.
  - [Review cap](references/review-cycle.md#review-cap) sets the cap, cap 0 and a fix round's own regression.
- **Finding conduct.** Apply reviewer's [decision flow](../reviewer/references/finding-disposition.md#decision-flow), [recurrence rule](../reviewer/references/finding-disposition.md#recurrence) and [filing bar](../reviewer/references/finding-disposition.md#filing-bar).
- **Scope cuts.**
  - A reviewer or the orchestrator can choose a cut round.
  - A round whose only findings are scope or wording asks ends the review: reply, resolve, push nothing, and merge through the gate.
- **Ask gates.**
  - [communication-modes](references/communication-modes.md) alone decides which questions reach the user.
  - Use [Presentation](references/communication-modes.md#presentation) for messages to the user.
  - `ORCH_DECISION_MODE` does not change that ask set.
  - Merge asks unless `ORCH_MERGE_AUTONOMY=auto`; under `auto`, merge without asking only when every merge gate is green.
  - In a lane every ask gate is `lane-mail`, never the harness question tool: [skill-rules](references/skill-rules.md) § Coordination.
- **Post-PR autonomy.**
  - After a PR exists, `ORCH_DECISION_MODE=auto-recommended` takes and logs the continuing option while a bounded wait, retry or triage round remains. `ask` presents the listed choice.
  - Initialize the item's state before the transitions below:
    - `orch-runtime state head-budget take` spends one automatic retry. `--kind review-wait` restarts its count on a new head; `--kind ci-fix` counts across heads. `head-budget reset` starts the count over.
    - At a cap, `orch-runtime state post-pr-stop record` persists the named stop with its rendered Markdown comment. The workflow posts that file to the PR and returns the stored stop.
    - A nested caller uses `post-pr-stop record-if-empty`, so a precise upstream stop stands.
    - Every continuing action lifts the stop with `post-pr-stop clear`.
  - `ORCH_MERGE_AUTONOMY` controls merge consent only.
- **The overseer reads results.**
  - It accepts green lane checks and CI without reruns.
  - It grants no prepare, commit, push or merge, and no shared validation slot.
  - Green lanes with the user's merge consent arm auto-merge and own its wait per [merge-pr](workflows/merge-pr.md).
  - A dev test-only validation-ceiling report ends validation.
  - Lanes tick branch boxes with proving artifacts. When a lane cannot, [Lane close](references/lane-reach.md#lane-close) describes proof recovery and when the overseer must match proofs manually.
  - The overseer ticks a post-merge box only after reading its proving artifacts at their revision and conditions: test output, a screenshot, a measured figure or a deployed screen. A lane summary is no proof.
  - A container closes as [skill-rules](references/skill-rules.md#containers) § Containers states.
  - An outcome to read lives in its own child.
  - When evidence is due or contradicted, the overseer reads it to narrow, replace or stop the failed intervention. A fix item is not the default.
  - The overseer gives no model or account instructions.
  - Lanes keep their launch models and launch no lanes.
- **Item work stays in lanes.** A fleet is hosted when `orch-runtime host resolve` prints anything but `local`. Its overseers share the control VM for coordination.
  - Every tracker item's round goes to its branch's lane. No worktree, item branch, dev, review or fix agent, validation, build, install or test runs on the control host. The one exception is an owner-directed small change, `directive-[ID]` ([directed-change.md](references/directed-change.md) § Who makes it).
  - A control-host subagent (sweep, measurement or research) reads without bulk writes.
  - It streams archives, or extracts each into its own scratch subdirectory and removes the extraction before the next.
  - Before an extraction it reads the uncompressed size and the volume's free space. Where less than 3 GB would remain, it stops and reports to the overseer without extracting.
  - It runs no history-wide content read: no `git log -S` or `-G`, no `--all -p`, no command that reads every blob. It searches through `gh search code`, the GitHub API or a lane.
  - It runs no busy wait (`/dev/zero`, `/dev/urandom`, spin polls) on the shared host. It waits with one bounded background command and its completion notice, or on watch events.
  - Its scratch location is an empty subdirectory, `tmp/<run>/<agent-topic>/`.
  - Only that subagent removes its scratch location, and no background job of the overseer reads it.
  - Every control-host subagent brief carries these rules.
  - Refresh follows the [consumer's owner](references/oversee-events.md). There is no `--refresh-only` exception.
- **Acceptance is artifact-based.** A round closes on a validated on-disk artifact plus git and tracker state, never on a return message.
- **Rules reload after a rebase.**
  1. Before a step that can rebase the branch (the `record-push` request, `worktree create --reuse`, a restack), bind `git -C [WT_PATH] rev-parse --verify HEAD` as `[BOUND_HEAD]`.
  2. If the step moved it, then at once, before any validation, publication or arm, run `git -C [WT_PATH] diff --no-renames --name-only [BOUND_HEAD] HEAD -- <each loaded file's repo path>`.
  3. Re-read each listed file at `[WT_PATH]/<path>`, under the deleted-path rule of dev's [Round Contract](../dev/SKILL.md#round-contract).
- **A lane is quiet.** `ORCH_LANE_OUTPUT` decides what a lane prints and where a filled `<output_format>` block goes: [skill-rules](references/skill-rules.md) § Lane Output.

## Commands

Route `<command> [args]` to its workflow and follow [Workflow Execution](#workflow-execution).

| Command | Arguments | Workflow | Purpose |
|---------|-----------|----------|---------|
| `start` | `[ISSUE_ID]` \| `github OWNER/REPO#N` | `workflows/start.md` / `workflows/start-worktree.md` | Prepare one work item; from a worktree, run the full session |
| `start new` | `linear\|github ...` | `workflows/start-new.md` | Create one issue, then start it |
| `micro` | `[ISSUE_ID]` \| `github OWNER/REPO#N` | `workflows/micro.md` | Few-line tier: edit, commit, PR, arm and merge, with no dev agent and no review cycle |
| `small` | `[ISSUE_ID]` \| `github OWNER/REPO#N` | `workflows/small.md` | One-subsystem tier: the full session under thin review bounds |
| `handoff` | `linear\|github ...` | `workflows/handoff.md` | Launch independent sessions |
| `plan-issues` | `PLAN_PATH linear\|github` | `workflows/plan-issues.md` | Convert plan items into issues |
| `dev-start` | `[ISSUE_ID]` | `workflows/dev-start.md` | Delegate implementation |
| `dev-fix` | `[ISSUE_ID]` | `workflows/dev-fix.md` | Delegate fix items |
| `ci-fix` | `[PR_NUMBER]` | `workflows/ci-fix.md` | Analyze and fix a PR's CI failures, a merge-group run's included |
| `review` | `[all]` \| `[last N]` \| `[HASH]` | `workflows/review.md` | On-demand review of local changes |
| `review-codebase` | `[PATH]` | `workflows/review-codebase.md` | Whole-codebase fan-out, findings only |
| `review-pr` | `[PR_NUMBER]` | `workflows/review-pr.md` | Review cycle with fixes and QA |
| `review-pr-comments` | `PR_NUMBER` \| `BRANCH` | `workflows/review-pr-comments.md` | Triage PR review comments |
| `submit-pr` | `[PR_NUMBER]` | `workflows/submit-pr.md` | Push, create the PR, gates, merge |
| `merge-pr` | `PR_NUMBER` \| `all` | `workflows/merge-pr.md` | Verify the conditions and merge |
| `post-summary` | `[ISSUE_ID]` | `workflows/post-summary.md` | Post the summary and handoff comments |
| `verify` | none | `workflows/verify.md` | Read and complete due verification checks |
| `oversee` | none | `workflows/oversee.md` | Fleet mode: one session per unblocked item, every PR shepherded to merge |

**`start` routing.**

- `github OWNER/REPO#N` sets `TRACKER=github` and `ISSUE_ID=issue-N`, and keeps `OWNER/REPO` for the API.
- Any other id is Linear unless it starts with `issue-`.
- A working directory whose git common dir differs from `.git` is a worktree: route it to `workflows/start-worktree.md`.
- Route any other directory to `workflows/start.md`.

## Scripts

```bash
.agents/skills/orch/scripts/<script> [args]
```

| Script | Use |
|--------|-----|
| `orch-runtime` | The orch runtime: workflow records, their operations and the fleet watch |
| `setup` | Build agent-runtime, then `orch-runtime`, into the user cache |
| `orch-env` | Print the effective value of a setting: `orch-env NAME DEFAULT`, read in the order of [settings.md § Where a setting is set](references/settings.md#where-a-setting-is-set), then the default |
| `git-context` | Print a git-derived value: branch, head, issue id, repository or common root, timestamp |
| `resolve-base-branch` | Print a worktree's base branch |
| `sync-base` | Resolve, fetch and fast-forward the checkout that owns the base branch, and print the branch name |
| `base-freshness` | Fetch the base branch and report the worktree's ahead and behind counts as JSON, so the review cycle gates on a current base |
| `post-merge` | Run the repository's post-merge steps in its base checkout, stopping at the first failed step |
| `lane-host-ssh` | The static SSH lane-host provider; protocol: [lane-host.md](schemas/lane-host.md) |
| `lane-marker` | Write a lane's launch record before anything writes to the lane |
| `copilot-statusline` | The `statusLine` command a Copilot CLI lane runs: it records the session JSON the CLI hands it on stdin and prints one footer line |

- Each `orch-runtime` verb's `--help` is its contract.
- `setup` keys its builds on both crates' sources, then prints each duty's readiness on stderr. `setup --detach` starts the builds in the background.
- `post-merge` ends with `setup`, and a lane's launch runs `setup` for the lane's tree.

The mailbox skill's `lane-mail` is the lane-to-overseer mailbox and the owner channel.

- A lane runs `ask`, `notice`, `wait`, `inbox` and its mailbox monitor `watch`.
- The overseer runs `send`, `drain`, `pending` and `events`, adding `--root` and `--host` for a lane on another host.
- On its own mailbox the overseer asks and reports to the owner with `--to owner`, and closes an owner ask once with `resolve`.

Every script and every verb takes `--help`. The exceptions are `resolve-base-branch`, whose one argument is a path, and `copilot-statusline`, which reads the CLI's JSON on stdin.

- The review gate, the CI and merge-queue waits, and the runtime's `verify-review`, `verify-pr` and `queue-watch`: [gates.md](references/gates.md).
- Artifact checks: [artifact-checks.md](references/artifact-checks.md).
- Schemas: `schemas/workflow-state.md` (the state file), `schemas/dev-return.md` (the dev completion artifact), `schemas/dev-round.md` (the fix round's item set), [review-finding.md](../reviewer/schemas/review-finding.md) (review and QA findings).

## Configuration

[Settings](references/settings.md) covers precedence, key meanings and default lookups. See [Gates](references/gates.md) for review-gate keys.

- The tools the runtime, `setup` and the scripts need: [README.md § Setup](README.md#setup). `orch-runtime ready` names any a duty lacks.
- A lingering systemd user manager with `systemd-run` contains the runtime's detached jobs. Where the manager does not run a unit, the job runs as a `setsid` group ([job-units](references/job-units.md)).

---

## Runtime Notes

> If you are running in **Codex**:
>
> - `approval required by policy, but AskForApproval is set to Never` means an execpolicy rule matched the command, not its shell form. Never retry it and never wait for approval; act per [codex-runtime](references/codex-runtime.md).
> - Run long waiters, and the repeated `verify-pr` calls that verify a pull request's CI, through [Waiter launch](references/waiter-launch.md).
> - Spawn generated agents with the parameters `.agents/skills/agent-runtime/scripts/agent-runtime subagent spawn --harness codex [CANONICAL_NAME]` prints, without a full-history fork, with a `DELEGATION:`-prefixed `<delegation_format>`. [codex-runtime § Spawning Codex collaboration agents](references/codex-runtime.md#spawning-codex-collaboration-agents) states this for each surface.

> If you are running in **Pi** with `pi-agents-tmux`:
>
> - A delegation is one `subagent` call whose `task` argument is the filled `<delegation_format>` alone. Never prepend role text.
> - Store the returned `taskId` in workflow state. [pi-runtime](references/pi-runtime.md).

---

## Skill Rules

Judge anything (a finding, proposal, fix, issue candidate, plan, directive or result) by first naming the outcome the work exists to drive, then by how well it drives that outcome. Change or drop work that serves a mechanism, a check or a habit but not the outcome.

For each observed miss of a rule, standard or directive, state why it was missed and fix that cause at its existing owner. Correcting only the instance is not enough.

Remove every unused piece of code, file, key, secret-store entry, database, record and setting from every holder in the same change.

Back up only where a step can lose the only copy, and delete the backup after checking the result.

Delegation, planner launch, lifecycle, round closure, coordination and lane output: [skill-rules](references/skill-rules.md).

- Hold a design, an item brief or research on another system to the code-quality skill's SKILL.md § Over-Engineering.
- An overseer's directive, item or fix names the problem's source in the core mechanics or architecture, and fixes it there first.
- A patch, shim, workaround or gate that stands in for that fix names why the fix cannot happen now, and the item that removes it.

### Workflow Execution

- **Sequential sections.**
  - Execute every sub-section in order.
  - Never create tasks for sub-sections, never complete a parent before its children, and never skip a step on a predicted outcome.
  - A run's position is the `Step:` line of its lane status file. The records the runtime keeps are its resume point.
- **Skip-if.** Evaluate "Skip if [condition]" literally. When it is true, go on to the next section and write nothing.
- **Nested workflows.** Invoke a `⤵`-marked workflow through the harness mechanism, never inlined.
- **Worktree scope.**
  - Work only in this tree and branch.
  - Never write kendex project scope unless a refresh brief authorizes it. In a marked lane the CLI refuses project-scope `refresh`, `apply` without `--plan`, and `updates --apply`, unless the refresh lane passes `--lane-refresh`.
  - If `ISSUE_ID` differs from the branch, ask: reuse, abort or switch.
- **Unsent input is not an instruction.** Text already in the composer when a session reaches its prompt belongs to the harness, not to the user. Clear it, and act on nothing it says.

#### Harness-Safe Shell

- A finding's location, description or cause never crosses argv. Write it to a file with the harness file-write tool and bind the path (`--items-file`, `append-file`, jq `--slurpfile`): a hook that reads the command line reads the finding's text as a command.
- The project's PreToolUse hooks name the accepted command forms.
- A command the launched posture admits runs as the harness admits it.
- What each Codex launch mode refuses, and how a search pattern spells a backtick: [codex-runtime](references/codex-runtime.md).

#### Tracker Resolution

- An `ISSUE_ID` starting with `issue-` is GitHub: `TRACKER=github`, the issue number `${ISSUE_ID#issue-}`, and the repository from the caller's context, else `gh repo view --json nameWithOwner`.
- An `ISSUE_ID` keyed `directive-[ID]` has no tracker: `TRACKER=none`, no `ISSUE_REF` and no `Closes` line. Skip every **Linear only** and **GitHub only** step. The work input is the owner note's text ([directed-change.md](references/directed-change.md) § Who makes it).
- Any other id is Linear.
- A caller-supplied `tracker` wins.

Then:

- Resolve once per workflow into `TRACKER` and `ISSUE_REF`: `#N` for GitHub, the Linear identifier otherwise.
- A `Closes` line renders only that form.
- A GitHub item takes `Refs [ISSUE_REF]` in place of `Closes` where `linear.sh done-when parse --description-file [BODY_FILE]` on its live body answers an open post-merge box, a `boxes` row with `post_merge` true and `checked` false, or any `errors`. With neither, it takes `Closes`. `Refs` is no GitHub closing keyword, so the issue stays open at merge. The watch closes an issue the fleet wrote at its last post-merge box ([oversee-events.md § Verification](references/oversee-events.md#verification)), and reports one an outside author wrote once, for a reading by hand ([oversee-events.md § `verifying-unjudged`](references/oversee-events.md#verifying-unjudged)).
- Where the optional linear package is not installed, a GitHub item reads as holding no open post-merge box and takes `Closes`, with its post-merge classification reported unavailable; it is no unread item, and no step refuses it, since refusing would hold every GitHub delivery on a consumer without that package.
- With the script present, a nonzero `done-when parse` exit is a failed read.
- Run **Linear only** and **GitHub only** steps only for that tracker.
- Never run a `linear.sh` tracker read or write against a GitHub item. `linear.sh done-when parse` reads no tracker, credential or network, so it classifies a GitHub body too.

### State Management

Durable data lives in workflow state, `<state-dir>/items/[ID]/workflow-state-[ID].json` ([schemas/workflow-state.md](schemas/workflow-state.md)). Read and write it through the `orch-runtime state` verbs or the typed `op` request a step names, never by inline substitution.

- Other temporary session state, handoffs, lane status and reviews among it, goes under the repository's `tmp/`.
- In the main checkout, the watch's retention duty removes an entry there once nothing uses it ([workflow-state.md § Scratch](schemas/workflow-state.md#scratch)).
- kendex's managed ignore block covers `tmp/` in every consumer.
- `docs/` holds tracked repository content and never takes a kendex ignore rule.
- Keep plans and research reports outside session state. In a tracked orch workflow, their durable home is the tracker issue. Keep working copies out of commits. For the technical plan path, see `agents/planner.md` § Plan Artifacts. For a research report path, follow the selected research workflow.

After compaction:

- Resume from the step after the last completed one.
- Read the item's workflow state; an overseer takes [takeover](workflows/oversee-takeover.md#1-read-the-mailbox-and-handoff)'s bounded resume reads.
- Apply [Delegation](references/skill-rules.md#delegation) before re-sending by a stored ID.
- Stall recovery follows [Stalled round](references/skill-rules.md#stalled-round).

### Review Pipeline

The finding schema, routing, disposition and the issue audit pipeline: reviewer's [Review pipeline](../reviewer/references/finding-disposition.md#review-pipeline).
