.pragma library
.import qs.Commons 1.0 as Commons

// vgs.google-drive's pure decisions, run under node by
// scripts/test-google-drive-logic.js: the one judge of the runner's status
// record and probe answer, the status values the service publishes from
// them, and what the bar widget, its popover and the notification draw
// from those values. `headline` is the one statement of where the sync
// stands: the bar, its tooltip, the popover and the Details `sync` value
// all read it. The runner, bin/google-drive, owns every rule about the sync; this
// file only reads its answers.

// The runner's overall states and a pair's states (bin/google-drive,
// renderStatus).
var STATES = ["idle", "running", "paused", "offline", "authorization-required", "initialization-required", "error", "not-set-up"];
var PAIR_STATES = ["idle", "running", "paused", "offline", "authorization-required", "initialization-required", "error"];
var ROUTES = ["copy", "two-way"];
var OPERATIONS = ["copy", "two-way", "initialize", "exports"];
var OUTCOMES = ["completed", "partial"];
var RECOVERIES = ["local-recovery", "drive-trash", "drive-revisions", "active-conflicts"];
var UNITS = ["installed", "absent", "stale"];
var CONFLICT_KINDS = ["shortcut-copy", "both-changed", "removed-locally", "removed-on-drive", "renamed", "unreadable-on-drive", "local-recovery", "conflict-unresolved", "duplicate-identical", "duplicate-different"];
var DUPLICATE_KINDS = ["duplicate-identical", "duplicate-different"];
// What became of the files Google refused in one run, one row for each run
// and kind (bin/google-drive notesOf). None needs the user, and every kind
// but waiting is notified once.
var NOTE_KINDS = ["taken-out", "refused", "view-only", "waiting"];
// How many of a note's files its row names.
var NOTE_NAMES = 10;
// Whether a review record needs the user or only says what the sync did
// (bin/google-drive needsOf decides it; this file only reads it).
var NEEDS = ["you", "nothing"];
// A review row's key, bin/google-drive conflictKey: a dismissal names it.
var CONFLICT_KEY = /^[0-9a-f]{16}$/;
// Local-file and recovery kinds can offer a folder action. Drive-only
// duplicate and unreadable-file records have no such action.
var LOCAL_ACTION_KINDS = ["both-changed", "removed-locally", "removed-on-drive", "renamed", "local-recovery", "conflict-unresolved"];
var PRESENCES = ["present", "absent", "locked", "unavailable"];
// The credential accounts of the manifest's `secrets`, in the order the
// page lists them (bin/google-drive probe prints the same set).
var ACCOUNTS = ["client-id", "client-secret", "token"];

// The conflicts the popover lists: the published values share one 64 KiB
// ceiling (PluginLogic.STATUS_MAX_BYTES) with the rest, and a removed
// Drive folder can make thousands. The popover states the rest as a count.
var CONFLICTS_MAX = 20;
var CLOUD_BYTES_MAX = 40000;
// A state's lines and hint, PluginLogic.STATUS_LIST_MAX and
// STATUS_HINT_MAX: a longer value is refused whole.
var LINES_MAX = 64;
var HINT_MAX = 200;
// A Google account address as the runner stores it on a token
// (bin/google-drive authorize): printable, at most 254 characters, one `@`.
var ADDRESS_MAX = 254;
var NOT_PRINTABLE = /[\u0000-\u001f\u007f-\u009f\u2028\u2029]/;

// What each state reads as and the tone it takes: `tone` is a status
// `state` tone (PluginLogic.STATUS_STATE_TONES). `idle` reads by the data's
// age (freshness). A pair reads by these; the whole sync by `headline`.
var STATE_VIEW = {
    running: { text: "Syncing", tone: "info", icon: "cloud-sync" },
    paused: { text: "Paused", tone: "info", icon: "cloud-off" },
    offline: { text: "Offline", tone: "warning", icon: "cloud-off" },
    "authorization-required": { text: "Sign-in needed", tone: "danger", icon: "cloud-alert" },
    "initialization-required": { text: "Sync stopped", tone: "warning", icon: "cloud-alert" },
    error: { text: "Sync failed", tone: "danger", icon: "cloud-alert" },
    "not-set-up": { text: "Not set up", tone: "warning", icon: "cloud" }
};
var CURRENT = { text: "Up to date", tone: "ok", icon: "cloud-check" };
var OUT_OF_DATE = { text: "Out of date", tone: "warning", icon: "cloud-alert" };
var NOT_SYNCED = { text: "Not synced yet", tone: "info", icon: "cloud" };
var NO_PAIRS = { text: "No folder pairs", tone: "warning", icon: "cloud" };
// A status state tone as a Badge tone.
var BADGE_TONES = { ok: "success", info: "info", warning: "warning", danger: "danger" };

// A run's last error, as plain text a user reads, {file} the path its
// `detail` names. A kind not listed here is
// a sync error.
var ERROR_TEXT = {
    offline: "VGS lost the connection to Google Drive. Check your connection before retrying.",
    "authorization-refused": "Google did not accept the sign-in. [Sign in again on the Google Drive page](page:vgs.google-drive/Settings/connection).",
    "credential-absent": "A Google Cloud key or the sign-in is missing. Add both keys, then [sign in on the Google Drive page](page:vgs.google-drive/Settings/connection).",
    "credential-locked": "Your keyring is locked. Unlock it to sync.",
    "source-missing": "VGS could not find a folder. Check both folders in the pair and restore the missing one before retrying.",
    "rclone-missing": "rclone is not installed.",
    "secret-tool-missing": "VGS cannot read your keyring.",
    "secret-tool-failed": "The keyring returned an error. VGS could not read the Google Drive keys. Check that your keyring opens, then try again.",
    "secret-tool-timeout": "VGS could not read the Google Drive keys in time. Wait for the keyring to respond, then try again.",
    interrupted: "The sync stopped before it finished. The cause is unknown.",
    "local-root-missing": "VGS could not find the folder on this computer. Restore it before retrying.",
    "identity-unknown": "VGS could not identify the Google account or folder. Check the sign-in and both folders before retrying.",
    "identity-unreadable": "VGS could not read the folder details on Google Drive. Check that the folder opens there before retrying.",
    "listing-unreadable": "VGS could not read the file list. Check that both folders open before retrying.",
    "listing-ambiguous": "VGS found items with the same name on Google Drive. Rename them there before retrying.",
    "access-path-occupied": "A shortcut uses the name VGS needs to check folder access. Move the shortcut out of the synced folder before retrying.",
    "access-file-missing": "A file VGS uses to check folder access is missing. Check both folders before setting up sync again.",
    "folders-differ": "The folders still differ. Compare them before setting up sync again.",
    "comparison-incomplete": "VGS could not finish comparing the folders. Check that both open before retrying.",
    "identity-changed": "The account or folder changed during setup. Check both folders and the sign-in before retrying.",
    "native-export-in-sync-root": "A downloaded Google document is in a synced folder. Move it out before setting up sync again.",
    "export-destination-exists": "A copy already exists in the separate copies folder. Compare the copies before retrying.",
    "initialization-required": "Sync stopped because two-way sync is not set up. Set up two-way sync to review and confirm the changes.",
    "baseline-evidence-unreadable": "VGS cannot read the earlier sync records. Keep the folders paused and compare them before setup.",
    "deletion-limit": "Sync stopped at the fixed 50% deletion limit for one folder.",
    "bisync-recovery-required": "The two-way sync history is missing or out of date. Compare both folders, then use Set up two-way sync.",
    "identity-shortcut": "VGS cannot sync a Google Drive shortcut. Remove this pair and add one with a folder in My Drive.",
    "pairs-invalid": "The folder pair list is not valid, so VGS copies nothing."
};

// Both views give the next step. The panel can also show the full path.
var FILE_ERRORS = {
    "copy-back-failed": "VGS could not copy {file} from Google Drive. The cause is unknown. Check that it opens there before retrying.",
    "removal-unverified": "VGS could not confirm whether Google removed {file}. Check the folder on Google Drive before trying again.",
    "folder-refused": "Google refused to add {file} to its folder. Move it to a folder you can change before retrying."
};
var ERROR_DEFAULT = "The sync failed for an unknown reason.";
var INITIALIZATION_REASONS = {
    "baseline-missing": "Two-way sync is not set up",
    "roots-changed": "The paired folders changed",
    "policy-changed": "VGS now syncs by other rules",
    "shortcut-copy": "Set up two-way sync to keep copies of Google Drive shortcuts here",
    "filters-changed": "Other files are left out of the sync now",
    "history-missing": "The saved two-way sync records are missing",
    "history-unreadable": "VGS cannot read the saved sync records. Compare both folders before setup",
    "identity-changed": "The account or a folder changed",
    "native-export-in-sync-root": "A downloaded Google document is inside a synced folder"
};
// A missing sign-in, the token's credential-absent.
var SIGNED_OUT_TEXT = "Google Drive is not signed in. [Sign in on the Google Drive page](page:vgs.google-drive/Settings/connection).";
// Each review row's one line: what the sync did, then what the user does,
// or that nothing is lost and how to remove the row from the list. A row
// of an earlier copy-only sync says where the file is now and what the
// user may do: copy-only sync puts back
// a file removed on one side, so a file unwanted on both goes from both
// (README.md § Features); another account's file can only be removed from
// the folder there. A variant key is the record's kind, or a
// kind and its case (conflictVariant). {to} is a Drive rename's new name, {owner} the address
// that owns a doubled name's copies. VGS keeps a displaced copy for 30 days
// (bin/google-drive KEEP_MS); Drive keeps an earlier revision of an upload
// under its own retention (developer.md).
var CONFLICT_TEXT = {
    "shortcut-copy": "This is a copy of a Google Drive shortcut. VGS does not sync it. To keep it, move it out of the synced folder.",
    "two-way-shortcut-copy": "This is a copy of a Google Drive shortcut. VGS does not sync it. If the shortcut is gone, set up two-way sync again to include this file.",
    "both-changed-kept": "Changed here and on Google Drive. The Google Drive version is here now. Compare it with the copy that was here, which VGS keeps for 30 days.",
    "both-changed": "Changed here and on Google Drive. The copy here was newer, so VGS copied it to Google Drive. If you need the other version, open the file's version history in Google Drive.",
    "removed-locally": "You deleted this here earlier, and copying brought it back. It is now here and on Google Drive. If you do not need it, delete it in both places.",
    "removed-on-drive": "This was deleted on Google Drive earlier, and copying brought it back. It is now here and on Google Drive. If you do not need it, delete it in both places.",
    renamed: "This was renamed to {to} on Google Drive, and now exists with both names. If you do not need this one, delete it here and on Google Drive.",
    "two-way-removed-locally": "You deleted this here, so it is now in the trash of Google Drive.",
    "two-way-removed-on-drive": "Deleted on Google Drive, so it is gone here too. VGS keeps a copy for 30 days.",
    "two-way-removed-on-drive-expired": "Deleted on Google Drive, so it is gone here too. VGS no longer has a copy. Check the trash on Google Drive if you need it.",
    "two-way-renamed": "Renamed to {to}.",
    "two-way-both-changed-local-recovery": "Changed here and on Google Drive. The newer version, from Google Drive, is here now. VGS keeps yours for 30 days, so that you can compare.",
    "two-way-both-changed-drive-trash": "Changed here and on Google Drive. Your newer version is on Google Drive now. The other one is in its trash.",
    "two-way-both-changed-drive-revisions": "Changed here and on Google Drive. Your newer version is on Google Drive now. You find the other one in the version history there.",
    "local-recovery-completed": "VGS keeps a copy of this file for 30 days. It does not know if the file was deleted or changed in both places.",
    "local-recovery-partial": "The sync stopped for an unknown reason. Files may have changed. Compare both folders with the copy VGS keeps for 30 days.",
    "local-recovery-expired": "VGS no longer has a copy. It cannot tell whether this file was deleted or changed in both places. Check both folders and the trash on Google Drive.",
    "exports-recovery-completed": "VGS downloaded this Google document again and keeps your earlier copy for 30 days. The document itself stays on Google Drive.",
    "exports-recovery-partial": "The download stopped for an unknown reason. It may have replaced copies. Compare the separate copies with the version VGS keeps for 30 days.",
    "initialize-recovery-completed": "VGS kept this copy during the setup, for 30 days. It does not know if the file was deleted or changed in both places.",
    "initialize-recovery-partial": "Setup stopped for an unknown reason. Files may have changed. Compare both folders with the copy VGS keeps for 30 days before confirming setup again.",
    "conflict-unresolved": "Changed here and on Google Drive at the same time, so VGS kept both. Choose which one you need. VGS deletes neither.",
    "duplicate-identical": "This file is on Google Drive more than once, with the same content. Nothing is lost. Keep one and delete the others there.",
    "duplicate-identical-shared": "This file is on Google Drive more than once, with the same content. Nothing is lost. Only {owner}, who shared them, can delete one.",
    "duplicate-identical-unowned": "This file is on Google Drive more than once, with the same content. Nothing is lost. Only their owner can delete one.",
    "duplicate-different": "Google Drive has different files with this same name, and VGS copied only one. Rename one there to get both, or delete the one you do not need.",
    "duplicate-different-shared": "Google Drive has different files with this same name, and VGS copied only one. Only {owner}, who shared them, can change that.",
    "duplicate-different-unowned": "Google Drive has different files with this same name, and VGS copied only one. Only their owner can change that."
};
// Why a limit a row's line states holds, by the line's variant: a line
// that states a limit has an info that says why
// (docs/architecture/design-system.md § Copy).
var CONFLICT_INFO = {
    "both-changed-kept": "VGS deletes these copies after 30 days. Move one out of the folder to keep it longer.",
    "two-way-removed-locally": "Google empties the trash by its own rules.",
    "two-way-removed-on-drive": "VGS deletes this copy after 30 days. Move it out of the folder to keep it longer.",
    "two-way-both-changed-local-recovery": "VGS deletes this copy after 30 days. Move it out of the folder to keep it longer.",
    "two-way-both-changed-drive-trash": "Google empties the trash by its own rules.",
    "two-way-both-changed-drive-revisions": "Google decides how long it keeps old versions. VGS has no copy.",
    "local-recovery-completed": "VGS deletes this copy after 30 days. Move it out of the folder to keep it longer.",
    "local-recovery-partial": "A failed operation does not undo changes it already made.\nKeep these copies until you review the active folders.\nMove them out of Kept copies to keep them longer than 30 days.",
    "exports-recovery-completed": "Change Google documents on Google Drive, not here: changes here never go back. VGS deletes this copy after 30 days, unless you move it out.",
    "view-only": "VGS deletes your version after 30 days. Move it out of the folder to keep it longer.",
    "exports-recovery-partial": "A failed download can already have replaced copies.\nThe separate copies folder never uploads to Drive.\nMove kept copies out to keep them longer than 30 days."
};
CONFLICT_INFO["initialize-recovery-completed"] = CONFLICT_INFO["local-recovery-completed"];
CONFLICT_INFO["initialize-recovery-partial"] = CONFLICT_INFO["local-recovery-partial"];
// A review row's mark: a file that needs the user, else a file that
// needs no action by its kind, a doubled name, a file not copied, or a
// file the sync kept.
var NEEDS_ICON = "file-exclamation-point";
var NOTE_ICONS = { "duplicate-identical": "copy", "duplicate-different": "copy", "unreadable-on-drive": "link-2-off", waiting: "clock" };
var NOTE_ICON = "file-check";
// What stands between a folder pair's name and each folder of a row's
// path, as "Documents › Taxes".
var PLACE_MARK = " \u203a ";
// rclone's reason for a file it could not copy, as the review row's line
// for it. The dangling shortcut row reads rclone v1.75.1's "failed to
// open source object: can't read dangling shortcut". The raw reason stays
// in the runner's record and log.
var REASON_TEXT = [
    { pattern: /dangling shortcut/, text: "This Google Drive shortcut points to a file VGS cannot open, so nothing was copied. If you do not need the shortcut, remove it in Google Drive." }
];
var REASON_DEFAULT = "VGS could not copy this file from Google Drive. The cause is unknown. Check that it opens there before retrying.";

var PAIR_RULE_TEXT = {
    shape: "Folder pair {id} is not a valid folder pair.",
    id: "Folder pair {id} has an invalid ID.",
    label: "Folder pair {id} needs a name of 1 to 64 characters without control characters.",
    remote: "Folder pair {id} needs a Google Drive path without empty parts, dots or control characters.",
    "drive-root": "Folder pair {id} uses the whole Drive.",
    local: "Folder pair {id} needs a full folder path on this computer without a final slash or parent steps.",
    "home-or-above": "Folder pair {id} uses your home folder or a folder above it.",
    "repository-root": "Folder pair {id} uses a Git repository.",
    "state-overlap": "Folder pair {id} overlaps the folder where VGS keeps its Google Drive records.",
    "vgs-overlap": "Folder pair {id} overlaps a VGS folder.",
    "unit-overlap": "Folder pair {id} overlaps the folder for system services.",
    "repository-inside": "Folder pair {id} holds a Git repository.",
    "duplicate-id": "Folder pair {id} has the same ID as another folder pair.",
    "local-overlap": "Folder pair {id} overlaps another folder pair.",
    "remote-overlap": "Folder pair {id} overlaps another Google Drive folder pair."
};

var PAIRS_RESET_HINT = "Start the list again to keep the old file and make an empty list.";

// The runner's exit while its rename from the plugin's previous name is
// held (bin/google-drive, the rename): a sync of that name's service runs,
// its timer could not be disabled, or systemctl gave no state. Nothing
// tells the shell when the hold ends, so the service asks again after
// HELD_RETRY_MS while the runner answers this.
var RUNNER_HELD = 75;
var HELD_RETRY_MS = 15000;

// Why the runner held the rename, read from its refusal line,
// `google-drive: refused: migration=held <reason>` (holdRename). First
// match wins; a held answer no row matches is `other`.
var HELD_REASONS = [
    { pattern: /migration=held reason=old-service-(active|activating|deactivating|reloading|refreshing)\b/, reason: "old-sync" },
    { pattern: /migration=held reason=old-service-unknown\b/, reason: "old-sync-unknown" },
    { pattern: /migration=held systemctl=missing\b/, reason: "systemd-missing" },
    { pattern: /migration=held systemctl=failed\b/, reason: "old-timer" }
];

// The Settings sync value while the runner holds the rename, by reason.
// It stands with or without a status record, since a held runner writes
// none.
var HELD_VIEW = {
    "old-sync": { tone: "info", text: "Waiting", hint: "A sync from before the update is still running. VGS shows more when it ends." },
    "old-sync-unknown": { tone: "warning", text: "Waiting", hint: "VGS could not tell whether a sync under the earlier name, Cloud Sync, still runs. VGS tries again soon." },
    "systemd-missing": { tone: "warning", text: "Waiting", hint: "VGS could not find systemd, which runs the hourly sync under the earlier name, Cloud Sync. VGS tries again soon." },
    "old-timer": { tone: "warning", text: "Waiting", hint: "VGS could not stop the hourly sync under the earlier name, Cloud Sync. VGS tries again soon." },
    other: { tone: "warning", text: "Waiting", hint: "VGS could not finish the move from the earlier name, Cloud Sync. VGS tries again soon." }
};

function heldReason(line) {
    var row = HELD_REASONS.find(function (r) { return r.pattern.test(line); });
    return row === undefined ? "other" : row.reason;
}

// What a failed request to the runner reads as, by its operation.
var PROBLEM_TEXT = {
    start: "VGS could not confirm that sync started.",
    pause: "VGS could not confirm that sync paused.",
    resume: "VGS could not confirm that sync resumed.",
    status: "VGS could not read the sync status.",
    probe: "VGS could not check the Google Drive keys.",
    "service-mode": "VGS could not confirm the sync choice. Sync now waits for it to be saved.",
    "mode-migration": "VGS could not save the sync choice for these folder pairs. Sync now waits for it to be saved.",
    dismiss: "VGS could not confirm that the file left the list.",
    "dismiss-all": "VGS could not confirm that the files left the list."
};

// Where a file that needs the user is shown: the bar icon's popover.
var NEEDS_HINT = "Open Google Drive in the bar to see what to do.";

// The Google Drive folder and the folder on this computer a pair joins,
// as a pair's second line shows them.
var PAIR_ARROW = " ⇄ ";
// A row's printable label and secondary line, PluginLogic.STATUS_LABEL_MAX
// and STATUS_TEXT_MAX: the runner admits a 64-character label and paths of
// any length, and a longer value is refused whole, so each is cut with an
// ellipsis.
var ROW_LABEL_MAX = 60;
var ROW_TEXT_MAX = 200;

function hasOwn(object, key) {
    return Object.prototype.hasOwnProperty.call(object, key);
}

function isObject(value) {
    return value !== null && typeof value === "object" && !Array.isArray(value);
}

function isText(value) {
    return typeof value === "string";
}

function isTime(value) {
    return value === null || (isText(value) && !isNaN(Date.parse(value)));
}

function msOf(iso) {
    return iso === null ? null : Date.parse(iso);
}

function dirname(file) {
    var at = file.lastIndexOf("/");
    return at <= 0 ? "/" : file.slice(0, at);
}

function errorOk(value) {
    return value === null || (isObject(value) && isText(value.kind)
        && (!hasOwn(value, "operation") || OPERATIONS.indexOf(value.operation) !== -1)
        && (!hasOwn(value, "mayHaveChanged") || typeof value.mayHaveChanged === "boolean")
        && (!hasOwn(value, "reason") || isText(value.reason)));
}

function absolutePath(value) {
    return isText(value) && value.charAt(0) === "/" && !NOT_PRINTABLE.test(value);
}

function pairOk(p) {
    return isObject(p) && !hasOwn(p, "direction") && isText(p.id) && isText(p.label) && isText(p.remote) && isText(p.local) && p.local.charAt(0) === "/"
        && PAIR_STATES.indexOf(p.state) !== -1 && isTime(p.lastSuccess) && isTime(p.staleAfter) && errorOk(p.lastError)
        && ROUTES.indexOf(p.route) !== -1 && (p.operation === null || ["copy", "two-way", "initialize"].indexOf(p.operation) !== -1)
        && isObject(p.initialization) && ["required", "ready"].indexOf(p.initialization.state) !== -1
        && (p.initialization.state === "ready" ? p.initialization.reason === null : isText(p.initialization.reason) && p.initialization.reason !== "")
        && absolutePath(p.recoveryPath) && absolutePath(p.exportsPath);
}

function keyOk(value) {
    return isText(value) && CONFLICT_KEY.test(value);
}

// A note carries these fields and no other: all its `paths`, the first of
// them as `path`, the addresses that own them, and only a note whose files
// are here a file or a recovery folder here.
var NOTE_FIELDS = ["kind", "pair", "pairLabel", "path", "paths", "owners", "folders", "since", "operation", "needs", "key", "localPath", "storedFolder", "unverified"];
function noteOk(c) {
    return Object.keys(c).every(function (k) { return NOTE_FIELDS.indexOf(k) !== -1; }) && isText(c.pair) && isText(c.pairLabel)
        && Array.isArray(c.paths) && c.paths.length > 0 && c.paths.every(function (p) { return isText(p) && p !== "" && p.charAt(0) !== "/"; }) && c.path === c.paths[0]
        && Array.isArray(c.owners) && c.owners.every(isAddress) && (c.kind !== "taken-out" || c.owners.length > 0) && (!hasOwn(c, "folders") || c.folders === true)
        && isText(c.since) && isTime(c.since) && c.operation === "two-way" && c.needs === "nothing" && keyOk(c.key)
        && (!hasOwn(c, "unverified") || c.kind === "waiting" && c.paths.indexOf(c.unverified) !== -1)
        && (!hasOwn(c, "localPath") || absolutePath(c.localPath) && c.paths.length === 1 && (c.kind === "refused" || c.kind === "view-only"))
        && (!hasOwn(c, "storedFolder") || absolutePath(c.storedFolder) && c.kind === "view-only");
}

// A doubled name carries `mine` and, only when it is not the user's,
// may carry `owner`, an address; no other kind carries either.
function conflictOk(c) {
    if (!isObject(c)) return false;
    if (NOTE_KINDS.indexOf(c.kind) !== -1) return noteOk(c);
    var duplicate = DUPLICATE_KINDS.indexOf(c.kind) !== -1;
    // The runner retains untagged copy history. Only an explicitly tagged
    // completed two-way record can report a removal or rename.
    var twoWay = c.operation === "two-way";
    if (hasOwn(c, "operation") && OPERATIONS.indexOf(c.operation) === -1) return false;
    if (hasOwn(c, "outcome") && OUTCOMES.indexOf(c.outcome) === -1) return false;
    if (hasOwn(c, "recovery") && RECOVERIES.indexOf(c.recovery) === -1) return false;
    if (hasOwn(c, "storedPath") && !absolutePath(c.storedPath)) return false;
    if (c.kind === "shortcut-copy" && (c.needs !== "you" || c.outcome !== undefined)) return false;
    if (twoWay && c.outcome !== "completed" && c.kind !== "local-recovery" && c.kind !== "shortcut-copy") return false;
    if (twoWay && c.kind === "removed-locally" && c.recovery !== "drive-trash") return false;
    if (twoWay && c.kind === "removed-on-drive" && c.recovery !== "local-recovery") return false;
    if (twoWay && c.kind === "both-changed" && ["local-recovery", "drive-trash", "drive-revisions"].indexOf(c.recovery) === -1) return false;
    if (c.kind === "local-recovery" && (["two-way", "initialize", "exports"].indexOf(c.operation) === -1
        || OUTCOMES.indexOf(c.outcome) === -1 || c.recovery !== "local-recovery")) return false;
    if (c.kind === "conflict-unresolved" && (!twoWay || c.outcome !== "completed" || c.recovery !== "active-conflicts")) return false;
    return CONFLICT_KINDS.indexOf(c.kind) !== -1 && isText(c.pair) && isText(c.pairLabel) && isText(c.path)
        && ((c.kind === "unreadable-on-drive" && !hasOwn(c, "localPath")) || (isText(c.localPath) && c.localPath.charAt(0) === "/"))
        && (c.kind !== "renamed" || isText(c.to)) && (c.kind !== "unreadable-on-drive" || isText(c.reason)) && isTime(c.since)
        && NEEDS.indexOf(c.needs) !== -1 && keyOk(c.key)
        && (duplicate ? typeof c.mine === "boolean" : !hasOwn(c, "mine"))
        && (!hasOwn(c, "owner") || (duplicate && c.mine === false && isAddress(c.owner)));
}

// The one judge of the runner's status record, status.json or `status`'s
// line (bin/google-drive renderStatus): { ok: true, record } or
// { ok: false, error } naming the first field that does not fit.
function parseStatus(text) {
    var doc;
    try {
        doc = JSON.parse(text);
    } catch (e) {
        return { ok: false, error: "status=not-json" };
    }
    if (!isObject(doc)) return { ok: false, error: "status=shape" };
    if (STATES.indexOf(doc.state) === -1) return { ok: false, error: "status=state" };
    if (typeof doc.paused !== "boolean") return { ok: false, error: "status=paused" };
    if (typeof doc.twoWaySync !== "boolean") return { ok: false, error: "status=twoWaySync" };
    if (typeof doc.copyModeMigration !== "boolean") return { ok: false, error: "status=copyModeMigration" };
    if (UNITS.indexOf(doc.units) === -1) return { ok: false, error: "status=units" };
    if (!isTime(doc.lastSuccess) || !isTime(doc.staleAfter)) return { ok: false, error: "status=time" };
    if (!errorOk(doc.lastError)) return { ok: false, error: "status=lastError" };
    if (!Array.isArray(doc.pairs) || !doc.pairs.every(pairOk)) return { ok: false, error: "status=pairs" };
    if (!Array.isArray(doc.conflicts) || !doc.conflicts.every(conflictOk)) return { ok: false, error: "status=conflicts" };
    if (doc.needsYou !== doc.conflicts.filter(function (c) { return c.needs === "you"; }).length) return { ok: false, error: "status=needsYou" };
    if (!Array.isArray(doc.dismissed) || !doc.dismissed.every(keyOk)) return { ok: false, error: "status=dismissed" };
    if (doc.attention !== null && !(isObject(doc.attention) && Array.isArray(doc.attention.reasons) && isText(doc.attention.key)
        && typeof doc.attention.notified === "boolean"))
        return { ok: false, error: "status=attention" };
    return { ok: true, record: doc };
}

// A Google account address a token carries, as the runner judges it.
function isAddress(value) {
    return isText(value) && value.length > 0 && value.length <= ADDRESS_MAX && !NOT_PRINTABLE.test(value) && value.split("@").length === 2;
}

// The one judge of `probe`'s line: { ok: true, presence: { account:
// { presence, needed, user? } } } or { ok: false, error }. Only a token's
// row carries `user`, the account it signed in as, and only when the
// runner read it.
function parseProbe(text) {
    var doc;
    try {
        doc = JSON.parse(text);
    } catch (e) {
        return { ok: false, error: "probe=not-json" };
    }
    if (!isObject(doc) || !Array.isArray(doc.credentials)) return { ok: false, error: "probe=shape" };
    var presence = {};
    for (var i = 0; i < doc.credentials.length; i++) {
        var c = doc.credentials[i];
        if (!isObject(c) || ACCOUNTS.indexOf(c.account) === -1 || PRESENCES.indexOf(c.presence) === -1 || typeof c.needed !== "boolean")
            return { ok: false, error: "probe=credential" };
        if (hasOwn(c, "user") && (c.account !== "token" || !isAddress(c.user)))
            return { ok: false, error: "probe=user account=" + c.account };
        presence[c.account] = { presence: c.presence, needed: c.needed };
        if (hasOwn(c, "user")) presence[c.account].user = c.user;
    }
    for (var a = 0; a < ACCOUNTS.length; a++)
        if (!hasOwn(presence, ACCOUNTS[a])) return { ok: false, error: "probe=missing account=" + ACCOUNTS[a] };
    return { ok: true, presence: presence };
}

// What STATE reads as, the data's age deciding an idle one: { text, tone,
// icon }. STALE_AFTER and NOW are epoch milliseconds, STALE_AFTER null
// before the first success.
function stateView(state, staleAfter, now) {
    if (state !== "idle") {
        if (!hasOwn(STATE_VIEW, state)) throw new Error("google-drive: state " + JSON.stringify(state) + " is not one of " + STATES.join(", "));
        return STATE_VIEW[state];
    }
    if (staleAfter === null) return NOT_SYNCED;
    return now < staleAfter ? CURRENT : OUT_OF_DATE;
}

function badgeTone(tone) {
    return BADGE_TONES[tone];
}

// Keep the punctuation visible without letting PageReference join it into
// a link. Apply this to inserted text before adding any trusted template.
function referenceLiteral(text) {
    return text.replace(/\]\(/g, "]\u2060(");
}

// ERROR as a sentence. A sentence that sends the user to a step links
// its row on Settings, which the Details tab's sync value opens as well.
function errorText(error, references, toast) {
    if (error === null) return "";
    if (error.kind === "pairs-invalid") return pairListResetHint(error);
    if (error.kind === "credential-absent" && error.account === "token") return SIGNED_OUT_TEXT;
    var text = hasOwn(ERROR_TEXT, error.kind) ? ERROR_TEXT[error.kind] : ERROR_DEFAULT;
    if (hasOwn(FILE_ERRORS, error.kind)) {
        text = FILE_ERRORS[error.kind].replace("{file}", function () {
            if (toast) return noticeFile(error.detail);
            if (!isText(error.detail)) return "a file";
            var detail = "\u201c" + error.detail + "\u201d";
            return references ? referenceLiteral(detail) : detail;
        });
        if (toast) return text + (error.mayHaveChanged === true ? " Other files may have changed." : "");
        return text + " Other files may have changed. Check both folders.";
    }
    if (error.operation === "exports") return "The Google document download stopped. It may have replaced copies. Check the separate copies and Kept copies before retrying.";
    if (error.kind === "deletion-limit") {
        if (error.mayHaveChanged === false) text += " This pass changed no files. Earlier work may have changed files.";
        else text += " Some files may already have changed.";
        return text + " Check both folders. Undo unintended deletions or renames before retrying.";
    }
    if (error.operation === "initialize") {
        var cause = hasOwn(ERROR_TEXT, error.kind) ? text : "The cause is unknown.";
        return "Setup stopped. " + cause + " Files may have changed. Compare both folders before confirming setup again.";
    }
    if (error.mayHaveChanged === true) text += " Files may have changed. Check both folders and Kept copies before retrying.";
    else if (error.mayHaveChanged === false) text += " This attempt changed no active sync file.";
    if (error.mayHaveChanged !== true && (error.kind === "interrupted" || !hasOwn(ERROR_TEXT, error.kind))) text += " Check both folders before retrying.";
    return text;
}

// The pair list reader's detail as one sentence a user reads. The keyed
// detail stays in the log and status record for support.
function pairListProblem(error) {
    if (error === null || error.kind !== "pairs-invalid" || !isText(error.detail)) return ERROR_TEXT["pairs-invalid"];
    if (error.detail === "pairs-file=not-json") return "The folder pair list file is damaged.";
    if (/^pairs-file=unreadable-/.test(error.detail)) return "VGS cannot read the folder pair list file. Check that you can read it first.";
    if (error.detail === "pairs-file=shape") return "The folder pair list file does not hold a list of folder pairs.";
    var match = /^pair=([a-z0-9-]{1,32}|\?) rule=([^ ]+)$/.exec(error.detail);
    if (match !== null && hasOwn(PAIR_RULE_TEXT, match[2])) {
        var id = match[1] === "?" ? "entry" : match[1];
        return PAIR_RULE_TEXT[match[2]].replace("{id}", function () { return referenceLiteral(id); });
    }
    return ERROR_TEXT["pairs-invalid"];
}

function pairListResetHint(error) {
    return pairListProblem(error) + " " + PAIRS_RESET_HINT;
}

function reasonText(reason) {
    var row = REASON_TEXT.find(function (r) { return r.pattern.test(reason); });
    return row === undefined ? REASON_DEFAULT : row.text;
}

function problemText(operation, firstLine) {
    if (operation === "") return "";
    if (operation === "initialize") return panelProblem("window", firstLine);
    var text = hasOwn(PROBLEM_TEXT, operation) ? PROBLEM_TEXT[operation] : "VGS could not reach Google Drive.";
    if (operation === "mode-migration") {
        if (/^refused: user-config=changed( |$)/.test(firstLine)) return text + " Settings changed during the save. Wait for VGS to try again.";
        if (/^refused: user-config=unavailable( |$)/.test(firstLine)) return text + " Settings are unavailable. Check that VGS can read its settings file.";
        if (firstLine.indexOf("refused: user-config=") === 0) return text + " " + Commons.Reply.line(firstLine);
    }
    if (operation === "status") {
        if (firstLine === "status record refused: status=not-json") return text + " The record is damaged. Reopen VGS to read a fresh status.";
        if (firstLine.indexOf("status record refused: ") === 0) return text + " The record is invalid. Reopen VGS to read a fresh status.";
        if (firstLine.indexOf("status record unreadable: ") === 0) return text + " Check access to the Google Drive status file, then reopen VGS.";
    }
    if (operation === "probe" && firstLine.indexOf("probe answer refused: ") === 0)
        return text + " The answer was invalid. Reopen VGS to check again.";
    // RunnerClient prefixes a refusal with the verb and exit code. Only
    // the runner's first refusal word selects a message, never its data.
    var refusal = /^\S+ exit=1 google-drive: refused: (\S+)/.exec(firstLine);
    var reason = refusal === null ? "" : refusal[1];
    if (operation === "start" && reason === "units=absent") return SCHEDULE_HINTS.failed;
    if (operation === "start" && reason === "systemctl=failed")
        return "The system could not start Google Drive sync. Check Hourly sync in Google Drive settings and choose Set up again.";
    if (reason === "state-lock=timeout") {
        var retry = operation === "pause" ? "press Pause again" : operation === "resume" ? "press Resume again" : "try again";
        return text + " VGS waited too long for access to the sync records. Wait a moment, then " + retry + ".";
    }
    if (reason === "runtime-dir=unset") return text + " The session folder is missing. Sign out and back in before retrying.";
    if (reason === "flock=failed") return text + " VGS could not secure the sync records. Check access to the session folder before retrying.";
    if (reason.indexOf("control=unreadable-") === 0) return text + " VGS could not read the sync settings. Check access to the Google Drive settings file.";
    if (/^control=(not-json|shape|two-way-shape|mode-admission-shape)$/.test(reason))
        return text + " The saved sync settings are damaged. Check the settings before retrying.";
    if (operation === "dismiss" && reason === "dismiss=unknown") return "The file is no longer on this list. Reopen Google Drive to see the current list.";
    if (operation === "dismiss" && reason === "dismiss=needs-you") return "The file still needs your attention. Review it under Needs you before dismissing it.";
    if (firstLine === operation + " start=failed" || firstLine.indexOf(operation + " start=failed ") === 0)
        return text + " The sync program did not start. Reopen VGS and try again.";
    if (operation === "dismiss" || operation === "dismiss-all") return text + " The list may already have changed. Check it before trying again.";
    if (operation === "pause" || operation === "resume") return text + " The setting may already have changed. Check the sync state before retrying.";
    if (operation === "start") return text + " The cause is unknown. Check the sync state before retrying.";
    return text + " The cause is unknown. Reopen VGS to try again.";
}


// The runner names the local path for local-file and recovery records.
// A kind whose fix is in Google Drive has no local action.
function hasLocalAction(conflict) {
    return LOCAL_ACTION_KINDS.indexOf(conflict.kind) !== -1 && conflict.localPath !== undefined;
}

// An error as the published data carries it: its kind, and the account
// it names, which errorText reads.
function publishedError(error) {
    if (error === null) return null;
    var out = { kind: error.kind };
    for (var key of ["account", "detail", "operation", "mayHaveChanged", "reason"])
        if (hasOwn(error, key)) out[key] = error[key];
    return out;
}

// Whether the runner could read the pair list; while it cannot, it
// refuses every pair change too.
function pairListValid(cloud) {
    return cloud.lastError === null || cloud.lastError.kind !== "pairs-invalid";
}

// Open only a recovery folder the runner actually names, never one
// inferred from a queued removal or from the current mode.
function copyFolder(conflict) {
    if (conflict.storedPath !== undefined) return dirname(conflict.storedPath);
    if (conflict.storedFolder !== undefined) return conflict.storedFolder;
    return undefined;
}

// CONFLICTS with the rows that need the user first, each part in the
// record's order, so neither the review list's cap nor its byte ceiling
// cuts a row that needs the user while a row that needs nothing stands.
function needsFirst(conflicts) {
    return conflicts.filter(function (c) { return c.needs === "you"; }).concat(conflicts.filter(function (c) { return c.needs !== "you"; }));
}

// The published `cloud` data the widget and the popover draw: the record
// with times as epoch milliseconds, each pair with its folder on this
// computer, `local`, and `needsYou`, the count of its own files that need
// the user, `needsYou`, the record's count of rows that need the user,
// the review list needs-first and capped, `conflictCount`, the count of
// its rows, and the last failed request. The review list and its count
// leave out each row that needs nothing whose key the record's `dismissed`
// names; a row that needs the user is never left out. Each conflict
// carries its `key`, the record's `needs`, `localAction`, whether it
// has an action on this computer, `localPath`, the file on this computer
// while the runner names one, `copyFolder`, the folder of a kept copy, a
// file not copied `why`, its line from rclone's reason, and a doubled
// name `mine` and, when the record names one, `owner`; a note its `count`,
// the first of its `paths`, at most two of its `owners`, since two already
// read as other accounts, and whether `folders` are among them.
function cloudValue(record, problem) {
    var shown = record.conflicts.filter(function (c) { return c.needs === "you" || record.dismissed.indexOf(c.key) === -1; });
    var conflicts = needsFirst(shown).slice(0, CONFLICTS_MAX).map(function (c) {
        var out = { kind: c.kind, pairLabel: c.pairLabel, path: c.path, since: msOf(c.since), needs: c.needs, localAction: hasLocalAction(c) };
        out.key = c.key;
        if (c.localPath !== undefined) out.localPath = c.localPath;
        if (c.storedPath !== undefined) out.storedPath = c.storedPath;
        for (var key of ["operation", "outcome", "recovery"])
            if (hasOwn(c, key)) out[key] = c[key];
        var copy = copyFolder(c);
        if (copy !== undefined) out.copyFolder = copy;
        if (c.kind === "renamed") out.to = c.to;
        if (c.kind === "unreadable-on-drive") out.why = reasonText(c.reason);
        if (DUPLICATE_KINDS.indexOf(c.kind) !== -1) {
            out.mine = c.mine;
            if (c.owner !== undefined) out.owner = c.owner;
        }
        if (NOTE_KINDS.indexOf(c.kind) !== -1) {
            out.count = c.paths.length;
            out.paths = c.paths.slice(0, NOTE_NAMES);
            out.owners = c.owners.slice(0, 2);
            out.folders = c.folders === true;
            if (hasOwn(c, "unverified")) out.unverified = c.unverified;
        }
        return out;
    });
    var value = {
        state: record.state,
        twoWaySync: record.twoWaySync,
        paused: record.paused,
        units: record.units,
        lastSuccess: msOf(record.lastSuccess),
        staleAfter: msOf(record.staleAfter),
        lastError: publishedError(causeError(record, dangerCause(record) || record.state)),
        pairs: record.pairs.map(function (p) {
            var own = record.conflicts.filter(function (c) { return c.pair === p.id; });
            return { id: p.id, label: p.label, remote: p.remote, local: p.local, state: p.state,
                route: p.route, operation: p.operation, initialization: p.initialization, recoveryPath: p.recoveryPath, exportsPath: p.exportsPath,
                lastSuccess: msOf(p.lastSuccess), staleAfter: msOf(p.staleAfter), lastError: publishedError(p.lastError),
                needsYou: own.filter(function (c) { return c.needs === "you"; }).length };
        }),
        conflicts: conflicts,
        conflictCount: shown.length,
        needsYou: record.needsYou,
        problem: problem
    };
    while (value.conflicts.length > 0 && JSON.stringify(value).length > CLOUD_BYTES_MAX) value.conflicts.pop();
    return value;
}

// COUNT files that need the user, the record's `needsYou`.
function needsLine(count) {
    return count === 1 ? "1 file needs you" : count + " files need you";
}

// Where the whole sync stands: { text, tone, icon, cause }, or null before
// the first record. CLOUD is the published `cloud` value. No folder pair
// comes first, then a folder pair whose hourly units are absent, which an
// install at its add could not finish, then Sign-in needed or a failed
// sync, of the whole sync or of any pair, since the runner ranks a running
// pair above another pair's failure; then the files that need the user,
// then the state, an idle one by the data's age. A row that needs
// nothing never raises the headline. `cause` is the state, `no-pairs` or
// `needs-you`. With no folder pair nothing asks for the hourly sync: the
// first pair installs it (bin/google-drive pairAddVerb).
function headline(cloud, now) {
    if (cloud === undefined || cloud === null) return null;
    if (cloud.state === "not-set-up")
        return cloud.pairs.length > 0 ? withCause(STATE_VIEW["not-set-up"], "not-set-up") : withCause(NO_PAIRS, "no-pairs");
    var danger = dangerCause(cloud);
    if (danger !== undefined) return withCause(STATE_VIEW[danger], danger);
    if (cloud.state === "initialization-required" || cloud.pairs.some(function (p) { return p.state === "initialization-required"; }))
        return withCause(STATE_VIEW["initialization-required"], "initialization-required");
    if (cloud.needsYou > 0) return { text: needsLine(cloud.needsYou), tone: "warning", icon: "cloud-alert", cause: "needs-you" };
    return withCause(stateView(cloud.state, cloud.staleAfter, now), cloud.state);
}

// The states that need the user, in the runner's order (PAIR_PRECEDENCE).
var DANGER_STATES = ["authorization-required", "error"];

function dangerCause(cloud) {
    return DANGER_STATES.find(function (state) {
        return cloud.state === state || cloud.pairs.some(function (p) { return p.state === state; });
    });
}

function withCause(view, cause) {
    return { text: view.text, tone: view.tone, icon: view.icon, cause: cause };
}

// The sentence the Details `sync` value gives for HEAD's cause, or "":
// where to see the files that need the user, the hourly sync a folder pair
// waits for, or the last error behind a failure or an offline sync.
function headlineHint(cloud, head) {
    if (head.cause === "needs-you") return NEEDS_HINT;
    if (head.cause === "not-set-up") return SCHEDULE_HINTS.failed;
    if (head.cause === "initialization-required") return ERROR_TEXT["initialization-required"];
    if (head.tone === "danger" || head.cause === "offline") return errorText(cloud.lastError, true);
    return "";
}

// What PAIR reads as wherever a pair shows, the tooltip and the Details
// sync lines: its state, and an idle pair by its own files that need the
// user before the data's age, in the headline's tone for them.
function pairView(pair, now) {
    if (pair.state === "running" && pair.operation === "initialize") return { text: "Setting up two-way sync", tone: "info", icon: "cloud-sync" };
    if (pair.state === "running" && pair.route === "copy") return { text: "Copying newer files", tone: "info", icon: "cloud-sync" };
    if (pair.state === "idle" && pair.needsYou > 0) return { text: needsLine(pair.needsYou), tone: "warning", icon: "cloud-alert" };
    return stateView(pair.state, pair.staleAfter, now);
}

// Each pair's line as the Details sync value and the tooltip show it: its
// label and pairView, never a file name.
function pairLines(pairs, now) {
    return pairs.map(function (p) {
        return referenceLiteral(p.label) + ": " + pairView(p, now).text;
    });
}

// The `sync` value: the headline, a line per pair and the headline's cause.
function syncValue(cloud, now) {
    var head = headline(cloud, now);
    var value = { tone: head.tone, text: head.text };
    if (cloud.pairs.length > 0) value.lines = pairLines(cloud.pairs, now).slice(0, LINES_MAX);
    var hint = headlineHint(cloud, head);
    // Details hints have a byte/length limit. Keep the full cause in the
    // popover rather than cutting a page reference in half.
    if (hint !== "") value.hint = hint.length > HINT_MAX ? "The sync stopped. Open Google Drive in the bar to see why and what to do." : hint;
    return value;
}

// The `schedule` value's hint by what it reads.
var SCHEDULE_HINTS = {
    on: "Google Drive syncs every hour while you are logged in, also while VGS is closed.",
    off: "Google Drive syncs every hour while you are logged in. This starts with your first folder pair.",
    stale: "The hourly sync is out of date. Choose Set up again.",
    failed: "The hourly sync is missing. Press Set up again beside Hourly sync."
};

// Whether the hourly units UNITS want Set up again: while they are out of
// date, or absent beside a folder pair, whose add could not install them.
// With no folder pair they are absent until the first add installs them
// (bin/google-drive pairAddVerb), so nothing asks for a step there.
function setupOffered(units, hasPairs) {
    if (UNITS.indexOf(units) === -1) throw new Error("google-drive: units " + JSON.stringify(units) + " is not one of " + UNITS.join(", "));
    return units === "stale" || (units === "absent" && hasPairs);
}

// The `schedule` step: whether the hourly units are what install
// writes now, with Set up again while setupOffered. Before the first
// folder pair, which installs them, the user has nothing to do here, so
// the step reads Not available, its hint saying what turns it on.
function scheduleValue(units, hasPairs) {
    if (!setupOffered(units, hasPairs)) return units === "installed" ? { tone: "ok", text: "On", hint: SCHEDULE_HINTS.on } : { tone: "info", text: "Off", hint: SCHEDULE_HINTS.off, available: false };
    return units === "stale" ? { tone: "warning", text: "Out of date", action: true, hint: SCHEDULE_HINTS.stale } : { tone: "warning", text: "Not on", action: true, hint: SCHEDULE_HINTS.failed };
}

// TEXT cut to MAX characters with an ellipsis.
function cut(text, max) {
    return text.length <= max ? text : text.slice(0, max - 1) + "\u2026";
}

// A pair's second line in the Settings row: its Google
// Drive folder and its folder on this computer, the second under HOME
// written from `~`.
function pairFolders(pair, home) {
    var local = home !== "" && (pair.local === home || pair.local.indexOf(home + "/") === 0) ? "~" + pair.local.slice(home.length) : pair.local;
    return "Drive/" + pair.remote + PAIR_ARROW + local;
}

// What a pair's Settings row says of it: its files that need the user as
// a warning, which the page draws as a chip, else its state.
function pairState(pair, now) {
    if (pair.state === "initialization-required") return { tone: "warning", text: STATE_VIEW["initialization-required"].text };
    if (pair.needsYou > 0) return { tone: "warning", text: needsLine(pair.needsYou) };
    var view = stateView(pair.state, pair.staleAfter, now);
    // A sync error has its own notification and danger headline. Its row
    // warns in the list, leaving setup failures to Needs attention.
    return { tone: pair.state === "error" ? "warning" : view.tone, text: view.text };
}

// The row the Settings list holds while the runner cannot read the pair
// list: it holds no pair then, and the repair is the `pairList` step's.
var UNREADABLE_ROW = { id: "unreadable", label: "The folder pair list cannot be read", secondary: "VGS copies nothing until you start the list again",
    state: { tone: "danger", text: "Not readable" }, actions: [] };

// The `pairs` rows value of CLOUD (PluginLogic, a `rows` entry): one row
// per pair, its label, its folders and its state, with Set up two-way sync
// while required and Remove. Both TUIs take the published pair id.
// While the runner cannot read the pair list it
// holds no pair and refuses every change but the repair, so the list holds
// UNREADABLE_ROW alone, with no Remove. HOME is the user's home folder.
function pairsValue(cloud, now, home) {
    if (!pairListValid(cloud)) return [UNREADABLE_ROW];
    return cloud.pairs.slice(0, LINES_MAX).map(function (p) {
        return { id: p.id, label: cut(p.label, ROW_LABEL_MAX), local: p.local, secondary: cut(pairFolders(p, home), ROW_TEXT_MAX), state: pairState(p, now),
            actions: cloud.twoWaySync && p.state !== "running" && p.initialization.state === "required" ? ["initialize", "remove"] : ["remove"] };
    });
}

// The `pairList` step: done while the runner reads the pair list,
// else why it cannot, with Start the list again, the one change it accepts
// then. A done step leaves the page by itself, so it is never hidden.
function pairListValue(cloud) {
    if (pairListValid(cloud)) return { tone: "ok", text: "Readable" };
    return { tone: "danger", text: "Not readable", hint: pairListResetHint(cloud.lastError), action: true };
}

// The `firstPair` step: done once a pair exists; while the runner cannot
// read the list, no add can finish it, so it names the repair, the
// `pairList` step.
// Until the probe's PRESENCE, null before its first answer, has a sign-in
// it waits for one, so the steps read in the order a new user takes them:
// the keys, the sign-in, then the first pair, whose sync needs both. The
// Settings tab's Add a folder pair stays open throughout.
function firstPairValue(cloud, presence) {
    if (!pairListValid(cloud))
        return { tone: "warning", text: "The folder pair list cannot be read", available: false, hint: "Use Start the folder pair list again, then add a pair" };
    if (cloud.pairs.length > 0) return { tone: "ok", text: "A folder pair is ready" };
    if (presence !== null && presence.token.presence !== "present")
        return { tone: "info", text: "Sign-in needed", available: false, hint: "Sign in to Google first" };
    return { tone: "warning", text: "No folder pair yet", action: true };
}

// Each key's hint and explanation on Settings, by account.
var KEY_ITEMS = [
    { label: "Client ID", account: "client-id", hint: "Ends in .apps.googleusercontent.com",
        info: "In Google Cloud, open Clients, choose your client and copy its Client ID." },
    { label: "Client secret", account: "client-secret", hint: "Starts with GOCSPX-. Google shows it only once.",
        info: "Google shows it only when you make it. If you lost it, open your client in Google Cloud and choose Add secret." }
];

// The `keys` presence list: the client ID and secret, each with the
// account the masked field stores.
function keyItems(presence) {
    return KEY_ITEMS.map(function (item) {
        return { label: item.label, value: presence[item.account].presence, hint: item.hint, info: item.info, secret: item.account };
    });
}

// The presences of the client ID and secret and the token, in that order.
function presences(presence) {
    return ACCOUNTS.map(function (a) { return presence[a].presence; });
}

// The keyring's state when it cannot answer for STATES, or null: locked
// first, since an unlock answers it.
function keyringView(states) {
    if (states.indexOf("locked") !== -1) return { tone: "warning", text: "Keyring locked", hint: "Unlock your keyring so VGS can read the keys" };
    if (states.indexOf("unavailable") !== -1) return { tone: "warning", text: "Keyring not readable", hint: "VGS could not check the keys. Check that your keyring opens, then reopen VGS." };
    return null;
}

// The `cloudKeys` step: done while both keys are stored. A key is added
// on its own line of the `keys` list, so the step names no action of its
// own.
function cloudKeysValue(presence) {
    var states = presences(presence).slice(0, 2);
    var keyring = keyringView(states);
    if (keyring !== null) return Object.assign({ available: false }, keyring);
    if (states[0] === "present" && states[1] === "present") return { tone: "ok", text: "Both keys are in your keyring" };
    return { tone: "warning", text: "Add the Client ID and the Client secret" };
}

// Whether Google refused the stored sign-in of a pair of RECORD.
function signInRefused(record) {
    return record !== null && record.pairs.some(function (p) {
        return p.lastError !== null && p.lastError.kind === "authorization-refused";
    });
}

// The `connection` step, the Google account, from the probe's PRESENCE and
// RECORD: not available until both keys are stored, Sign in while no
// sign-in is, Sign in again once Google refused it, else done, with Sign
// out.
function connectionValue(presence, record) {
    var states = presences(presence);
    var keyring = keyringView(states);
    if (keyring !== null) return Object.assign({ available: false }, keyring);
    if (states[0] !== "present" || states[1] !== "present")
        return { tone: "info", text: "Keys needed", available: false, hint: "Add the Client ID and the Client secret first" };
    if (states[2] !== "present") return { tone: "warning", text: "Not signed in", action: "signIn" };
    if (signInRefused(record)) return { tone: "danger", text: "Google did not accept the sign-in", action: "again" };
    return { tone: "ok", text: "Signed in", action: "signOut", hint: SIGN_OUT_HINT };
}
var SIGN_OUT_HINT = "Sign out stops the sync. Your files stay here and in Google Drive.";

// The `account` Details reading: the Google account signed in, by its
// address as the token names it, which the manifest draws as plain text
// while it needs nothing; a sign-in Google refused, or none, says where to
// sign in. Sign out is the `connection` step's.
function accountValue(presence, record) {
    var states = presences(presence);
    var keyring = keyringView(states);
    if (keyring !== null) return keyring;
    if (states[2] !== "present") return { tone: "info", text: "Not signed in", hint: "[Sign in on Settings](page:vgs.google-drive/Settings/connection)" };
    if (signInRefused(record)) return { tone: "danger", text: "Sign-in refused", hint: "[Sign in again on Settings](page:vgs.google-drive/Settings/connection)" };
    var user = presence.token.user;
    return { tone: "ok", text: user !== undefined && user.length <= ROW_TEXT_MAX ? user : "Signed in" };
}

function initializationValue(cloud, presence) {
    if (!cloud.twoWaySync) return { tone: "ok", text: "Two-way sync is off" };
    if (!pairListValid(cloud)) return { tone: "warning", text: "Folder pairs missing", available: false, hint: "Start the folder pair list again first" };
    if (cloud.pairs.length === 0) return { tone: "info", text: "Folder pair missing", available: false, hint: "Add a folder pair first" };
    if (cloud.pairs.some(function (p) { return p.state === "running"; }))
        return { tone: "info", text: "Something else is running", available: false, hint: "Wait until it is finished" };
    if (presence === null || presences(presence).some(function (p) { return p !== "present"; }))
        return { tone: "info", text: "Sign-in needed", available: false, hint: "Add the keys and sign in first" };
    var required = setupPairs(cloud);
    if (required.length > 0)
        return { tone: "warning", text: "Sync stopped", action: true, hint: ERROR_TEXT["initialization-required"],
            lines: required.slice(0, LINES_MAX).map(function (p) {
                var reason = p.initialization.reason;
                return cut(p.label + ": sync stopped. " + (hasOwn(INITIALIZATION_REASONS, reason) ? INITIALIZATION_REASONS[reason] : "The folders need setup again"), ROW_TEXT_MAX);
            }) };
    return { tone: "ok", text: "Ready" };
}

// Both raw runner records and published cloud values carry these fields.
// A single stopped pair goes straight to its setup; several use the TUI's
// chooser, which reads the current pair list again when it opens.
function setupPairs(cloud) {
    return cloud.twoWaySync ? cloud.pairs.filter(function (p) {
        return p.state !== "running" && p.initialization.state === "required";
    }) : [];
}

function setupAction(pairs) {
    return { label: "Set up two-way sync", tui: "initialize", args: pairs.length === 1 ? [pairs[0].id] : [] };
}

function stoppedFolders(pairs) {
    return Commons.TextList.listed(pairs.map(function (p) { return p.label; }));
}

function setupMessage(pairs) {
    return stoppedFolders(pairs) + (pairs.length === 1 ? " needs" : " need") + " setup for two-way sync.";
}

// The values the service publishes (the manifest's `status`): from the
// record, `sync`, the headline; `schedule`, the hourly units; `pairs`,
// the Settings rows; `pairList`, the repair of a list the runner cannot
// read; `firstPair`; `cloud`, the data the widget and the popover draw; and
// `lastSync`, the time of the last complete sync, or null to clear it.
// From the probe, the key list, its step, the sign-in step and the
// account. RECORD and PRESENCE are null until their first answer, which
// leaves their values out. HELD is the heldReason the runner last held the
// rename for, "" for none: while it holds, `sync` says why, with or
// without a record. HOME is the user's home folder, which a pair's
// folders are written from.
function statusValues(record, presence, problem, held, now, home) {
    var values = {};
    if (record !== null) {
        var cloud = cloudValue(record, problem);
        values.sync = syncValue(cloud, now);
        values.schedule = scheduleValue(record.units, cloud.pairs.length > 0);
        values.pairs = pairsValue(cloud, now, home);
        values.pairList = pairListValue(cloud);
        values.firstPair = firstPairValue(cloud, presence);
        values.initialization = initializationValue(cloud, presence);
        values.cloud = cloud;
        values.lastSync = cloud.lastSuccess;
    }
    if (presence !== null) {
        values.keys = keyItems(presence);
        values.cloudKeys = cloudKeysValue(presence);
        values.connection = connectionValue(presence, record);
        values.account = accountValue(presence, record);
    }
    if (record === null && problem !== "") values.sync = { tone: "danger", text: "Status unavailable", hint: problem };
    if (record !== null && problem !== "" && values.sync.hint === undefined) values.sync.hint = problem;
    if (held !== "") {
        if (!hasOwn(HELD_VIEW, held)) throw new Error("google-drive: held reason " + JSON.stringify(held) + " is not one of " + Object.keys(HELD_VIEW).join(", "));
        values.sync = Object.assign({}, HELD_VIEW[held]);
    }
    return values;
}

// The status keys whose value differs between PREVIOUS and NEXT, the
// values last published and those to publish: a key NEXT lacks and
// PREVIOUS holds is written as null, which clears it.
function changedKeys(previous, next) {
    var keys = Object.keys(next).filter(function (k) { return JSON.stringify(previous[k]) !== JSON.stringify(next[k]); });
    Object.keys(previous).forEach(function (k) {
        if (!hasOwn(next, k) && previous[k] !== null) keys.push(k);
    });
    return keys;
}

// A headline tone as the bar draws it.
var BAR_TONES = { ok: "calm", info: "calm", warning: "warning", danger: "danger" };

// The corner count's level for a bar TONE: a warning or danger icon counts
// at its own level, a calm one at the normal level.
function countLevel(tone) {
    return tone === "warning" || tone === "danger" ? tone : "normal";
}

// The bar widget: { hidden, icon, tone, spinning, badge, countLevel }, the
// headline's icon and tone (calm, warning or danger), badge the count of
// files that need the user as BarItem's `count` text, "" for none, at
// countLevel of that tone: a row that
// needs nothing never counts. The icon is hidden until a folder pair
// exists, so a bar that places it before setup shows nothing to act on, but
// not while the pair list cannot be read. CLOUD is the published value,
// undefined before the first.
function widgetView(cloud, now) {
    if (cloud === undefined || cloud === null || (cloud.pairs.length === 0 && pairListValid(cloud))) return { hidden: true, icon: "cloud", tone: "calm", spinning: false, badge: "", countLevel: "normal" };
    var head = headline(cloud, now);
    var tone = BAR_TONES[head.tone];
    return { hidden: false, icon: head.icon, tone: tone, spinning: cloud.state === "running", badge: cloud.needsYou > 0 ? String(cloud.needsYou) : "", countLevel: countLevel(tone) };
}

// The widget's tooltip: the headline as its title, then a list of detail
// lines: one per pair, its label and state, the files that need the user
// when the headline does not say so, and the last sync's time in the
// shell's wording (TIME_TEXT).
function widgetTooltip(cloud, now, timeText) {
    if (cloud === undefined || cloud === null) return { title: "Google Drive", details: [] };
    var head = headline(cloud, now);
    var lines = pairLines(cloud.pairs, now);
    if (cloud.needsYou > 0 && head.cause !== "needs-you") lines.push(needsLine(cloud.needsYou));
    if (cloud.lastSuccess !== null) lines.push("Last sync " + timeText(cloud.lastSuccess, now));
    return { title: "Google Drive: " + head.text, details: lines };
}

// The popover's header: { icon, tone, headline, meta }, the headline's
// icon, its tone as a Badge tone and its text, and the line under it: the
// last complete sync in the shell's wording (TIME_TEXT) and the count of
// folder pairs, or, while the sync stops, when it last synced. It names
// no file.
function panelHeader(cloud, now, timeText) {
    var head = headline(cloud, now);
    var stopped = head.tone === "danger";
    var meta = cloud.lastSuccess === null ? "Not synced yet" : (stopped ? "Last synced " : "Synced ") + timeText(cloud.lastSuccess, now);
    if (!stopped && cloud.pairs.length > 0) meta += " · " + (cloud.pairs.length === 1 ? "1 folder pair" : cloud.pairs.length + " folder pairs");
    var running = cloud.pairs.filter(function (p) { return p.state === "running"; });
    var mode = running.length === 0 ? (cloud.modePending ? "Saving your choice" : cloud.twoWaySync ? "Next sync: two-way" : "Next sync: newer files only")
        : running.some(function (p) { return p.operation === "initialize"; }) ? "Setting up two-way sync"
        : running.every(function (p) { return p.route === "copy"; }) ? "Copying newer files"
        : running.every(function (p) { return p.route === "two-way"; }) ? "Syncing both ways" : "Syncing";
    return { icon: head.icon, tone: badgeTone(head.tone), headline: head.text, meta: meta, mode: mode };
}

// What a problem reads as in the popover: a callout that says what
// happened and offers its one fix, an `action` { label, tui } that opens
// the plugin's own TUI or { label, tab } that opens that tab of the
// plugin's page, or null where the fix is the user's alone or the
// footer's Sync now. Panel draws any page reference as plain words because
// the bottom action already opens that page: each notice has at most one link.
var CALLOUTS = {
    "signed-out": { tone: "danger", text: "Google Drive is not signed in. Sign in to start the sync.", action: { label: "Sign in", tui: "connect" } },
    "sign-in-refused": { tone: "danger", text: "Google did not accept the sign-in. Sign in again to resume the sync.", action: { label: "Sign in again", tui: "connect" } },
    "keys-missing": { tone: "danger", text: "VGS needs both Google Cloud keys to sync. Add the Client ID and the Client secret, then sign in.", action: { label: "Add the keys", tab: "Settings/keys" } },
    "keyring-locked": { tone: "danger", text: "Your keyring is locked. Unlock it, then use Sync now.", action: null },
    "first-pair": { tone: "warning", text: "Hourly sync starts with the first pair.", action: { label: "Add a folder pair", tui: "add-pair" } },
    "not-set-up": { tone: "warning", text: SCHEDULE_HINTS.failed, action: { label: "Set up again", tui: "setup" } },
    stale: { tone: "warning", text: SCHEDULE_HINTS.stale, action: { label: "Open Settings", tab: "Settings/schedule" } }
};
// A failed sync's fix by its error kind, where one place holds it.
var FAILED_ACTIONS = {
    "source-missing": { label: "Check the folder pairs", tab: "Settings" },
    "rclone-missing": { label: "Install rclone", tab: "Settings/Attention" },
    "deletion-limit": { label: "Review the folder pairs", tab: "Settings" },
    "bisync-recovery-required": { label: "Open Settings", tab: "Settings/initialization" },
    "baseline-evidence-unreadable": { label: "Open Settings", tab: "Settings/initialization" }
};
// The error kinds a sign-in or a key answers.
var SIGN_IN_KINDS = ["authorization-refused", "credential-absent", "credential-locked"];

// renderStatus ranks states separately from errors. Select the newest
// matching pair before publication drops timestamps. A list failure has
// no pair. Notices also count the standing failure of a running pair.
function causeError(record, cause, standing) {
    var newest = null;
    for (var pair of record.pairs) {
        var error = pair.lastError;
        if (error === null) continue;
        if (pair.state !== cause && !(standing && pair.state === "running"
            && SIGN_IN_KINDS.indexOf(error.kind) === -1
            && error.kind !== "offline" && error.kind !== "initialization-required")) continue;
        if (newest === null || String(error.at).localeCompare(String(newest.at)) > 0) newest = error;
    }
    return newest === null ? record.lastError : newest;
}

// The same stopped pair as the callout, before publication drops the
// attempt time. A later status write alone does not change the request.
function deletionStop(record) {
    if (record === null || record.state !== "error" || record.paused || !record.twoWaySync || record.copyModeMigration) return null;
    var error = causeError(record, dangerCause(record) || record.state);
    if (error === null || error.kind !== "deletion-limit" || error.operation !== "two-way" || !isText(error.at) || !isTime(error.at)) return null;
    var pair = record.pairs.find(function (p) { return p.lastError === error; });
    if (pair === undefined || pair.state !== "error" || pair.route !== "two-way" || pair.operation !== "two-way"
        || pair.initialization.state !== "ready" || !/^[a-z0-9][a-z0-9-]{0,31}$/.test(pair.id)) return null;
    return { id: pair.id, key: JSON.stringify([pair.id, pair.label, pair.local, pair.remote, error]) };
}

// The runner's deletionSummary gives totals and up to four samples of
// each kind per side. The digest covers the full list shown in the terminal.
var DELETION_PROBLEMS = {
    "not-stopped": "This pair is no longer stopped at the deletion limit. Check the current sync state.",
    paused: "This pair is paused. Resume it before checking the list again.",
    binding: "VGS could not verify the account or folders. Check the sign-in and both folders.",
    credentials: "VGS could not read the keys or sign-in. Check your keyring and Google account.",
    changed: "The list changed. Check both folders before reviewing the list again.",
    incomplete: "VGS could not verify the whole list of removals. Compare both folders before trying again.",
    ambiguous: "VGS could not identify every file. Check for duplicate or unclear names in both folders.",
    "all-files": "This sync would remove every file in a folder. Restore the files you want to keep before retrying.",
    "preview-failed": "VGS could not check the removals. Check your connection and access to both folders.",
    busy: "Another sync or setup holds this pair. Wait for it to finish before checking the list again."
};

function deletionAnswer(id, ok, output, line) {
    var incomplete = { problem: DELETION_PROBLEMS.incomplete };
    if (!ok) {
        var refusal = /^deletion-preview exit=(?:1|75) google-drive: refused: allow=([a-z-]+)$/.exec(line);
        return { problem: refusal !== null && hasOwn(DELETION_PROBLEMS, refusal[1])
            ? DELETION_PROBLEMS[refusal[1]] : DELETION_PROBLEMS["preview-failed"] };
    }
    if (!isText(output)) return incomplete;
    var plan;
    try { plan = JSON.parse(output); }
    catch (e) { return incomplete; }
    if (!isObject(plan) || Object.keys(plan).length !== 3 || plan.pair !== id || !isText(plan.digest)
        || !/^[0-9a-f]{64}$/.test(plan.digest) || !Array.isArray(plan.sides) || plan.sides.length === 0
        || JSON.stringify(plan) + "\n" !== output) return incomplete;
    var previous = "";
    for (var side of plan.sides) {
        if (!isObject(side) || Object.keys(side).length !== 5 || (side.side !== "local" && side.side !== "drive")
            || side.side <= previous || !Number.isSafeInteger(side.count) || !Number.isSafeInteger(side.folderCount)
            || side.folderCount < 1 || side.folderCount > side.count || !Array.isArray(side.files)
            || side.files.length !== Math.min(4, side.count) || !side.files.every(deletionName)
            || !Array.isArray(side.folders) || side.folders.length !== Math.min(4, side.folderCount)) return incomplete;
        var remaining = side.count;
        for (var folder of side.folders) {
            if (!isObject(folder) || Object.keys(folder).length !== 2 || !Number.isSafeInteger(folder.count) || folder.count < 1
                || (folder.path !== "." && !deletionName(folder.path))) return incomplete;
            remaining -= folder.count;
        }
        var omitted = side.folderCount - side.folders.length;
        if (remaining < omitted || (omitted === 0 && remaining !== 0)) return incomplete;
        previous = side.side;
    }
    return { sides: plan.sides, action: { label: "Allow once", tui: "allow-once", args: [id, plan.digest] } };
}

function deletionName(name) {
    return isText(name) && name.trim() === name && Array.from(name).length <= 96 && !NOT_PRINTABLE.test(name)
        && !/[\u200b-\u200f\u202a-\u202e\u2060-\u206f\ufeff\ufffd]/.test(name)
        && !name.split("/").some(function (part) { return part === "" || part === "." || part === ".."; });
}

// The panel draws these lines as plain text. The compact status can omit
// all samples, but the omitted counts and action still cover every file.
function deletionLines(side) {
    var lines = side.folders.map(function (folder) {
        return (folder.path === "." ? "Top folder" : folder.path) + " (" + folder.count + ")";
    });
    var folders = side.folderCount - side.folders.length;
    if (folders > 0) lines.push(folders + (folders === 1 ? " more folder" : " more folders"));
    lines = lines.concat(side.files);
    var files = side.count - side.files.length;
    if (files > 0) lines.push(files + (files === 1 ? " more file" : " more files"));
    return lines.join("\n");
}

// PluginLogic.statusWrite limits the whole snapshot to 64 KiB. Keep the
// counts and the original digest when other status leaves less room.
function publishDeletion(values, answer) {
    values.cloud.deletion = answer;
    if (answer.sides && Commons.SettingValues.utf8Bytes(JSON.stringify(values)) > 65536) {
        values.cloud.deletion = { action: answer.action, sides: answer.sides.map(function (side) {
            return { side: side.side, count: side.count, folderCount: side.folderCount, folders: [], files: [] };
        }) };
    }
}

function signInCallout(error) {
    if (error !== null && error.kind === "credential-locked") return CALLOUTS["keyring-locked"];
    if (error !== null && error.kind === "credential-absent") return CALLOUTS[error.account === "token" ? "signed-out" : "keys-missing"];
    return CALLOUTS["sign-in-refused"];
}

// How the core file route's end REPLY, the answer a review row's open
// receives, reads in the popover: `opened`, `gone` for the route's
// `reason=missing`, else `failed`.
function openFileEnd(reply) {
    if (reply === "ok") return "opened";
    return /^refused: file=.* reason=missing$/.test(reply) ? "gone" : "failed";
}

// The panel's direct replies come from IpcRegistry, TuiRunner and
// Plugins.openSettingsPage. The reply can contain a path or an exception.
function panelProblem(operation, reply) {
    if (reply === "ok") return "";
    if (operation === "file" || operation === "folder") {
        var folder = operation === "folder";
        if (reply === "refused: tui=core/edit reason=busy-other") return "Another file is open in the editor. Close it, then open this file again.";
        if (/^refused: file=.* reason=unreadable$/.test(reply))
            return folder ? "VGS could not read the folder. Check that you can open it in your file manager." : "VGS could not read the file. Check that you can open it in your file manager.";
        if (/^refused: file=.* reason=not-a-folder$/.test(reply)) return "VGS could not find a folder there. Check whether it was moved or renamed.";
        if (/^refused: file=.* reason=not-a-file$/.test(reply)) return "This path no longer points to a file. Check the folder for the file's new name.";
        if (/^refused: file=.* reason=program$/.test(reply)) return "VGS cannot open this file because it is a program. Check it in your file manager.";
        if (reply.indexOf("refused: edit=") === 0)
            return folder ? "VGS refused the folder path. Check the path in your file manager." : "VGS refused the file path. Check the folder and open the file there.";
        return folder ? "VGS could not open the folder. Check it in your file manager." : "VGS could not open the file. Check it in your file manager.";
    }
    if (operation === "settings") {
        if (reply === "refused: manager=none") return "Google Drive settings could not open because Settings is disabled. Enable it and try again.";
        if (reply === "refused: page-open=unsaved") return "Google Drive settings did not open because your changes could not be saved. Check your edits and try again.";
        if (reply === "refused: page-open=cancelled") return "Opening Google Drive settings was cancelled. Finish editing, then try again.";
        if (reply === "refused: screen=none") return "VGS could not find a display for Settings. Check your display and try again.";
        if (reply.indexOf("unknown: ") === 0) return "Google Drive settings are no longer available. Check that Google Drive is enabled and try again.";
        return "VGS could not show Google Drive settings. Open Settings and select Google Drive.";
    }
    if (operation === "window") {
        if (/^refused: tui=\S+ reason=busy$/.test(reply)) return "This step is already open. Finish it there before trying again.";
        if (/^refused: tui=\S+ reason=busy-other$/.test(reply)) return "Another request is open for this step. Close it, then try again.";
        if (/^refused: tui=\S+ reason=(launcher-missing|disabled|undeclared|args)$/.test(reply)) return Commons.Reply.line(reply);
        return "VGS could not open the window for this step. The cause is unknown. Try the action again.";
    }
    var request = operation === "sync" ? "start" : operation;
    if (reply === "unknown: " + operation) return PROBLEM_TEXT[request] + " The service did not accept the request. Reopen Google Drive and try again.";
    return problemText(request, reply);
}

// REVISIT(D175): Independent tasks could need separate setup actions.
// The first pair needs the keys and the sign-in in that order. The
// runner can report no pairs before the keyring has answered.
function firstPairCallout(values) {
    if (values.cloudKeys === undefined || values.connection === undefined) return null;
    if (values.cloudKeys.available === false) return { tone: "warning", text: values.cloudKeys.hint, action: null };
    if (values.cloudKeys.tone !== "ok") return { tone: "warning", text: "Google Drive needs your Client ID and Client secret.", action: CALLOUTS["keys-missing"].action };
    if (values.connection.available === false) return { tone: "warning", text: values.connection.hint, action: null };
    if (values.connection.action === "signIn") return { tone: "warning", text: "Choose the Google account to sync.", action: CALLOUTS["signed-out"].action };
    if (values.connection.action === "again") return CALLOUTS["sign-in-refused"];
    return values.firstPair?.action === true ? CALLOUTS["first-pair"] : null;
}

// The popover's problem callout for CLOUD, or null: a sign-in, a key or
// the keyring, a failed sync, an offline sync, or hourly units absent
// beside a folder pair or out of date. It takes the place of the error
// lines under the headline.
function problemCallout(cloud, now, values) {
    var head = headline(cloud, now);
    if (head.cause === "authorization-required" || head.cause === "error") {
        var error = cloud.lastError;
        var kind = error === null ? "" : error.kind;
        if (head.cause === "authorization-required" || SIGN_IN_KINDS.indexOf(kind) !== -1) return signInCallout(error);
        if (kind === "pairs-invalid")
            return { tone: "danger", text: pairListResetHint(error), action: { label: "Start the list again", tui: "reset-pairs" } };
        return { tone: "danger", text: errorText(error, true), action: hasOwn(FAILED_ACTIONS, kind) ? FAILED_ACTIONS[kind] : null };
    }
    if (head.cause === "initialization-required") {
        var required = setupPairs(cloud);
        return { tone: "warning", text: referenceLiteral(setupMessage(required)), action: setupAction(required) };
    }
    if (head.cause === "no-pairs" && values !== undefined) return firstPairCallout(values);
    if (head.cause === "not-set-up") return CALLOUTS["not-set-up"];
    if (cloud.state === "offline") return { tone: "warning", text: errorText(cloud.lastError, true), action: null };
    if (cloud.units === "stale") return CALLOUTS.stale;
    return null;
}

// The popover's content under its header: text for a pause or an
// incomplete sync, otherwise every folder pair while in sync.
var PAUSED_BODY = "Nothing is synced until you choose Resume.";
var STATE_BODY = {
    "out-of-date": "The last successful sync is out of date. Press Sync now.",
    "not-synced": "No sync has finished yet. Choose Sync now."
};
function panelContent(cloud, now) {
    var head = headline(cloud, now);
    if (cloud.paused) return { kind: "text", text: (head.cause === "paused" ? "" : "Paused. ") + PAUSED_BODY };
    if (cloud.conflictCount > 0 || problemCallout(cloud, now) !== null || cloud.state !== "idle") return { kind: "text", text: "" };
    var view = stateView(cloud.state, cloud.staleAfter, now);
    if (view === OUT_OF_DATE) return { kind: "text", text: STATE_BODY["out-of-date"] };
    if (view === NOT_SYNCED) return { kind: "text", text: STATE_BODY["not-synced"] };
    return { kind: "pairs", pairs: cloud.pairs };
}

// The CONFLICT_TEXT key of a published CONFLICT other than a file not
// copied: a change on both sides by whether VGS kept the copy that was
// here, a doubled name by whether the user owns a copy and else whether
// the record names the owner.
function conflictVariant(conflict) {
    if (conflict.kind === "local-recovery") {
        if (conflict.copyFolder === undefined) return "local-recovery-expired";
        return (conflict.operation === "exports" ? "exports-recovery-" : conflict.operation === "initialize" ? "initialize-recovery-" : "local-recovery-") + conflict.outcome;
    }
    if (conflict.kind === "shortcut-copy" && conflict.operation === "two-way") return "two-way-shortcut-copy";
    if (conflict.operation === "two-way") {
        if (conflict.kind === "removed-on-drive" && conflict.copyFolder === undefined) return "two-way-removed-on-drive-expired";
        if (conflict.kind === "both-changed") return "two-way-both-changed-" + conflict.recovery;
        if (["removed-locally", "removed-on-drive", "renamed"].indexOf(conflict.kind) !== -1) return "two-way-" + conflict.kind;
    }
    if (conflict.kind === "both-changed") return conflict.copyFolder !== undefined ? "both-changed-kept" : "both-changed";
    if (DUPLICATE_KINDS.indexOf(conflict.kind) === -1 || conflict.mine) return conflict.kind;
    return conflict.kind + (conflict.owner !== undefined ? "-shared" : "-unowned");
}

// The popover's row explains what happened and names the owner.
function noteText(note, count, what) {
    var one = count === 1;
    var owner = note.owners.length === 1 ? note.owners[0] : "";
    var text;
    switch (note.kind) {
    case "taken-out":
        text = what + (one ? " is" : " are") + " now in " + (owner !== "" ? owner + "'s Google Drive" : "their owners' Google Drives") + ", not in your trash.";
        break;
    case "refused":
        text = "Google did not let you remove " + what + ", so " + (one ? "it is" : "they are") + " back on this computer."
            + " If you still want " + (one ? "it" : "them") + " removed, ask the owner for help.";
        break;
    case "view-only":
        text = "Google does not let you change " + what + ". " + (one ? "The Google Drive version is" : "The Google Drive versions are") + " here now. VGS keeps your version"
            + (one ? "" : "s") + " for 30 days.";
        break;
    case "waiting":
        text = "Google asked VGS to wait. Check " + what + " before retrying.";
        if (note.unverified !== undefined) text += " " + errorText({ kind: "removal-unverified", detail: note.unverified });
        break;
    default:
        throw new Error("google-drive: note " + JSON.stringify(note.kind) + " is not one of " + NOTE_KINDS.join(", "));
    }
    return text.charAt(0).toUpperCase() + text.slice(1);
}

function noteCount(count, folders) {
    return count + (folders ? " items" : " files");
}

// A note's notification: its one file by name, or how many in which pair.
var NOTE_TITLES = {
    "taken-out": ["Removed from the shared folder", " removed from the shared folder"],
    refused: ["Google refused a removal", " could not be removed"],
    "view-only": ["You can only view a file", " are view-only for you"]
};
// Leave room for the result on the toast. The row names the whole file.
var NOTE_NAME_MAX = 18;
function noticeFile(path) {
    if (!isText(path)) return "a file";
    var name = path.slice(path.lastIndexOf("/") + 1);
    return name.length > NOTE_NAME_MAX ? "a file" : "\u201c" + referenceLiteral(name) + "\u201d";
}

function noteNotice(note) {
    var count = note.paths.length, many = noteCount(count, note.folders === true);
    var one = count === 1;
    var what = one ? noticeFile(note.path) : many + " in " + referenceLiteral(note.pairLabel);
    var message;
    switch (note.kind) {
    case "taken-out":
        message = "Not in your trash: " + what + (one ? " stays in its owner's Google Drive." : " stay in their owners' Google Drives.");
        break;
    case "refused":
        message = (what === "a file" ? "A file" : what) + (one ? " is" : " are") + " back on this computer. If you still want " + (one ? "it" : "them") + " removed, ask the owner for help.";
        break;
    case "view-only":
        message = "Google's " + (one ? "version" : "versions") + " of " + what + (one ? " is" : " are") + " here now. VGS keeps yours for 30 days.";
        break;
    }
    return { title: count === 1 ? NOTE_TITLES[note.kind][0] : many + NOTE_TITLES[note.kind][1],
        message: message, tone: "info" };
}

// A row's place: its folder pair's name, then each folder of its path, or
// for a note of several files the first of their names.
function placeOf(conflict) {
    if (conflict.count > 1) {
        var names = conflict.paths.map(function (p) { return p.slice(p.lastIndexOf("/") + 1); });
        var rest = conflict.count - names.length;
        return conflict.pairLabel + PLACE_MARK + Commons.TextList.listed(rest > 0 ? names.concat([rest + " more"]) : names);
    }
    var at = conflict.path.lastIndexOf("/");
    return [conflict.pairLabel].concat(at <= 0 ? [] : conflict.path.slice(0, at).split("/")).join(PLACE_MARK);
}

// One conflict's row in the popover: { name, file, place, detail, info,
// icon, needs, action }, its file's name, the file its name opens, the
// published `localPath`, or null while the file is not on this computer,
// its place (placeOf), its one line (conflictVariant, or for a file not
// copied the line of its reason), why a limit that line states holds
// (CONFLICT_INFO, "" for none), its mark, the published `needs`, and its
// action, or null: { kind: "folder", label, folder }, Show older copy,
// which opens the folder of the copy VGS kept, on a row that needs the
// user and has a local action; { kind: "dismiss", label, key }, Dismiss,
// on every row that needs nothing, which hides it until its record
// changes. A row that needs the user has no Dismiss, since its fix is
// still the user's. The popover wraps each line, so none is cut.
function conflictRow(conflict) {
    var variant = conflict.kind === "unreadable-on-drive" ? "" : conflictVariant(conflict);
    var note = NOTE_KINDS.indexOf(conflict.kind) !== -1;
    var what = variant === "" ? conflict.why : note ? noteText(conflict, conflict.count, conflict.count === 1 ? (conflict.folders ? "this folder" : "this file") : "these " + noteCount(conflict.count, conflict.folders))
        : CONFLICT_TEXT[variant]
        .replace("{to}", function () { return conflict.to; })
        .replace("{owner}", function () { return conflict.owner; });
    var needs = conflict.needs === "you";
    var folder = conflict.kind === "conflict-unresolved" && conflict.localPath !== undefined ? dirname(conflict.localPath) : conflict.copyFolder;
    var folderAction = folder === undefined ? null : { kind: "folder", label: conflict.kind === "conflict-unresolved" ? "Open both versions"
        : conflict.operation === undefined || conflict.operation === "copy" ? "Show older copy" : "Open kept copy", folder: folder };
    var action = !needs ? { kind: "dismiss", label: "Dismiss", key: conflict.key }
        : conflict.localAction ? folderAction : null;
    // Completed removals have no active file, and a rename opens its
    // destination, never the retired source. Copy history keeps its path.
    var file = conflict.localPath !== undefined && conflict.kind !== "shortcut-copy" ? conflict.localPath : null;
    if (conflict.operation === "two-way") {
        if (conflict.kind === "removed-locally") file = null;
        if (conflict.kind === "removed-on-drive") file = conflict.storedPath === undefined ? null : conflict.storedPath;
        if (conflict.kind === "renamed" && file !== null) file = file.slice(0, file.length - conflict.path.length) + conflict.to;
    }
    if (conflict.kind === "local-recovery") file = conflict.storedPath === undefined ? null : conflict.storedPath;
    var name = note && conflict.count > 1 ? noteCount(conflict.count, conflict.folders) : conflict.path.slice(conflict.path.lastIndexOf("/") + 1);
    // Panel draws linked names with LinkText and opens the original file path.
    return { name: file === null ? name : referenceLiteral(name), file: file, place: placeOf(conflict), detail: what, info: hasOwn(CONFLICT_INFO, variant) ? CONFLICT_INFO[variant] : "",
        icon: needs ? NEEDS_ICON : hasOwn(NOTE_ICONS, conflict.kind) ? NOTE_ICONS[conflict.kind] : NOTE_ICON, needs: conflict.needs, action: action,
        variant: variant, operation: conflict.operation, outcome: conflict.outcome, recovery: conflict.recovery,
        recoveryAction: !needs && conflict.operation !== undefined && conflict.operation !== "copy" ? folderAction : null };
}

// The label of the opened list's one action over the rows that need no
// action: Dismiss all, which hides every one of them, the ones the list
// leaves out included (bin/google-drive dismiss-all).
var DISMISS_ALL = "Dismiss all";

// The popover's review: { needs, notes, notesLine, moreNeeds, moreNotes },
// the rows that need the user and the rows that need no action, each in
// the published order; the line the rows that need no action fold into,
// "" with none; and the line that counts each part's rows the published
// list leaves out (cloudValue's cap), "" when it holds them all. The
// counts are the record's less its dismissed rows, not the list's.
function reviewView(cloud) {
    var rows = cloud.conflicts.map(conflictRow);
    var needs = rows.filter(function (r) { return r.needs === "you"; });
    var notes = rows.filter(function (r) { return r.needs !== "you"; });
    var noteCount = cloud.conflictCount - cloud.needsYou;
    var needsRest = cloud.needsYou - needs.length, notesRest = noteCount - notes.length;
    return {
        needs: needs,
        notes: notes,
        notesLine: noteCount === 0 ? "" : (noteCount === 1 ? "1 file needs no action" : noteCount + " files need no action"),
        moreNeeds: needsRest <= 0 ? "" : needsRest === 1 ? "1 more file needs you" : needsRest + " more files need you",
        moreNotes: notesRest <= 0 ? "" : notesRest === 1 ? "1 more file needs no action" : notesRest + " more files need no action"
    };
}

// Whether a run would copy PAIR: not paused, and not waiting for a key or
// a sign-in only the user can add. A locked keyring is not one: the run
// reads the keyring again, so Sync now stays the way to retry after an
// unlock.
function pairCanSync(pair) {
    if (pair.state === "paused") return false;
    if (pair.state === "initialization-required") return false;
    if (pair.route === "two-way" && pair.initialization.state === "required") return false;
    return pair.state !== "authorization-required" || (pair.lastError !== null && pair.lastError.kind === "credential-locked");
}

// Why Sync now cannot start while the footer shows.
var SYNC_REASONS = {
    paused: "Sync is paused. Choose Resume.",
    running: "Wait until the sync that runs now ends",
    mode: "Wait until VGS has saved your choice"
};

// The popover's footer for CLOUD, undefined before the first value:
// { shown, pause, sync }. It shows only while a sync can run: a folder
// pair exists, its hourly units are there to start the sync, and the sync
// is paused, which Resume ends, or a folder pair can sync (pairCanSync).
// `pause` is Pause, or Resume while paused; `sync` is Sync now, with the
// reason it cannot start now, "" when it can: a pause or a running sync.
function footerView(cloud) {
    var shown = cloud !== undefined && cloud !== null && cloud.pairs.length > 0 && cloud.units !== "absent" && (cloud.paused || cloud.pairs.some(pairCanSync));
    if (!shown) return { shown: false, pause: null, sync: null };
    return {
        shown: true,
        pause: cloud.paused ? { text: "Resume", icon: "play", action: "resume" } : { text: "Pause", icon: "pause", action: "pause" },
        sync: { text: "Sync now", icon: "refresh-cw", action: "sync", reason: cloud.paused ? SYNC_REASONS.paused : cloud.state === "running" ? SYNC_REASONS.running : cloud.modePending ? SYNC_REASONS.mode : "" }
    };
}

// The notification RECORD asks for while it needs the user, or null:
// { title, message, tone, action? }. A setup action has the same TUI and
// argv as the callout. The core caps notification messages at 600 chars;
// the popover and the step's lines retain the complete stopped-folder list.
function notification(record) {
    if (record.attention === null) return null;
    var reasons = record.attention.reasons;
    // The runner names a note only once the standing reasons were notified.
    if (reasons.indexOf("files") !== -1) {
        var note = record.conflicts.find(function (c) { return c.key === record.attention.key; });
        return note === undefined ? null : noteNotice(note);
    }
    if (reasons.indexOf("error") !== -1) {
        var error = causeError(record, "error", true);
        return { title: "Google Drive sync failed", message: errorText(error, true, true), tone: "danger" };
    }
    // The connection step publishes the refusal to the core.
    if (reasons.indexOf("authorization-required") !== -1) return null;
    if (reasons.indexOf("initialization-required") !== -1) {
        var required = setupPairs(record);
        var message = setupMessage(required);
        if (message.length > 600) {
            var names = [], remaining = required.length;
            for (var pair of required) {
                if ((names.concat([pair.label]).join(", ")).length > 350) break;
                names.push(pair.label);
                remaining--;
            }
            message = Commons.TextList.listed(names.concat([remaining + " more folders"])) + " need setup for two-way sync.";
        }
        return { title: "Google Drive sync stopped", message: referenceLiteral(message), tone: "warning", action: setupAction(required) };
    }
    if (reasons.indexOf("conflicts") !== -1)
        return { title: "Google Drive needs you", message: needsLine(record.needsYou) + ". " + NEEDS_HINT, tone: "warning" };
    if (reasons.indexOf("units-stale") !== -1)
        return { title: "Google Drive needs setup", message: "The hourly sync is out of date. [Set it up again on the Google Drive page](page:vgs.google-drive/Settings/schedule).", tone: "warning" };
    return null;
}

// The epoch milliseconds at which RECORD's idle data turns old, after NOW,
// or null: the service republishes then, since nothing else changes.
function nextStale(record, now) {
    var times = [record.staleAfter].concat(record.pairs.map(function (p) { return p.staleAfter; }))
        .map(msOf).filter(function (t) { return t !== null && t > now; });
    return times.length === 0 ? null : Math.min.apply(null, times);
}
