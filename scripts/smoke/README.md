# Smoke harness restoration

Read this before changing a row fixture or diagnosing a restoration failure. [Validation](../../docs/architecture/validation.md#nested-sandbox) owns the rules for row boundaries and verdicts. [`leaks.sh`](leaks.sh) implements the boundary. The harness's own start and stop helpers only manage processes.

## Boundary readings

1. At entry, wait for reported theme idle. Take the required start reading and keep it immutable. Each nested row has its own checkpoint. The reading includes plugin enablement and actual session-bus ownership, as relations to the current shell or a generation-bound process in the run.
2. After the row's assertions, freeze the original end reading before mutation. Diagnose undeclared compositor, harness and stand-in leaks, crash reports and layer owners against the original readings. A mapped layer with a gone owner reads immediately as `cause=owner-gone`, without a settle wait. That reading and a bus name with an unreadable owner PID can print holders of unclaimed connections to the nested compositor or bus. The holder report is evidence only.
3. After [restoration](#restoration-order), take a separate post reading. Compare plugin enablement with absent IDs treated as disabled, complete discovery and coverage of required registry entries. A missing enabled ID fails. Compare the actual session-bus ownership relations. Plugin, package and image files, other configuration and state and key bindings have no boundary transaction.

## Wallpaper checkpoint

[`persisted-inputs.py`](persisted-inputs.py) reads `background` and `backgrounds.json` as a single unit under the existing theme lock. The required checkpoint records absence, opaque regular bytes and modes, or literal symlink target bytes. It is independent of advisory [evidence](evidence.py). The helper holds no-follow parent descriptors in the owned world. It refuses special entries, changes during acquisition, replaced parents and units whose metadata and payloads exceed 1 MiB. It preserves the original bytes and supplies no defaults.

The entry checkpoint reads the target without changing it. Restoration publishes `background` first and `backgrounds.json` last under the lock. It releases the lock before shell or queue waits. After reported idle, the separate post reading reacquires the lock and compares the whole pair. The helper's lock and operation bound is 10 seconds. The reported-idle wait is 20 seconds. Each helper deadline precedes its outer backstop to leave time for the keyed cause, receipt and cleanup. A hold that expires after complete capture reports `hold-expired`. The checkpoint remains complete. The helper starts no children and passes no descriptors into a child shell.

An unreadable entry or a post mismatch ends the world with a failure. A publication failure is a restoration-step failure. Attempt no second publication. The post reading decides whether the world ends. [Persisted-input controls](../test-smoke-persisted-inputs.py) and [evidence controls](../test-smoke-evidence.py) cover the checkpoint and the separate evidence.

## Restoration order

1. Run the boundary operation once. A living failed row gets full restoration of its boundary-owned classes with its declared leaves honored. Preserve the original failures and status. Managed restoration waits for reported theme idle. A failed managed restoration gets no full retry.
2. Restore the captured launch variables, including their types. For full restoration, stop the acquired shell generations before publishing the wallpaper checkpoint. The consent fixture's declared `options` leave retains the whole post-Connect unit of loader, welcome marker and consent state. Otherwise restore the captured Hyprland configuration before starting a replacement from the run tree.
3. Restore plugin flags and required bus names. Restore flags before any replacement that releases a name. For full restoration, reload the configuration, close only proved additional run owners and restore recoverable focus.
4. Log an unfinished phase as `restoration step=<phase> cause=<key>`, fail the row and continue to the next phase. Restoration and the post reading each use their own IPC timeout latch. A restoration IPC timeout fails the row. Read every class again. An unreadable required class, a remaining undeclared difference or a shim failure ends the world with the original failure status, or status 1 if the row had no failure status.

The [consent fixture](rows/hyprland-consent.sh) covers the retained unit and isolated Lua rollback.

## Shell stop outcomes

The [harness](harness.sh) and [recorder](display-record.sh) bind process generations with pidfds and bound acquisition, stopping and reaping. A freed instance lock alone gives no proof of child exit. The recorder stops the runner's tree and checks for processes still holding the stopped shell's connection ends to the nested compositor or a world bus. [`socket_ends.py`](socket_ends.py) alone identifies which end belongs to which server. A process name or saved PID gives no cleanup authority. Preserve entry clients and independent device, compositor, bus and recorder owners.

| Outcome | Meaning |
| --- | --- |
| `stopped` | The runner stopped on its orderly path or was already gone. |
| `forced` | The recorder killed the runner tree after the orderly stop bound. |
| `survived` | A process outside the stopped runner held one of the shell's connection ends. The recorder killed and named it. |
| `unproved` | Ownership, exit or socket cleanup could not be proved. A refused descriptor read or an end still open after cleanup is unproved. |
| `lock-held` | The instance lock stayed held after the stop. |

If there is no readable shell to inspect because the runner or shell is already gone or the recorder can establish another documented no-shell state, the recorder reports `survivor-check=not-run` with the reason. The stop word records the runner outcome. The survivor check supplies no proof in that case.

A row's explicit stop fails on every outcome other than `stopped`. Restoration also accepts `forced` for cleanup. An already-gone runner is reported as `stopped`. [ANR controls](../test-smoke-anr.py) cover owned process cleanup.
