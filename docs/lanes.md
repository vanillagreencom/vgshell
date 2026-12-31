# VGS workers

## Start

- Set `ITEM` to your item ID and run `.agents/skills/mailbox/scripts/lane-mail inbox --item ITEM` first.
- Ask the overseer to copy any file your brief needs from outside your checkout into it. Never search for it.
- Follow [lane mail](../.agents/skills/orch/references/skill-rules.md#lane-mail) and [lane output](../.agents/skills/orch/references/skill-rules.md#lane-output).
- Read the inbox before every push.
- Keep `tmp/lane-status-ITEM.md` current with `Step:`, `Blocker:`, `Review:`, handoff paths, validation minutes per round and the push or merge record.
- After each ask, run `lane-mail wait --item ITEM --id ASK` with the returned ID. Read the inbox when it ends. Accept a final result delivered as a directive.
- In Codex, hold long waits in the same turn. Use one exec cell with `write_stdin` until exit, without yielding to the model.
- Update status at the start and end of the wait.
- Copy Safety and the validation sections through Repairs into every dev, fix, review and QA brief. Pass the search and scratch limits to every subagent.

## Safety

- Treat Home as the owner's desktop. Use only the nested sandbox and its stand-ins for tests.
- Follow [Process](architecture/runtime.md#process), [Host safety](architecture/validation.md#host-safety) and [Secrets](architecture/secrets.md).
- Leave host NetworkManager, nmcli, the running Jarvis daemon, its real home, the owner's other computers and real mailboxes alone, even with disposable targets.
- Never touch the live Hyprland or Quickshell sessions or their product IPC.
- Never use the host's keyrings, PAM, polkit, sudo, authentication, power controls or real devices in tests.
- Never suspend, hibernate, shut down or end the sessions of the owner's other computers.
- No worker or helper lists or prints `tmp/lane-mail/` or its credential files. Name one file per read.
- This repository and its recovery branches are public. Never commit or push a file from `tmp/`.
- Report a security fault that is not repaired on `main` by lane mail only. Push no branch of that item, and put no word of the fault in a commit, a pull request or an issue.
- For that item, save the commits with `git bundle create tmp/save.bundle origin/main..HEAD` after each commit and send the overseer its sha256. Push after the overseer releases the landing.
- State in a commit message what the code does, never how a fault can be used.
- Never install, refresh or apply from a lane.
- Signal only a PID you started yourself and recorded at its start.
- Never signal a PID found by name or command-line search, or any agent session or its sandbox.
- Never read environment dumps or a unit's `Environment` or `EnvironmentFiles` properties.
- Read only a named safe property with `systemctl --user --property=NAME show -- UNIT`.
- Follow [File searches](../.agents/skills/orch/references/skill-rules.md#file-searches). Search only inside your worktree. Read installed headers by name.
- For upstream sources use the installed version's tag. Review and QA use `gh api` when a clone would require scratch outside the worktree.
- Follow [Temporary artifacts](architecture/runtime.md#temporary-artifacts). Use only your worktree's `tmp/` for scratch, never system temporary folders.
- In confinement fetch with `.agents/skills/github/scripts/git-https-auth -C . fetch origin`. Never export `GIT_CONFIG_*` or write Git config.

## Lane tests

- Follow [Selection](architecture/validation.md#selection), [Test](../DEVELOPMENT.md#test) and [Latency budgets](architecture/validation.md#latency-budgets).
- Reserve CPUs 0 through 7 for nested units on Home.
- On a computer with at least 32 threads, set `N` to the numeric part of your item and prefix every lane test with `taskset -c "$((8 + 4 * (N % 6)))-$((11 + 4 * (N % 6)))"`.
- With fewer than 32 threads, ask the overseer for a CPU allocation.
- Use all CPUs only when the overseer clears the host.
- Check for a render node with `ls /dev/dri`.
- Without a render node, ask the overseer for required drawing tests, shader tests, Xvfb, GPU builds and nested rows. Never start them locally.
- Never call `systemd-run` or set `RuntimeMaxSec`.
- Fetch before reading the base with `git merge-base HEAD origin/main`.
- Wait for a green offline exit on the same commit before requesting Home validation.
- Request no separate row covered by that run except a new or failing nested row before the full run.
- Record row-entry, window and retake waits and total duration in lane status.

## Home validation

- Fetch and [restack](../.agents/skills/worktree/SKILL.md) onto current `origin/main` before each validation request unless the clean restack proof below carries.
- Recheck offline proof after a change of head.
- Use the round's admission command before each run. For a new attempt set `"attempt": "next"` in the [request](../.agents/skills/orch/schemas/workflow-state.md#stages).
- Take the ID from `dev-validate-ID` in the returned `run_dir`. Never invent it.
- Run locally only outside confinement, with a render node, a writable shared queue and a passing `scripts/nested-slot.sh --check-slice`.
- For that case run one bounded background command in your own process tree through [nested-slot.sh](../scripts/nested-slot.sh). Set `BASE` to the fetched merge base and `ID` to the admitted run ID.

  ```sh
  scripts/nested-slot.sh --item ITEM --run-kind validation -- .agents/skills/orch/scripts/orch-runtime validate entry --foreground --worktree . --validate-mode range --base BASE --run-id ID
  ```

- Omit the ID argument only for a round without admission. Wait for exit before reading the record.
- Otherwise ask the overseer to start the unit with [run-unit.sh](../scripts/run-unit.sh). Request only approved runs.
- Start the ask with `run-unit validate base=BASE run-id=ID` using the full base SHA. Append ` changed=SHA` for a fix. Use the admitted ID for the watch's end notice.
- Start a capture ask with `run-unit shots scene=SCENE tree=TREE` using the absolute checkout path. For a standalone before picture use a clean tree at base.
- For a baseline pair request the same caller tree and a before revision under [Screenshot baselines](architecture/validation.md#screenshot-baselines).
- For a trace, name the exact rows and confirm `scripts/qml-smoke.sh --rows ROWS --list-rows` passed at the script revision. A row that cannot run alone blocks the request.
- Use the returned unit and run directory or capture folder. Wait for the capture files or run `orch-runtime validate entry --wait --run-dir DIR` through the checkout's orch script.
- Continue a running unit's wait after exit 3. See [Validation wait](../.agents/skills/orch/references/codex-runtime.md#validation-wait).
- For a queued unit in Codex, send one `run-unit result ID` ask and hold `lane-mail wait --item ITEM --id ASK --timeout 28800 --interval 30` until the unit ends. Treat queue position as a directive.
- Rebase and admit again if directed while queued. Keep your queue place.
- Add no delay to the slot gate. Treat a killed unit as having no verdict.
- Read `orch-runtime validate entry --record --run-dir DIR` after exit, including when no ID bound a watch notice.

## Repairs

- Report your defect by notice and fix it in your branch without asking.
- If a run is active, prepare the fix in a separate linked worktree under `tmp/` and integrate it after exit. With read-only registration use a [scratch clone](../.agents/skills/worktree/SKILL.md#second-checkouts-in-a-confined-lane).
- Check for a stale base before fixing an offline failure.
- Use the same validation entry for a fix, including a comment-only change. Pass the [round base](architecture/validation.md#selection) as `--base` locally or `changed=SHA` in the Home ask. Use `--changed` only with `scripts/validate`.
- Record the log line for a failure outside the diff's selected inputs and let the change proceed. Ask only about unmatched failures the diff reaches.
- Follow [Faults](architecture/validation.md#faults) for unmeasured checks.
- After restack, compare `git rev-parse HEAD^{tree}` with `git merge-tree --write-tree VALIDATED_HEAD NEW_MAIN`.
- If the trees match, record the equality and reuse the proof without a new run.
- Never pass the pre-restack head as `--base`.

## Landing

- Follow the [orch project instructions](../.agents/skills/orch/SKILL.md#project-instructions) and the route from `.agents/skills/orch/scripts/orch-env ORCH_DELIVERY pr`.
- Ask before editing a line another active lane changes. Hold the push for the answer.
- Count a merge-tree conflict as overlap only if it names a file your branch changes.
- Wait for every validation unit to end before pushing even a checkpoint.
- In confinement use direct delivery. Never use `pr-merge` or `record-push` in publish mode.
- For direct delivery run `.agents/skills/worktree/scripts/worktree push --prepare-base` and validate the resulting single commit.
- Fetch and check that the full `origin/main` ID matches the receipt's `before` value. Never type or shorten it.
- Run `.agents/skills/worktree/scripts/worktree push --to-base BASE` with that ID. Send the command to the overseer if it hangs.
- Close out immediately after direct delivery without verify-head, CodeQL or other CI waits.
- For packaging follow [Release](../DEVELOPMENT.md#release). Name any AUR publication due from the overseer in the done line.

## Boxes and evidence

- Give each completed box an indented `Evidence:` line naming its proof. Follow [controller writes](../.agents/skills/orch/workflows/start-worktree.md#controller-tracker-writes) where applicable.
- Follow [post-merge filing](../.agents/skills/project-management/references/filing.md#done-when). Name the reader in `Where:` and use the landed UTC time for `Trigger:` with a relative `Deadline:`.
- For an event that may never come, name the test or reading that closes the box as unexercised at the deadline.
- Mark evidence available only through the owner's daily use as “daily use, waived at merge”.
- Leave quiet-host readings for post-merge verification.
- Send filing drafts, including kendex reports, by path under `tmp/`. Follow [Tracked issue creation](../.agents/skills/orch/references/skill-rules.md#tracked-issue-creation) before a proposal.
- Attach raw validation directories, reviews, dev returns and merge proofs in one archive comment before release.
- Use `.agents/skills/linear/scripts/linear.sh comments create ITEM --body-file FILE --attach ARCHIVE`.
- Send the closeout notice. Leave cycle recording to the overseer.

## Pictures and copy

- Follow [Copy](architecture/design-system.md#copy) and [Screenshot baselines](architecture/validation.md#screenshot-baselines).
- Follow the [orch picture policy](../.agents/skills/orch/SKILL.md#project-instructions) for changed views.
- Match the before picture's state and framing to the after picture.
- Crop owner pictures with [readme-shots.sh](../scripts/readme-shots.sh) using `content` or `item`. Show the full output only for a screen-wide change.
- Omit scale, size and pixel counts from captions. Where needed say “a test copy of the shell that runs inside a window”.
