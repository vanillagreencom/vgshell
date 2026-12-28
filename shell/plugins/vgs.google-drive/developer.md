# Google Drive developer reference

Read when changing sync, conflict status or migration. The [manifest](manifest.json) declares entry points, secrets and TUIs. [bin/google-drive](bin/google-drive) owns pair storage, credentials, scheduler units, sync and status records. Its header defines verbs, paths, replies and exit codes.

## Sync ownership

The hourly timer and Sync now start the same user service. The runner also holds per-pair locks. The plugin never runs rclone itself.

`pairAddVerb` writes the pair list under the state lock. A failed scheduler install keeps the pair and reports the failure for retry.

Settings owns `twoWaySync`. [Service.qml](Service.qml) admits the install before its first mode mirror: existing pairs with no saved choice get a one-time Off write through the configure capability. Every saved choice, including On, stays unchanged. One key in the plugin's existing control record tracks admission, including admission with no pairs, so a fresh install keeps the On default when its first pair is added. Admission never infers a release or a choice from per-pair history.

The service's private `service-mode` command mirrors Settings into that control record for the hourly runner. Settings is the only mode-choice interface. The mirror starts no sync, invalidates no baseline and clears no pause. An active pair keeps its pinned route. On uses `runPairTwoWay`; explicit Off uses `runPairCopy`. An unprepared pair stays stopped while On, without a copy fallback. The notification and flyout action open the initialize TUI for the stopped pair, or its chooser when several need setup. The Setup action always opens the chooser; a Settings pair-row action passes that row's pair id.

`initializeVerb` is the only resync entry. It holds the pair's lock from the first comparison through initialization, and asks the user's consent, No by default, after rclone's dry-run preview. Before consent it only plans: missing `RCLONE_TEST` access files and moves of in-folder native exports into the pair's `exports/` directory, each move proved by the pair's inventory. Unproved or changed evidence, an occupied destination or any difference it cannot explain refuses with paths and a plain action.

Declining consent changes nothing. After consent the runner checks the plan and its evidence again before making the planned changes. It never overwrites an export destination or discards a copy. Earlier records do not decide removal or rename intent; the owner reviews those choices and keeps other writers paused.

The successful binding in pair state names the signed-in account, both roots and their identities, and the fixed policy. Identity refuses an ambiguous folder; no new per-file baseline is stored. Rclone owns the persistent `bisync/` workdir. `bisync-filters.txt` comes from `EXCLUDES` and the shortcut paths admitted at setup. Native-document refresh cannot change it.

On runs bisync with the fixed flags `bisyncArgs` in [bin/google-drive](bin/google-drive) sets, which keep the deletion stop and lock and never resync, force or use a second backup directory. Drive Trash remains at its default. Supported recovery belongs to rclone; an unsupported history failure preserves evidence and holds for fresh explicit initialization.

All transfers and sync listings use `--drive-skip-shortcuts`. The discovery listing alone reads composite Drive IDs and the dangling shortcut MIME type. Copy-only uses its ordinary files as the first inventory and saves local shortcut paths before transfer. A real Drive entry or an absent local copy ends the exclusion. A missing shortcut with a local copy keeps the exclusion and a review row.

Two-way checks at setup and once for an existing binding. A new shortcut alone needs no setup. A real folder replaced by a shortcut follows ordinary removal rules. The filters stay fixed until explicit setup because bisync compares their MD5 with the previous run. A new setup rechecks the exclusions after consent. A shortcut gone before the first scan without saved evidence looks like a new local file. Keep shortcut changes outside the run.

Off keeps the two `copy --update` legs and its inventory/export protection. Before its first actual copy call it persists `baseline: null`, even when that call later fails or is killed. An unused off/on toggle leaves the binding usable. A replaced local file in Off retains the earlier unchanged-download disposal rule; On never applies that rule to recovered bytes.

On downloads native exports only into the pair state's `exports/` folder, with an ephemeral native-only allow-list, the existing export formats and local overwrite recovery. It never uploads from there or adds these files to bisync history. A local ordinary path colliding with a current native export name holds before bisync because Drive can import an `.xlsx` onto a same-named Sheet. Genuine Office files remain included. Native export rename/removal can leave an earlier download, as in Off.

## Conflict status

[GoogleDriveLogic.js](GoogleDriveLogic.js) judges the runner's status in `parseStatus` and derives published data in `cloudValue`. `needsYou` counts records that require user action, not every review record. A doubled name's ownership and copy metadata belong to the runner's `duplicateRecords`, not a view's inference.

A conflict key identifies the whole record. Dismiss applies only to a current record needing no user action; `dismissVerb` checks it under the lock. Dismiss all hides every such record in one call, including records past the popover's 20-row list; `dismissAllVerb` reads them under the same lock. A changed record can reappear with a new key. Dismissed keys survive restart but are retained only for current records, except when the pair list is unreadable.

New records carry an operation tag. Untagged records remain historical copy events; toggling the mode never rewords them into completed deletions. `bisyncRecords` consumes rclone's reported actions and actual backup bytes, not VGS rename matching. Only a successful operation promotes upstream actions to completed notes. A failed operation retains generic partial local recovery and never claims a queued removal completed. Recovery generation age controls the local keep; active undecidable conflict variants remain until settled.

Status names the next route, the pinned active route, initialization readiness, local recovery and export locations. Nonzero bisync preserves lastSuccess; it never uses the copy leg's partial-download success exception. Some files can change before failure. Only an actual pre-mutation refusal, such as the deletion-limit stop, says no synced file changed. Paused automatic runs do no sync, initialization or pruning; an explicit initialization can establish a paused pair without resuming it.

`conflictRow` owns local actions. A kept copy can offer its folder; duplicate and unreadable Drive objects require action in Drive. A local file opens through the core's file route. A missing file keeps its row and explains the failure.

## Credentials and migration

Credentials stay in the keyring. The token's `user` attribute identifies the signed-in account. Sign out clears the token and marks pairs as needing sign-in; client keys and synced files remain.

`migrateRenameIfNeeded` owns the previous-name migration. Keep its state lock, ordered moves and `rename.pending` retry record. It does not replace a destination already present or delete an old credential before checking its copy, including the token's account attribute.

For an enabled plugin, an active old sync, a failed timer disable or unreadable service state holds the invocation with exit 75. The old timer remains enabled while that sync runs. A later incomplete step, such as a locked keyring, keeps its retry record and permits the normal verb; unresolved old credentials read locked or unavailable, never absent.

For a disabled plugin, the manifest's migration entry follows the [startup migration contract](../../../.agents/skills/vgs-plugin/references/api.md#startup-migrations). It stops and disables old and partial units before taking the state lock, starts no sync and enables no timer. Failed stop or incomplete keyring work returns failure for retry. Temporary service overrides are removed on success and failure.

## IPC and runner

[Service.qml](Service.qml) defines IPC replies. It watches the completed status record and publishes it for the widget and panel. The runner's header is the command contract.

<details>
<summary>Show command</summary>

```text
shell/plugins/vgs.google-drive/bin/google-drive status
```

</details>
