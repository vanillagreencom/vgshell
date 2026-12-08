# Updates developer reference

Read when changing checks, cached status or update actions. The [manifest](manifest.json) owns settings, entry points, status keys and TUIs. [Service.qml](Service.qml) owns the cached snapshot, check process, cadence and status publication.

## Sources

[bin/check](bin/check) defines the check's stdout protocol. [NormalizeCheck.js](NormalizeCheck.js) holds the check lock until its probe groups finish and the snapshot is committed. The VGS probe consumes the AUR result from the same check so it can choose the update step without starting another AUR query. The service publishes each result as it arrives. A failed stream leaves the last committed file in place. So does a whole check that reached no server, which `UpdatesLogic.unreachedCheck` judges before the write: the check refuses as `check=unreachable`, and the service keeps the last results on view and retries soon.

[UpdatesLogic.js](UpdatesLogic.js) owns source validation, counts, notes and bounded shared status. A failed source keeps its own error and unknown count. Retry queries the timed-out package source. If its AUR result offers a VGS candidate, the runner asks the VGS installed-files judge about that result before publishing it. Retry replaces only the selected row and preserves the full check's timestamp.

The runner's full package list stays in the status file. Published rows are bounded for views; their omitted count describes what publication left out.

## Cadence

The service waits for cache and boot readings before scheduling. It publishes the cached snapshot, checks when due and accepts an explicit request. Requests during a refresh's startup reads, connectivity admission or check execution join that refresh. An update run asks its own check at its end. The service also checks when a TUI ends without having asked for a check. An update run's request or TUI end during a refresh queues one replacement, since the active refresh may have read the packages before the run's last step. The service discards progress from a superseded run and keeps the check active through the replacement. A check process failure retains the committed snapshot and schedules a retry.

The service watches pacman's log for an install outside the Updates window. Once the log has been quiet for five seconds after a change, the service reads it and requests one check when a `transaction completed` line appeared since its last read. The log's content at the service's first read starts no check. While an Update all or Update one source run has not yet asked its own check, the service requests none, since that check follows the run's last package step. When the run asks its check, and at the end of a TUI whose run asked none, the service reads the log again without judging it. After the run's check, an install from another terminal is checked even while the run's window stays open, and the log viewer suppresses nothing. A completed transaction that arrives during a refresh queues one replacement, as a run's check does.

At start and at each TUI end the service reads the pipeline's [outcome file](pipeline.md#outcomes-and-transcript) and publishes the pending outcome as `lastRun`, under the pipeline's [Completion rules](pipeline.md#completion).

`UpdatesLogic` owns cache age, prior-boot handling, retry timing, TUI-end detection and the outcome judge. A new service instance does not treat old ended TUIs as new runs.

## IPC

`check` returns `started` when the refresh is accepted after status publication; a check process starts only after startup reads complete and connectivity admission succeeds. It returns `queued` when joining an active refresh. The argument `run` marks the request as an update run's own check, which queues the replacement [§ Cadence](#cadence) describes; any other request schedules no further check. If checking-status publication fails, it returns `refused: check=status-unavailable` and starts no admission or check process. `status` returns the published values. The service's registration block is the current handler list.

<details>
<summary>Show command</summary>

```text
vgshell ipc call vgs.updates invoke check ''
vgshell ipc call vgs.updates invoke check run
vgshell ipc call vgs.updates invoke status ''
```

</details>

## Views and mutations

The widget and window read published status. Refresh calls the service; update actions open the manifest's TUIs. [UpdatesLogic.js](UpdatesLogic.js) owns their display decisions. A check needs no elevation; an update uses the [pipeline contract](pipeline.md).

Reboot-notice actions use the core system step rather than changing host configuration in a view.

## Third-party review

The [package-review contract](../../../docs/architecture/commands-are-data.md#package-review) owns consent, agent selection and admission. [The pipeline reference](pipeline.md#third-party-review) defines how Updates consumes prepared decisions. The plugin owns no separate review agent table, prompt, verdict parser or review TUI.
