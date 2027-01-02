# Google Drive developer reference

Read when changing sync, conflict status or migration. The [manifest](manifest.json) declares entry points, secrets and TUIs. [bin/google-drive](bin/google-drive) owns pair storage, credentials, scheduler units, sync and status records. Its header defines verbs, paths, replies and exit codes.

## Sync ownership

The hourly timer and Sync now start the same user service. The runner also holds per-pair locks. The plugin never runs rclone itself.

`pairAddVerb` writes the pair list under the state lock. A failed scheduler install keeps the pair and reports the failure for retry.

Settings owns `twoWaySync`. [Service.qml](Service.qml) admits the install before its first mode mirror: existing pairs with no saved choice get a one-time Off write through the configure capability. Every saved choice, including On, stays unchanged. One key in the plugin's existing control record tracks admission, including admission with no pairs, so a fresh install keeps the On default when its first pair is added. Admission never infers a release or a choice from per-pair history.

The service's private `service-mode` command mirrors Settings into that control record for the hourly runner. Settings is the only mode-choice interface. The mirror starts no sync, invalidates no baseline and clears no pause. An active pair keeps its pinned route. On uses `runPairTwoWay`; explicit Off uses `runPairCopy`. An unprepared pair stays stopped while On, without a copy fallback. The notification and flyout action open the initialize TUI for the stopped pair, or its chooser when several need setup. The action of the Two-way sync setup step always opens the chooser; a Settings pair-row action passes that row's pair id.

The local binding uses the resolved path and inode because a btrfs remount can change the device number. A replacement volume with the same root inode and a copied `RCLONE_TEST` can pass both checks and propagate deletions below rclone's limit.

`initializeVerb` is the only resync entry. It holds the pair's lock from the first comparison through initialization, and asks the user's consent, No by default, after rclone's dry-run preview. Before consent it only plans: folders that stand on one side only, missing `RCLONE_TEST` access files and moves of in-folder native exports into the pair's `exports/` directory, each move proved by the pair's inventory. `equalSet` builds every plan in path order, so the recheck compares plans, not Google's listing order. Unproved or changed evidence, an occupied destination or any difference it cannot explain refuses with paths and a plain action.

Declining consent changes nothing. After consent the runner checks the plan and its evidence again before making the planned changes. It never overwrites an export destination, discards a copy or copies a file that one side lacks. One normal bisync ends the setup, because a resync leaves no `-old` listings and `--recover` needs them. Earlier records do not decide removal or rename intent; the owner reviews those choices and keeps other writers paused.

The successful binding in pair state names the signed-in account, both roots and their identities, and the fixed policy. Identity refuses an ambiguous folder; no new per-file baseline is stored. Rclone owns the persistent `bisync/` workdir. `bisync-filters.txt` comes from `EXCLUDES` and the shortcut paths admitted at setup. Native-document refresh cannot change it.

On runs bisync with the fixed flags `bisyncArgs` in [bin/google-drive](bin/google-drive) sets, which keep the deletion stop and lock and never resync, force or use a second backup directory. Drive Trash remains at its default. Supported recovery belongs to rclone; an unsupported history failure preserves evidence and holds for fresh explicit initialization. The exceptions are the failures that [Files Google refuses](#files-google-refuses) names.

All transfers and sync listings use `--drive-skip-shortcuts`. The discovery listing alone reads composite Drive IDs and the dangling shortcut MIME type. Copy-only uses its ordinary files as the first inventory and saves local shortcut paths before transfer. A real Drive entry or an absent local copy ends the exclusion. A missing shortcut with a local copy keeps the exclusion and a review row.

Two-way checks at setup and once for an existing binding. A new shortcut alone needs no setup. A real folder replaced by a shortcut follows ordinary removal rules. The filters stay fixed until explicit setup because bisync compares their MD5 with the previous run. A new setup rechecks the exclusions after consent. A shortcut gone before the first scan without saved evidence looks like a new local file. Keep shortcut changes outside the run.

Off keeps the two `copy --update` legs and its inventory/export protection. Before its first actual copy call it persists `baseline: null`, even when that call later fails or is killed. An unused off/on toggle leaves the binding usable. A replaced local file in Off retains the earlier unchanged-download disposal rule; On never applies that rule to recovered bytes.

On downloads native exports only into the pair state's `exports/` folder, with an ephemeral native-only allow-list, the existing export formats and local overwrite recovery. It never uploads from there or adds these files to bisync history. A local ordinary path colliding with a current native export name holds before bisync because Drive can import an `.xlsx` onto a same-named Sheet. Genuine Office files remain included. Native export rename/removal can leave an earlier download, as in Off.

## Allow once

`deletionStop` selects the unpaused two-way pair behind the deletion warning. The service requests `deletion-preview` and discards stale replies. It withdraws the offer while the terminal is pending or running. When that state clears, it refreshes status and requests a new preview if the stop remains, even after a failed launch with no end record.

`deletionSummary` reports file and parent folder totals per affected side, with up to four folders and four file paths each. `deletionAnswer` checks the counts and samples. If the status would exceed 64 KiB, `publishDeletion` drops the samples and keeps the totals and action.

Under the pair lock, `deletionPlan` checks the binding, access files and saved listings. It refuses pending folder work. `dryDeletionQueue` runs bisync on copies of the listings in a private work directory. `reviewedFiles` checks the queue and totals against both filtered inventories. Each removal needs a matching original on both sides and an unchanged file on the side that would lose it. Each side must retain an ordinary file.

The panel passes the pair ID and digest to [allow-once.sh](tui/allow-once.sh). `allowVerb` holds the pair lock through review and sync. It rebuilds the plan before asking and after consent. The digest binds the pair, stop, history, current evidence and every removal, including paths outside the summary. The runner rechecks credentials and controls before starting. Other writers must stay paused through sync because rclone scans the folders again.

`showDeletions` lists all files by side and folder. It pipes the review to `less` when available if the line count exceeds the terminal height. Otherwise it writes directly. A failed write or pager stops the review before the question. The question names the file counts for affected sides and defaults to No.

`runPairTwoWay` uses the 100% limit for the approved first pass only. Every repeat and later sync uses 50%. The runner saves no permission.

## Files Google refuses

rclone ends a run with "Must run --resync" when Google answers one trash, upload or conflict with 403. `refusals` in [bin/google-drive](bin/google-drive) reads that output and accepts it only when such answers are all that failed. A rate limit is not one of them. Every other critical failure drops the binding and needs setup.

After each accepted failure the runner settles the files and repeats the bisync. It repeats while a pass settled a new file, at most `REPEATS` times in one run.

A complete report of refused trash alone lets the runner restore the two listings rclone renamed during that pass. The restored listings keep the last good run as the comparison point when Google asks the runner to wait. Every pass still applies the deletion limit.

- A refused trash. `takeOut` reads the file's rights directly before the write and sends `files.update` with `removeParents`. The local file must be absent. The id, name, MD5 and single parent must be as listed before the bisync. Another account must own the file, and Google must forbid the trash and allow the removal. Any 2xx accepts the write, including 204 with no body. After acceptance or a lost answer the runner reads the same ID once. The write body never decides the result. HTTP 404 confirms removal because removing the parent can end this account's access. A successful read must name the same ID. The object has left the shared folder if its parent list excludes the folder or the read omits `parents`. A link, group or domain share can keep the object visible after its only visible parent disappears. A rate limit stops the batch. Other failed reads, a missing or different ID or malformed `parents` leave the object's place unknown. When Google declines removal or the follow-up shows the file is still in the folder, `copyBack` restores the file here with `--ignore-existing`. After an unverified file removal or a failed copy back, `settleTrashes` handles the other files before reporting the first failure. A lost connection or sign-in stops the batch immediately. Never add a DELETE, a `trashed` write or an `addParents`.
- A refused conflict: the version from here is newer, so it goes over as an update of the same Drive file. The owner and the older revision stay. This path never takes a file out of the folder.
- A file with `canEdit` false: `takeDriveVersion` keeps the bytes from here in recovery, checks them, then renames the Drive's version into place.
- A new file in a folder that takes none: the run fails and names the file. The binding stays.

rclone hides a refused folder delete and ends with exit 0. `settleFolders` lists the Drive folders once after the last pass. Removing an empty folder requires a complete search that finds no children, including native documents and shortcuts. If Google asks the runner to wait, it keeps the queued folder IDs with the binding. The next run checks those IDs, local absence and the folder's contents before bisync.

When Google asks the runner to wait, no call follows. The pair keeps its binding and its last success and reads idle, and the next run goes on.

`googleRequest` owns every direct call. Pass secrets on its stdin only, and never log Google's text.

`releaseStuck` ends the stop that builds up to commit 0d46b25e7a made after one refused trash. It restores the listings and the binding only when the saved evidence and Google's answer prove that cause.

Known limits:

- For other failures, rclone's recovery can still read listings from the run before the last good one. Those older listings can cause a file to come back or a batch of removals to reach the deletion limit.
- An empty folder of the user's own that held a refused folder comes back empty at the next run. A folder that holds a Google document, a shortcut or an excluded file also comes back.
- If the runner is killed before it saves the note, a file can leave the folder without a note.
- A new file in a folder that takes none stops that pair's removals until the user moves the file.
- rclone stops at each conflict, so one run settles at most `REPEATS` refused conflicts.
- An ordinary file whose owner forbids downloads still ends in setup. A Google document that cannot be downloaded only leaves a row.

## Conflict status

[GoogleDriveLogic.js](GoogleDriveLogic.js) judges the runner's status in `parseStatus` and derives published data in `cloudValue`. `needsYou` counts records that require user action, not every review record. A doubled name's ownership and copy metadata belong to the runner's `duplicateRecords`, not a view's inference.

A conflict key identifies the whole record. Dismiss applies only to a current record needing no user action; `dismissVerb` checks it under the lock. Dismiss all hides every such record in one call, including records past the popover's 20-row list; `dismissAllVerb` reads them under the same lock. A changed record can reappear with a new key. Dismissed keys survive restart but are retained only for current records, except when the pair list is unreadable.

A pair's `notes` hold what became of files Google refused, one note for each run and kind, however many files it has. None needs the user. `attention` gives each note one notice of its own, with the reason `files`, after the standing reasons had theirs. The control record's `told` keeps the keys, so no other attention brings a note back. A waiting note gives no notice. A note goes after 30 days.

New records carry an operation tag. Untagged records remain historical copy events; toggling the mode never rewords them into completed deletions. `bisyncRecords` consumes rclone's reported actions and actual backup bytes, not VGS rename matching. Only a successful operation, or one that failed in refused trashes alone, promotes upstream actions to completed notes. A failed operation retains generic partial local recovery and never claims a queued removal completed. Recovery generation age controls the local keep; active undecidable conflict variants remain until settled.

Status names the next route, the pinned active route, initialization readiness, local recovery and export locations. Nonzero bisync preserves lastSuccess; it never uses the copy leg's partial-download success exception. Some files can change before failure. The deletion limit stops the current pass, but earlier passes or pending folder work may already have changed files. Paused automatic runs do no sync, initialization or pruning; an explicit initialization can establish a paused pair without resuming it.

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
