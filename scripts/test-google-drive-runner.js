#!/usr/bin/env node
// The Google Drive runner, shell/plugins/vgs.google-drive/bin/google-drive, end to
// end against rclone's `local` backend. Existing copy cases explicitly select
// Off; the two-way table runs real bisync after the production initializer.
// A failed preview keeps rclone diagnostics off the setup screen. A busy
// initializer reports its diagnostic on stderr, while run keeps its receipt.
// No fixture fabricates rclone history. A Drive-side add and change reach
// the mirror after one run; a local edit since the last download keeps
// both versions and reads `both-changed`; a Drive deletion keeps the file and
// reads `removed-on-drive`; a rename reads `renamed` where the backend has
// object ids; a run during another is `busy` and starts no second copy; a
// TERM stop-post settles an unfinished run without a new failure and the
// next run resumes; a SIGKILL interruption still fails; pause persists across processes
// and a paused run copies nothing; an edit saved as a copy ends is kept as
// `both-changed` by the next run; offline and authorization failures keep
// the last success; a keyring locked while logind reads no login session
// open shows nothing and owes one pass, which the first status in a
// session starts, while a locked keyring inside a session or with no
// reading needs a sign-in; a download that ran to its end past a file Drive could
// not open ends synced with that file and a doubled name to review and
// keeps that file's baseline, while a network cause in the same lines, an
// error that names no file and a fatal exit stay a failure; a doubled
// name is identical or different, and the account's own or not, from one
// read-only listing of its folder that runs only when the copy met a
// doubled name; each review record needs the user or nothing, and only
// the ones that need the user ask for attention or change its key; the
// earlier doubled-name record is dropped on the first invocation, and a
// notified status record stays notified across the key's change; the
// exclusions; pair validation; install, start, probe
// and status; the first pair-add installs the units, a failed install
// keeps the pair, and each pair publishes its local folder; the probe names a token's account; authorize stores the
// token Google's consent returns through secret-tool's stdin as the
// account's one item, named for the account Drive's about read returns,
// with the access token on curl's stdin; sign-out clears one direction;
// attention-seen keeps a notified key across renders until the key
// changes or a settled record needs nothing; two failing pairs keep one
// key through a run; the rename from the plugin's previous name holds
// while a sync of the old units runs, with an hourly timer enabled
// throughout, moves the directories, the units and the keyring items with
// the token's account in one invocation, keeps the setup log a TUI holds
// open in place, holds the keyring step alone while the keyring is locked
// with the held items read as locked, keeps a concurrent invocation
// waiting until it ends, and changes nothing a second time;
// a file whose trash Google refuses leaves the shared folder or comes back,
// under each condition on its own, through a rate limit, a failed copy
// back, a kill and the repeat limit, and so do folders and moves; a refused
// conflict goes over as an update, a view-only file takes the Drive's
// version, and a folder that takes no file names it; a pair the build
// before stopped comes out by itself; each run gives one note and one
// notice for each of these; setup makes one-sided folders, follows no
// listing order and ends with a normal run; a shared folder's shortcut is
// named; and no credential value reaches an argv, a log line, a unit or
// the status record.
//
// Every case runs in its own scratch home and runtime directory with a PATH
// of stand-ins: `secret-tool` keeps items as files under the case's stub
// directory, `systemctl` records its calls, `curl` records its argv and
// stdin and answers for Google from the fixture Drive, and `rclone` records its argv and
// RCLONE_* environment, swaps the drive remote for the local backend
// rooted at the case's fixture Drive and runs the host's rclone, except
// for `authorize`, which it answers itself with a fixture token, so no
// browser opens and no consent leaves the machine. Only the login case
// stands in `loginctl`, which answers the user's logind State from the
// case's stub directory; every other case has none.
// No case reaches the user's keyring, systemd manager, logind, rclone
// config or network.
//
// The controls at the end edit a copy of the runner, one rule at a time,
// and require the case that rule serves to fail on the copy.
// loads: shell/plugins/vgs.google-drive/tui/allow-once.sh -- the attended cases resolve the public script from the plugin directory
"use strict";
const assert = require("node:assert/strict");
const childProcess = require("node:child_process");
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");
const { load } = require("../bin/lib/qml-library.js");

const RUNNER = path.join(__dirname, "..", "shell", "plugins", "vgs.google-drive", "bin", "google-drive");
// The runner's rclone remote, as every Drive path in its argv names it.
const REMOTE_PREFIX = "vgsdrive:";

function which(command) {
    for (const dir of String(process.env.PATH || "").split(path.delimiter)) {
        const candidate = path.join(dir, command);
        try {
            fs.accessSync(candidate, fs.constants.X_OK);
            if (fs.statSync(candidate).isFile()) return fs.realpathSync(candidate);
        } catch (_e) {
            // Keep looking.
        }
    }
    return null;
}

const HOST = {};
for (const tool of ["rclone", "flock", "bash", "mkfifo", "script"]) {
    HOST[tool] = which(tool);
    if (HOST[tool] === null) {
        console.log("test-google-drive-runner: unavailable: " + tool + "=missing");
        process.exit(77);
    }
}
// A read-only folder makes rclone's delete fail, which root passes over.
if (process.getuid() === 0) {
    console.log("test-google-drive-runner: unavailable: euid=0");
    process.exit(77);
}

const scratch = fs.mkdtempSync(path.join(os.tmpdir(), "test-google-drive-runner-"));
process.on("exit", () => fs.rmSync(scratch, { recursive: true, force: true }));

const SECRETS = {
    "client-id": "fake-client-7f3a",
    "client-secret": "fake-secret-91c2",
    "token": "{\"access_token\":\"fake-access-55aa\",\"token_type\":\"Bearer\",\"refresh_token\":\"fake-refresh-d81e\",\"expiry\":\"2026-01-01T00:00:00Z\"}"
};
// The token the rclone stand-in's `authorize` prints, as rclone v1.75.1
// prints one: its JSON on one line between the paste lines. Its refresh
// token holds a quote, a space and a percent sign, which reach the store
// byte for byte and no argv.
const CONSENT_REFRESH = "fake-consent-refresh-f00d \\\"50% off\\\"";
const CONSENT_TOKEN = "{\"access_token\":\"fake-consent-access-c0de\",\"token_type\":\"Bearer\",\"refresh_token\":\"" + CONSENT_REFRESH + "\",\"expiry\":\"2026-10-10T13:00:00Z\"}";
const CONSENT_VALUES = ["fake-consent-access-c0de", CONSENT_REFRESH];
// The address the curl stand-in's about read answers with.
const ACCOUNT = "someone@example.com";
const ABOUT_URL = "https://www.googleapis.com/drive/v3/about?fields=user(emailAddress)";
const TOKEN_URL = "https://oauth2.googleapis.com/token";
const FILES_URL = "https://www.googleapis.com/drive/v3/files/";
// The access token the curl stand-in's token endpoint answers with, and the
// account that owns the files of others.
const FRESH_ACCESS = "fake-fresh-access-3b7e";
const THEIRS = "other@example.com";
// Text every log, record and unit of every case is checked against.
const SEEN = [];

// rclone v1.75.1's own lines: the first from a drive remote with a fake
// token under `unshare -rn` (no network), the second from an empty token.
const OFFLINE_LINE = "2026/10/10 11:53:47 CRITICAL: Failed to create file system for \"vgsdrive:Docs\": couldn't find root directory ID: Get \"https://www.googleapis.com/drive/v3/files/root?alt=json&fields=id&prettyPrint=false&supportsAllDrives=true\": couldn't fetch token: Post \"https://oauth2.googleapis.com/token\": dial tcp [2607:f8b0:400e:c0d::5f]:443: connect: cannot assign requested address";
// The reason rclone v1.75.1 gave for a Drive shortcut whose target is gone.
const DANGLING_REASON = "failed to open source object: can't read dangling shortcut";
// OFFLINE_LINE's cause as the reason of one file's error: the file form is
// rclone's, the pairing with this cause is composed here.
const OFFLINE_REASON = OFFLINE_LINE.slice(OFFLINE_LINE.indexOf("couldn't fetch token"));
const AUTH_LINE = "2026/10/10 11:53:57 CRITICAL: Failed to create file system for \"vgsdrive:Docs\": drive: failed when making oauth client: failed to create oauth client: empty token found - please run \"rclone config reconnect vgsdrive{XLZpn}:\"";

// The plugin's judge of the status record, which every case's record meets.
const Logic = load(path.join(__dirname, "..", "shell", "plugins", "vgs.google-drive", "GoogleDriveLogic.js"),
    { "qs.Commons 1.0": { TextList: load(path.join(__dirname, "..", "shell", "Commons", "TextList.js")) } });

// ------------------------------------------------------------ the world

function write(file, text, mode) {
    fs.mkdirSync(path.dirname(file), { recursive: true });
    fs.writeFileSync(file, text, { mode: mode || 0o644 });
}

function read(file) {
    return fs.readFileSync(file, "utf8");
}

let worlds = 0;
// A fresh home, runtime directory, stand-ins and fixture Drive.
function world(options) {
    const opts = Object.assign({ secrets: Object.keys(SECRETS), ids: false, user: null, twoWaySync: false }, options || {});
    const root = path.join(scratch, "w" + (worlds += 1));
    const w = {
        root,
        home: path.join(root, "home"),
        run: path.join(root, "run"),
        stub: path.join(root, "stub"),
        bin: path.join(root, "bin"),
        drive: opts.drive || path.join(root, "drive"),
        second: path.join(root, "second-folder")
    };
    for (const dir of [w.home, w.stub, w.bin, w.drive, w.second, path.join(w.stub, "secrets"), path.join(w.stub, "old-secrets")]) fs.mkdirSync(dir, { recursive: true });
    fs.mkdirSync(w.run, { recursive: true, mode: 0o700 });
    w.state = path.join(w.home, ".local", "state", "vgshell", "google-drive");
    w.mirror = path.join(w.home, "mirror", "docs");
    w.env = {
        PATH: w.bin,
        HOME: w.home,
        XDG_CONFIG_HOME: path.join(w.home, ".config"),
        XDG_STATE_HOME: path.join(w.home, ".local", "state"),
        XDG_DATA_HOME: path.join(w.home, ".local", "share"),
        XDG_RUNTIME_DIR: w.run,
        TMPDIR: path.join(root, "temp"),
        VGS_TUI_LIB: path.join(w.stub, "tui-lib.sh"),
        VGS_TEST_RUN: "1",
        // The runner must not hand these to rclone.
        RCLONE_CONFIG: path.join(root, "leaked-config"),
        RCLONE_CONFIG_VGSDRIVE_TYPE: "s3"
    };
    fs.mkdirSync(w.env.TMPDIR, { recursive: true });
    // Existing copy protections exercise the explicit Off route. Omit the
    // field in On worlds to exercise the shipped default without a test API.
    if (!opts.twoWaySync) write(path.join(w.state, "control.json"), JSON.stringify({
        paused: false, pausedPairs: [], notifiedKey: null, dismissed: [], twoWaySync: false
    }));
    write(path.join(w.stub, "tui-lib.sh"), `vgs_tui_confirm() { gum confirm "$2" -- "$1"; }\n`);
    write(path.join(w.bin, "gum"), `#!${process.execPath}
const fs = require("fs");
const path = require("path");
const stub = ${JSON.stringify(w.stub)};
if (process.argv[2] === "style") process.exit(0);
fs.appendFileSync(stub + "/confirm.calls", JSON.stringify(process.argv.slice(2)) + "\\n");
if (fs.existsSync(stub + "/edit-at-confirm")) fs.writeFileSync(${JSON.stringify(path.join(w.mirror, "edit.txt"))}, "changed after comparison\\n");
// Lock files an editor makes and removes beside an open document while the
// owner confirms, in the folder \`lock-files-at-confirm\` names. A 64 KiB
// block, ext4's largest, holds at most 248 names of 255 bytes, so 256 such
// names grow the folder on ext4, whose directory never shrinks when a child
// leaves; on btrfs and tmpfs the move out of it shrinks it.
if (fs.existsSync(stub + "/lock-files-at-confirm")) {
  const folder = fs.readFileSync(stub + "/lock-files-at-confirm", "utf8");
  const locks = Array.from({ length: 256 }, (_, i) => path.join(folder, ".~lock." + String(i).padStart(248, "0")));
  for (const lock of locks) fs.writeFileSync(lock, "", { flag: "wx" });
  for (const lock of locks) fs.unlinkSync(lock);
}
if (fs.existsSync(stub + "/folder-at-confirm")) fs.mkdirSync(fs.readFileSync(stub + "/folder-at-confirm", "utf8"));
if (fs.existsSync(stub + "/pause-at-confirm")) {
  const file = ${JSON.stringify(path.join(w.state, "control.json"))};
  const c = JSON.parse(fs.readFileSync(file, "utf8"));
  c.pausedPairs = ["docs"];
  fs.writeFileSync(file, JSON.stringify(c));
}
if (fs.existsSync(stub + "/remove-at-confirm")) fs.unlinkSync(fs.readFileSync(stub + "/remove-at-confirm", "utf8"));
if (fs.existsSync(stub + "/swap-at-confirm")) {
  const [restored, removed] = JSON.parse(fs.readFileSync(stub + "/swap-at-confirm", "utf8"));
  const mirror = ${JSON.stringify(w.mirror)};
  const source = path.join(${JSON.stringify(w.drive)}, "Docs", restored);
  const dest = path.join(mirror, restored);
  fs.copyFileSync(source, dest);
  const time = fs.statSync(source).mtime;
  fs.utimesSync(dest, time, time);
  fs.unlinkSync(path.join(mirror, removed));
}
if (fs.existsSync(stub + "/closed-question")) process.exit(130);
process.exit(fs.existsSync(stub + "/decline") ? 1 : 0);
`, 0o755);
    fs.symlinkSync(HOST.flock, path.join(w.bin, "flock"));
    fs.symlinkSync(process.execPath, path.join(w.bin, "node"));
    // USER names the token item's account, as authorize stores it.
    for (const account of opts.secrets) write(path.join(w.stub, "secrets", account === "token" && opts.user !== null ? "token.user." + opts.user : account), SECRETS[account]);
    if (opts.ids) write(path.join(w.stub, "ids"), "");
    // Each item is a file of the store: <account> holds one without a
    // `user` attribute, <account>.user.<address> one with it, and
    // <account>.locked marks the account's items locked. secrets/ holds the
    // plugin's service, old-secrets/ the service of its name before the
    // rename, and any other service is refused. It prints as libsecret's
    // secret-tool does: the label and an unlocked item's secret on stdout,
    // the attributes and a lock failure on stderr. A store of the account
    // \`block-store\` names leaves \`store-blocked\` and waits for a line on
    // the \`release\` fifo before it writes.
    write(path.join(w.bin, "secret-tool"), `#!${process.execPath}
const fs = require("fs");
const path = require("path");
const stub = ${JSON.stringify(w.stub)};
const stores = { "vgs-google-drive": ${JSON.stringify(path.join(w.stub, "secrets"))}, "vgs-cloud-sync": ${JSON.stringify(path.join(w.stub, "old-secrets"))} };
const calls = ${JSON.stringify(path.join(w.stub, "secret-tool.calls"))};
const args = process.argv.slice(2);
const items = account => fs.readdirSync(store).filter(n => n === account || n.startsWith(account + ".user.")).sort();
const keyed = (rest, more) => rest.length === 4 + more && rest[0] === "service" && Object.hasOwn(stores, rest[1]) && rest[2] === "account";
const at = args.indexOf("service");
const service = at === -1 ? "" : args[at + 1];
const store = stores[service];
if (args[0] === "store") {
    const rest = args.slice(2);
    if (!String(args[1]).startsWith("--label=") || !(keyed(rest, 0) || keyed(rest, 2) && rest[4] === "user")) process.exit(2);
    fs.appendFileSync(calls, args.join(" ") + "\\n");
    if (fs.existsSync(stub + "/block-store") && fs.readFileSync(stub + "/block-store", "utf8") === rest[3]) {
        fs.unlinkSync(stub + "/block-store");
        fs.writeFileSync(stub + "/store-blocked", "");
        fs.readFileSync(stub + "/release");
    }
    fs.writeFileSync(path.join(store, rest.length === 6 ? rest[3] + ".user." + rest[5] : rest[3]), fs.readFileSync(0));
    process.exit(0);
}
if (args[0] === "clear") {
    const rest = args.slice(1);
    if (!keyed(rest, 0)) process.exit(2);
    fs.appendFileSync(calls, args.join(" ") + "\\n");
    // libsecret clears unlocked items alone, and exits 1 with no output
    // when it cleared none.
    const cleared = fs.existsSync(path.join(store, rest[3] + ".locked")) ? [] : items(rest[3]);
    for (const name of cleared) fs.unlinkSync(path.join(store, name));
    process.exit(cleared.length === 0 ? 1 : 0);
}
const all = args[1] === "--all";
const rest = args.slice(all ? 2 : 1);
if (args[0] !== "search" || !keyed(rest, 0)) process.exit(2);
const account = rest[3];
if (fs.existsSync(stub + "/observe-attention")) {
    const status = JSON.parse(fs.readFileSync(${JSON.stringify(path.join(w.state, "status.json"))}, "utf8"));
    fs.appendFileSync(stub + "/attention-renders", JSON.stringify(status) + "\\n");
}
const locked = fs.existsSync(path.join(store, account + ".locked"));
let found = items(account);
if (locked && found.length === 0) found = [account];
for (const name of all ? found : found.slice(0, 1)) {
    process.stdout.write("[/org/freedesktop/secrets/collection/login/1]\\nlabel = VGS " + account + "\\n" + (locked ? "" : "secret = " + fs.readFileSync(path.join(store, name), "utf8") + "\\n"));
    process.stderr.write("attribute.service = " + service + "\\nattribute.account = " + account + "\\n" + (name === account ? "" : "attribute.user = " + name.slice(account.length + ".user.".length) + "\\n")
        + (locked ? "secret-tool: Cannot get secret of a locked object\\n" : ""));
}
`, 0o755);
    // Google: records its argv and stdin, then answers as curl's
    // --write-out does, the body, a newline and the code. The about read
    // answers from curl-mode: `fail` with 401 as for a refused token, `bad`
    // with an address the judge refuses, else with ACCOUNT.
    // The token, files.get and files.update calls serve the fixture Drive,
    // whose ids are inode numbers, from the `google` file:
    //   files   by path under Docs, a file or folder of THEIRS that Google
    //           lets the user take out of its folder, changed by `get`, fields of
    //           the read's answer (null leaves one out), `getCode`,
    //           `patchCode`, `patchLost`,
    //           a write done whose answer never comes, or `recreate`,
    //           text a user saves here at the read; any other file is the
    //           user's own
    //           A successful removal returns 204 and loses access. A file
    //           shared directly remains readable with verifyCode 200.
    //           keepInFolder leaves the target in place, and verifyCode or
    //           verifyWithoutParents changes the following file read.
    //           verifyFields overrides fields in that read.
    //   token   { code, body } in place of the fresh token
    //   limit   { at, code, reason }: from call AT on, Google asks to wait
    //   killAt  the write that ends with a kill of the runner
    //   removeNext  paths, of which the user deletes here the one after
    //           the written file at its write, or a batch in that place
    // A code of 0 is no answer, curl's exit 28. The write moves the file to
    // the `second` folder, which stands for its owner's Drive.
    write(path.join(w.bin, "curl"), `#!${process.execPath}
const fs = require("fs");
const path = require("path");
const crypto = require("crypto");
const stub = ${JSON.stringify(w.stub)};
const drive = ${JSON.stringify(w.drive)};
const mirror = ${JSON.stringify(w.mirror)};
const second = ${JSON.stringify(w.second)};
const argv = process.argv.slice(2);
fs.appendFileSync(stub + "/curl.calls", JSON.stringify({ argv, stdin: fs.readFileSync(0, "utf8") }) + "\\n");
function answer(code, body) {
    if (code === 0) process.exit(28);
    process.stdout.write((typeof body === "string" ? body : JSON.stringify(body)) + "\\n" + code);
    process.exit(0);
}
const url = new URL(argv[argv.length - 1]);
if (url.pathname.endsWith("/about")) {
    const mode = fs.existsSync(stub + "/curl-mode") ? fs.readFileSync(stub + "/curl-mode", "utf8") : "";
    if (mode === "fail") answer(401, { error: { code: 401, message: "Invalid Credentials" } });
    answer(200, { user: { emailAddress: mode === "bad" ? "two@at@example.com" : ${JSON.stringify(ACCOUNT)} } });
}
const google = JSON.parse(fs.readFileSync(stub + "/google", "utf8"));
fs.appendFileSync(stub + "/google.count", ".");
if (google.limit && fs.statSync(stub + "/google.count").size >= google.limit.at)
    answer(google.limit.code, { error: { code: google.limit.code, message: "Slow down", errors: [{ reason: google.limit.reason }] } });
if (url.host === "oauth2.googleapis.com") {
    if (google.token) answer(google.token.code, google.token.body);
    answer(200, { access_token: ${JSON.stringify(FRESH_ACCESS)}, token_type: "Bearer", expires_in: 3600 });
}
const listed = /^'(\\w+)' in parents and trashed=false$/.exec(url.searchParams.get("q") || "");
const id = listed !== null ? listed[1] : url.pathname.split("/").pop();
const root = path.join(drive, "Docs");
let rel = null;
const walk = dir => {
    for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
        const at = path.join(dir, entry.name);
        if (String(fs.statSync(at).ino) === id) rel = path.relative(root, at);
        else if (entry.isDirectory()) walk(at);
    }
};
walk(root);
const notFound = { error: { code: 404, message: "File not found", errors: [{ reason: "notFound" }] } };
if (!argv.includes("--request") && url.searchParams.get("fields") === "id,parents") {
    const moved = rel === null ? fs.readdirSync(second).find(name => String(fs.statSync(path.join(second, name)).ino) === id) : undefined;
    if (rel !== null || moved !== undefined) {
        const original = rel === null ? Object.keys(google.files).find(name => path.basename(name) === moved) : rel;
        const rule = google.files[original] || {};
        const code = rule.verifyCode === undefined ? (rel === null ? 404 : 200) : rule.verifyCode;
        if (code !== 200) answer(code, "");
        const parent = rel === null ? second : path.dirname(path.join(root, rel));
        const body = rule.verifyWithoutParents ? { id } : { id, parents: [String(fs.statSync(parent).ino)] };
        answer(200, Object.assign(body, rule.verifyFields));
    }
}
if (rel === null) answer(404, notFound);
const file = path.join(root, rel);
const parent = String(fs.statSync(path.dirname(file)).ino);
const rule = google.files[rel];
if (listed !== null) {
    const body = (rule && rule.children) || { files: fs.readdirSync(file).slice(0, 1).map(name => ({ id: name })) };
    const fields = url.searchParams.get("fields").split(",");
    answer(200, Object.fromEntries(Object.entries(body).filter(([key]) => fields.includes(key === "files" ? "files(id)" : key))));
}
if (argv.includes("--request")) {
    const write = rule || {};
    const code = write.patchCode === undefined ? 204 : write.patchCode;
    if (code < 200 || code >= 300) answer(code, "<html>refused</html>");
    if (url.searchParams.get("removeParents") !== parent) answer(400, { error: { code: 400 } });
    if (!write.keepInFolder) {
        fs.renameSync(file, path.join(second, path.basename(file)));
        if (google.removeNext) {
            const next = google.removeNext[google.removeNext.indexOf(rel) + 1];
            for (const name of [].concat(next)) fs.unlinkSync(path.join(mirror, name));
        }
        if (google.killAt === rel) process.kill(process.ppid, "SIGKILL");
    }
    if (write.patchLost) answer(0, "");
    answer(code, code === 200 ? { id, parents: [] } : "");
}
const theirs = rule !== undefined;
const isFolder = fs.statSync(file).isDirectory();
const body = { id, name: path.basename(file), parents: [parent], trashed: false, ownedByMe: !theirs,
    mimeType: isFolder ? "application/vnd.google-apps.folder" : "application/octet-stream",
    owners: [{ emailAddress: theirs ? ${JSON.stringify(THEIRS)} : ${JSON.stringify(ACCOUNT)} }],
    capabilities: { canTrash: !theirs, canRemoveMyDriveParent: true, canEdit: true } };
if (!isFolder) body.md5Checksum = crypto.createHash("md5").update(fs.readFileSync(file)).digest("hex");
if (theirs) {
    for (const key of Object.keys(rule.get || {})) {
        if (rule.get[key] === null) delete body[key];
        else body[key] = rule.get[key] === "FOLDER-PARENT" ? [String(fs.statSync(drive).ino)] : rule.get[key] === "TWO-PARENTS" ? [parent, "elsewhere"] : rule.get[key];
    }
    if (rule.recreate) fs.writeFileSync(path.join(mirror, rel), rule.recreate);
}
answer(theirs && rule.getCode !== undefined ? rule.getCode : 200, body);
`, 0o755);
    // \`enable --now\` and \`disable --now\` keep the enabled units in
    // \`enabled\`, one a line. \`is-active\` prints activating while the
    // \`old-run\` file exists, as a oneshot sync reads while it runs, then
    // inactive with systemctl's exit 3; asked after the old state directory
    // has gone, it leaves \`moved-early\`. The first disable of the previous
    // timer while \`fire-on-disable\` exists starts the previous sync first,
    // as the timer elapsing just before the disable would. \`reset-failed\`
    // exits 1, as systemctl does for a unit its manager no longer holds.
    write(path.join(w.stub, "stop-post.js"), `const fs = require("fs");
const cp = require("child_process");
const stub = ${JSON.stringify(w.stub)};
const service = process.argv[2];
if (!fs.existsSync(stub + "/stop-post-commands")) process.exit(0);
const command = JSON.parse(fs.readFileSync(stub + "/stop-post-commands", "utf8"))[service];
if (!command || fs.existsSync(stub + "/suppressed-" + service)) process.exit(0);
fs.appendFileSync(stub + "/stop-post-executed", service + "\\n");
const out = cp.spawnSync(command[0], command.slice(1), { env: process.env, stdio: "ignore", timeout: 3000, killSignal: "SIGKILL" });
process.exit(out.status === null ? 1 : out.status);
`);
    write(path.join(w.bin, "systemctl"), `#!${HOST.bash}
stub=${JSON.stringify(w.stub)}
printf '%s\\n' "$*" >>"$stub/systemctl.calls"
[[ ! -f $stub/systemctl-fail ]] || exit 1
reload_overrides() {
  for service in vgs-cloud-sync.service vgs-google-drive.service; do
    override=${JSON.stringify(w.run)}/systemd/user/$service.d/90-vgs-google-drive-migrate.conf
    if [[ -f $override && $(<"$override") == $'[Service]\\nExecStopPost=' ]]; then : >"$stub/suppressed-$service"
    else /usr/bin/rm -f "$stub/suppressed-$service"; fi
  done
}
case $2 in
  daemon-reload) reload_overrides ;;
  enable)
    units=()
    [[ -f $stub/enabled ]] && mapfile -t units <"$stub/enabled"
    for unit in "\${units[@]}"; do [[ $unit == "$4" ]] && exit 0; done
    printf '%s\\n' "$4" >>"$stub/enabled" ;;
  disable)
    reload_overrides
    if [[ $4 == vgs-cloud-sync.timer && -f $stub/fire-on-disable && ! -e $stub/fired ]]; then : >"$stub/fired"; : >"$stub/old-run"; fi
    units=()
    [[ -f $stub/enabled ]] && mapfile -t units <"$stub/enabled"
    : >"$stub/enabled"
    for unit in "\${units[@]}"; do [[ $unit == "$4" ]] || printf '%s\\n' "$unit" >>"$stub/enabled"; done
    if [[ $4 == vgs-cloud-sync.service ]]; then
      [[ ! -f $stub/stop-fail ]] || exit 1
      [[ ! -f $stub/stop-unconfirmed ]] || exit 0
      was_active=false
      if [[ -f $stub/old-run ]]; then : >"$stub/old-run-stopped"; was_active=true; fi
      /usr/bin/rm -f "$stub/old-run"
      if [[ $was_active == true ]]; then ${JSON.stringify(process.execPath)} "$stub/stop-post.js" "$4" || exit 1; fi
    fi
    if [[ $4 == vgs-google-drive.service ]]; then
      was_active=false
      [[ ! -f $stub/new-run ]] || was_active=true
      /usr/bin/rm -f "$stub/new-run"
      if [[ $was_active == true ]]; then ${JSON.stringify(process.execPath)} "$stub/stop-post.js" "$4" || exit 1; fi
    fi ;;
  is-active)
    if [[ $3 == vgs-cloud-sync.service ]]; then
      [[ -d ${JSON.stringify(path.join(w.home, ".local", "state", "vgshell", "cloud-sync"))} ]] || : >"$stub/moved-early"
      if [[ -f $stub/old-run ]]; then echo activating; exit 3; fi
    elif [[ $3 == vgs-google-drive.service && -f $stub/new-run ]]; then echo activating; exit 3; fi
    echo inactive
    exit 3 ;;
  reset-failed)
    exit 1 ;;
esac
`, 0o755);
    // Each rclone call also records the status record's attention as the
    // run's own render left it.
    write(path.join(w.stub, "record.js"), `const fs = require("fs");
const env = {};
for (const name of Object.keys(process.env)) if (name.startsWith("RCLONE_")) env[name] = process.env[name];
const status = ${JSON.stringify(path.join(w.state, "status.json"))};
const attention = fs.existsSync(status) ? JSON.parse(fs.readFileSync(status, "utf8")).attention : null;
fs.appendFileSync(${JSON.stringify(path.join(w.stub, "rclone.calls"))}, JSON.stringify({ argv: process.argv.slice(2), env, attention }) + "\\n");
`);
    // The listing filter: object ids from inode numbers when \`ids\` exists,
    // and Size -1, as rclone's drive backend lists a Google-native
    // document, for each path the \`exports\` file names.
    write(path.join(w.stub, "listing.js"), `const fs = require("fs");
const path = require("path");
const stub = process.argv[2];
const drive = process.argv[3];
const args = process.argv.slice(4);
const remote = args.find(a => a.startsWith("vgsdrive:"));
const root = remote === undefined ? args.find(a => a.startsWith("/") && fs.existsSync(a) && fs.statSync(a).isDirectory()) : path.join(drive, remote.slice("vgsdrive:".length));
const items = JSON.parse(fs.readFileSync(0, "utf8"));
const exportsFile = path.join(stub, "exports");
const exported = fs.existsSync(exportsFile) ? fs.readFileSync(exportsFile, "utf8").split("\\n").filter(Boolean) : [];
for (const item of items) {
    if (fs.existsSync(path.join(stub, "ids"))) item.ID = String(fs.statSync(path.join(root, item.Path)).ino);
    else if (!args.includes("--drive-skip-shortcuts")) item.ID = item.Path;
    if (exported.includes(item.Path)) item.Size = -1;
}
// Drive shortcut IDs and dangling MIME type from drive.go resolveShortcut.
if (remote === "vgsdrive:Docs" && !args.includes("--drive-skip-shortcuts") && fs.existsSync(stub + "/links")) {
    for (const Path of JSON.parse(fs.readFileSync(stub + "/links"))) {
        if (Path === "Parent") {
            console.error("2026/12/28 03:08:14 ERROR : Parent: Ignoring folder shortcut as it points to an ancestor directory creating a loop");
            continue;
        }
        const IsDir = Path.endsWith("Folder");
        const broken = Path === "broken";
        items.push({ Path, IsDir, ID: broken ? "missing" : "target\\tlink",
            MimeType: broken ? "application/vnd.google-apps.shortcut.dangling" : "application/octet-stream" });
    }
}
// A folder another person shares stands in My Drive as a shortcut, which
// --drive-skip-shortcuts leaves out.
if (remote === "vgsdrive:" && fs.existsSync(stub + "/root-links"))
    for (const Path of JSON.parse(fs.readFileSync(stub + "/root-links"))) {
        const at = items.findIndex(item => item.Path === Path);
        if (args.includes("--drive-skip-shortcuts")) items.splice(at, 1);
        else items[at].ID = "target\\tlink";
    }
// Drive permits duplicate names; the local backend cannot represent that
// documented lsjson answer, so each fixture duplicates a real item.
if (fs.existsSync(stub + "/duplicate-directory-listing") && args.includes("--dirs-only") && items.length > 0)
    items.push(items[0]);
if (fs.existsSync(stub + "/duplicate-file-listing") && !args.includes("--dirs-only")) {
    const file = items.find(item => !item.IsDir);
    if (file) items.push(file);
}
// Google lists a folder in any order: with \`reorder\`, each listing comes
// in the reverse order of the one before.
if (fs.existsSync(stub + "/reorder")) {
    fs.appendFileSync(stub + "/reorder", ".");
    items.sort((a, b) => a.Path < b.Path ? -1 : 1);
    if (fs.statSync(stub + "/reorder").size % 2 === 0) items.reverse();
}
process.stdout.write(JSON.stringify(items));
`);
    // Google's refusal of a trash or an upload, which the local backend cannot
    // give: while a bisync runs, each Drive folder `refuse-trash` names is
    // read-only, so rclone's own delete or copy in it fails, and the reason rclone prints
    // reads as the line rclone v1.76.1's drive backend printed for a 403. A
    // folder in `once` is read-only for the first bisync alone, and one
    // with no file is left alone but with `always`.
    write(path.join(w.stub, "refuse.js"), `const fs = require("fs");
const path = require("path");
const stub = process.argv[2];
const rule = JSON.parse(fs.readFileSync(stub + "/refuse-trash", "utf8"));
const locked = process.argv[3] === "lock";
const first = !fs.existsSync(stub + "/refuse.err");
for (const rel of rule.folders.concat(first || !locked ? rule.once || [] : [])) {
    const folder = path.join(${JSON.stringify(path.join(w.drive, "Docs"))}, rel);
    if (fs.existsSync(folder) && (!locked || rule.always || fs.readdirSync(folder, { withFileTypes: true }).some(e => e.isFile()))) fs.chmodSync(folder, locked ? 0o555 : 0o755);
}
if (!locked) {
    let report = fs.readFileSync(stub + "/refuse.err", "utf8").replace(/: (?:remove|open) [^\\x1b\\n]*: permission denied/g,
        ": googleapi: Error 403: The user does not have sufficient permissions for this file., " + (rule.reason || "insufficientFilePermissions"));
    if (report.includes("failed to delete")) {
        const damage = fs.existsSync(stub + "/refused-history") ? fs.readFileSync(stub + "/refused-history", "utf8") : "";
        if (damage === "another failure") report = report.replace(/^(.* - retrying as --resilient is set.*)$/m,
            "2026/12/28 14:55:31 ERROR : another operation failed\\n$1");
        if (damage === "older report") report = report.replace(/^\\d{4}\\/\\d\\d\\/\\d\\d \\d\\d:\\d\\d:\\d\\d/gm, "2000/01/01 00:00:00");
        if (damage === "incomplete report") report = report.split("\\n").filter(line => !line.includes("Must run --resync")).join("\\n");
        if (damage === "missing listing") {
            const dir = ${JSON.stringify(path.join(w.state, "pairs", "docs", "bisync"))};
            const listing = fs.readdirSync(dir).find(name => name.endsWith(".path2.lst-err"));
            fs.unlinkSync(path.join(dir, listing));
        }
    }
    process.stderr.write(report);
}
`);
    // A listing of one Drive folder with each copy's metadata, as the
    // runner asks for a folder that holds a doubled name: the items
    // \`folder-listings\` maps the folder's remote path to, which the local
    // backend cannot hold, since a folder there holds a name once; with
    // \`folder-listing-offline\`, rclone's offline failure instead.
    write(path.join(w.stub, "folder-listing.js"), `const fs = require("fs");
const stub = process.argv[2];
const at = process.argv.slice(3).find(a => a.startsWith("vgsdrive:"));
const listings = JSON.parse(fs.readFileSync(stub + "/folder-listings", "utf8"));
if (fs.existsSync(stub + "/folder-listing-offline")) {
    process.stderr.write(${JSON.stringify(JSON.stringify(OFFLINE_LINE))} + "\\n");
    process.exit(1);
}
if (!Object.hasOwn(listings, at)) {
    process.stderr.write("stand-in: no folder listing for " + at + "\\n");
    process.exit(3);
}
process.stdout.write(JSON.stringify(listings[at]));
`);
    // The rclone stand-in: `mode` prints a real failure line instead of
    // running; `block` holds the first copy until `release` is written.
    write(path.join(w.bin, "rclone"), `#!${HOST.bash}
stub=${JSON.stringify(w.stub)}
${JSON.stringify(process.execPath)} "$stub/record.js" "$@"
mode=""
[[ -f $stub/mode ]] && mode=$(<"$stub/mode")
if [[ $3 == authorize ]]; then
  printf 'Waiting for code...\\n' >&2
  [[ $mode == no-refresh ]] && token='{"access_token":"x","token_type":"Bearer"}' || token=${JSON.stringify(CONSENT_TOKEN)}
  printf 'Paste the following into your remote machine --->\\n%s\\n<---End paste\\n' "$token"
  exit 0
fi
case "$mode" in
  offline) printf '%s\\n' ${JSON.stringify(OFFLINE_LINE)} >&2; exit 1 ;;
  auth) printf '%s\\n' ${JSON.stringify(AUTH_LINE)} >&2; exit 1 ;;
esac
if [[ \${RCLONE_CONFIG_VGSDRIVE_SCOPE:-} != drive && $3 == copy ]]; then
  remote=""
  local_source=""
  for word in "$@"; do
    [[ $word == vgsdrive:Shared ]] && remote=Shared
    [[ -d $word && $word == "$HOME"/* ]] && local_source="$word"
  done
  if [[ -n $remote && -n $local_source ]]; then
    mkdir -p ${JSON.stringify(w.second)}/"$remote"
    cp -a -- "$local_source/." ${JSON.stringify(w.second)}/"$remote"/
    exit 0
  fi
fi
export RCLONE_CONFIG_VGSDRIVE_TYPE=local
if [[ -f $stub/standard-names ]]; then
  export RCLONE_LOCAL_ENCODING=Slash,Ctl,Del,Dot
  export RCLONE_CONFIG_VGSDRIVE_ENCODING=Slash,Ctl,Del,Dot
fi
unset RCLONE_CONFIG_VGSDRIVE_CLIENT_ID RCLONE_CONFIG_VGSDRIVE_CLIENT_SECRET RCLONE_CONFIG_VGSDRIVE_TOKEN RCLONE_CONFIG_VGSDRIVE_SCOPE
cd ${JSON.stringify(w.drive)} || exit 9
if [[ -f $stub/block && ! -e $stub/blocked && ( $3 == copy || $3 == bisync ) ]]; then
  : >"$stub/blocked"
  read -r _ <"$stub/release"
fi
# The local backend has no native documents. Honor the production skip flag
# against the named native fixture, without implementing bisync itself.
native_excludes=()
if [[ " $* " == *" --drive-skip-gdocs "* && -f $stub/exports ]]; then
  while IFS= read -r rel || [[ -n $rel ]]; do native_excludes+=(--exclude "/$rel"); done <"$stub/exports"
fi
# The legs by their words: the download copies from vgsdrive: into a
# folder, the upload from a folder to vgsdrive:.
leg=""
if [[ $3 == copy && $4 == --update && $5 == vgsdrive:* ]]; then leg=download; folder=$6; fi
if [[ $3 == copy && $4 == --update && $6 == vgsdrive:* ]]; then leg=upload; folder=$5; fi
if [[ $leg == upload && -f $stub/fail-upload && ! -e $stub/failed-upload ]]; then
  : >"$stub/failed-upload"
  printf 'Failed to copy: stand-in upload error\n' >&2
  exit 1
fi
# Drive files rclone cannot open and a name Drive holds twice, in the
# lines rclone v1.75.1 printed for them: the copy leaves out each file
# \`unreadable\` names, one a line, repeats their errors over three
# attempts and exits 1, as rclone did; for each name \`duplicate\` holds,
# one a line, it prints the notice; with \`duplicate\` alone it exits 0
# after the notice. The file \`recovered\` names fails in the first attempt
# alone; \`uncounted\` adds an error no line names a file for to every
# attempt's count; \`fatal\` ends the copy after one attempt with exit 7.
if [[ $leg == download && ( -f $stub/unreadable || -f $stub/duplicate ) ]]; then
  gone=()
  [[ -f $stub/unreadable ]] && mapfile -t gone <"$stub/unreadable"
  excludes=()
  for rel in "\${gone[@]}"; do excludes+=(--exclude "/$rel"); done
  ${JSON.stringify(HOST.rclone)} "$@" "\${excludes[@]}" || exit 9
  twice() {
    [[ -f $stub/duplicate ]] || return 0
    while IFS= read -r rel || [[ -n $rel ]]; do printf '2026/10/13 00:03:27 NOTICE: %s: Duplicate object found in source - ignoring\\n' "$rel" >&2; done <"$stub/duplicate"
  }
  if [[ \${#gone[@]} == 0 ]]; then twice; exit 0; fi
  reason=$(<"$stub/unreadable-reason")
  attempts=3
  [[ -f $stub/fatal ]] && attempts=1
  for ((attempt = 1; attempt <= attempts; attempt++)); do
    errors=\${#gone[@]}
    [[ -f $stub/uncounted ]] && errors=$((errors + 1))
    if [[ $attempt == 1 && -f $stub/recovered ]]; then
      errors=$((errors + 1))
      printf '2026/10/13 00:04:58 ERROR : %s: Failed to copy: %s\\n' "$(<"$stub/recovered")" "$reason" >&2
    fi
    twice
    for rel in "\${gone[@]}"; do
      printf '2026/10/13 00:04:59 NOTICE: Dangling shortcut "%s" detected\\n' "\${rel##*/}" >&2
      printf '2026/10/13 00:04:59 ERROR : %s: Failed to copy: %s\\n' "$rel" "$reason" >&2
    done
    printf '2026/10/13 00:04:59 ERROR : Attempt %s/%s failed with %s errors and: %s\\n' "$attempt" "$attempts" "$errors" "$reason" >&2
  done
  [[ -f $stub/fatal ]] && exit 7
  # rclone's closing notice carries the count only above one error.
  if [[ $errors == 1 ]]; then
    printf '2026/10/13 00:04:59 NOTICE: Failed to copy: %s\\n' "$reason" >&2
  else
    printf '2026/10/13 00:04:59 NOTICE: Failed to copy with %s errors: last error was: %s\\n' "$errors" "$reason" >&2
  fi
  exit 1
fi
if [[ $3 == lsjson && " $* " == *" --metadata "* && -f $stub/folder-listings ]]; then
  exec ${JSON.stringify(process.execPath)} "$stub/folder-listing.js" "$stub" "$@"
fi
if [[ $3 == lsjson && ( -f $stub/ids || -f $stub/exports || " $* " != *" --drive-skip-shortcuts "* ) ]]; then
  set -o pipefail
  ${JSON.stringify(HOST.rclone)} "$@" "\${native_excludes[@]}" | ${JSON.stringify(process.execPath)} "$stub/listing.js" "$stub" ${JSON.stringify(w.drive)} "$@"
  results=("\${PIPESTATUS[@]}")
  exit "$(( results[0] ? results[0] : results[1] ))"
fi
# \`fail-copyback\` holds rclone's line for a copy from Drive that fails;
# \`kill-at-bisync\` counts down the bisyncs to the one that ends in a kill
# of the runner before it starts.
if [[ $3 == copyto && $4 == vgsdrive:* && -f $stub/fail-copyback ]]; then
  printf '%s\\n' "$(<"$stub/fail-copyback")" >&2
  exit 1
fi
# The refresh of the native copies leaves out the document
# \`unreadable-export\` names, with rclone's lines for a file it could not copy.
if [[ $3 == copy && $5 == */exports && -f $stub/unreadable-export ]]; then
  rel=$(<"$stub/unreadable-export")
  ${JSON.stringify(HOST.rclone)} "$@" --filter "- /$rel" || exit 9
  printf '2026/12/28 14:55:31 ERROR : %s: Failed to copy: the owner forbids downloads\\n2026/12/28 14:55:31 ERROR : Attempt 3/3 failed with 1 errors and: the owner forbids downloads\\n' "$rel" >&2
  exit 1
fi
if [[ $3 == bisync && -f $stub/kill-at-bisync ]]; then
  left=$(<"$stub/kill-at-bisync")
  printf '%s' "$((left - 1))" >"$stub/kill-at-bisync"
  if [[ $left == 1 ]]; then kill -KILL "$PPID"; exit 1; fi
fi
if [[ $3 == bisync && " $* " == *" --dry-run "* && -f $stub/omit-queue ]]; then
  ${JSON.stringify(HOST.rclone)} "$@" "\${native_excludes[@]}" 2>"$stub/preview.err"
  status=$?
  ${JSON.stringify(process.execPath)} -e 'const s = require("fs").readFileSync(process.argv[1], "utf8"); process.stderr.write(s.replace(/^.*Queue delete.*$/m, ""))' "$stub/preview.err"
elif [[ $3 == bisync && " $* " != *" --dry-run "* && -f $stub/refuse-trash ]]; then
  ${JSON.stringify(process.execPath)} "$stub/refuse.js" "$stub" lock
  ${JSON.stringify(HOST.rclone)} "$@" "\${native_excludes[@]}" 2>"$stub/refuse.err"
  status=$?
  ${JSON.stringify(process.execPath)} "$stub/refuse.js" "$stub" print
else
  ${JSON.stringify(HOST.rclone)} "$@" "\${native_excludes[@]}"
  status=$?
fi
if [[ $status == 0 && $3 == bisync && " $* " == *" --dry-run "* && -f $stub/fail-preview ]]; then
  printf '%s\\n' "$(<"$stub/fail-preview")" >&2
  status=1
fi
if [[ $status == 0 && $3 == bisync && " $* " != *" --resync "* && -f $stub/fail-normal-bisync ]]; then
  printf '2026/11/07 22:40:59 ERROR : Bisync aborted. Please try again.\\n' >&2
  status=1
fi
if [[ $status == 0 && $3 == bisync && " $* " != *" --dry-run "* && -f $stub/fail-after-bisync ]]; then
  printf '2026/11/07 22:40:59 ERROR : Bisync aborted. Please try again.\\n' >&2
  status=1
fi
# A user's save landing as a leg ends: once, the file the trigger names,
# after the download leg (edit-after-copy) or the upload leg
# (edit-after-upload).
for trigger in edit-after-copy:download edit-after-upload:upload; do
  if [[ -f $stub/\${trigger%%:*} && ! -e $stub/edited && $leg == "\${trigger#*:}" ]]; then
    printf 'edited during the copy\n' >"$folder/$(<"$stub/\${trigger%%:*}")"
    : >"$stub/edited"
  fi
done
: >"$stub/exited"
exit $status
`, 0o755);
    return w;
}

function cli(w, args, runner, env = w.env) {
    const out = childProcess.spawnSync(process.execPath, [runner || RUNNER].concat(args), { env: env, encoding: "utf8", timeout: 120000 });
    assert.notEqual(out.status, null, "runner " + args.join(" ") + " did not end: " + out.error);
    SEEN.push(out.stdout, out.stderr);
    return out;
}

function addPair(w, runner, pair) {
    const def = Object.assign({ id: "docs", label: "Documents", remote: "Docs", local: w.mirror }, pair || {});
    // pair-add asks the Drive about shortcuts; the cases count the syncs' calls.
    const file = path.join(w.stub, "rclone.calls");
    const calls = fs.existsSync(file) ? read(file) : null;
    const out = cli(w, ["pair-add", "--definition", JSON.stringify(def)], runner);
    assert.equal(out.status, 0, out.stderr);
    if (calls !== null) write(file, calls);
    else fs.rmSync(file, { force: true });
    return def;
}

function status(w, runner) {
    const out = cli(w, ["status"], runner);
    assert.equal(out.status, 0, out.stderr);
    const parsed = JSON.parse(out.stdout);
    assert.deepEqual(parsed, JSON.parse(read(path.join(w.state, "status.json"))), "status prints what it writes");
    const judged = Logic.parseStatus(out.stdout);
    assert.ok(judged.ok, "the plugin reads the record: " + judged.error);
    return parsed;
}

function jsonLines(file) {
    return fs.existsSync(file) ? read(file).trim().split("\n").map(line => JSON.parse(line)) : [];
}

function rcloneCalls(w) {
    return jsonLines(path.join(w.stub, "rclone.calls"));
}

// The stand-in keyring's items of DIRECTION's token, as their file names.
function tokenItems(w) {
    return fs.readdirSync(path.join(w.stub, "secrets")).filter(n => n === "token" || n.startsWith("token.user.")).sort();
}

function drive(w, rel, text, mtimeSeconds) {
    const file = path.join(w.drive, "Docs", rel);
    write(file, text);
    if (mtimeSeconds !== undefined) fs.utimesSync(file, mtimeSeconds, mtimeSeconds);
}

function mirrorFiles(w) {
    const found = [];
    const walk = rel => {
        for (const entry of fs.readdirSync(path.join(w.mirror, rel), { withFileTypes: true })) {
            const child = rel === "" ? entry.name : rel + "/" + entry.name;
            if (entry.isDirectory()) walk(child);
            else found.push(child);
        }
    };
    if (fs.existsSync(w.mirror)) walk("");
    return found.sort();
}

function runOk(w, runner, result) {
    const out = cli(w, ["run"], runner);
    assert.equal(out.stdout, "pair=docs result=" + (result || "idle") + "\n", out.stderr);
    return out;
}

function sleep(ms) {
    return new Promise(resolve => setTimeout(resolve, ms));
}

// Waits for FILE, the stand-in's acknowledgement that it reached its block.
async function waitFor(file, what) {
    const deadline = Date.now() + 30000;
    while (!fs.existsSync(file)) {
        if (Date.now() > deadline) throw new Error("timed out waiting for " + what);
        await sleep(20);
    }
}

// Lets a blocked stand-in go on; false when no reader is waiting.
function release(w) {
    let fd;
    try {
        fd = fs.openSync(path.join(w.stub, "release"), fs.constants.O_WRONLY | fs.constants.O_NONBLOCK);
    } catch (e) {
        if (e.code === "ENXIO") return false;
        throw e;
    }
    fs.writeSync(fd, "go\n");
    fs.closeSync(fd);
    return true;
}

// The runner on ARGS in W, started and not waited for.
function spawnRunner(w, args, runner, isolated = false) {
    const child = childProcess.spawn(process.execPath, [runner || RUNNER].concat(args), { env: w.env, stdio: ["ignore", "pipe", "pipe"], detached: isolated });
    const exited = new Promise(resolve => child.on("exit", resolve));
    const done = new Promise(resolve => {
        let stdout = "";
        let stderr = "";
        child.stdout.on("data", d => { stdout += d; });
        child.stderr.on("data", d => { stderr += d; });
        child.on("close", (code, signal) => {
            SEEN.push(stdout, stderr);
            resolve({ code, signal, stdout, stderr });
        });
    });
    return { child, exited, done };
}

function startBlocked(w, runner, isolated = false) {
    write(path.join(w.stub, "block"), "");
    fs.rmSync(path.join(w.stub, "exited"), { force: true });
    const made = childProcess.spawnSync(HOST.mkfifo, [path.join(w.stub, "release")], { env: w.env });
    assert.equal(made.status, 0, String(made.stderr));
    return spawnRunner(w, ["run"], runner, isolated);
}

// ------------------------------------------------------------- the cases

// A Drive-side add and change reach the mirror after one run, through the
// drive remote rclone receives in its environment alone.
function caseCopy(runner) {
    const w = world();
    addPair(w, runner);
    drive(w, "a.txt", "one\n", 1700000000);
    runOk(w, runner);
    assert.deepEqual(mirrorFiles(w), ["a.txt"]);
    drive(w, "a.txt", "one, changed on Drive\n", 1700003600);
    drive(w, "b.txt", "added on Drive\n", 1700003600);
    runOk(w, runner);
    assert.equal(read(path.join(w.mirror, "a.txt")), "one, changed on Drive\n");
    assert.equal(read(path.join(w.mirror, "b.txt")), "added on Drive\n");
    // The unedited earlier download of a.txt is not kept as a conflict.
    assert.deepEqual(fs.readdirSync(path.join(w.state, "pairs", "docs", "conflicts")), []);
    const s = status(w, runner);
    assert.equal(s.pairs[0].state, "idle");
    assert.deepEqual(s.pairs[0].changes, { added: 1, updated: 1 });
    assert.deepEqual(s.conflicts, []);
    assert.equal(Date.parse(s.pairs[0].staleAfter) - Date.parse(s.pairs[0].lastSuccess), 2 * 3600 * 1000);
    const calls = rcloneCalls(w);
    assert.ok(calls.length >= 2);
    for (const call of calls) {
        assert.deepEqual(call.argv.slice(0, 2), ["--config", "/dev/null"]);
        assert.deepEqual(call.env, {
            RCLONE_CONFIG_VGSDRIVE_TYPE: "drive",
            RCLONE_CONFIG_VGSDRIVE_CLIENT_ID: SECRETS["client-id"],
            RCLONE_CONFIG_VGSDRIVE_CLIENT_SECRET: SECRETS["client-secret"],
            RCLONE_CONFIG_VGSDRIVE_TOKEN: SECRETS["token"],
            RCLONE_CONFIG_VGSDRIVE_SCOPE: "drive"
        });
        const at = call.argv.indexOf("--drive-export-formats");
        if (at !== -1) assert.equal(call.argv[at + 1], "docx,xlsx,pptx,svg");
    }
    assert.ok(calls.some(c => c.argv[2] === "copy" && c.argv.includes("vgsdrive:Docs") && c.argv.includes(w.mirror)));
    return w;
}

// A local edit since the last download: Drive's version in the mirror, the
// edit kept in conflict storage outside it, reported as `both-changed`.
function caseBothChangedKept(runner) {
    const w = world();
    addPair(w, runner);
    drive(w, "a.txt", "Drive version\n", 1700000000);
    runOk(w, runner);
    write(path.join(w.mirror, "a.txt"), "edited here, longer than before\n");
    fs.utimesSync(path.join(w.mirror, "a.txt"), 1700000500, 1700000500);
    drive(w, "a.txt", "Drive version changed\n", 1700001000);
    runOk(w, runner);
    assert.equal(read(path.join(w.mirror, "a.txt")), "Drive version changed\n");
    const s = status(w, runner);
    assert.equal(s.conflicts.length, 1);
    const c = s.conflicts[0];
    assert.equal(c.kind, "both-changed");
    assert.equal(c.pair, "docs");
    assert.equal(c.path, "a.txt");
    assert.equal(c.localPath, path.join(w.mirror, "a.txt"));
    assert.ok(c.storedPath.startsWith(path.join(w.state, "pairs", "docs", "conflicts") + "/"));
    assert.equal(read(c.storedPath), "edited here, longer than before\n");
    assert.deepEqual(s.attention.reasons, ["conflicts"]);
    assert.equal(cli(w, ["status", "--quiet"], runner, Object.assign({}, w.env, {
        EXIT_CODE: "killed", EXIT_STATUS: "TERM"
    })).status, 0);
    assert.deepEqual(status(w, runner).conflicts, s.conflicts);
    assert.deepEqual(status(w, runner).attention, s.attention);
    // The record holds on the next run, and leaves once the kept copy is
    // removed.
    runOk(w, runner);
    assert.equal(status(w, runner).conflicts.length, 1);
    fs.unlinkSync(c.storedPath);
    runOk(w, runner);
    assert.ok(!status(w, runner).conflicts.some(c => c.path === "old-record.txt"));
}

// A local edit saved as a run's copy ends matches nothing Drive listed, so
// it does not become the baseline: the next run, which replaces it with
// Drive's version, keeps it as `both-changed`.
// A user's save landing as a leg ends is newer than Drive's copy, so it
// reaches Drive, in the same run after the download leg or in the next run
// after the upload leg, and reads as no conflict either way: the baseline
// is the state Drive listed last.
function caseEditDuringCopy(runner) {
    for (const trigger of ["edit-after-copy", "edit-after-upload"]) {
        const w = world();
        addPair(w, runner);
        drive(w, "a.txt", "drive v1\n", 1700000000);
        runOk(w, runner);
        // An edit this run uploads, then the save as a leg ends.
        write(path.join(w.mirror, "a.txt"), "edit one\n");
        fs.utimesSync(path.join(w.mirror, "a.txt"), 1700003600, 1700003600);
        write(path.join(w.stub, trigger), "a.txt");
        runOk(w, runner);
        assert.equal(fs.existsSync(path.join(w.stub, "edited")), true, trigger + " fired");
        assert.equal(read(path.join(w.mirror, "a.txt")), "edited during the copy\n", trigger);
        runOk(w, runner);
        assert.equal(read(path.join(w.drive, "Docs", "a.txt")), "edited during the copy\n", trigger);
        assert.equal(read(path.join(w.mirror, "a.txt")), "edited during the copy\n", trigger);
        assert.deepEqual(status(w, runner).conflicts, [], trigger);
    }
}

// A Drive deletion keeps the local file and reads `removed-on-drive`; a
// rename reads `renamed` where the backend has object ids, and as a
// removal where it tracks by path.
function caseRemovedAndRenamed(runner) {
    for (const ids of [true, false]) {
        const w = world({ ids: ids });
        addPair(w, runner);
        drive(w, "a.txt", "stays\n", 1700000000);
        drive(w, "b.txt", "deleted on Drive\n", 1700000000);
        drive(w, "c.txt", "renamed on Drive\n", 1700000000);
        runOk(w, runner);
        fs.unlinkSync(path.join(w.drive, "Docs", "b.txt"));
        fs.renameSync(path.join(w.drive, "Docs", "c.txt"), path.join(w.drive, "Docs", "c2.txt"));
        runOk(w, runner);
        assert.deepEqual(mirrorFiles(w), ["a.txt", "b.txt", "c.txt", "c2.txt"]);
        assert.equal(read(path.join(w.mirror, "b.txt")), "deleted on Drive\n");
        const kinds = status(w, runner).conflicts.map(c => [c.kind, c.path, c.to === undefined ? null : c.to]);
        assert.deepEqual(kinds, ids
            ? [["removed-on-drive", "b.txt", null], ["renamed", "c.txt", "c2.txt"]]
            : [["removed-on-drive", "b.txt", null], ["removed-on-drive", "c.txt", null]]);
    }
}

// A run while another holds the pair's lock is `busy` (exit 75) and starts
// no rclone; the first run finishes.
async function caseBusy(runner) {
    const w = world();
    addPair(w, runner);
    drive(w, "a.txt", "one\n", 1700000000);
    const first = startBlocked(w, runner);
    try {
        await waitFor(path.join(w.stub, "blocked"), "the first copy");
        const before = rcloneCalls(w).length;
        assert.equal(status(w, runner).state, "running");
        assert.equal(cli(w, ["status", "--quiet"], runner, Object.assign({}, w.env, {
            EXIT_CODE: "killed", EXIT_STATUS: "TERM"
        })).status, 0);
        assert.equal(status(w, runner).state, "running", "stop-post does not settle a held pair");
        const second = cli(w, ["run"], runner);
        assert.equal(second.status, 75, second.stderr);
        assert.equal(second.stdout, "pair=docs result=busy\n");
        const setup = cli(w, ["initialize", "--pair", "docs"], runner);
        assert.equal(setup.status, 75);
        assert.match(setup.stderr, /^pair=docs result=busy$/m);
        assert.equal(setup.stdout, "", "a busy initializer keeps its diagnostic off the screen");
        assert.equal(rcloneCalls(w).length, before, "a busy run starts no rclone");
    } finally {
        if (release(w)) await first.done;
    }
    const ended = await first.done;
    assert.equal(ended.code, 0, ended.stderr);
    assert.deepEqual(mirrorFiles(w), ["a.txt"]);
}

// SIGKILL of the runner leaves its copy owning the lock until it ends.
// TERM of the isolated fixture group models systemd's control-group stop;
// only its killed/TERM stop-post settles the abandoned running state.
async function caseInterrupted(runner, only = null) {
    const rows = [
        { route: "copy", signal: "SIGKILL" },
        { route: "two-way", signal: "SIGKILL" },
        { route: "copy", signal: "SIGTERM" },
        { route: "two-way", signal: "SIGTERM" },
        { route: "copy", signal: "SIGTERM", priorFailure: true }
    ];
    for (const row of rows.filter(r => only === null || r.signal === only)) {
    const route = row.route;
    const w = route === "copy" ? world() : twoWayWorld(runner);
    if (route === "copy") {
        addPair(w, runner);
        drive(w, "a.txt", "one\n", 1700000000);
    } else {
        initialize(w, runner);
        drive(w, "a.txt", "one\n", 1700000000);
    }
    if (row.priorFailure) {
        write(path.join(w.stub, "mode"), "auth");
        assert.equal(cli(w, ["run"], runner).status, 1);
        fs.unlinkSync(path.join(w.stub, "mode"));
    }
    const previousFile = path.join(w.state, "pairs", "docs", "state.json");
    const previous = fs.existsSync(previousFile) ? JSON.parse(read(previousFile)) : { lastError: null, baseline: null };
    const previousSuccess = status(w, runner).lastSuccess;
    const term = row.signal === "SIGTERM";
    const first = startBlocked(w, runner, term);
    let released = false;
    try {
        await waitFor(path.join(w.stub, "blocked"), "the copy");
        if (term) process.kill(-first.child.pid, row.signal);
        else first.child.kill(row.signal);
        await first.exited;
        if (term) {
            const ended = await first.done;
            assert.equal(ended.signal, "SIGTERM");
            const stateFile = path.join(w.state, "pairs", "docs", "state.json");
            const abandoned = read(stateFile);
            const resultRows = [
                { env: {}, settled: false },
                { env: { EXIT_CODE: "exited", EXIT_STATUS: "1" }, settled: false },
                { env: { EXIT_CODE: "killed", EXIT_STATUS: "KILL" }, settled: false },
                { env: { EXIT_CODE: "dumped", EXIT_STATUS: "ABRT" }, settled: false },
                { env: { SERVICE_RESULT: "signal", EXIT_CODE: "killed", EXIT_STATUS: "TERM" }, settled: true }
            ];
            for (const result of resultRows) {
                write(stateFile, abandoned);
                const stopped = cli(w, ["status", "--quiet"], runner, Object.assign({}, w.env, result.env));
                assert.equal(stopped.status, 0, stopped.stderr);
                assert.equal(stopped.stdout, "");
                const s = status(w, runner);
                assert.equal(s.pairs[0].state, result.settled ? row.priorFailure ? "authorization-required" : "idle" : "error");
                assert.deepEqual(s.pairs[0].lastError, result.settled ? previous.lastError : {
                    kind: "interrupted", at: JSON.parse(abandoned).startedAt, operation: route, mayHaveChanged: true
                });
                assert.equal(s.lastSuccess, previousSuccess);
                assert.deepEqual(JSON.parse(read(stateFile)).baseline, previous.baseline);
                if (result.settled) {
                    assert.equal(JSON.parse(read(stateFile)).startedAt, null);
                    assert.deepEqual(s.attention === null ? [] : s.attention.reasons, row.priorFailure ? ["authorization-required"] : []);
                }
            }
            // No pause or replacement baseline is needed: the same run path
            // and rclone's resilient/recover flags consume the saved history.
            const resumed = runOk(w, runner);
            assert.equal(resumed.status, 0, resumed.stderr);
            assert.equal(status(w, runner).lastError, null);
            assert.ok(fs.existsSync(path.join(w.mirror, "a.txt")));
            continue;
        }
        assert.equal(status(w, runner).pairs[0].state, "running", "the orphaned copy holds the lock");
        const before = rcloneCalls(w).length;
        const second = cli(w, ["run"], runner);
        assert.equal(second.status, 75, second.stderr);
        assert.equal(second.stdout, "pair=docs result=busy\n");
        assert.equal(rcloneCalls(w).length, before, "no second copy starts beside the orphaned one");
        released = release(w);
        assert.ok(released, "the orphaned copy waits for its release");
        await waitFor(path.join(w.stub, "exited"), "the orphaned copy");
        // The stand-in writes its mark just before it exits and drops the
        // lock; the lock is read again until it is free.
        const deadline = Date.now() + 30000;
        let s = status(w, runner);
        while (s.pairs[0].state === "running" && Date.now() < deadline) {
            await sleep(20);
            s = status(w, runner);
        }
        assert.equal(s.pairs[0].state, "error");
        assert.equal(s.pairs[0].lastError.kind, "interrupted");
        assert.equal(s.pairs[0].lastSuccess, previousSuccess);
    } finally {
        if (!released && release(w)) await waitFor(path.join(w.stub, "exited"), "the orphaned copy");
    }
    }
}

// Pause is the runner's own record: a later process reads it, a paused run
// copies nothing, and resume lets the next run copy.
function casePause(runner) {
    const w = world();
    addPair(w, runner);
    let out = cli(w, ["pause"], runner);
    assert.equal(out.stdout, "paused=all\n", out.stderr);
    const s = JSON.parse(read(path.join(w.state, "status.json")));
    assert.equal(s.paused, true);
    assert.equal(s.pairs[0].state, "paused");
    drive(w, "a.txt", "one\n", 1700000000);
    out = runOk(w, runner, "paused");
    assert.equal(out.status, 0);
    assert.deepEqual(rcloneCalls(w), []);
    assert.deepEqual(mirrorFiles(w), []);
    assert.equal(cli(w, ["resume"], runner).stdout, "resumed=all\n");
    runOk(w, runner);
    assert.deepEqual(mirrorFiles(w), ["a.txt"]);
    // One pair alone.
    assert.equal(cli(w, ["pause", "--pair", "docs"], runner).stdout, "paused=docs\n");
    runOk(w, runner, "paused");
    assert.equal(status(w, runner).paused, false);
    assert.equal(cli(w, ["pause", "--pair", "nope"], runner).status, 1);
}

// Offline and refused authorization keep the last success and the mirror;
// a missing or locked credential runs no rclone.
function caseFailures(runner) {
    const rows = [
        { name: "offline", setup: w => write(path.join(w.stub, "mode"), "offline"), state: "offline", kind: "offline", rclone: true },
        { name: "rclone refuses the token", setup: w => write(path.join(w.stub, "mode"), "auth"), state: "authorization-required", kind: "authorization-refused", rclone: true },
        { name: "no credential", setup: w => fs.unlinkSync(path.join(w.stub, "secrets", "token")), state: "authorization-required", kind: "credential-absent", account: "token", rclone: false },
        { name: "locked store", setup: w => write(path.join(w.stub, "secrets", "client-id.locked"), ""), state: "authorization-required", kind: "credential-locked", account: "client-id", rclone: false }
    ];
    for (const row of rows) {
        const w = world();
        assert.equal(cli(w, ["install"], runner).status, 0);
        addPair(w, runner);
        drive(w, "a.txt", "one\n", 1700000000);
        runOk(w, runner);
        const success = status(w, runner).pairs[0].lastSuccess;
        drive(w, "b.txt", "not yet\n", 1700000000);
        row.setup(w);
        const calls = rcloneCalls(w).length;
        const out = cli(w, ["run"], runner);
        assert.equal(out.status, 1, row.name);
        assert.equal(out.stdout, "pair=docs result=" + row.state + "\n", row.name);
        assert.equal(rcloneCalls(w).length > calls, row.rclone, row.name);
        assert.deepEqual(mirrorFiles(w), ["a.txt"], row.name);
        const s = status(w, runner);
        assert.equal(cli(w, ["status", "--quiet"], runner, Object.assign({}, w.env, {
            EXIT_CODE: "killed", EXIT_STATUS: "TERM"
        })).status, 0);
        const stopped = status(w, runner);
        assert.deepEqual(stopped.pairs, s.pairs, row.name + ": stop-post preserves a recorded failure");
        assert.deepEqual(stopped.attention, s.attention, row.name);
        assert.equal(s.state, row.state, row.name);
        assert.equal(s.pairs[0].lastSuccess, success, row.name);
        assert.equal(s.lastSuccess, success, row.name);
        assert.equal(s.pairs[0].lastError.kind, row.kind, row.name);
        if (row.account !== undefined) assert.equal(s.pairs[0].lastError.account, row.account, row.name);
        if (row.state === "authorization-required") assert.deepEqual(s.attention.reasons, ["authorization-required"], row.name);
        // The same cause again keeps the attention key, so the plugin does
        // not notify again for it.
        assert.equal(cli(w, ["run"], runner).stdout, "pair=docs result=" + row.state + "\n", row.name);
        assert.deepEqual(status(w, runner).attention, s.attention, row.name + ": a repeated failure keeps the key");
    }
    // Another cause changes the key.
    const w = world();
    assert.equal(cli(w, ["install"], runner).status, 0);
    addPair(w, runner);
    drive(w, "a.txt", "one\n", 1700000000);
    runOk(w, runner);
    write(path.join(w.stub, "mode"), "auth");
    cli(w, ["run"], runner);
    const refused = status(w, runner).attention.key;
    fs.unlinkSync(path.join(w.stub, "mode"));
    fs.unlinkSync(path.join(w.stub, "secrets", "token"));
    cli(w, ["run"], runner);
    assert.notEqual(status(w, runner).attention.key, refused, "a new cause changes the key");
    // Offline with a kept conflict: the conflict alone needs the user, so
    // repeated offline runs keep the key.
    const v = world();
    assert.equal(cli(v, ["install"], runner).status, 0);
    addPair(v, runner);
    drive(v, "a.txt", "one\n", 1700000000);
    runOk(v, runner);
    write(path.join(v.mirror, "a.txt"), "edited here, longer than before\n");
    fs.utimesSync(path.join(v.mirror, "a.txt"), 1700000500, 1700000500);
    drive(v, "a.txt", "one changed on Drive\n", 1700001000);
    runOk(v, runner);
    const kept = status(v, runner).attention;
    assert.deepEqual(kept.reasons, ["conflicts"]);
    write(path.join(v.stub, "mode"), "offline");
    cli(v, ["run"], runner);
    cli(v, ["run"], runner);
    assert.deepEqual(status(v, runner).attention, kept, "offline runs keep the conflicts' key");
}

// logind's answers to the runner's State read (sd_uid_get_state(3)'s
// words), a read that fails and no loginctl: WAITS is whether a pass that
// finds the keyring locked waits for the login instead of needing a
// sign-in.
const LOGIN_ROWS = [
    { name: "lingering", answer: "lingering\n", waits: true },
    { name: "closing", answer: "closing\n", waits: true },
    { name: "active", answer: "active\n", waits: false },
    { name: "online", answer: "online\n", waits: false },
    { name: "an unknown word", answer: "opening\n", waits: false },
    { name: "a failed read", answer: null, waits: false },
    { name: "no loginctl", answer: undefined, waits: false }
];

// loginctl answering `show-user <this uid> --property=State --value` with
// the stub's login-state file, and exiting 1, as for a user logind does
// not hold, without one.
function loginStandIn(w) {
    write(path.join(w.bin, "loginctl"), `#!${HOST.bash}
stub=${JSON.stringify(w.stub)}
[[ $# == 4 && $1 == show-user && $2 == ${process.getuid()} && $3 == --property=State && $4 == --value ]] || exit 64
[[ -f $stub/login-state ]] || exit 1
printf '%s' "$(<"$stub/login-state")"
printf '\n'
`, 0o755);
}

function serviceStarts(w) {
    const file = path.join(w.stub, "systemctl.calls");
    return fs.existsSync(file) ? read(file).split("\n").filter(l => l === "--user start --no-block vgs-google-drive.service").length : 0;
}

// The hourly pass of a user manager that lingers can run before login
// unlocks the keyring. Before login it shows nothing and owes a pass that
// the shell's first status read in the session starts, once; inside a
// session, or without a reading, the locked keyring needs a sign-in.
function caseLoginWait(runner) {
    for (const row of LOGIN_ROWS) {
        const w = world();
        if (row.answer !== undefined) loginStandIn(w);
        assert.equal(cli(w, ["install"], runner).status, 0);
        addPair(w, runner);
        drive(w, "a.txt", "one\n", 1700000000);
        runOk(w, runner);
        const before = status(w, runner);
        write(path.join(w.stub, "secrets", "client-id.locked"), "");
        if (typeof row.answer === "string") write(path.join(w.stub, "login-state"), row.answer);
        const calls = rcloneCalls(w).length;
        const out = cli(w, ["run"], runner);
        assert.equal(rcloneCalls(w).length, calls, row.name + ": a locked keyring runs no rclone");
        if (row.waits) {
            assert.equal(out.stdout, "pair=docs result=waiting\n", row.name + ": waits");
            assert.equal(out.status, 0, row.name);
            const waiting = status(w, runner);
            assert.deepEqual(waiting.pairs, before.pairs, row.name + ": a pass before login shows nothing");
            assert.equal(waiting.state, before.state, row.name);
            assert.deepEqual(waiting.attention, before.attention, row.name);
            // Login: PAM unlocks the keyring and logind reads a session.
            fs.unlinkSync(path.join(w.stub, "secrets", "client-id.locked"));
            write(path.join(w.stub, "login-state"), "active\n");
            const starts = serviceStarts(w);
            assert.equal(cli(w, ["status", "--quiet"], runner).status, 0);
            assert.equal(serviceStarts(w), starts + 1, row.name + ": the first status in the session starts the owed pass");
            assert.equal(cli(w, ["status", "--quiet"], runner).status, 0);
            assert.equal(serviceStarts(w), starts + 1, row.name + ": an owed pass starts once");
            drive(w, "b.txt", "two\n", 1700000000);
            runOk(w, runner);
            assert.deepEqual(mirrorFiles(w), ["a.txt", "b.txt"], row.name);
            continue;
        }
        assert.equal(out.stdout, "pair=docs result=authorization-required\n", row.name + ": needs a sign-in");
        assert.equal(out.status, 1, row.name);
        const s = status(w, runner);
        assert.equal(s.pairs[0].state, "authorization-required", row.name);
        assert.equal(s.pairs[0].lastError.kind, "credential-locked", row.name);
        assert.equal(s.pairs[0].lastSuccess, before.pairs[0].lastSuccess, row.name);
        assert.deepEqual(s.attention.reasons, ["authorization-required"], row.name);
        if (row.answer !== undefined) write(path.join(w.stub, "login-state"), "active\n");
        const starts = serviceStarts(w);
        assert.equal(cli(w, ["status", "--quiet"], runner).status, 0);
        assert.equal(serviceStarts(w), starts, row.name + ": a pass not owed is not started");
    }
}

const EXCLUDED = ["~$draft.docx", ".~lock.sheet.ods#", "notes.swp", "notes.txt~", ".#notes.txt", "big.iso.partial", "file.crdownload",
    ".git/config", "sub/.git/HEAD", ".agents/state.json", "local/derived/text.md", "archive/legacy-backups/2019.zip", "sub/key.pem",
    "server.key", "credentials.json", "token.json", "client_secret_123.json", ".env", ".env.local", "id_ed25519"];
const KEPT = ["keep.txt", "archive/2020/keep.pdf", "sub/report.docx"];

// What never enters the mirror and never leaves the upload folder.
function caseExclusions(runner) {
    const w = world();
    addPair(w, runner);
    for (const rel of EXCLUDED.concat(KEPT)) drive(w, rel, "x " + rel + "\n", 1700000000);
    runOk(w, runner);
    assert.deepEqual(mirrorFiles(w), KEPT.slice().sort());
    const uploads = path.join(w.home, "inbox", "agent-uploads");
    fs.mkdirSync(path.join(w.drive, "Inbox", "agent-uploads"), { recursive: true });
    // A `.git` at the upload folder's own root makes it a repository root,
    // which the pair rules refuse; a nested one is excluded.
    for (const rel of EXCLUDED.filter(rel => rel !== ".git/config" && rel !== "sub/.git/HEAD").concat(KEPT)) write(path.join(uploads, rel), "u " + rel + "\n");
    addPair(w, runner, { id: "uploads", label: "Agent uploads", remote: "Inbox/agent-uploads", local: uploads });
    const out = cli(w, ["run", "--pair", "uploads"], runner);
    assert.equal(out.stdout, "pair=uploads result=idle\n", out.stderr);
    const sent = [];
    const walk = (dir, rel) => {
        for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
            const child = rel === "" ? entry.name : rel + "/" + entry.name;
            if (entry.isDirectory()) walk(path.join(dir, entry.name), child);
            else sent.push(child);
        }
    };
    walk(path.join(w.drive, "Inbox", "agent-uploads"), "");
    assert.deepEqual(sent.sort(), KEPT.slice().sort());
    const call = rcloneCalls(w).find(c => c.argv[2] === "copy" && c.argv.includes(uploads) && c.argv.includes("vgsdrive:Inbox/agent-uploads"));
    assert.equal(call.env.RCLONE_CONFIG_VGSDRIVE_SCOPE, "drive");
    assert.equal(call.env.RCLONE_CONFIG_VGSDRIVE_CLIENT_ID, SECRETS["client-id"]);
    assert.equal(call.env.RCLONE_CONFIG_VGSDRIVE_TOKEN, SECRETS["token"]);
    assert.ok(!call.argv.some(a => a.startsWith("--drive-import-formats")));
}

// Each refusal of a pair, against an existing pair `docs`.
function validationRows(w) {
    const repoDir = path.join(w.home, "repo");
    fs.mkdirSync(path.join(repoDir, ".git"), { recursive: true });
    fs.mkdirSync(path.join(w.home, "projects", "deep", "personal", ".git"), { recursive: true });
    return [
        { rule: null, def: { id: "uploads", remote: "Inbox/agent-uploads", local: path.join(w.home, "inbox") } },
        { rule: "shape", def: { extra: true } },
        { rule: "id", def: { id: "Bad_Id" } },
        { rule: "label", def: { label: "" } },
        { rule: "drive-root", def: { remote: "" } },
        { rule: "remote", def: { remote: "Other/../Docs" } },
        { rule: "local", def: { local: "mirror/other" } },
        { rule: "home-or-above", def: { local: w.home } },
        { rule: "home-or-above", def: { local: "/" } },
        { rule: "home-or-above", def: { local: path.dirname(w.home) } },
        { rule: "repository-root", def: { local: repoDir } },
        { rule: "state-overlap", def: { local: path.join(w.state, "elsewhere") } },
        { rule: "vgs-overlap", def: { local: path.join(w.home, ".local", "share", "vgshell", "google-drive", "engine") } },
        { rule: "vgs-overlap", def: { local: path.join(w.home, ".config") } },
        { rule: "unit-overlap", def: { local: path.join(w.home, ".config", "systemd", "user") } },
        { rule: "repository-inside", def: { local: w.home + "/projects" } },
        { rule: "duplicate-id", def: { id: "docs" } },
        { rule: "local-overlap", def: { local: path.join(w.mirror, "sub") } },
        { rule: "remote-overlap", def: { remote: "Docs/Sub" } }
    ].map(row => Object.assign(row, { def: Object.assign({ id: "other", label: "Other", remote: "Other", local: path.join(w.home, "mirror", "other") }, row.def) }));
}

function caseValidation(runner, onlyRule) {
    const w = world();
    addPair(w, runner);
    const before = read(path.join(w.home, ".config", "vgshell", "google-drive", "pairs.json"));
    for (const row of validationRows(w)) {
        if (onlyRule !== undefined && row.rule !== onlyRule) continue;
        const out = cli(w, ["pair-add", "--definition", JSON.stringify(row.def)], runner);
        if (row.rule === null) {
            assert.equal(out.status, 0, out.stderr);
            assert.equal(cli(w, ["pair-remove", row.def.id], runner).status, 0);
            continue;
        }
        assert.equal(out.status, 1, "rule " + row.rule + " " + JSON.stringify(row.def));
        const refused = /^google-drive: refused: pair=\S+ rule=(\S+)$/m.exec(out.stderr);
        assert.ok(refused !== null, out.stderr);
        assert.equal(refused[1], row.rule, JSON.stringify(row.def));
        assert.equal(read(path.join(w.home, ".config", "vgshell", "google-drive", "pairs.json")), before);
    }
    if (onlyRule !== undefined) return;
    // A hand-edited list that breaks a rule runs nothing and reads as an
    // error.
    write(path.join(w.home, ".config", "vgshell", "google-drive", "pairs.json"), JSON.stringify({ pairs: [{ id: "all", label: "All", remote: "", local: w.mirror }] }));
    const calls = rcloneCalls(w).length;
    const out = cli(w, ["run"], runner);
    assert.equal(out.status, 1);
    assert.match(out.stderr, /^google-drive: refused: pair=all rule=drive-root$/m);
    assert.equal(rcloneCalls(w).length, calls);
    const s = status(w, runner);
    assert.equal(s.state, "error");
    assert.equal(s.lastError.kind, "pairs-invalid");
    // Removing a pair deletes no file.
    const v = world();
    addPair(v, runner);
    drive(v, "a.txt", "one\n", 1700000000);
    runOk(v, runner);
    assert.equal(cli(v, ["pair-remove", "docs"], runner).stdout, "removed=docs\n");
    assert.deepEqual(mirrorFiles(v), ["a.txt"]);
    assert.equal(status(v, runner).state, "not-set-up");
}

// install writes both units and enables the timer through systemctl;
// start asks systemd for the same service; the units name the engine copy
// and hold no credential.
function caseInstall(runner) {
    const w = world();
    assert.equal(status(w, runner).state, "not-set-up");
    let out = cli(w, ["start"], runner);
    assert.equal(out.status, 1);
    assert.match(out.stderr, /^google-drive: refused: units=absent$/m);
    out = cli(w, ["install"], runner);
    assert.equal(out.stdout, "installed=vgs-google-drive.timer changed=2\n", out.stderr);
    const unitDir = path.join(w.home, ".config", "systemd", "user");
    const service = read(path.join(unitDir, "vgs-google-drive.service"));
    const timer = read(path.join(unitDir, "vgs-google-drive.timer"));
    SEEN.push(service, timer);
    const engines = fs.readdirSync(path.join(w.home, ".local", "share", "vgshell", "google-drive", "engine"));
    assert.equal(engines.length, 1);
    const engine = path.join(w.home, ".local", "share", "vgshell", "google-drive", "engine", engines[0], "google-drive");
    assert.equal(read(engine), read(runner || RUNNER));
    assert.ok((fs.statSync(engine).mode & 0o111) !== 0);
    const lines = service.split("\n");
    assert.ok(lines.includes("Type=oneshot"));
    assert.ok(lines.includes("ExecStart=\"" + process.execPath + "\" \"" + engine + "\" \"run\""));
    assert.ok(lines.includes("SuccessExitStatus=75"));
    assert.ok(timer.split("\n").includes("OnCalendar=hourly"));
    assert.ok(timer.split("\n").includes("Persistent=true"));
    assert.deepEqual(read(path.join(w.stub, "systemctl.calls")).trim().split("\n"), ["--user daemon-reload", "--user enable --now vgs-google-drive.timer"]);
    addPair(w, runner);
    assert.equal(cli(w, ["pairs", "--lines"], runner).stdout, "docs\tDocuments\n", "the Remove a folder pair list");
    assert.equal(status(w, runner).units, "installed");
    out = cli(w, ["install"], runner);
    assert.equal(out.stdout, "installed=vgs-google-drive.timer changed=0\n");
    out = cli(w, ["start"], runner);
    assert.equal(out.stdout, "started=vgs-google-drive.service\n", out.stderr);
    assert.deepEqual(read(path.join(w.stub, "systemctl.calls")).trim().split("\n").slice(2), ["--user enable --now vgs-google-drive.timer", "--user start --no-block vgs-google-drive.service"]);
    write(path.join(unitDir, "vgs-google-drive.service"), service.replace(engines[0], "0000000000000000"));
    const s = status(w, runner);
    assert.equal(s.units, "installed");
    assert.ok(read(path.join(unitDir, "vgs-google-drive.service")).includes(engines[0]));
}

// The hourly sync is no setup step. A home with no pair and no units asks
// for nothing. The first pair-add installs the units and enables the
// timer; a pair-add on a home whose units exist calls no systemctl. Each
// failed install keeps the pair, prints its cause, leaves no unit file
// and reads absent in the status record, and the next pair-add installs.
// Each pair publishes its Drive folder and its local folder.
const INSTALL_FAILURES = [
    { name: "user manager refuses", plant: w => write(path.join(w.stub, "systemctl-fail"), ""), unplant: w => fs.rmSync(path.join(w.stub, "systemctl-fail")), line: "install=failed systemctl=failed args=daemon-reload exit=1" },
    { name: "systemctl missing", plant: w => fs.renameSync(path.join(w.bin, "systemctl"), path.join(w.stub, "systemctl")), unplant: w => fs.renameSync(path.join(w.stub, "systemctl"), path.join(w.bin, "systemctl")), line: "install=failed systemctl=missing" }
];

function casePairAddInstalls(runner) {
    const unitFiles = w => ["vgs-google-drive.service", "vgs-google-drive.timer"].filter(name => fs.existsSync(path.join(w.home, ".config", "systemd", "user", name)));
    const calls = w => fs.existsSync(path.join(w.stub, "systemctl.calls")) ? read(path.join(w.stub, "systemctl.calls")).trim().split("\n") : [];
    const add = (w, id) => {
        const out = cli(w, ["pair-add", "--definition", JSON.stringify({ id: id, label: id, remote: "Drive/" + id, local: path.join(w.home, "mirror", id) })], runner);
        assert.equal(out.status, 0, out.stderr);
        return out.stdout;
    };
    const w = world();
    const empty = status(w, runner);
    assert.deepEqual([empty.units, empty.pairs.length, empty.attention], ["absent", 0, null]);
    assert.equal(add(w, "docs"), "added=docs\ninstalled=vgs-google-drive.timer changed=2\n");
    assert.deepEqual(calls(w), ["--user daemon-reload", "--user enable --now vgs-google-drive.timer"]);
    assert.deepEqual(unitFiles(w), ["vgs-google-drive.service", "vgs-google-drive.timer"]);
    assert.equal(add(w, "more"), "added=more\n");
    assert.equal(calls(w).length, 2, "a pair-add on a home with units installs nothing");
    const s = status(w, runner);
    assert.equal(s.units, "installed");
    assert.deepEqual(s.pairs.map(p => [p.id, p.remote, p.local]), [["docs", "Drive/docs", path.join(w.home, "mirror", "docs")], ["more", "Drive/more", path.join(w.home, "mirror", "more")]]);
    for (const row of INSTALL_FAILURES) {
        const v = world();
        row.plant(v);
        assert.equal(add(v, "docs"), "added=docs\n" + row.line + "\n", row.name);
        assert.equal(cli(v, ["pairs", "--lines"], runner).stdout, "docs\tdocs\n", row.name);
        assert.deepEqual(unitFiles(v), [], row.name);
        const failed = status(v, runner);
        assert.deepEqual([failed.units, failed.state, failed.pairs.map(p => p.id)], ["absent", "not-set-up", ["docs"]], row.name);
        row.unplant(v);
        assert.equal(add(v, "more"), "added=more\ninstalled=vgs-google-drive.timer changed=2\n", row.name);
        assert.equal(status(v, runner).units, "installed", row.name);
    }
}

// The words of one unit line's value as systemd reads them back, the
// forms the runner writes and no other: whitespace between words, each word
// double-quoted with `\\` and `\"` escaped (systemd.syntax(7) § Quoting),
// `%%` for `%` (systemd.unit(5) § Specifiers), and on a command line `$$`
// for `$` (systemd.service(5) § Command lines). Environment= gives `$` no
// meaning (systemd.exec(5)).
function unitWords(value, commandLine) {
    const words = [];
    let i = 0;
    while (i < value.length) {
        assert.equal(value[i], "\"", "an unquoted word at " + i + ": " + value);
        let word = "";
        for (i += 1; value[i] !== "\""; i += 1) {
            assert.ok(i < value.length, "an unterminated word: " + value);
            const pair = value.slice(i, i + 2);
            if (value[i] === "\\") assert.ok(pair === "\\\\" || pair === "\\\"", "escape " + pair + ": " + value);
            else if (value[i] === "%") assert.equal(pair, "%%", "a specifier: " + value);
            else if (value[i] === "$" && commandLine) assert.equal(pair, "$$", "a variable: " + value);
            else {
                word += value[i];
                continue;
            }
            word += pair[1];
            i += 1;
        }
        i += 1;
        if (i < value.length) assert.equal(value[i++], " ", "words run together: " + value);
        words.push(word);
    }
    return words;
}

// install hands the service every directory as systemd reads it back, a
// quote, a space, a percent sign, a dollar sign and a backslash in each
// included, and names the engine copy under them the same way on both
// command lines. A control character in a directory is refused before
// any unit is written.
function caseUnitWords(runner) {
    const w = world();
    const odd = path.join(w.root, "a \"quoted\" 100% $HOME back\\slash");
    const dirs = {
        XDG_CONFIG_HOME: path.join(odd, "config"),
        XDG_STATE_HOME: path.join(odd, "state"),
        XDG_DATA_HOME: path.join(odd, "data"),
        XDG_RUNTIME_DIR: path.join(odd, "run")
    };
    Object.assign(w.env, dirs);
    fs.mkdirSync(dirs.XDG_RUNTIME_DIR, { recursive: true, mode: 0o700 });
    const out = cli(w, ["install"], runner);
    assert.equal(out.stdout, "installed=vgs-google-drive.timer changed=2\n", out.stderr);
    const service = read(path.join(dirs.XDG_CONFIG_HOME, "systemd", "user", "vgs-google-drive.service"));
    SEEN.push(service);
    const value = key => {
        const found = service.split("\n").filter(l => l.startsWith(key + "="));
        assert.equal(found.length, 1, key);
        return found[0].slice(key.length + 1);
    };
    assert.deepEqual(unitWords(value("Environment"), false).sort(), Object.entries(dirs).map(([name, dir]) => name + "=" + dir).sort());
    const engineRoot = path.join(dirs.XDG_DATA_HOME, "vgshell", "google-drive", "engine");
    const engines = fs.readdirSync(engineRoot);
    assert.equal(engines.length, 1);
    const engine = path.join(engineRoot, engines[0], "google-drive");
    assert.deepEqual(unitWords(value("ExecStart"), true), [process.execPath, engine, "run"]);
    assert.deepEqual(unitWords(value("ExecStopPost"), true), [process.execPath, engine, "status", "--quiet"]);
    const v = world();
    v.env.XDG_STATE_HOME = path.join(v.root, "state\nnext");
    const refused = cli(v, ["install"], runner);
    assert.equal(refused.status, 1);
    assert.match(refused.stderr, /^google-drive: refused: unit-argument=control-character$/m);
    assert.ok(!fs.existsSync(path.join(v.env.XDG_CONFIG_HOME, "systemd", "user", "vgs-google-drive.service")));
}

// The probe reads presence alone, a locked item included, and a token's
// `user` attribute when it holds an address, a locked item's too.
function caseProbe(runner) {
    const w = world({ secrets: ["client-id", "client-secret"] });
    write(path.join(w.stub, "secrets", "token.user." + ACCOUNT), SECRETS["token"]);
    write(path.join(w.stub, "secrets", "token.locked"), "");
    addPair(w, runner);
    let out = cli(w, ["probe"], runner);
    assert.equal(out.status, 0, out.stderr);
    assert.deepEqual(JSON.parse(out.stdout), { credentials: [
        { account: "client-id", presence: "present", needed: true },
        { account: "client-secret", presence: "present", needed: true },
        { account: "token", presence: "locked", needed: true, user: ACCOUNT }
    ] });
    // A token without `user`, and one whose `user` is no address, carry none.
    const v = world({ secrets: ["token"] });
    write(path.join(v.stub, "secrets", "token.user.not an address"), SECRETS["token"]);
    out = cli(v, ["probe"], runner);
    assert.equal(out.status, 0, out.stderr);
    const rows = JSON.parse(out.stdout).credentials.filter(c => c.account === "token");
    assert.deepEqual(rows, [
        { account: "token", presence: "present", needed: false }
    ]);
}

// authorize reads the direction's client from the keyring, hands it to
// `rclone authorize drive` in the environment alone with the direction's
// scope, and stores the token rclone prints through secret-tool's stdin,
// byte for byte, never printing it. A missing client secret starts no
// consent, and a token without a refresh token is not stored.
//
// The token item names the account Drive's about read returns as its
// `user`, and is the account's one item: an older one without `user`, or
// of another user, is gone. The access token reaches curl on stdin alone.
// A failed read, or an address the judge refuses, still stores the token,
// without `user`, and logs one keyed line.
function caseAuthorize(runner) {
    const w = world({ secrets: ["client-id", "client-secret", "client-id", "client-secret"] });
    write(path.join(w.stub, "secrets", "token"), "an older sign-in");
    write(path.join(w.stub, "secrets", "token.user.other@example.com"), "another account's sign-in");
    for (const direction of ["drive"]) {
        const out = cli(w, ["authorize"], runner);
        assert.equal(out.stdout, "authorized=" + "drive" + "\n", out.stderr);
        assert.deepEqual(tokenItems(w, direction), ["token.user." + ACCOUNT]);
        assert.equal(read(path.join(w.stub, "secrets", "token.user." + ACCOUNT)), CONSENT_TOKEN);
        assert.ok(!out.stdout.includes("fake-consent") && !out.stderr.includes("fake-consent"), "the token is printed");
        assert.ok(!/^google-drive: account=/m.test(out.stderr), out.stderr);
    }
    const reads = jsonLines(path.join(w.stub, "curl.calls"));
    assert.equal(reads.length, 1);
    for (const call of reads) {
        assert.ok(!call.argv.some(a => CONSENT_VALUES.some(v => a.includes(v))), "the token is in curl's argv: " + JSON.stringify(call.argv));
        assert.equal(call.stdin, "Authorization: Bearer " + CONSENT_VALUES[0] + "\n");
        assert.deepEqual([call.argv[0], call.argv[call.argv.length - 1]], ["-q", ABOUT_URL]);
        assert.ok(call.argv.includes("--max-time"));
    }
    const calls = rcloneCalls(w);
    assert.deepEqual(calls.map(c => c.argv), [["--config", "/dev/null", "authorize", "drive"]]);
    assert.deepEqual(calls.map(c => c.env), [{
        RCLONE_DRIVE_CLIENT_ID: SECRETS["client-id"],
        RCLONE_DRIVE_CLIENT_SECRET: SECRETS["client-secret"],
        RCLONE_DRIVE_SCOPE: "drive"
    }]);
    const stores = read(path.join(w.stub, "secret-tool.calls")).trim().split("\n");
    assert.deepEqual(stores, [
        "clear service vgs-google-drive account token",
        "store --label=VGS Google Drive token service vgs-google-drive account token user " + ACCOUNT
    ]);
    for (const row of [{ mode: "fail", reason: "http=401" }, { mode: "bad", reason: "address-invalid" }]) {
        const u = world({ secrets: ["client-id", "client-secret"] });
        write(path.join(u.stub, "secrets", "pull-token.user.other@example.com"), "another account's sign-in");
        write(path.join(u.stub, "curl-mode"), row.mode);
        const out = cli(u, ["authorize"], runner);
        assert.equal(out.stdout, "authorized=drive\n", out.stderr);
        assert.deepEqual(tokenItems(u), ["token"], row.mode);
        assert.equal(read(path.join(u.stub, "secrets", "token")), CONSENT_TOKEN, row.mode);
        assert.deepEqual(out.stderr.split("\n").filter(l => l.startsWith("google-drive: account=")), ["google-drive: account=unread reason=" + row.reason], row.mode);
    }
    const v = world({ secrets: ["client-id"] });
    let out = cli(v, ["authorize"], runner);
    assert.equal(out.status, 1);
    assert.match(out.stderr, /^google-drive: refused: credential=absent account=client-secret$/m);
    assert.deepEqual(rcloneCalls(v), []);
    const x = world({ secrets: ["client-id", "client-secret"] });
    write(path.join(x.stub, "mode"), "no-refresh");
    out = cli(x, ["authorize"], runner);
    assert.match(out.stderr, /^google-drive: refused: authorize=no-token$/m);
    assert.ok(!fs.existsSync(path.join(x.stub, "secrets", "token")));
}

// sign-out clears every item of one direction's token and leaves the other
// direction and the client keys; that direction's pairs read as needing a
// sign-in at once, their last success kept. A locked item is not cleared,
// and sign-out says so.
function caseSignOut(runner) {
    const w = world();
    write(path.join(w.stub, "secrets", "token.user." + ACCOUNT), SECRETS["token"]);
    assert.equal(cli(w, ["install"], runner).status, 0);
    addPair(w, runner);
    const uploads = path.join(w.home, "inbox");
    fs.mkdirSync(uploads, { recursive: true });
    fs.mkdirSync(path.join(w.drive, "Inbox"), { recursive: true });
    addPair(w, runner, { id: "uploads", label: "Agent uploads", remote: "Inbox", local: uploads });
    drive(w, "a.txt", "one\n", 1700000000);
    const ran = cli(w, ["run"], runner);
    assert.equal(ran.status, 0, ran.stderr);
    const before = status(w, runner);
    const out = cli(w, ["sign-out"], runner);
    assert.equal(out.stdout, "signed-out=drive\n", out.stderr);
    assert.deepEqual(tokenItems(w), []);
    for (const account of ["client-id", "client-secret"]) assert.ok(fs.existsSync(path.join(w.stub, "secrets", account)), account);
    const s = JSON.parse(read(path.join(w.state, "status.json")));
    const docs = s.pairs.find(p => p.id === "docs");
    assert.equal(docs.state, "authorization-required");
    assert.deepEqual([docs.lastError.kind, docs.lastError.account], ["credential-absent", "token"]);
    assert.equal(docs.lastSuccess, before.pairs.find(p => p.id === "docs").lastSuccess);
    assert.equal(s.pairs.find(p => p.id === "uploads").state, "authorization-required");
    assert.deepEqual(status(w, runner).pairs, s.pairs, "the next render keeps it");
    assert.deepEqual([s.attention.reasons, s.attention.notified], [["authorization-required"], true], "the user's own sign-out notifies nothing");
    assert.deepEqual(mirrorFiles(w), ["a.txt"]);
    // A sign-in again: the direction's pairs leave the sign-in state at
    // once, their last success kept; the other direction stays as it was.
    const back = cli(w, ["authorize"], runner);
    assert.equal(back.stdout, "authorized=drive\n", back.stderr);
    const t = JSON.parse(read(path.join(w.state, "status.json")));
    const signedIn = t.pairs.find(p => p.id === "docs");
    assert.deepEqual([signedIn.state, signedIn.lastError, signedIn.lastSuccess], ["idle", null, docs.lastSuccess]);
    assert.equal(t.pairs.find(p => p.id === "uploads").state, "idle");
    assert.equal(t.attention, null);
    const v = world();
    write(path.join(v.stub, "secrets", "token.locked"), "");
    const locked = cli(v, ["sign-out"], runner);
    assert.equal(locked.status, 1);
    assert.match(locked.stderr, /^google-drive: refused: credential=locked account=token$/m);
    assert.equal(cli(v, ["sign-out", "both"], runner).status, 2);
}

// pairs-reset is only for an invalid list: it keeps the damaged bytes,
// starts a valid empty list, refreshes status and lets pair changes work
// again. A valid or absent list is never reset.
function casePairsReset(runner) {
    const w = world();
    const file = path.join(w.home, ".config", "vgshell", "google-drive", "pairs.json");
    const damaged = "{\"pairs\": [";
    write(file, damaged);
    const out = cli(w, ["pairs-reset"], runner);
    assert.equal(out.status, 0, out.stderr);
    assert.match(out.stdout, /^reset=pairs\.json\.damaged-\d{8}T\d{6}Z\n$/);
    const keptName = out.stdout.trim().slice("reset=".length);
    const kept = path.join(path.dirname(file), keptName);
    assert.equal(fs.existsSync(kept), true, "the damaged file is kept");
    assert.equal(read(kept), damaged, "the damaged bytes are kept exactly");
    assert.deepEqual(JSON.parse(read(file)), { pairs: [] });
    const rendered = JSON.parse(read(path.join(w.state, "status.json")));
    assert.equal(rendered.lastError, null);
    assert.deepEqual(rendered.pairs, []);
    addPair(w, runner);
    const validBefore = read(file);
    const refused = cli(w, ["pairs-reset"], runner);
    assert.equal(refused.status, 1);
    assert.match(refused.stderr, /^google-drive: refused: pairs=valid$/m);
    assert.equal(read(file), validBefore, "a valid list is unchanged");
    assert.deepEqual(fs.readdirSync(path.dirname(file)).filter(name => name.startsWith("pairs.json.damaged-")).sort(), [keptName]);

    const absent = world();
    const absentFile = path.join(absent.home, ".config", "vgshell", "google-drive", "pairs.json");
    const absentOut = cli(absent, ["pairs-reset"], runner);
    assert.equal(absentOut.status, 1);
    assert.match(absentOut.stderr, /^google-drive: refused: pairs=valid$/m);
    assert.equal(fs.existsSync(absentFile), false, "an absent list stays absent");

    const invalidPair = world();
    const invalidPairFile = path.join(invalidPair.home, ".config", "vgshell", "google-drive", "pairs.json");
    write(invalidPairFile, JSON.stringify({ pairs: [{ id: "docs", label: "Documents", remote: "Docs", local: invalidPair.home }] }));
    const prefixed = "google-drive: refused: pairs=invalid pair=docs rule=home-or-above";
    const add = cli(invalidPair, ["pair-add", "--definition", JSON.stringify({ id: "more", label: "More", remote: "More", local: path.join(invalidPair.home, "more") })], runner);
    assert.equal(add.status, 1);
    assert.match(add.stderr, new RegExp("^" + prefixed + "$", "m"));
    const remove = cli(invalidPair, ["pair-remove", "docs"], runner);
    assert.equal(remove.status, 1);
    assert.match(remove.stderr, new RegExp("^" + prefixed + "$", "m"));
    const lines = cli(invalidPair, ["pairs", "--lines"], runner);
    assert.equal(lines.status, 1);
    assert.match(lines.stderr, new RegExp("^" + prefixed + "$", "m"));

    assert.equal(cli(world(), ["pairs-reset", "extra"], runner).status, 2);
}

// attention-seen marks the record's key notified across renders, pause
// and resume, and a process that reads it afresh; a new key reads
// notified=false again.
function caseAttention(runner) {
    const w = world();
    assert.equal(cli(w, ["install"], runner).status, 0);
    addPair(w, runner);
    drive(w, "a.txt", "one\n", 1700000000);
    runOk(w, runner);
    assert.equal(status(w, runner).attention, null);
    write(path.join(w.mirror, "a.txt"), "edited here, longer than before\n");
    fs.utimesSync(path.join(w.mirror, "a.txt"), 1700000500, 1700000500);
    drive(w, "a.txt", "one changed on Drive\n", 1700001000);
    runOk(w, runner);
    const first = status(w, runner).attention;
    assert.deepEqual([first.reasons, first.notified], [["conflicts"], false]);
    const out = cli(w, ["attention-seen", first.key], runner);
    assert.equal(out.stdout, "seen=" + first.key + "\n", out.stderr);
    const seen = Object.assign({}, first, { notified: true });
    assert.deepEqual(JSON.parse(read(path.join(w.state, "status.json"))).attention, seen, "attention-seen rewrites the record");
    assert.deepEqual(status(w, runner).attention, seen, "a second render keeps it");
    for (const args of [["pause"], ["resume"], ["pause", "--pair", "docs"], ["resume", "--pair", "docs"]]) {
        assert.equal(cli(w, args, runner).status, 0);
        assert.deepEqual(status(w, runner).attention, seen, args.join(" ") + " keeps it");
    }
    write(path.join(w.stub, "mode"), "auth");
    cli(w, ["run"], runner);
    const next = status(w, runner).attention;
    assert.notEqual(next.key, first.key);
    assert.equal(next.notified, false, "a new key is not notified");
    for (const bad of [[], ["nope"], [first.key, "extra"]]) assert.equal(cli(w, ["attention-seen"].concat(bad), runner).status, 2, JSON.stringify(bad));
    // A failure that recovers and returns the same way notifies again.
    const u = world();
    assert.equal(cli(u, ["install"], runner).status, 0);
    addPair(u, runner);
    drive(u, "a.txt", "one\n", 1700000000);
    runOk(u, runner);
    write(path.join(u.stub, "mode"), "auth");
    cli(u, ["run"], runner);
    const refused = status(u, runner).attention;
    assert.equal(cli(u, ["attention-seen", refused.key], runner).status, 0);
    assert.equal(status(u, runner).attention.notified, true);
    fs.unlinkSync(path.join(u.stub, "mode"));
    runOk(u, runner);
    assert.equal(status(u, runner).attention, null);
    write(path.join(u.stub, "mode"), "auth");
    cli(u, ["run"], runner);
    const again = status(u, runner).attention;
    assert.deepEqual([again.key, again.notified], [refused.key, false], "a returned failure is not notified");
}

// Two pairs refused at once keep one attention key through a whole run:
// the renders as each pair starts and ends, which the rclone stand-in
// records, and the one after it.
function caseRunKey(runner) {
    const w = world();
    assert.equal(cli(w, ["install"], runner).status, 0);
    addPair(w, runner);
    const uploads = path.join(w.home, "inbox");
    fs.mkdirSync(uploads, { recursive: true });
    addPair(w, runner, { id: "up", label: "Agent uploads", remote: "Inbox", local: uploads });
    write(path.join(w.stub, "mode"), "auth");
    cli(w, ["run"], runner);
    const settled = status(w, runner).attention;
    assert.deepEqual(settled.reasons, ["authorization-required"]);
    const before = rcloneCalls(w).length;
    const out = cli(w, ["run"], runner);
    assert.equal(out.stdout, "pair=docs result=authorization-required\npair=up result=authorization-required\n", out.stderr);
    const during = rcloneCalls(w).slice(before).map(c => c.attention === null ? null : c.attention.key);
    assert.equal(during.length, 2);
    assert.deepEqual(during.concat([status(w, runner).attention.key]), [settled.key, settled.key, settled.key]);
}

// No credential value in any argv, log line, unit or status record.
function caseNoLeak() {
    for (const dir of fs.readdirSync(scratch)) {
        const statusFile = path.join(scratch, dir, "home", ".local", "state", "vgshell", "google-drive", "status.json");
        if (fs.existsSync(statusFile)) SEEN.push(read(statusFile));
        const pairs = path.join(path.dirname(statusFile), "pairs");
        for (const id of fs.existsSync(pairs) ? fs.readdirSync(pairs) : [])
            if (fs.existsSync(path.join(pairs, id, "state.json"))) SEEN.push(read(path.join(pairs, id, "state.json")));
        for (const name of ["rclone.calls", "curl.calls"])
            for (const call of jsonLines(path.join(scratch, dir, "stub", name))) SEEN.push(JSON.stringify(call.argv));
    }
    assert.ok(SEEN.length > 50);
    for (const text of SEEN) {
        for (const [account, value] of Object.entries(SECRETS))
            assert.ok(!String(text).includes(value), "the value of " + account + " leaked");
        for (const value of CONSENT_VALUES) assert.ok(!String(text).includes(value), "the consent token leaked");
        for (const value of [FRESH_ACCESS, "fake-refresh-d81e", "fake-access-55aa"]) assert.ok(!String(text).includes(value), "a token leaked");
    }
}

function caseFullDriveSharedFolder(runner) {
    const w = world();
    const local = path.join(w.home, "mirror", "shared");
    const added = cli(w, ["pair-add", "--definition", JSON.stringify({ id: "shared", label: "Shared", remote: "Shared", local: local })], runner);
    assert.equal(added.status, 0, added.stderr);
    write(path.join(w.drive, "Shared", "original.txt"), "drive\n");
    write(path.join(local, "local.txt"), "local\n");
    const ran = cli(w, ["run"], runner);
    assert.equal(ran.stdout, "pair=shared result=idle\n", ran.stderr);
    assert.equal(fs.existsSync(path.join(w.drive, "Shared", "local.txt")), true);
    assert.equal(read(path.join(w.drive, "Shared", "local.txt")), "local\n");
    assert.equal(fs.existsSync(path.join(w.second, "Shared", "local.txt")), false);
    assert.equal(fs.readdirSync(w.drive).filter(name => name === "Shared").length, 1);
}

function caseLocalAdd(runner) {
    const w = world();
    addPair(w, runner);
    write(path.join(w.mirror, "local-add.txt"), "local add\n");
    runOk(w, runner);
    assert.equal(read(path.join(w.drive, "Docs", "local-add.txt")), "local add\n");
}

function caseRemovedLocally(runner) {
    const w = world();
    addPair(w, runner);
    drive(w, "removed-local.txt", "drive copy\n", 1700000000);
    runOk(w, runner);
    fs.unlinkSync(path.join(w.mirror, "removed-local.txt"));
    runOk(w, runner);
    assert.equal(read(path.join(w.drive, "Docs", "removed-local.txt")), "drive copy\n");
    assert.equal(read(path.join(w.mirror, "removed-local.txt")), "drive copy\n");
    assert.deepEqual(status(w, runner).conflicts.map(c => [c.kind, c.path]), [["removed-locally", "removed-local.txt"]]);
}

function caseRemovedOnDriveReturns(runner) {
    const w = world();
    addPair(w, runner);
    drive(w, "removed-drive.txt", "local copy\n", 1700000000);
    runOk(w, runner);
    fs.unlinkSync(path.join(w.drive, "Docs", "removed-drive.txt"));
    runOk(w, runner);
    assert.equal(read(path.join(w.mirror, "removed-drive.txt")), "local copy\n");
    assert.equal(read(path.join(w.drive, "Docs", "removed-drive.txt")), "local copy\n");
    assert.deepEqual(status(w, runner).conflicts.map(c => [c.kind, c.path]), [["removed-on-drive", "removed-drive.txt"]]);
}

function caseBothChangedLocalNewer(runner) {
    const w = world();
    addPair(w, runner);
    drive(w, "local-newer.txt", "base\n", 1700000000);
    runOk(w, runner);
    drive(w, "local-newer.txt", "drive older\n", 1700000500);
    write(path.join(w.mirror, "local-newer.txt"), "local newer\n");
    fs.utimesSync(path.join(w.mirror, "local-newer.txt"), 1700001000, 1700001000);
    runOk(w, runner);
    assert.equal(read(path.join(w.drive, "Docs", "local-newer.txt")), "local newer\n");
    const found = status(w, runner).conflicts.find(c => c.path === "local-newer.txt");
    assert.equal(found.kind, "both-changed");
    assert.equal(Object.prototype.hasOwnProperty.call(found, "storedPath"), false);
}

// A both-changed file gone from both sides leaves the pair record at the
// next run, unless the record holds a kept copy, the only version left.
function caseBothChangedGoneBothSides(runner) {
    const w = world();
    addPair(w, runner);
    drive(w, "no-copy.txt", "base\n", 1700000000);
    drive(w, "kept.txt", "Drive version\n", 1700000000);
    runOk(w, runner);
    drive(w, "no-copy.txt", "drive older\n", 1700000500);
    write(path.join(w.mirror, "no-copy.txt"), "local newer\n");
    fs.utimesSync(path.join(w.mirror, "no-copy.txt"), 1700001000, 1700001000);
    write(path.join(w.mirror, "kept.txt"), "edited here, longer than before\n");
    fs.utimesSync(path.join(w.mirror, "kept.txt"), 1700000500, 1700000500);
    drive(w, "kept.txt", "Drive version changed\n", 1700001000);
    runOk(w, runner);
    const records = () => JSON.parse(read(path.join(w.state, "pairs", "docs", "state.json"))).records
        .map(r => [r.kind, r.path, typeof r.stored === "string"]).sort();
    assert.deepEqual(records(), [["both-changed", "kept.txt", true], ["both-changed", "no-copy.txt", false]]);
    for (const rel of ["no-copy.txt", "kept.txt"]) {
        fs.unlinkSync(path.join(w.drive, "Docs", rel));
        fs.unlinkSync(path.join(w.mirror, rel));
    }
    runOk(w, runner);
    assert.deepEqual(records(), [["both-changed", "kept.txt", true]]);
}

// An export of a Google-native document (the stand-in lists it at Size
// -1) comes down and never goes up, edited here or not, and a name with
// rclone filter characters is excluded as itself.
function caseExportNoUpload(runner) {
    const w = world();
    addPair(w, runner);
    const name = "Plan [draft] *v2*.docx";
    write(path.join(w.stub, "exports"), name + "\n");
    drive(w, name, "exported\n", 1700000000);
    runOk(w, runner);
    assert.equal(read(path.join(w.mirror, name)), "exported\n");
    write(path.join(w.mirror, name), "edited here\n");
    runOk(w, runner);
    assert.equal(read(path.join(w.drive, "Docs", name)), "exported\n");
    const upload = rcloneCalls(w).filter(c => c.argv[2] === "copy" && c.argv[5].startsWith(REMOTE_PREFIX));
    assert.ok(upload.length >= 2 && upload.every(c => c.argv.includes("--exclude-from")));
}

// After a Google Doc is renamed (or moved, or deleted) on Drive, the old
// export stays here, a removal to review, and never uploads in any later
// run.
function caseExportRenamedOnDrive(runner) {
    const w = world();
    addPair(w, runner);
    write(path.join(w.stub, "exports"), "Report.docx\n");
    drive(w, "Report.docx", "exported\n", 1700000000);
    runOk(w, runner);
    fs.renameSync(path.join(w.drive, "Docs", "Report.docx"), path.join(w.drive, "Docs", "Final.docx"));
    write(path.join(w.stub, "exports"), "Final.docx\n");
    runOk(w, runner);
    runOk(w, runner);
    assert.equal(fs.existsSync(path.join(w.drive, "Docs", "Report.docx")), false);
    assert.equal(read(path.join(w.mirror, "Report.docx")), "exported\n");
    assert.deepEqual(status(w, runner).conflicts.map(c => [c.kind, c.path]), [["removed-on-drive", "Report.docx"]]);
}

// A failed upload leg after a complete download keeps the baseline the
// download reached, so a later local edit is a local change, not a
// conflict with a Drive change the mirror already holds.
function caseFailedUploadKeepsBaseline(runner) {
    const w = world();
    addPair(w, runner);
    drive(w, "a.txt", "one\n", 1700000000);
    runOk(w, runner);
    drive(w, "a.txt", "two, from Drive\n", 1700003600);
    write(path.join(w.stub, "fail-upload"), "");
    runOk(w, runner, "error");
    assert.equal(read(path.join(w.mirror, "a.txt")), "two, from Drive\n");
    write(path.join(w.mirror, "a.txt"), "three, edited here\n");
    fs.utimesSync(path.join(w.mirror, "a.txt"), 1700007200, 1700007200);
    runOk(w, runner);
    assert.equal(read(path.join(w.drive, "Docs", "a.txt")), "three, edited here\n");
    assert.deepEqual(status(w, runner).conflicts, []);
}

// Names with a space, an en dash and a no-break space, as Drive allows.
const UNREADABLE = ["reports/Plan – first draft.pdf", "reports/Second gone.pdf"];
const DUPLICATE = "reports/Twice listed.txt";
// Another Google account than the signed-in ACCOUNT, and two md5 values.
const OTHER = "someone.else@example.com";
const MD5_ONE = "0f2d7d1a5b3e4c6a8b9d0e1f2a3b4c5d";
const MD5_TWO = "9e8d7c6b5a4f3e2d1c0b9a8f7e6d5c4b";

// One copy of a doubled name as the folder listing gives it: OWNER is
// its `owner` metadata, or null for a copy that names none, as a shared
// drive's file does; MD5 null for a Google-native document, which rclone
// lists with Size -1 and no md5.
function listedCopy(rel, id, size, md5, owner) {
    const name = rel.slice(rel.lastIndexOf("/") + 1);
    const item = { Path: name, Name: name, Size: size, MimeType: "text/plain", ModTime: "2026-10-13T00:00:00Z", IsDir: false, ID: id, Metadata: { "content-type": "text/plain" } };
    if (md5 !== null) item.Hashes = { md5: md5 };
    if (owner !== null) item.Metadata.owner = owner;
    return item;
}

// Each [rel, copies] of NAMES as a name Drive holds twice: the copy leg's
// notice, and its copies in the listing of its folder. The fixture Drive
// file the copy leg copies is the caller's.
function plantDoubled(w, names) {
    const listings = {};
    for (const [rel, copies] of names) {
        const folder = "vgsdrive:Docs" + (rel.includes("/") ? "/" + rel.slice(0, rel.lastIndexOf("/")) : "");
        listings[folder] = (listings[folder] || []).concat(copies);
    }
    write(path.join(w.stub, "duplicate"), names.map(n => n[0]).join("\n") + "\n");
    write(path.join(w.stub, "folder-listings"), JSON.stringify(listings));
}

// Two different copies of DUPLICATE the signed-in account owns.
const MINE_DIFFERENT = [listedCopy(DUPLICATE, "copy-1", 13, MD5_ONE, ACCOUNT), listedCopy(DUPLICATE, "copy-2", 20, MD5_TWO, ACCOUNT)];

function plantUnreadable(w, reason) {
    drive(w, "a.txt", "one\n", 1700000000);
    for (const rel of UNREADABLE) drive(w, rel, "a shortcut to nothing\n", 1700000000);
    write(path.join(w.stub, "unreadable"), UNREADABLE.join("\n") + "\n");
    write(path.join(w.stub, "unreadable-reason"), reason);
    drive(w, DUPLICATE, "listed twice\n", 1700000000);
    plantDoubled(w, [[DUPLICATE, MINE_DIFFERENT]]);
}

// The structured fields of a status record's conflict a duplicate or the
// needs rule decides.
function marks(c) {
    return { kind: c.kind, path: c.path, needs: c.needs, mine: c.mine, owner: c.owner };
}

// A download that copied every file but two Drive could not open, and met
// a name Drive holds twice: the pair is synced, the run exits 0, and the
// three files wait for review, once each for rclone's three attempts. A
// file that failed in the first attempt alone and then copied is not one.
// A file with no copy here names no local folder.
function caseUnreadableOnDrive(runner) {
    const w = world({ user: ACCOUNT });
    assert.equal(cli(w, ["install"], runner).status, 0);
    addPair(w, runner);
    plantUnreadable(w, DANGLING_REASON);
    write(path.join(w.stub, "recovered"), "a.txt");
    const out = cli(w, ["run"], runner);
    assert.equal(out.stdout, "pair=docs result=idle\n", out.stderr);
    assert.equal(out.status, 0);
    assert.deepEqual(mirrorFiles(w), ["a.txt", DUPLICATE]);
    const s = status(w, runner);
    assert.equal(s.pairs[0].state, "idle");
    assert.equal(s.pairs[0].lastError, null);
    assert.notEqual(s.pairs[0].lastSuccess, null);
    assert.deepEqual(s.conflicts.map(c => [c.kind, c.path, c.reason, c.localPath, c.needs]), [
        ["unreadable-on-drive", UNREADABLE[0], DANGLING_REASON, undefined, "nothing"],
        ["unreadable-on-drive", UNREADABLE[1], DANGLING_REASON, undefined, "nothing"],
        ["duplicate-different", DUPLICATE, undefined, path.join(w.mirror, DUPLICATE), "you"]
    ]);
    assert.equal(s.needsYou, 1);
    assert.deepEqual(s.attention.reasons, ["conflicts"]);
    return w;
}

// The same files failing again keep their records' time, so the attention
// key stands, also past the age at which other records are removed; once
// they copy, no record of them or of the doubled name stays.
function caseUnreadableClears(runner) {
    const w = caseUnreadableOnDrive(runner);
    const first = status(w, runner);
    runOk(w, runner);
    assert.deepEqual(status(w, runner).conflicts, first.conflicts);
    assert.equal(status(w, runner).attention.key, first.attention.key);
    const stateFile = path.join(w.state, "pairs", "docs", "state.json");
    const state = JSON.parse(read(stateFile));
    for (const record of state.records) record.since = "2000-01-01T00:00:00.000Z";
    write(stateFile, JSON.stringify(state));
    runOk(w, runner);
    assert.deepEqual(status(w, runner).conflicts.map(c => c.since), first.conflicts.map(() => "2000-01-01T00:00:00.000Z"));
    fs.unlinkSync(path.join(w.stub, "unreadable"));
    fs.unlinkSync(path.join(w.stub, "duplicate"));
    fs.unlinkSync(path.join(w.stub, "folder-listings"));
    runOk(w, runner);
    assert.deepEqual(mirrorFiles(w), ["a.txt", DUPLICATE].concat(UNREADABLE).sort());
    assert.deepEqual(status(w, runner).conflicts, []);
}

// A download that could not run to its end stays a failed sync with no
// file to review: a network cause that shows as file errors, an error
// count above the files named, and rclone's fatal exit.
const DOWNLOAD_FAILURES = [
    { name: "network cause", reason: OFFLINE_REASON, flag: null, state: "offline", kind: "offline" },
    { name: "error naming no file", reason: DANGLING_REASON, flag: "uncounted", state: "error", kind: "rclone-failed" },
    { name: "fatal exit", reason: DANGLING_REASON, flag: "fatal", state: "error", kind: "rclone-failed" }
];

function caseDownloadFailures(runner, only) {
    for (const row of DOWNLOAD_FAILURES.filter(r => only === undefined || r.name === only)) {
        const w = world();
        addPair(w, runner);
        plantUnreadable(w, row.reason);
        if (row.flag !== null) write(path.join(w.stub, row.flag), "");
        const out = cli(w, ["run"], runner);
        assert.equal(out.stdout, "pair=docs result=" + row.state + "\n", row.name + ": " + out.stderr);
        assert.equal(out.status, 1, row.name);
        const s = status(w, runner);
        assert.equal(s.pairs[0].lastError.kind, row.kind, row.name);
        assert.equal(s.pairs[0].lastSuccess, null, row.name);
        assert.deepEqual(s.conflicts, [], row.name);
    }
}

// A clean download that met a name Drive holds twice records it.
function caseDuplicateOnCleanRun(runner) {
    const w = world({ user: ACCOUNT });
    addPair(w, runner);
    drive(w, DUPLICATE, "listed twice\n", 1700000000);
    plantDoubled(w, [[DUPLICATE, MINE_DIFFERENT]]);
    const out = cli(w, ["run"], runner);
    assert.equal(out.stdout, "pair=docs result=idle\n", out.stderr);
    assert.equal(out.status, 0);
    assert.deepEqual(status(w, runner).conflicts.map(marks), [{ kind: "duplicate-different", path: DUPLICATE, needs: "you", mine: true, owner: undefined }]);
}

// A doubled name's record, from the folder listing alone: identical
// when every copy has the same md5 and size, else different; mine when
// the signed-in account owns a copy, compared without case; a record
// that is not mine names the copies' owner when one is named. USER is
// the account the token item names, null for a token that names none.
const DUPLICATE_ROWS = [
    { name: "identical copies the account owns", user: ACCOUNT, copies: [listedCopy(DUPLICATE, "c1", 13, MD5_ONE, ACCOUNT), listedCopy(DUPLICATE, "c2", 13, MD5_ONE, ACCOUNT)],
        want: { kind: "duplicate-identical", needs: "nothing", mine: true, owner: undefined } },
    { name: "different copies the account owns", user: ACCOUNT, copies: MINE_DIFFERENT,
        want: { kind: "duplicate-different", needs: "you", mine: true, owner: undefined } },
    { name: "one copy the account owns", user: ACCOUNT, copies: [listedCopy(DUPLICATE, "c1", 13, MD5_ONE, OTHER), listedCopy(DUPLICATE, "c2", 20, MD5_TWO, ACCOUNT.toUpperCase())],
        want: { kind: "duplicate-different", needs: "you", mine: true, owner: undefined } },
    { name: "different copies another account owns", user: ACCOUNT, copies: [listedCopy(DUPLICATE, "c1", 13, MD5_ONE, OTHER), listedCopy(DUPLICATE, "c2", 20, MD5_TWO, OTHER)],
        want: { kind: "duplicate-different", needs: "nothing", mine: false, owner: OTHER } },
    { name: "identical copies another account owns", user: ACCOUNT, copies: [listedCopy(DUPLICATE, "c1", 13, MD5_ONE, OTHER), listedCopy(DUPLICATE, "c2", 13, MD5_ONE, OTHER)],
        want: { kind: "duplicate-identical", needs: "nothing", mine: false, owner: OTHER } },
    { name: "Google-native documents", user: ACCOUNT, copies: [listedCopy(DUPLICATE, "c1", -1, null, ACCOUNT), listedCopy(DUPLICATE, "c2", -1, null, ACCOUNT)],
        want: { kind: "duplicate-different", needs: "you", mine: true, owner: undefined } },
    { name: "same md5, another size", user: ACCOUNT, copies: [listedCopy(DUPLICATE, "c1", 13, MD5_ONE, ACCOUNT), listedCopy(DUPLICATE, "c2", 14, MD5_ONE, ACCOUNT)],
        want: { kind: "duplicate-different", needs: "you", mine: true, owner: undefined } },
    { name: "a shared drive's copies name no owner", user: ACCOUNT, copies: [listedCopy(DUPLICATE, "c1", 13, MD5_ONE, null), listedCopy(DUPLICATE, "c2", 20, MD5_TWO, null)],
        want: { kind: "duplicate-different", needs: "nothing", mine: false, owner: undefined } },
    { name: "the token names no account", user: null, copies: MINE_DIFFERENT,
        want: { kind: "duplicate-different", needs: "nothing", mine: false, owner: ACCOUNT } }
];

function caseDuplicateRecords(runner, only) {
    for (const row of DUPLICATE_ROWS.filter(r => only === undefined || r.name === only)) {
        const w = world({ user: row.user });
        assert.equal(cli(w, ["install"], runner).status, 0);
        addPair(w, runner);
        drive(w, DUPLICATE, "listed twice\n", 1700000000);
        plantDoubled(w, [[DUPLICATE, row.copies]]);
        runOk(w, runner);
        const s = status(w, runner);
        assert.deepEqual(s.conflicts.map(marks), [Object.assign({ path: DUPLICATE }, row.want)], row.name);
        assert.equal(s.needsYou, row.want.needs === "you" ? 1 : 0, row.name);
        assert.deepEqual(s.attention === null ? [] : s.attention.reasons, row.want.needs === "you" ? ["conflicts"] : [], row.name);
        const stored = JSON.parse(read(path.join(w.state, "pairs", "docs", "state.json"))).records;
        assert.deepEqual(stored.map(r => [r.kind, r.mine, r.owner]), [[row.want.kind, row.want.mine, row.want.owner]], row.name + ": the pair record keeps the marks");
    }
}

// The folder listing that decides a doubled name is read-only, runs only
// when the copy met a doubled name, and once per folder that holds one.
// A listing that fails fails the sync as any other leg does.
function caseDuplicateListing(runner) {
    const w = world({ user: ACCOUNT });
    addPair(w, runner);
    drive(w, "a.txt", "one\n", 1700000000);
    runOk(w, runner);
    const metadataReads = () => rcloneCalls(w).filter(c => c.argv[2] === "lsjson" && c.argv.includes("--metadata"));
    assert.deepEqual(metadataReads(), [], "no doubled name, no folder listing");
    const second = "reports/Also twice.txt";
    const root = "Top twice.txt";
    for (const rel of [DUPLICATE, second, root]) drive(w, rel, "listed twice\n", 1700000000);
    plantDoubled(w, [
        [DUPLICATE, MINE_DIFFERENT],
        [second, [listedCopy(second, "c3", 5, MD5_ONE, ACCOUNT), listedCopy(second, "c4", 5, MD5_ONE, ACCOUNT)]],
        [root, [listedCopy(root, "c5", 5, MD5_ONE, OTHER), listedCopy(root, "c6", 7, MD5_TWO, OTHER)]]
    ]);
    runOk(w, runner);
    const reads = metadataReads();
    assert.deepEqual(reads.map(c => c.argv.slice(2, 11)), [
        ["lsjson", "--files-only", "--hash", "--hash-type", "md5", "--metadata", "--drive-metadata-owner", "read", "vgsdrive:Docs/reports"],
        ["lsjson", "--files-only", "--hash", "--hash-type", "md5", "--metadata", "--drive-metadata-owner", "read", "vgsdrive:Docs"]
    ]);
    for (const call of reads) assert.equal(call.argv[call.argv.indexOf("--drive-export-formats") + 1], "docx,xlsx,pptx,svg");
    assert.deepEqual(status(w, runner).conflicts.map(c => [c.path, c.kind, c.needs]).sort(), [
        [root, "duplicate-different", "nothing"],
        [second, "duplicate-identical", "nothing"],
        [DUPLICATE, "duplicate-different", "you"]
    ].sort());
    write(path.join(w.stub, "folder-listing-offline"), "");
    const out = cli(w, ["run"], runner);
    assert.equal(out.stdout, "pair=docs result=offline\n", out.stderr);
    assert.equal(status(w, runner).pairs[0].lastError.kind, "offline");
}

// Whether each kind of review record needs the user, from records as the
// runner writes them; then a record whose rows all need nothing asks for
// no attention, one row that needs the user brings the reason back, and a
// note added beside it keeps the key.
const NEEDS_ROWS = [
    [{ kind: "both-changed", path: "b.txt" }, "you"],
    [{ kind: "removed-locally", path: "l.txt" }, "nothing"],
    [{ kind: "removed-on-drive", path: "d.txt" }, "nothing"],
    [{ kind: "renamed", path: "r.txt", to: "r2.txt" }, "nothing"],
    [{ kind: "unreadable-on-drive", path: "s.lnk", reason: DANGLING_REASON }, "nothing"],
    [{ kind: "unreadable-on-drive", path: "u.pdf", reason: "failed to open source object: stand-in read error" }, "you"],
    [{ kind: "duplicate-identical", path: "i.txt", mine: true }, "nothing"],
    [{ kind: "duplicate-different", path: "m.txt", mine: true }, "you"],
    [{ kind: "duplicate-different", path: "o.txt", mine: false, owner: OTHER }, "nothing"]
];

function writeRecords(w, records) {
    const file = path.join(w.state, "pairs", "docs", "state.json");
    const state = fs.existsSync(file) ? JSON.parse(read(file)) : {};
    state.records = records.map(r => Object.assign({ since: "2026-10-13T00:00:00.000Z" }, r));
    write(file, JSON.stringify(state));
}

function caseNeedsAttention(runner) {
    const w = world();
    assert.equal(cli(w, ["install"], runner).status, 0);
    addPair(w, runner);
    drive(w, "a.txt", "one\n", 1700000000);
    runOk(w, runner);
    writeRecords(w, NEEDS_ROWS.map(row => row[0]));
    const all = status(w, runner);
    assert.deepEqual(all.conflicts.map(c => [c.path, c.needs]), NEEDS_ROWS.map(row => [row[0].path, row[1]]));
    assert.equal(all.needsYou, NEEDS_ROWS.filter(row => row[1] === "you").length);
    const notes = NEEDS_ROWS.filter(row => row[1] === "nothing").map(row => row[0]);
    writeRecords(w, notes);
    const quiet = status(w, runner);
    assert.equal(quiet.needsYou, 0);
    assert.equal(quiet.attention, null, "notes alone ask for no attention");
    const needing = NEEDS_ROWS.find(row => row[0].kind === "both-changed")[0];
    writeRecords(w, notes.slice(1).concat([needing]));
    const asked = status(w, runner);
    assert.equal(asked.needsYou, 1);
    assert.deepEqual(asked.attention.reasons, ["conflicts"]);
    writeRecords(w, notes.concat([needing]));
    assert.equal(status(w, runner).attention.key, asked.attention.key, "a note beside it keeps the key");
}

// Dismiss (VGS-1936): the popover's Dismiss keeps a row's key in the pause
// record, and the record lists it while the row stands, across renders, a
// pause and a pair list that cannot be read; a row that needs the user, a
// key that names no row and a key that is no key are refused. A change to
// the row makes a new key and drops the old one. A doubled name's key
// follows its copies, and a dismissal of a record written before records
// held `version` carries to the sync that adds it.
function caseDismiss(runner) {
    const w = world({ user: ACCOUNT });
    assert.equal(cli(w, ["install"], runner).status, 0);
    addPair(w, runner);
    drive(w, "a.txt", "one\n", 1700000000);
    runOk(w, runner);
    writeRecords(w, [{ kind: "removed-on-drive", path: "a.txt" }, { kind: "both-changed", path: "a.txt" }]);
    const controlFile = path.join(w.state, "control.json");
    const kept = () => JSON.parse(read(controlFile)).dismissed;
    const first = status(w, runner);
    const note = first.conflicts.find(c => c.needs === "nothing"), needing = first.conflicts.find(c => c.needs === "you");
    assert.ok(/^[0-9a-f]{16}$/.test(note.key) && note.key !== needing.key, "each row has its own key");
    assert.deepEqual(first.dismissed, []);
    const REFUSED = [
        ["a row that needs the user", needing.key, 1, /^google-drive: refused: dismiss=needs-you key=/m],
        ["a key that names no row", "ffffffffffffffff", 1, /^google-drive: refused: dismiss=unknown key=ffffffffffffffff$/m],
        ["a key that is no key", "a.txt", 2, /^google-drive: refused: key=a\.txt$/m]
    ];
    for (const [label, key, code, line] of REFUSED) {
        const out = cli(w, ["dismiss", key], runner);
        assert.equal(out.status, code, label + ": " + out.stderr);
        assert.match(out.stderr, line, label);
    }
    assert.deepEqual(status(w, runner).dismissed, [], "a refusal keeps nothing");
    const dismissed = cli(w, ["dismiss", note.key], runner);
    assert.equal(dismissed.status, 0, dismissed.stderr);
    assert.equal(dismissed.stdout, "dismissed=" + note.key + "\n");
    assert.deepEqual([JSON.parse(read(path.join(w.state, "status.json"))).dismissed, kept()], [[note.key], [note.key]], "the dismiss rewrites the record");
    assert.deepEqual(status(w, runner).dismissed, [note.key], "a render of the same row keeps it");
    for (const verb of ["pause", "resume"]) assert.equal(cli(w, [verb], runner).status, 0);
    assert.deepEqual(kept(), [note.key], "a pause keeps it");
    const pairsFile = path.join(w.home, ".config", "vgshell", "google-drive", "pairs.json");
    const pairs = read(pairsFile);
    write(pairsFile, "{\"pairs\": [");
    assert.equal(cli(w, ["status", "--quiet"], runner).status, 0);
    assert.deepEqual(kept(), [note.key], "a pair list that cannot be read drops nothing");
    write(pairsFile, pairs);
    writeRecords(w, [{ kind: "removed-on-drive", path: "a.txt", since: "2026-10-14T00:00:00.000Z" }, { kind: "both-changed", path: "a.txt" }]);
    const changed = status(w, runner);
    assert.notEqual(changed.conflicts.find(c => c.needs === "nothing").key, note.key, "a changed row has a new key");
    assert.deepEqual([changed.dismissed, kept()], [[], []], "the old key is dropped");

    // A doubled name: identical copies another account owns, which need
    // nothing.
    writeRecords(w, []);
    drive(w, DUPLICATE, "listed twice\n", 1700000000);
    const copies = modTime => [listedCopy(DUPLICATE, "c1", 13, MD5_ONE, OTHER), listedCopy(DUPLICATE, "c2", 13, MD5_ONE, OTHER)]
        .map(c => Object.assign(c, { ModTime: modTime }));
    plantDoubled(w, [[DUPLICATE, copies("2026-10-13T00:00:00Z")]]);
    runOk(w, runner);
    const doubled = () => status(w, runner).conflicts.find(c => c.path === DUPLICATE);
    const before = doubled();
    assert.equal(before.needs, "nothing");
    runOk(w, runner);
    assert.equal(doubled().key, before.key, "a sync of the same copies keeps the key");
    plantDoubled(w, [[DUPLICATE, copies("2026-10-15T00:00:00Z")]]);
    runOk(w, runner);
    assert.notEqual(doubled().key, before.key, "a changed copy makes a new key");
    // The record as a runner before `version` wrote it, dismissed; the next
    // sync adds the version and keeps the dismissal.
    const stateFile = path.join(w.state, "pairs", "docs", "state.json");
    const state = JSON.parse(read(stateFile));
    for (const r of state.records) delete r.version;
    write(stateFile, JSON.stringify(state));
    const unversioned = doubled();
    assert.equal(cli(w, ["dismiss", unversioned.key], runner).status, 0);
    runOk(w, runner);
    const versioned = status(w, runner);
    const row = versioned.conflicts.find(c => c.path === DUPLICATE);
    assert.notEqual(row.key, unversioned.key, "the sync adds the version");
    assert.deepEqual([versioned.dismissed, kept()], [[row.key], [row.key]], "the dismissal carries to the versioned record");
}

// Dismiss all (VGS-2726): one call keeps the key of every row that needs
// nothing, more rows than the popover lists (GoogleDriveLogic.CONFLICTS_MAX,
// 20) among them, once each beside a key one Dismiss kept, and keeps no row
// that needs the user. A second call with nothing left adds nothing and is
// no refusal; an argument is refused.
function caseDismissAll(runner) {
    const w = world({ user: ACCOUNT });
    assert.equal(cli(w, ["install"], runner).status, 0);
    addPair(w, runner);
    drive(w, "a.txt", "one\n", 1700000000);
    runOk(w, runner);
    const restored = Array.from({ length: 21 }, (_, i) => ({ kind: "removed-locally", path: "Vendor/receipt-" + i + ".pdf" }));
    writeRecords(w, NEEDS_ROWS.map(row => row[0]).concat(restored));
    const before = status(w, runner);
    const notes = before.conflicts.filter(c => c.needs === "nothing").map(c => c.key);
    const needing = before.conflicts.filter(c => c.needs === "you").map(c => c.key);
    assert.ok(notes.length > 20 && needing.length > 0, "more notes than the popover lists, beside rows that need the user");
    assert.equal(cli(w, ["dismiss", notes[0]], runner).status, 0);
    const all = cli(w, ["dismiss-all"], runner);
    assert.equal(all.status, 0, all.stderr);
    assert.equal(all.stdout, "dismissed-all=" + (notes.length - 1) + "\n");
    const after = status(w, runner);
    const kept = JSON.parse(read(path.join(w.state, "control.json"))).dismissed;
    assert.deepEqual([after.dismissed.slice().sort(), kept.slice().sort()], [notes.slice().sort(), notes.slice().sort()], "every note's key, once");
    assert.deepEqual([after.needsYou, after.attention], [before.needsYou, before.attention], "the rows that need the user still ask for attention");
    const again = cli(w, ["dismiss-all"], runner);
    assert.deepEqual([again.status, again.stdout], [0, "dismissed-all=0\n"], "nothing left to dismiss is no refusal");
    assert.deepEqual(status(w, runner).dismissed.slice().sort(), notes.slice().sort());
    const argued = cli(w, ["dismiss-all", notes[0]], runner);
    assert.equal(argued.status, 2, argued.stderr);
    assert.match(argued.stderr, /^google-drive: refused: argument=[0-9a-f]{16}$/m);
}

// The pair record's earlier doubled-name kind, which said nothing of the
// copies, is dropped on the first invocation, with no credential or
// network; the next sync that meets the name records it whole. A status
// record an earlier runner notified of stays notified across the change
// of key, so the update raises no notification; one it had not notified
// of stays not notified.
const MIGRATION_ROWS = [
    { name: "notified", notified: true },
    { name: "not notified", notified: false }
];

function caseDuplicateMigration(runner, only) {
    for (const row of MIGRATION_ROWS.filter(r => only === undefined || r.name === only)) {
        const w = world({ user: ACCOUNT });
        assert.equal(cli(w, ["install"], runner).status, 0);
        addPair(w, runner);
        drive(w, "a.txt", "one\n", 1700000000);
        runOk(w, runner);
        const stateFile = path.join(w.state, "pairs", "docs", "state.json");
        const old = JSON.parse(read(stateFile));
        old.records = [
            { kind: "duplicate-on-drive", path: DUPLICATE, since: "2026-10-13T00:00:00.000Z" },
            { kind: "both-changed", path: "b.txt", since: "2026-10-13T00:00:00.000Z" }
        ];
        write(stateFile, JSON.stringify(old));
        // The earlier runner's record: no needsYou, its key over every row.
        const earlier = JSON.parse(read(path.join(w.state, "status.json")));
        delete earlier.needsYou;
        earlier.attention = { reasons: ["conflicts"], key: "0123456789abcdef", notified: row.notified };
        write(path.join(w.state, "status.json"), JSON.stringify(earlier));
        write(path.join(w.state, "control.json"), JSON.stringify({ paused: false, pausedPairs: [], twoWaySync: false, notifiedKey: row.notified ? "0123456789abcdef" : null }));
        const out = cli(w, ["pairs"], runner);
        assert.equal(out.status, 0, row.name + ": " + out.stderr);
        assert.deepEqual(JSON.parse(read(stateFile)).records.map(r => r.kind), ["both-changed"], row.name);
        assert.equal(rcloneCalls(w).filter(c => c.argv.includes("--metadata")).length, 0, row.name + ": the migration lists nothing");
        const s = JSON.parse(read(path.join(w.state, "status.json")));
        assert.deepEqual([s.needsYou, s.attention.reasons, s.attention.notified], [1, ["conflicts"], row.notified], row.name);
        assert.deepEqual(status(w, runner).attention, s.attention, row.name + ": a later render keeps it");
        drive(w, DUPLICATE, "listed twice\n", 1700000000);
        plantDoubled(w, [[DUPLICATE, MINE_DIFFERENT]]);
        runOk(w, runner);
        assert.deepEqual(status(w, runner).conflicts.filter(c => c.path === DUPLICATE).map(marks), [{ kind: "duplicate-different", path: DUPLICATE, needs: "you", mine: true, owner: undefined }], row.name);
    }
}

// A changed Drive file whose download failed keeps the baseline of the
// copy here, and counts as no change: the sync that copies it later makes
// no conflict of it. Its older copy here names its folder.
function caseUnreadableKeepsBaseline(runner) {
    const w = world();
    addPair(w, runner);
    drive(w, "a.txt", "one\n", 1700000000);
    runOk(w, runner);
    drive(w, "a.txt", "two, from Drive\n", 1700003600);
    write(path.join(w.stub, "unreadable"), "a.txt\n");
    write(path.join(w.stub, "unreadable-reason"), DANGLING_REASON);
    runOk(w, runner);
    const held = status(w, runner);
    assert.deepEqual(held.conflicts.map(c => [c.kind, c.path, c.localPath]), [["unreadable-on-drive", "a.txt", path.join(w.mirror, "a.txt")]]);
    assert.deepEqual(held.pairs[0].changes, { added: 0, updated: 0 });
    assert.equal(read(path.join(w.mirror, "a.txt")), "one\n");
    fs.unlinkSync(path.join(w.stub, "unreadable"));
    runOk(w, runner);
    assert.equal(read(path.join(w.mirror, "a.txt")), "two, from Drive\n");
    assert.deepEqual(status(w, runner).conflicts, []);
}

// A pair with nothing synced whose only Drive file could not be copied,
// and whose Drive folder then goes away: the next sync has no download
// and keeps no record of that folder's files.
function caseUnreadableDriveFolderGone(runner) {
    const w = world();
    addPair(w, runner);
    drive(w, UNREADABLE[0], "a shortcut to nothing\n", 1700000000);
    write(path.join(w.stub, "unreadable"), UNREADABLE[0] + "\n");
    write(path.join(w.stub, "unreadable-reason"), DANGLING_REASON);
    plantDoubled(w, [[DUPLICATE, MINE_DIFFERENT]]);
    // An excluded file: the mirror exists and nothing uploads.
    write(path.join(w.mirror, "notes.swp"), "swap\n");
    runOk(w, runner);
    assert.deepEqual(status(w, runner).conflicts.map(c => c.kind), ["unreadable-on-drive", "duplicate-different"]);
    fs.rmSync(path.join(w.drive, "Docs"), { recursive: true, force: true });
    write(path.join(w.mirror, "first.txt"), "first\n");
    runOk(w, runner);
    assert.deepEqual(status(w, runner).conflicts, []);
}

// Two Drive-newer conflicts on one path keep two copies and two records.
function caseRepeatedConflict(runner) {
    const w = world();
    addPair(w, runner);
    drive(w, "n.md", "base\n", 1700000000);
    runOk(w, runner);
    for (const [round, at] of [[1, 1700001000], [2, 1700003000]]) {
        write(path.join(w.mirror, "n.md"), "edit " + round + " here\n");
        fs.utimesSync(path.join(w.mirror, "n.md"), at - 500, at - 500);
        drive(w, "n.md", "drive " + round + "\n", at);
        runOk(w, runner);
    }
    const kept = status(w, runner).conflicts.filter(c => c.path === "n.md").map(c => read(c.storedPath)).sort();
    assert.deepEqual(kept, ["edit 1 here\n", "edit 2 here\n"]);
}

// A path both sides hold with no baseline: a newer, different local file
// replaces Drive's and is recorded; an equal one is no conflict.
function caseSamePathNoBaseline(runner) {
    const w = world();
    addPair(w, runner);
    drive(w, "same.txt", "same\n", 1700000000);
    write(path.join(w.mirror, "same.txt"), "same\n");
    fs.utimesSync(path.join(w.mirror, "same.txt"), 1700000500, 1700000500);
    drive(w, "differs.txt", "drive's\n", 1700000000);
    write(path.join(w.mirror, "differs.txt"), "this computer's\n");
    fs.utimesSync(path.join(w.mirror, "differs.txt"), 1700000500, 1700000500);
    runOk(w, runner);
    assert.equal(read(path.join(w.drive, "Docs", "differs.txt")), "this computer's\n");
    assert.deepEqual(status(w, runner).conflicts.map(c => [c.kind, c.path, c.storedPath]), [["both-changed", "differs.txt", undefined]]);
}

// An old pair list the new judge refuses, such as an upload pair over a
// folder that holds a Git repository, is still migrated: every verb runs,
// the status reads the list as invalid, and Start again recovers.
function casePairListMigrationRefused(runner) {
    const w = world();
    const pairsFile = path.join(w.env.XDG_CONFIG_HOME, "vgshell", "google-drive", "pairs.json");
    const local = path.join(w.home, "outbox");
    fs.mkdirSync(path.join(local, "project", ".git"), { recursive: true });
    write(pairsFile, JSON.stringify({ pairs: [{ id: "uploads", label: "Uploads", direction: "upload", remote: "Up", local: local }] }));
    const s = status(w, runner);
    assert.deepEqual([s.state, s.lastError.kind], ["error", "pairs-invalid"]);
    assert.match(s.lastError.detail, /rule=repository-inside/);
    assert.equal(JSON.parse(read(pairsFile)).pairs[0].direction, undefined);
    const reset = cli(w, ["pairs-reset"], runner);
    assert.equal(reset.status, 0, reset.stderr);
    assert.deepEqual(JSON.parse(read(pairsFile)), { pairs: [] });
}

// Kept local edits the previous runner recorded get 30 days from the
// upgrade, not deletion by the first prune.
function caseStateMigrationKeepsCopies(runner) {
    const w = world();
    addPair(w, runner);
    const pairDir = path.join(w.state, "pairs", "docs");
    write(path.join(pairDir, "conflicts", "20200101T000000Z-1", "a.txt"), "kept edit\n");
    write(path.join(pairDir, "state.json"), JSON.stringify({
        state: "idle", startedAt: null, lastAttempt: null, lastSuccess: null, lastError: null, changes: null,
        localEdits: [{ path: "a.txt", stored: "20200101T000000Z-1/a.txt", at: "2020-01-01T00:00:00.000Z" }]
    }));
    drive(w, "a.txt", "drive\n", 1700000000);
    runOk(w, runner);
    const kept = status(w, runner).conflicts;
    assert.deepEqual(kept.map(c => [c.kind, c.path]), [["both-changed", "a.txt"]]);
    assert.equal(read(kept[0].storedPath), "kept edit\n");
    assert.ok(Date.now() - Date.parse(kept[0].since) < 3600 * 1000);
}

// Old client keys split across the two old clients: both keys come from
// the one client that holds both; with no complete client nothing is
// copied and the old accounts stay, so no key is lost.
function caseCredentialMigrationMixed(runner) {
    const w = world({ secrets: [] });
    for (const account of ["pull-client-id", "upload-client-id", "upload-client-secret", "upload-token"])
        write(path.join(w.stub, "secrets", account), OLD_SECRETS[account]);
    assert.equal(cli(w, ["probe"], runner).status, 0);
    assert.equal(read(path.join(w.stub, "secrets", "client-id")), "old-upload-client");
    assert.equal(read(path.join(w.stub, "secrets", "client-secret")), "old-upload-secret");
    const held = world({ secrets: [] });
    write(path.join(held.stub, "secrets", "pull-client-id"), OLD_SECRETS["pull-client-id"]);
    const out = cli(held, ["probe"], runner);
    assert.equal(out.status, 0, out.stderr);
    assert.match(out.stderr, /^google-drive: migration=held reason=credential-incomplete$/m);
    assert.equal(read(path.join(held.stub, "secrets", "pull-client-id")), "old-pull-client");
}

// Units an earlier runner installed are rewritten to name this runner on
// its next invocation; a refresh the user manager refuses leaves them
// stale and the verb still answers.
function caseStaleUnitsRefresh(runner) {
    const w = world();
    assert.equal(cli(w, ["install"], runner).status, 0);
    const unitFile = path.join(w.home, ".config", "systemd", "user", "vgs-google-drive.service");
    const engineRoot = path.join(w.home, ".local", "share", "vgshell", "google-drive", "engine");
    const hash = fs.readdirSync(engineRoot)[0];
    const installed = read(unitFile);
    write(unitFile, installed.split(hash).join("0000000000000000"));
    write(path.join(w.stub, "systemctl-fail"), "");
    const failed = status(w, runner);
    assert.equal(failed.units, "stale");
    assert.ok(failed.attention.reasons.includes("units-stale"));
    fs.rmSync(path.join(w.stub, "systemctl-fail"));
    assert.equal(status(w, runner).units, "installed");
    assert.equal(read(unitFile), installed);
}

// The layout the runner kept under its name before the rename to Google
// Drive, planted in W: a paused pair with an inventory and a kept copy,
// the setup log, an engine copy, the hourly units with the timer enabled
// and, unless KEYRING is false, the three keyring items, the token naming
// its account.
const OLD_NAME = "cloud-sync";
const OLD_KEPT = "20990101T000000Z-1/a.txt";

function oldPlaces(w) {
    return {
        config: path.join(w.env.XDG_CONFIG_HOME, "vgshell", OLD_NAME),
        state: path.join(w.env.XDG_STATE_HOME, "vgshell", OLD_NAME),
        data: path.join(w.env.XDG_DATA_HOME, "vgshell", OLD_NAME)
    };
}

function plantOldLayout(w, keyring) {
    fs.rmSync(path.join(w.state, "control.json"), { force: true });
    const old = oldPlaces(w);
    write(path.join(old.config, "pairs.json"), JSON.stringify({ pairs: [{ id: "docs", label: "Documents", remote: "Docs", local: w.mirror }] }, null, 2) + "\n");
    write(path.join(old.state, "control.json"), JSON.stringify({ paused: false, pausedPairs: ["docs"], twoWaySync: false, notifiedKey: null }, null, 2) + "\n");
    write(path.join(old.state, "pairs", "docs", "state.json"), JSON.stringify({
        state: "idle", startedAt: null, lastAttempt: null, lastSuccess: null, lastError: null, changes: null,
        records: [{ kind: "both-changed", path: "a.txt", stored: OLD_KEPT, since: new Date().toISOString() }]
    }, null, 2) + "\n");
    write(path.join(old.state, "pairs", "docs", "inventory.json"), JSON.stringify({ entries: { "a.txt": { size: 6, mtimeMs: 1, hash: null, id: null } } }, null, 2) + "\n");
    write(path.join(old.state, "pairs", "docs", "conflicts", OLD_KEPT), "kept edit\n");
    write(path.join(old.state, "setup.log"), "earlier line\n");
    write(path.join(old.data, "engine", "0000000000000000", OLD_NAME), "the previous runner\n", 0o755);
    const unitDir = path.join(w.env.XDG_CONFIG_HOME, "systemd", "user");
    write(path.join(unitDir, "vgs-cloud-sync.service"), "[Service]\nExecStart=" + path.join(old.data, "engine", "0000000000000000", OLD_NAME) + " run\n");
    write(path.join(unitDir, "vgs-cloud-sync.timer"), "[Timer]\nOnCalendar=hourly\n");
    write(path.join(w.stub, "enabled"), "vgs-cloud-sync.timer\n");
    if (keyring === false) return old;
    write(path.join(w.stub, "old-secrets", "client-id"), SECRETS["client-id"]);
    write(path.join(w.stub, "old-secrets", "client-secret"), SECRETS["client-secret"]);
    write(path.join(w.stub, "old-secrets", "token.user." + ACCOUNT), SECRETS["token"]);
    return old;
}

// Every file under each of DIRS, by path, with its bytes.
function snapshot(dirs) {
    const files = {};
    for (const dir of dirs) {
        const walk = d => {
            if (!fs.existsSync(d)) return;
            for (const entry of fs.readdirSync(d, { withFileTypes: true })) {
                const child = path.join(d, entry.name);
                if (entry.isDirectory()) walk(child);
                else files[child] = fs.readFileSync(child, "utf8");
            }
        };
        walk(dir);
    }
    return files;
}

// What Google Drive's Settings and Details tabs read from the
// runner's status record and probe, through the plugin's own judge.
function setupValues(w, runner) {
    const statusOut = cli(w, ["status"], runner);
    const probeOut = cli(w, ["probe"], runner);
    assert.equal(statusOut.status + probeOut.status, 0, statusOut.stderr + probeOut.stderr);
    const record = Logic.parseStatus(statusOut.stdout);
    const presence = Logic.parseProbe(probeOut.stdout);
    assert.ok(record.ok && presence.ok, JSON.stringify([record, presence]));
    // The judge runs in its own realm; JSON brings its answer into this one.
    return JSON.parse(JSON.stringify(Logic.statusValues(record.record, presence.presence, "", "", Date.now())));
}

// The units the systemctl stand-in holds enabled, sorted.
function enabledUnits(w) {
    const file = path.join(w.stub, "enabled");
    return fs.existsSync(file) ? read(file).split("\n").filter(Boolean).sort() : [];
}

const CREDENTIAL_ACCOUNTS = ["client-id", "client-secret", "token"];
const UNIT_HOLD = { exit: "held", reason: "old-service-activating" };
const FIRST_RENAME_CALLS = [
    "--user is-active vgs-cloud-sync.service",
    "--user disable --now vgs-cloud-sync.timer",
    "--user is-active vgs-cloud-sync.service",
    "--user daemon-reload",
    "--user enable --now vgs-google-drive.timer",
    "--user daemon-reload",
    "--user reset-failed vgs-cloud-sync.service vgs-cloud-sync.timer"
];
// Each state the rename can meet at the shell's first start, the hold it
// makes and what ends the hold. Every row then ends with the same moved
// home.
const RENAME_ROWS = [
    { name: "previous service idle", plant: () => {}, hold: null, calls: FIRST_RENAME_CALLS },
    {
        name: "previous service syncing",
        plant: w => write(path.join(w.stub, "old-run"), ""),
        hold: UNIT_HOLD,
        release: w => fs.unlinkSync(path.join(w.stub, "old-run")),
        calls: ["--user is-active vgs-cloud-sync.service"].concat(FIRST_RENAME_CALLS)
    },
    {
        name: "previous timer starts a sync as it is disabled",
        plant: w => write(path.join(w.stub, "fire-on-disable"), ""),
        hold: UNIT_HOLD,
        release: w => fs.unlinkSync(path.join(w.stub, "old-run")),
        calls: [
            "--user is-active vgs-cloud-sync.service",
            "--user disable --now vgs-cloud-sync.timer",
            "--user is-active vgs-cloud-sync.service",
            "--user enable --now vgs-cloud-sync.timer"
        ].concat(FIRST_RENAME_CALLS)
    },
    {
        name: "keyring locked",
        plant: w => { for (const account of CREDENTIAL_ACCOUNTS) write(path.join(w.stub, "old-secrets", account + ".locked"), ""); },
        hold: { exit: 0, reason: "credential-locked" },
        release: w => { for (const account of CREDENTIAL_ACCOUNTS) fs.unlinkSync(path.join(w.stub, "old-secrets", account + ".locked")); },
        calls: FIRST_RENAME_CALLS
    }
];

// The held invocation of ROW: a running previous sync refuses it with the
// code the plugin's service asks again on, with nothing moved and the
// previous timer enabled; a locked keyring holds its own step alone, and
// every reader takes the held items as locked, never as absent.
function assertRenameHeld(w, row, runner, out, before) {
    const old = oldPlaces(w);
    if (row.hold.exit === "held") {
        assert.equal(out.status, Logic.RUNNER_HELD, out.stderr);
        assert.match(out.stderr, new RegExp("^google-drive: refused: migration=held reason=" + row.hold.reason + "$", "m"));
        assert.equal(Logic.heldReason(out.stderr), "old-sync", "the service reads the runner's hold as a running previous sync");
        assert.deepEqual(snapshot(Object.values(old)), before);
        assert.deepEqual(fs.readdirSync(w.state), ["setup.log"]);
        assert.deepEqual(enabledUnits(w), ["vgs-cloud-sync.timer"]);
        return;
    }
    assert.equal(out.status, 0, out.stderr);
    for (const account of CREDENTIAL_ACCOUNTS)
        assert.match(out.stderr, new RegExp("^google-drive: migration=held reason=" + row.hold.reason + " account=" + account + "$", "m"));
    assert.ok(!/result=written/.test(out.stderr), out.stderr);
    for (const dir of Object.values(old)) assert.equal(fs.existsSync(dir), false, dir);
    assert.deepEqual(enabledUnits(w), ["vgs-google-drive.timer"]);
    assert.ok(fs.existsSync(path.join(w.state, "rename.pending")));
    assert.deepEqual(fs.readdirSync(path.join(w.stub, "secrets")), []);
    const probed = cli(w, ["probe"], runner);
    assert.deepEqual(JSON.parse(probed.stdout).credentials.map(c => c.presence), ["locked", "locked", "locked"]);
    assert.equal(setupValues(w, runner).account.text, "Keyring locked");
    assert.equal(cli(w, ["resume", "--pair", "docs"], runner).status, 0);
    assert.equal(cli(w, ["run"], runner).stdout, "pair=docs result=authorization-required\n");
    assert.equal(JSON.parse(read(path.join(w.state, "pairs", "docs", "state.json"))).lastError.kind, "credential-locked");
    assert.equal(cli(w, ["pause", "--pair", "docs"], runner).status, 0);
    assert.match(cli(w, ["authorize"], runner).stderr, /^google-drive: refused: credential=locked account=client-id$/m);
}

// A home with the layout of the plugin's name before the rename, its
// hourly units installed and enabled, a paused pair and all three keyring
// items, and the setup log a floating TUI already holds open under the new
// name, in each state of RENAME_ROWS: the invocation that state allows
// moves everything, installs the units under the new name, keeps both
// setup logs with the TUI's file in place and leaves nothing under the old
// name, and an hourly timer is enabled throughout. A further invocation
// changes nothing.
function caseRenameMigration(runner, only) {
    for (const row of RENAME_ROWS.filter(r => only === undefined || r.name === only)) {
        const w = world({ secrets: [] });
        const old = plantOldLayout(w);
        write(path.join(w.state, "setup.log"), "later line\n");
        const tuiLog = fs.statSync(path.join(w.state, "setup.log")).ino;
        row.plant(w);
        const unitDir = path.join(w.env.XDG_CONFIG_HOME, "systemd", "user");
        let out = cli(w, ["status"], runner);
        if (row.hold !== null) {
            assertRenameHeld(w, row, runner, out, snapshot(Object.values(old)));
            row.release(w);
            out = cli(w, ["status"], runner);
        }
        assert.equal(out.status, 0, row.name + ": " + out.stderr);
        assert.match(out.stderr, /^google-drive: migration=rename old=cloud-sync result=written$/m);
        for (const dir of Object.values(old)) assert.equal(fs.existsSync(dir), false, dir);
        assert.equal(fs.existsSync(path.join(w.state, "rename.pending")), false);
        assert.deepEqual(read(path.join(w.env.XDG_CONFIG_HOME, "vgshell", "google-drive", "pairs.json")), JSON.stringify({ pairs: [{ id: "docs", label: "Documents", remote: "Docs", local: w.mirror }] }, null, 2) + "\n");
        assert.deepEqual(JSON.parse(read(path.join(w.state, "control.json"))).pausedPairs, ["docs"]);
        assert.deepEqual(JSON.parse(read(path.join(w.state, "pairs", "docs", "inventory.json"))).entries["a.txt"].size, 6);
        assert.equal(fs.statSync(path.join(w.state, "setup.log")).ino, tuiLog);
        assert.equal(read(path.join(w.state, "setup.log")), "later line\n");
        assert.equal(read(path.join(w.state, "setup.before-rename.log")), "earlier line\n");
        const s = JSON.parse(out.stdout);
        assert.deepEqual([s.units, s.pairs.map(p => [p.id, p.state])], ["installed", [["docs", "paused"]]]);
        assert.deepEqual(s.conflicts.map(c => c.storedPath), [path.join(w.state, "pairs", "docs", "conflicts", OLD_KEPT)]);
        assert.equal(read(s.conflicts[0].storedPath), "kept edit\n");
        // Nothing moved while the previous service read busy, and the
        // previous units went after the new ones were in.
        assert.equal(fs.existsSync(path.join(w.stub, "moved-early")), false);
        assert.deepEqual(read(path.join(w.stub, "systemctl.calls")).trim().split("\n"), row.calls, row.name);
        assert.deepEqual(enabledUnits(w), ["vgs-google-drive.timer"]);
        assert.deepEqual(fs.readdirSync(unitDir).sort(), ["vgs-google-drive.service", "vgs-google-drive.timer"]);
        assert.match(read(path.join(unitDir, "vgs-google-drive.timer")), /^OnCalendar=hourly$/m);
        const engines = fs.readdirSync(path.join(w.env.XDG_DATA_HOME, "vgshell", "google-drive", "engine"));
        assert.equal(engines.length, 1);
        assert.ok(read(path.join(unitDir, "vgs-google-drive.service")).includes(path.join(engines[0], "google-drive")));
        assert.deepEqual(fs.readdirSync(path.join(w.stub, "old-secrets")), []);
        assert.deepEqual(fs.readdirSync(path.join(w.stub, "secrets")).sort(), ["client-id", "client-secret", "token.user." + ACCOUNT]);
        for (const [account, file] of [["client-id", "client-id"], ["client-secret", "client-secret"], ["token", "token.user." + ACCOUNT]])
            assert.equal(read(path.join(w.stub, "secrets", file)), SECRETS[account], account);
        const values = setupValues(w, runner);
        assert.deepEqual([values.schedule.tone, values.firstPair.tone, values.account.tone, values.keys.map(k => k.value)],
            ["ok", "ok", "ok", ["present", "present"]], row.name);
        assert.equal(cli(w, ["probe"], runner).stdout, JSON.stringify({ credentials: [
            { account: "client-id", presence: "present", needed: true },
            { account: "client-secret", presence: "present", needed: true },
            { account: "token", presence: "present", needed: true, user: ACCOUNT }
        ] }) + "\n");

        if (row.name === "previous service idle") {
            for (const name of ["vgs-cloud-sync.service", "vgs-google-drive.service"])
                write(path.join(w.run, "systemd", "user", name + ".d", "90-vgs-google-drive-migrate.conf"), "[Service]\nExecStopPost=\n");
            assert.equal(cli(w, ["probe"], runner).status, 0);
            for (const name of ["vgs-cloud-sync.service", "vgs-google-drive.service"])
                assert.equal(fs.existsSync(path.join(w.run, "systemd", "user", name + ".d", "90-vgs-google-drive-migrate.conf")), false);
        }

        const places = [w.home, path.join(w.stub, "secrets"), path.join(w.stub, "old-secrets")];
        const before = snapshot(places);
        const calls = ["systemctl.calls", "secret-tool.calls"].map(name => read(path.join(w.stub, name)));
        const again = cli(w, ["probe"], runner);
        assert.equal(again.status, 0, again.stderr);
        assert.ok(!/migration=/.test(again.stderr), again.stderr);
        assert.deepEqual(snapshot(places), before);
        assert.deepEqual(["systemctl.calls", "secret-tool.calls"].map(name => read(path.join(w.stub, name))), calls);
    }
}

// Disabled startup shares the rename operations, but stops active old and
// partial-new services and never enables a schedule or invokes a sync.
// A failed stop or locked keyring keeps the source data for the next start.
function caseDisabledMigration(runner, only) {
    const partialInstall = w => {
        const units = path.join(w.env.XDG_CONFIG_HOME, "systemd", "user");
        const stopPost = JSON.parse(read(path.join(w.stub, "stop-post-commands")))["vgs-google-drive.service"];
        write(path.join(units, "vgs-google-drive.service"), "[Service]\nExecStopPost=" + stopPost.map(word => JSON.stringify(word)).join(" ") + "\n");
        write(path.join(units, "vgs-google-drive.timer"), "partial timer\n");
        write(path.join(w.stub, "enabled"), "vgs-cloud-sync.timer\nvgs-google-drive.timer\n");
        write(path.join(w.stub, "new-run"), "");
    };
    const rows = [
        { name: "disabled", plant: () => {} },
        { name: "active old service", plant: w => write(path.join(w.stub, "old-run"), "") },
        { name: "partial new install", plant: partialInstall },
        { name: "locked keyring", plant: w => {
            for (const account of CREDENTIAL_ACCOUNTS) write(path.join(w.stub, "old-secrets", account + ".locked"), "");
        }, release: w => {
            for (const account of CREDENTIAL_ACCOUNTS) fs.unlinkSync(path.join(w.stub, "old-secrets", account + ".locked"));
        } },
        ...["stop-fail", "stop-unconfirmed"].map(marker => ({ name: marker, plant: w => {
            partialInstall(w);
            write(path.join(w.stub, "old-run"), "");
            write(path.join(w.stub, marker), "");
        }, release: w => fs.unlinkSync(path.join(w.stub, marker)), stopHeld: true }))
    ];
    for (const row of rows.filter(row => only === undefined || row.name === only)) {
        const w = world({ secrets: [] });
        const old = plantOldLayout(w);
        const oldEngine = path.join(old.data, "engine", "0000000000000000", OLD_NAME);
        write(oldEngine, read(runner || RUNNER), 0o755);
        const partialEngine = path.join(w.env.XDG_DATA_HOME, "vgshell", "google-drive", "engine", "partial", "google-drive");
        const oldStatus = [process.execPath, oldEngine, "status", "--quiet"];
        const partialStatus = [process.execPath, partialEngine, "status", "--quiet"];
        write(partialEngine, read(runner || RUNNER), 0o755);
        write(path.join(w.stub, "stop-post-commands"), JSON.stringify({ "vgs-cloud-sync.service": oldStatus, "vgs-google-drive.service": partialStatus }));
        row.plant(w);
        const before = snapshot(Object.values(old));
        const assertCleanStop = () => {
            for (const name of ["vgs-cloud-sync.service", "vgs-google-drive.service"])
                assert.equal(fs.existsSync(path.join(w.run, "systemd", "user", name + ".d", "90-vgs-google-drive-migrate.conf")), false, row.name + ": " + name);
            assert.equal(fs.existsSync(path.join(w.stub, "stop-post-executed")), false, row.name);
        };
        let out;
        if (runner === undefined) {
            out = childProcess.spawnSync(path.join(path.dirname(RUNNER), "..", "migrate"), ["disabled"], { env: w.env, encoding: "utf8", timeout: 120000 });
        } else out = cli(w, ["migrate", "disabled"], runner);
        assertCleanStop();
        if (row.release) {
            assert.equal(out.status, 75, row.name + ": " + out.stderr);
            assert.deepEqual(enabledUnits(w), [], row.name);
            if (row.stopHeld) {
                assert.deepEqual(snapshot(Object.values(old)), before);
                assert.ok(fs.existsSync(path.join(w.stub, "old-secrets", "token.user." + ACCOUNT)));
            } else {
                assert.ok(fs.existsSync(path.join(w.state, "rename.pending")));
                assert.ok(fs.existsSync(path.join(w.stub, "old-secrets", "token.user." + ACCOUNT)));
                assert.equal(fs.existsSync(path.join(w.stub, "secret-tool.calls")), false);
            }
            row.release(w);
            out = cli(w, ["migrate", "disabled"], runner);
            assertCleanStop();
        }
        assert.equal(out.status, 0, row.name + ": " + out.stderr);
        assert.deepEqual(enabledUnits(w), [], row.name);
        assert.equal(fs.existsSync(path.join(w.stub, "old-run")), false);
        assert.equal(fs.existsSync(path.join(w.stub, "new-run")), false);
        if (row.name === "active old service") assert.ok(fs.existsSync(path.join(w.stub, "old-run-stopped")));
        for (const dir of Object.values(old)) assert.equal(fs.existsSync(dir), false, row.name + ": " + dir);
        for (const name of ["vgs-cloud-sync.service", "vgs-cloud-sync.timer"])
            assert.equal(fs.existsSync(path.join(w.env.XDG_CONFIG_HOME, "systemd", "user", name)), false);
        assert.deepEqual(fs.readdirSync(path.join(w.stub, "old-secrets")), []);
        assert.equal(fs.existsSync(path.join(w.state, "rename.pending")), false);
        assert.equal(read(path.join(w.state, "pairs", "docs", "conflicts", OLD_KEPT)), "kept edit\n");
        const calls = read(path.join(w.stub, "systemctl.calls"));
        assert.ok(!calls.split("\n").some(line => /--user (enable|start) /.test(line)), row.name + ": " + calls);
        for (const name of ["rclone.calls", "curl.calls"]) assert.equal(fs.existsSync(path.join(w.stub, name)), false);
        const places = [w.home, path.join(w.stub, "secrets"), path.join(w.stub, "old-secrets")];
        const after = snapshot(places);
        assert.equal(cli(w, ["migrate", "disabled"], runner).status, 0);
        assert.deepEqual(snapshot(places), after);
        assert.equal(read(path.join(w.stub, "systemctl.calls")), calls);
        assert.deepEqual(status(w, runner).pairs.map(pair => [pair.id, pair.state]), [["docs", "paused"]]);
        for (const name of ["rclone.calls", "curl.calls"]) assert.equal(fs.existsSync(path.join(w.stub, name)), false);
    }
}

// A rename on a home whose units were never installed, held inside its
// keyring step after every directory has moved, and a sign-out started
// then: the sign-out waits for the rename on the state lock, so the token
// the rename moves is the one it clears and no sign-in comes back.
async function caseRenameConcurrent(runner) {
    const w = world({ secrets: [] });
    plantOldLayout(w);
    for (const unit of ["vgs-cloud-sync.service", "vgs-cloud-sync.timer"]) fs.unlinkSync(path.join(w.env.XDG_CONFIG_HOME, "systemd", "user", unit));
    // flock, logged: a call that waits names -w first.
    fs.unlinkSync(path.join(w.bin, "flock"));
    write(path.join(w.bin, "flock"), "#!" + HOST.bash + "\nprintf '%s\\n' \"$*\" >>" + JSON.stringify(path.join(w.stub, "flock.calls")) + "\nexec " + JSON.stringify(HOST.flock) + " \"$@\"\n", 0o755);
    const waits = () => fs.existsSync(path.join(w.stub, "flock.calls")) ? read(path.join(w.stub, "flock.calls")).split("\n").filter(line => line.startsWith("-w ")).length : 0;
    const made = childProcess.spawnSync(HOST.mkfifo, [path.join(w.stub, "release")]);
    assert.equal(made.status, 0, String(made.stderr));
    write(path.join(w.stub, "block-store"), "token");
    const rename = spawnRunner(w, ["status"], runner);
    let signOut = null;
    try {
        await waitFor(path.join(w.stub, "store-blocked"), "the rename's token store");
        for (const dir of Object.values(oldPlaces(w))) assert.equal(fs.existsSync(dir), false, dir);
        assert.equal(fs.existsSync(path.join(w.state, "rename.pending")), true, "moved directories keep the pending rename record before token storage");
        const before = waits();
        signOut = spawnRunner(w, ["sign-out"], runner);
        const deadline = Date.now() + 30000;
        while (waits() === before) {
            if (Date.now() > deadline) throw new Error("timed out waiting for the sign-out's lock wait");
            await sleep(20);
        }
        while (!release(w)) await sleep(20);
        const [renamed, signedOut] = await Promise.all([rename.done, signOut.done]);
        assert.equal(renamed.code, 0, renamed.stderr);
        assert.equal(signedOut.code, 0, signedOut.stderr);
        assert.equal(signedOut.stdout, "signed-out=drive\n");
        assert.deepEqual(fs.readdirSync(path.join(w.stub, "old-secrets")), []);
        assert.deepEqual(fs.readdirSync(path.join(w.stub, "secrets")).sort(), ["client-id", "client-secret"]);
    } finally {
        // A stand-in still waiting on the fifo outlives a killed runner.
        release(w);
        for (const started of [rename, signOut]) if (started !== null && started.child.exitCode === null && started.child.signalCode === null) {
            started.child.kill("SIGKILL");
            await started.exited;
        }
    }
}

function casePruneConflictStorage(runner) {
    for (const twoWaySync of [false, true]) {
    const w = twoWaySync ? twoWayWorld(runner) : world();
    if (twoWaySync) initialize(w, runner);
    else addPair(w, runner);
    const old = path.join(w.state, "pairs", "docs", "conflicts", "20000101T000000Z-1", "old.txt");
    const young = path.join(w.state, "pairs", "docs", "conflicts", "29990101T000000Z-1", "young.txt");
    write(old, "old");
    write(young, "young");
    const stateFile = path.join(w.state, "pairs", "docs", "state.json");
    write(stateFile, JSON.stringify(Object.assign(fs.existsSync(stateFile) ? JSON.parse(read(stateFile)) : {}, {
        records: [{ kind: "both-changed", path: "old-record.txt", since: "2000-01-01T00:00:00.000Z" }]
    })));
    drive(w, "a.txt", "one\n", 1700000000);
    runOk(w, runner);
    assert.equal(fs.existsSync(old), false);
    assert.equal(fs.existsSync(young), true);
    assert.ok(!status(w, runner).conflicts.some(c => c.path === "old-record.txt"));
    }
}

// Deletion is available only through the admitted bisync route, never a
// standalone destructive command. Copy backup is download-only.
const approvedPasses = new Map();
function assertNoDeletingArgv(w) {
    for (const [index, call] of rcloneCalls(w).entries()) {
        const words = call.argv;
        const shown = JSON.stringify(words);
        assert.ok(!/^(sync|move|moveto|delete|deletefile|purge|rmdir|rmdirs|cleanup|dedupe)$/.test(words[2]), shown);
        for (const word of words) {
            assert.ok(!word.startsWith("--delete") && !word.startsWith("--remove-") && word !== "--drive-use-trash=false", shown);
            assert.ok(!["--force", "--ignore-errors", "--inplace", "--backup-dir2", "--ignore-listing-checksum", "--no-slow-hash", "--slow-hash-sync-only"].includes(word), shown);
        }
        if (words[2] === "bisync") {
            const approved = approvedPasses.get(w.stub)?.get(index);
            assert.equal(words[words.indexOf("--max-delete") + 1], approved === undefined ? "50" : "100", shown);
            if (approved !== undefined) {
                assert.equal(words.includes("--dry-run"), approved, shown);
                assert.ok(!words.includes("--resync"), shown);
            }
            assert.equal(words[words.indexOf("--max-lock") + 1], "2m", shown);
            assert.ok(words.includes("--recover") && words.includes("--resilient"), shown);
        }
        const at = words.indexOf("--backup-dir");
        if (at === -1) continue;
        const copyDownload = words[3] === "--update" && words[4].startsWith(REMOTE_PREFIX);
        const exportDownload = words[2] === "copy" && words[3].startsWith(REMOTE_PREFIX)
            && words[4].startsWith(path.join(w.state, "pairs") + "/") && words[4].endsWith("/exports");
        assert.ok(copyDownload || exportDownload, "backup only on the download leg: " + shown);
        assert.ok(words[at + 1].startsWith(path.join(w.state, "pairs") + "/"), "backup inside the pair records: " + shown);
    }
}

function caseForbiddenRcloneArgv(runner) {
    const w = world();
    addPair(w, runner);
    drive(w, "a.txt", "one\n", 1700000000);
    runOk(w, runner);
    write(path.join(w.mirror, "b.txt"), "two\n");
    runOk(w, runner);
    assertNoDeletingArgv(w);
}

// Every world the cases made, so the argv rule holds over every run.
function assertNoDeletingArgvAnywhere() {
    let checked = 0;
    let removals = 0;
    for (const name of fs.readdirSync(scratch)) {
        if (!/^w\d+$/.test(name)) continue;
        const root = path.join(scratch, name);
        assertNoDeletingArgv({ stub: path.join(root, "stub"), state: path.join(root, "home", ".local", "state", "vgshell", "google-drive") });
        checked += 1;
        for (const { argv, stdin } of jsonLines(path.join(root, "stub", "curl.calls"))) {
            const shown = JSON.stringify(argv);
            const url = argv[argv.length - 1];
            assert.ok(!shown.includes("DELETE") && !/trashed["\\]*:|addParents/.test(shown + stdin), shown);
            if (!argv.includes("--request")) assert.ok(url === ABOUT_URL || url === TOKEN_URL || /^[^?]+\/files\/[\w-]+\?supportsAllDrives=true&fields=id,/.test(url) || /^[^?]+\/files\?q='\w+'%20in%20parents%20and%20trashed%3Dfalse&/.test(url), shown);
            else {
                removals += 1;
                assert.equal(argv[argv.indexOf("--request") + 1], "PATCH", shown);
                assert.equal(argv[argv.indexOf("--data") + 1], "{}", shown);
                assert.match(url, /^https:\/\/www\.googleapis\.com\/drive\/v3\/files\/[\w-]+\?removeParents=[\w-]+&supportsAllDrives=true&fields=id,parents$/);
            }
        }
    }
    assert.equal(checked, worlds);
    assert.ok(removals > 0, "no case took a file out of a folder");
}

const OLD_SECRETS = {
    "pull-client-id": "old-pull-client",
    "pull-client-secret": "old-pull-secret",
    "pull-token": "old-pull-token",
    "upload-client-id": "old-upload-client",
    "upload-client-secret": "old-upload-secret",
    "upload-token": "old-upload-token"
};

function plantOldSecrets(w) {
    for (const [account, value] of Object.entries(OLD_SECRETS)) write(path.join(w.stub, "secrets", account), value);
}

function assertMigratedSecrets(w) {
    assert.equal(read(path.join(w.stub, "secrets", "client-id")), "old-pull-client");
    assert.equal(read(path.join(w.stub, "secrets", "client-secret")), "old-pull-secret");
    assert.deepEqual(tokenItems(w), []);
    for (const account of Object.keys(OLD_SECRETS))
        assert.equal(fs.existsSync(path.join(w.stub, "secrets", account)), false, account);
}

// The first run of the new runner over the previous version's files: the
// six old keyring accounts go, the client keys move to the one credential,
// no token is kept, so the status asks for Connect; the pair list, the
// pair's state and its inventory are rewritten in the new form.
function caseCredentialMigration(runner) {
    const w = world({ secrets: [] });
    plantOldSecrets(w);
    const pairsFile = path.join(w.env.XDG_CONFIG_HOME, "vgshell", "google-drive", "pairs.json");
    write(pairsFile, JSON.stringify({ pairs: [{ id: "docs", label: "Documents", direction: "pull", remote: "Docs", local: w.mirror }] }));
    const pairDir = path.join(w.state, "pairs", "docs");
    write(path.join(pairDir, "state.json"), JSON.stringify({
        state: "idle", startedAt: null, lastAttempt: null, lastSuccess: null, lastError: null, changes: null,
        localEdits: [{ path: "a.txt", stored: "20990101T000000Z-1/a.txt", at: "2099-01-01T00:00:00.000Z" }]
    }));
    write(path.join(pairDir, "conflicts", "20990101T000000Z-1", "a.txt"), "kept edit\n");
    write(path.join(pairDir, "inventory.json"), JSON.stringify({ entries: {
        "b.txt": { size: 1, mtimeMs: 1, hash: null, id: null, state: "removed-on-drive", since: "2099-01-01T00:00:00.000Z" }
    } }));
    const out = cli(w, ["run"], runner);
    assert.equal(out.stdout, "pair=docs result=authorization-required\n", out.stderr);
    assertMigratedSecrets(w);
    assert.deepEqual(JSON.parse(read(pairsFile)), { pairs: [{ id: "docs", label: "Documents", local: w.mirror, remote: "Docs" }] });
    const state = JSON.parse(read(path.join(pairDir, "state.json")));
    assert.equal(Object.prototype.hasOwnProperty.call(state, "localEdits"), false);
    assert.deepEqual(state.records.map(r => [r.kind, r.path]).sort(), [["both-changed", "a.txt"], ["removed-on-drive", "b.txt"]]);
    assert.equal(JSON.parse(read(path.join(pairDir, "inventory.json"))).entries["b.txt"].state, undefined);
    const s = status(w, runner);
    assert.equal(s.pairs[0].state, "authorization-required");
    assert.deepEqual([s.lastError.kind, s.lastError.account], ["credential-absent", "token"]);
    assert.ok(s.attention.reasons.includes("authorization-required"));
}

// The shell probes at start, so the probe migrates too.
function caseCredentialMigrationProbe(runner) {
    const w = world({ secrets: [] });
    plantOldSecrets(w);
    const probe = cli(w, ["probe"], runner);
    assert.equal(probe.status, 0, probe.stderr);
    assertMigratedSecrets(w);
    const rows = JSON.parse(probe.stdout).credentials.map(c => [c.account, c.presence]);
    assert.deepEqual(rows, [["client-id", "present"], ["client-secret", "present"], ["token", "absent"]]);
}

// A pair never synced whose Drive folder does not exist yet: the upload
// leg creates it.
function caseMissingRemoteFirstSync(runner) {
    const w = world();
    addPair(w, runner);
    write(path.join(w.mirror, "first.txt"), "first\n");
    const out = cli(w, ["run"], runner);
    assert.equal(out.stdout, "pair=docs result=idle\n", out.stderr);
    assert.equal(read(path.join(w.drive, "Docs", "first.txt")), "first\n");
}

// A synced pair whose Drive folder went away is an error, not a re-upload.
function caseMissingRemoteWithBaseline(runner) {
    const w = world();
    addPair(w, runner);
    drive(w, "a.txt", "one\n", 1700000000);
    runOk(w, runner);
    fs.rmSync(path.join(w.drive, "Docs"), { recursive: true, force: true });
    const out = cli(w, ["run"], runner);
    assert.equal(out.stdout, "pair=docs result=error\n", out.stderr);
    assert.equal(status(w, runner).lastError.kind, "source-missing");
    assert.equal(fs.existsSync(path.join(w.drive, "Docs")), false);
}

// ---------------------------------------------------- initialized two-way

function twoWayWorld(runner) {
    const w = world({ ids: true, user: ACCOUNT, twoWaySync: true });
    addPair(w, runner);
    seedEqual(w, "Docs", w.mirror);
    return w;
}

function seedEqual(w, remote, local) {
    for (let i = 0; i < 24; i++) {
        const rel = "neutral-" + i + ".txt";
        for (const root of [path.join(w.drive, remote), local]) {
            write(path.join(root, rel), "unchanged neutral " + i + "\n");
            fs.utimesSync(path.join(root, rel), 1700000000, 1700000000);
        }
    }
    for (const root of [path.join(w.drive, remote), local]) {
        write(path.join(root, "RCLONE_TEST"), "access sentinel\n");
        fs.utimesSync(path.join(root, "RCLONE_TEST"), 1700000000, 1700000000);
    }
}

function equalFile(w, rel, bytes) {
    drive(w, rel, bytes, 1700000000);
    write(path.join(w.mirror, rel), bytes);
    fs.utimesSync(path.join(w.mirror, rel), 1700000000, 1700000000);
}

function initialize(w, runner, id = "docs") {
    const out = cli(w, ["initialize", "--pair", id], runner);
    assert.equal(out.status, 0, "initialization admitted: " + out.stderr);
    assert.ok(out.stdout.endsWith("initialized=" + id + "\n"), "initialization receipt");
    assert.deepEqual(jsonLines(path.join(w.stub, "confirm.calls")).at(-1).slice(0, 2), ["confirm", "--default=false"]);
    const state = JSON.parse(read(path.join(w.state, "pairs", id, "state.json")));
    assert.equal(state.baseline.account, ACCOUNT);
    assert.equal(state.route, "two-way");
    assert.equal(state.operation, "initialize", "explicit initialization keeps its own operation");
    return state;
}

function caseInitializationAttention(runner) {
    const w = twoWayWorld(runner);
    const photos = path.join(w.home, "mirror", "photos");
    const rows = [
        { ids: ["docs"], change: () => {} },
        { ids: ["docs", "photos"], run: true, change: () => {
            seedEqual(w, "Photos", photos);
            addPair(w, runner, { id: "photos", label: "Photos", remote: "Photos", local: photos });
        } },
        { ids: ["photos"], change: () => initialize(w, runner) }
    ];
    let previous = null;
    for (const row of rows) {
        row.change();
        const record = status(w, runner);
        assert.deepEqual(record.pairs.filter(p => p.state === "initialization-required").map(p => p.id).sort(), row.ids);
        assert.notEqual(record.attention, null, "stopped pair set changes attention");
        assert.deepEqual(record.attention.reasons, ["initialization-required"]);
        assert.notEqual(record.attention.key, previous, "stopped pair set changes attention");
        assert.equal(record.attention.notified, false, "changed stopped pair set has not been notified");
        assert.equal(cli(w, ["attention-seen", record.attention.key], runner).status, 0);
        assert.deepEqual(status(w, runner).attention, Object.assign({}, record.attention, { notified: true }), "unchanged stopped pair set stays notified");
        if (row.run) {
            assert.ok(record.pairs.every(p => p.lastError === null), "the first ordinary run has no saved failure");
            write(path.join(w.stub, "observe-attention"), "");
            const out = cli(w, ["run"], runner);
            assert.equal(out.status, 1, out.stderr);
            const renders = jsonLines(path.join(w.stub, "attention-renders"));
            const running = new Set(renders.flatMap(r => r.pairs.filter(p => p.state === "running").map(p => p.id)));
            assert.deepEqual([...running].sort(), row.ids, "ordinary run observed both producer steps");
            for (const during of renders) {
                assert.deepEqual(during.pairs.filter(p => p.initialization.state === "required").map(p => p.id).sort(), row.ids);
                assert.deepEqual(during.attention, Object.assign({}, record.attention, { notified: true }), "ordinary run keeps setup attention");
            }
            assert.deepEqual(status(w, runner).attention, Object.assign({}, record.attention, { notified: true }), "ordinary run keeps setup attention after both holds");
            fs.unlinkSync(path.join(w.stub, "observe-attention"));
        }
        previous = record.attention.key;
    }
}

function caseModeAdmission(runner) {
    const old = world({ twoWaySync: true });
    fs.mkdirSync(old.mirror, { recursive: true });
    fs.mkdirSync(path.join(old.drive, "Docs"), { recursive: true });
    write(path.join(old.home, ".config/vgshell/google-drive/pairs.json"), JSON.stringify({ pairs: [
        { id: "docs", label: "Documents", remote: "Docs", local: old.mirror }
    ] }));
    write(path.join(old.state, "pairs/docs/state.json"), JSON.stringify({ state: "idle", records: [], lastError: null }));
    const before = status(old, runner);
    assert.equal(before.copyModeMigration, true, "existing pairs need Settings admission");
    assert.equal(before.twoWaySync, true, "admission metadata never overrides the Settings mirror");
    assert.equal(cli(old, ["run"], runner).stdout, "pair=docs result=initialization-required\n", "a timer can arrive before Service admission");
    assert.equal(cli(old, ["service-mode", "false"], runner).status, 0);
    const off = status(old, runner);
    assert.equal(off.pairs[0].state, "idle", "copy mode withdraws the former setup hold");
    assert.equal(off.attention, null, "copy mode withdraws the former setup notice before its next run");
    runOk(old, runner);
    const admitted = status(old, runner);
    assert.equal(admitted.copyModeMigration, false);
    assert.equal(admitted.pairs[0].route, "copy");
    assert.equal(admitted.attention, null, "r188 copy route needs no setup notice");
    const fresh = world({ twoWaySync: true });
    assert.equal(status(fresh, runner).twoWaySync, true, "fresh empty install keeps On");
    addPair(fresh, runner);
    assert.equal(status(fresh, runner).twoWaySync, true, "fresh first pair keeps On");
    assert.equal(status(fresh, runner).copyModeMigration, false, "fresh admission survives pair-add");
    assert.equal(cli(fresh, ["set-two-way", "false"], runner).status, 2, "public second mode writer is removed");
}

function caseInitializationPreparation(runner, only) {
    const rows = ["download", "historical", "decline", "edited", "historical-edited", "hash-edited", "size-edited", "occupied", "changed-at-confirm", "local-access-only", "remote-access-only"];
    for (const name of rows.filter(name => only === undefined || only === name)) {
        const w = world({ ids: true, user: ACCOUNT });
        addPair(w, runner);
        seedEqual(w, "Docs", w.mirror);
        for (const root of [w.mirror, path.join(w.drive, "Docs")]) fs.unlinkSync(path.join(root, "RCLONE_TEST"));
        const rel = "reports/Plan.docx";
        write(path.join(w.stub, "exports"), rel + "\n");
        drive(w, rel, "downloaded native document\n", 1700000000);
        runOk(w, runner);
        const inventoryFile = path.join(w.state, "pairs/docs/inventory.json");
        const inventory = JSON.parse(read(inventoryFile));
        const original = inventory.entries[rel];
        assert.equal(original.size, Buffer.byteLength("downloaded native document\n"), "download records byte size");
        assert.match(original.hash, /^[0-9a-f]{32}$/, "download records MD5");
        if (name.startsWith("historical")) {
            Object.assign(inventory.entries[rel], { size: -1, hash: null });
            write(inventoryFile, JSON.stringify(inventory));
        }
        if (name === "edited" || name === "historical-edited") {
            write(path.join(w.mirror, rel), "owner edit\n");
            fs.utimesSync(path.join(w.mirror, rel), 1700003600, 1700003600);
            runOk(w, runner);
            assert.deepEqual(JSON.parse(read(inventoryFile)).entries[rel], inventory.entries[rel], "skipped newer edit cannot replace download proof");
        }
        if (name === "hash-edited" || name === "size-edited") {
            write(path.join(w.mirror, rel), name === "hash-edited" ? "Downloaded native document\n" : "different size\n");
            fs.utimesSync(path.join(w.mirror, rel), 1700000000, 1700000000);
        }
        if (name === "local-access-only" || name === "remote-access-only") {
            const root = name === "local-access-only" ? w.mirror : path.join(w.drive, "Docs");
            write(path.join(root, "RCLONE_TEST"), "access sentinel\n");
            fs.utimesSync(path.join(root, "RCLONE_TEST"), 1700000000, 1700000000);
        }
        const destination = path.join(w.state, "pairs/docs/exports", rel);
        if (name === "occupied") write(destination, "keep destination\n");
        if (name === "decline") write(path.join(w.stub, "decline"), "");
        if (name === "changed-at-confirm") write(path.join(w.stub, "edit-at-confirm"), "");
        // The folder the download leaves changes size on every file system.
        if (name === "download") write(path.join(w.stub, "lock-files-at-confirm"), path.join(w.mirror, "reports"));
        assert.equal(cli(w, ["service-mode", "true"], runner).status, 0);
        const roots = snapshot([w.mirror, w.drive]);
        const out = cli(w, ["initialize", "--pair", "docs"], runner);
        if (["download", "historical", "local-access-only", "remote-access-only"].includes(name)) {
            assert.equal(out.status, 0, name + ": " + out.stderr + out.stdout);
            assert.equal(fs.existsSync(path.join(w.mirror, rel)), false, name + ": download moved out");
            assert.equal(read(destination), "downloaded native document\n", name + ": export bytes preserved");
            for (const root of [w.mirror, path.join(w.drive, "Docs")])
                assert.equal(read(path.join(root, "RCLONE_TEST")), name.endsWith("access-only") ? "access sentinel\n" : "VGS Google Drive access check\n", name + ": access file created");
            assert.ok(JSON.parse(read(path.join(w.state, "pairs/docs/state.json"))).baseline, name + ": baseline stored");
        } else {
            assert.equal(out.status, name === "decline" ? 0 : 1, name + ": " + out.stderr);
            if (name !== "changed-at-confirm") assert.deepEqual(snapshot([w.mirror, w.drive]), roots, name + ": no synced changes");
            if (name.endsWith("edited") || name === "occupied")
                assert.ok(out.stdout.includes(name === "occupied" ? destination : path.join(w.mirror, rel)), name + ": refusal names file");
            assert.equal(fs.existsSync(destination), name === "occupied", name + ": no export overwritten or created");
            assert.equal(fs.existsSync(path.join(w.mirror, "RCLONE_TEST")), false, name + ": no access file created");
            assert.equal(JSON.parse(read(path.join(w.state, "pairs/docs/state.json"))).baseline, null, name + ": no baseline stored");
        }
    }
}

// Both previews run real local bisync. The stand-in adds a network failure
// to the first dry run. The second reaches the confirmation and declines.
function caseInitializationPreview(runner) {
    const w = twoWayWorld(runner);
    const failure = path.join(w.stub, "fail-preview");
    write(failure, OFFLINE_LINE);
    const before = snapshot([w.mirror, w.drive]);
    const failed = cli(w, ["initialize", "--pair", "docs"], runner);
    assert.equal(failed.status, 1);
    assert.match(failed.stderr, /initialize=preview-failed /);
    assert.ok(failed.stderr.includes(OFFLINE_LINE));
    assert.ok(!failed.stdout.includes(OFFLINE_LINE), "a failed preview keeps diagnostics off the screen");
    assert.ok(failed.stdout.includes("connection") && failed.stdout.includes(w.mirror) && failed.stdout.includes("vgsdrive:Docs"));
    assert.deepEqual(jsonLines(path.join(w.stub, "confirm.calls")), []);
    fs.unlinkSync(failure);
    write(path.join(w.stub, "decline"), "");
    const declined = cli(w, ["initialize", "--pair", "docs"], runner);
    assert.equal(declined.status, 0);
    const preview = declined.stderr.split("\n").find(line => line.includes("Synching Path1"));
    assert.ok(preview && declined.stdout.includes(preview), "a successful preview reaches the screen");
    assert.deepEqual(jsonLines(path.join(w.stub, "confirm.calls")).map(call => call.slice(0, 2)), [["confirm", "--default=false"]]);
    const passes = rcloneCalls(w).filter(c => c.argv[2] === "bisync");
    assert.equal(passes.length, 2);
    assert.ok(passes.every(c => c.argv.includes("--dry-run")));
    assert.deepEqual(snapshot([w.mirror, w.drive]), before);
}

// A folder on one side alone is named before the consent and made on the
// other side after it; anything else on one side is named and refuses.
function caseInitializationFolders(runner, only) {
    const plant = (w, side, rel) => fs.mkdirSync(path.join(side === "here" ? w.mirror : path.join(w.drive, "Docs"), rel), { recursive: true });
    const rows = [
        { name: "both sides", ok: true, plant: w => { plant(w, "here", "mine/inner"); plant(w, "drive", "shared/inner"); } },
        { name: "declined", decline: true, plant: w => plant(w, "here", "mine/inner") },
        { name: "changed at confirm", kind: "comparison-changed", late: w => path.join(w.drive, "Docs", "late"), plant: w => plant(w, "here", "mine/inner") },
        { name: "a file on one side", kind: "folders-differ", names: ["theirs/x.txt"], plant: w => { plant(w, "here", "mine"); drive(w, "theirs/x.txt", "x\n", 1700000000); } },
        { name: "a file where a folder is", kind: "folders-differ", names: ["same"], plant: w => { write(path.join(w.mirror, "same"), "file\n"); drive(w, "same/x.txt", "x\n", 1700000000); } }
    ];
    for (const row of rows.filter(r => only === undefined || only === r.name)) {
        const w = twoWayWorld(runner);
        row.plant(w);
        if (row.decline) write(path.join(w.stub, "decline"), "");
        if (row.late) write(path.join(w.stub, "folder-at-confirm"), row.late(w));
        const before = snapshot([w.mirror, w.drive]);
        const out = cli(w, ["initialize", "--pair", "docs"], runner);
        const asked = jsonLines(path.join(w.stub, "confirm.calls")).length;
        if (row.ok || row.decline || row.late) {
            assert.equal(asked, 1, row.name);
            assert.ok(out.stdout.includes("Create folder: vgsdrive:Docs/mine/inner\n"), row.name + ": the preview names each folder");
        }
        if (row.ok) {
            assert.equal(out.status, 0, row.name + ": " + out.stderr);
            assert.ok(out.stdout.includes("Create folder: " + path.join(w.mirror, "shared/inner") + "\n"), row.name);
            for (const root of [w.mirror, path.join(w.drive, "Docs")])
                for (const rel of ["mine/inner", "shared/inner"]) assert.ok(fs.statSync(path.join(root, rel)).isDirectory(), row.name + ": " + rel);
            const passes = normalBisyncs(w);
            runOk(w, runner);
            assert.equal(normalBisyncs(w) - passes, 1, row.name);
            continue;
        }
        assert.equal(out.status, row.decline ? 0 : 1, row.name + ": " + out.stderr);
        if (row.late) fs.rmdirSync(row.late(w));
        assert.deepEqual(snapshot([w.mirror, w.drive]), before, row.name + ": nothing was made");
        if (row.kind) assert.match(out.stderr, new RegExp("initialize=" + row.kind), row.name);
        if (row.names) {
            assert.equal(asked, 0, row.name);
            const named = JSON.parse(/ path=(".*")$/m.exec(out.stderr)[1]);
            assert.equal(named, row.names.map(rel => path.join(w.mirror, rel) + " and vgsdrive:Docs/" + rel).join(", "), row.name + ": only the repair is named");
        }
    }
}

// A folder of another person is a shortcut in My Drive: pair-add and setup
// say so, and a Drive that gives no answer keeps no pair out.
function caseSharedFolderShortcut(runner) {
    const w = world({ ids: true, user: ACCOUNT, twoWaySync: true });
    write(path.join(w.stub, "root-links"), JSON.stringify(["Shared with me"]));
    fs.mkdirSync(path.join(w.drive, "Shared with me", "Taxes"), { recursive: true });
    const add = remote => cli(w, ["pair-add", "--definition", JSON.stringify({ id: "docs", label: "Docs", remote, local: w.mirror })], runner);
    for (const remote of ["Shared with me", "Shared with me/Taxes"]) {
        const out = add(remote);
        assert.equal(out.status, 1);
        assert.match(out.stderr, /^google-drive: refused: pair=docs rule=drive-shortcut$/m);
        assert.equal(status(w, runner).pairs.length, 0);
    }
    write(path.join(w.stub, "mode"), "offline");
    assert.equal(add("Shared with me").status, 0, "no answer adds the pair");
    fs.unlinkSync(path.join(w.stub, "mode"));
    fs.mkdirSync(w.mirror, { recursive: true });
    const out = cli(w, ["initialize", "--pair", "docs"], runner);
    assert.equal(out.status, 1);
    assert.match(out.stderr, /initialize=identity-shortcut path="vgsdrive:Shared with me"/);
    assert.deepEqual(jsonLines(path.join(w.stub, "confirm.calls")), []);
}

// Google lists the same documents in another order at each listing.
function caseInitializationOrder(runner) {
    const w = world({ ids: true, user: ACCOUNT });
    addPair(w, runner);
    seedEqual(w, "Docs", w.mirror);
    const docs = ["b/Plan.docx", "a/Plan.docx", "Budget.xlsx", "caf\u00e9.docx"];
    write(path.join(w.stub, "exports"), docs.join("\n") + "\n");
    for (const rel of docs) drive(w, rel, "native " + rel + "\n", 1700000000);
    runOk(w, runner);
    assert.equal(cli(w, ["service-mode", "true"], runner).status, 0);
    write(path.join(w.stub, "reorder"), "");
    const out = cli(w, ["initialize", "--pair", "docs"], runner);
    assert.equal(out.status, 0, "another order is no change: " + out.stderr);
    assert.ok(fs.statSync(path.join(w.stub, "reorder")).size > 3);
    assert.deepEqual(out.stdout.split("\n").filter(l => l.startsWith("Move download copy: ")).map(l => path.relative(w.mirror, l.slice(20).split(" -> ")[0])), docs.slice().sort(), "the preview has path order");
    for (const rel of docs) assert.equal(read(path.join(w.state, "pairs/docs/exports", rel)), "native " + rel + "\n");
}

// Setup ends with a normal run, whose older listings rclone's recovery
// needs; a failure of that run is a failure of the setup.
function caseInitializationClosingRun(runner) {
    const w = twoWayWorld(runner);
    write(path.join(w.stub, "fail-normal-bisync"), "");
    const out = cli(w, ["initialize", "--pair", "docs"], runner);
    assert.equal(out.status, 1, "the closing run fails the setup");
    assert.equal(pairState(w).baseline, null, "no binding without the closing run");
    fs.unlinkSync(path.join(w.stub, "fail-normal-bisync"));
    initialize(w, runner);
    const old = fs.readdirSync(path.join(w.state, "pairs/docs/bisync")).filter(n => n.endsWith(".lst-old"));
    assert.equal(old.length, 2, "both older listings stand");
}

// Admission reaches the production runner and real read-only rclone checks.
// The confirmation fixture supplies consent only, never baseline files.
function caseInitializationAdmission(runner) {
    const rows = [
        { name: "unknown one-sided file", plant: w => drive(w, "unknown.txt", "unknown\n", 1700000000), kind: "folders-differ" },
        { name: "different bytes", plant: w => {
            equalFile(w, "different.txt", "before\n");
            write(path.join(w.mirror, "different.txt"), "after!\n");
        }, kind: "folders-differ" },
        { name: "bad existing evidence", plant: w => write(path.join(w.state, "pairs", "docs", "inventory.json"), "{"), kind: "baseline-evidence-unreadable" },
        { name: "bad state evidence", plant: w => write(path.join(w.state, "pairs", "docs", "state.json"), "{"), kind: "baseline-evidence-unreadable" },
        { name: "ambiguous file path", plant: w => write(path.join(w.stub, "duplicate-file-listing"), ""), kind: "listing-ambiguous" },
        { name: "ambiguous Drive folder", plant: w => write(path.join(w.stub, "duplicate-directory-listing"), ""), kind: "listing-ambiguous" },
        { name: "changed after confirmation", plant: w => write(path.join(w.stub, "edit-at-confirm"), ""), kind: "folders-differ" },
        { name: "pause changed after confirmation", plant: w => {
            assert.equal(cli(w, ["service-mode", "true"], runner).status, 0);
            write(path.join(w.stub, "pause-at-confirm"), "");
        }, kind: "control-changed" },
        { name: "unknown account", plant: w => {
            fs.renameSync(path.join(w.stub, "secrets", "token.user." + ACCOUNT), path.join(w.stub, "secrets", "token"));
        }, kind: "identity-unknown" },
        { name: "orphan old export", plant: w => {
            equalFile(w, "Report.docx", "old exported document\n");
            write(path.join(w.state, "pairs", "docs", "inventory.json"), JSON.stringify({ entries: {
                "Report.docx": { export: true, size: -1, mtimeMs: 1699999999000, hash: null, id: "native-doc-id" }
            } }));
        }, kind: "native-export-in-sync-root" }
    ];
    for (const row of rows) {
        const w = twoWayWorld(runner);
        row.plant(w);
        const before = snapshot([w.mirror, w.drive]);
        const out = cli(w, ["initialize", "--pair", "docs"], runner);
        assert.equal(out.status, 1, row.name);
        assert.match(out.stderr, new RegExp("initialize=" + row.kind), row.name);
        assert.ok(!rcloneCalls(w).some(c => c.argv[2] === "bisync" && !c.argv.includes("--dry-run")), row.name);
        if (row.name !== "changed after confirmation") assert.deepEqual(snapshot([w.mirror, w.drive]), before, row.name);
        if (row.name === "bad existing evidence" || row.name === "bad state evidence") {
            const file = path.join(w.state, "pairs", "docs", row.name === "bad state evidence" ? "state.json" : "inventory.json");
            const failed = cli(w, ["run"], runner);
            assert.equal(failed.status, 1, "normal On refuses unreadable evidence");
            assert.equal(read(file), "{", "normal On cannot erase unreadable evidence");
        }
    }
    const w = twoWayWorld(runner);
    equalFile(w, "restored.txt", "owner explicitly keeps this equal file\n");
    writeRecords(w, [{ kind: "removed-locally", path: "restored.txt" }]);
    const first = cli(w, ["run"], runner);
    assert.equal(first.status, 1);
    assert.equal(first.stdout, "pair=docs result=initialization-required\n");
    assert.deepEqual(rcloneCalls(w), [], "default On never copies or auto-initializes");
    write(path.join(w.stub, "decline"), "");
    const canceled = cli(w, ["initialize", "--pair", "docs"], runner);
    assert.equal(canceled.status, 0);
    assert.ok(!rcloneCalls(w).some(c => c.argv[2] === "bisync" && !c.argv.includes("--dry-run")));
    fs.unlinkSync(path.join(w.stub, "decline"));
    const retired = "owner-retired.txt";
    equalFile(w, retired, "owner manually retires these bytes\n");
    fs.unlinkSync(path.join(w.mirror, retired));
    fs.unlinkSync(path.join(w.drive, "Docs", retired));
    const out = cli(w, ["initialize", "--pair", "docs"], runner);
    assert.equal(out.status, 0, out.stderr);
    assert.ok(out.stdout.includes('"kind": "removed-locally"'), "historical evidence reaches confirmation");
    runOk(w, runner);
    assert.equal(read(path.join(w.mirror, "restored.txt")), "owner explicitly keeps this equal file\n");
    assert.equal(fs.existsSync(path.join(w.mirror, retired)), false);
    assert.equal(fs.existsSync(path.join(w.drive, "Docs", retired)), false);
    assert.ok(!status(w, runner).conflicts.some(c => c.kind === "removed-locally"));
}

function caseLocalIdentity(runner) {
    const w = twoWayWorld();
    const state = initialize(w);
    const file = path.join(w.state, "pairs", "docs", "state.json");
    const identity = [fs.realpathSync(w.mirror), fs.statSync(w.mirror).ino];
    assert.deepEqual(state.baseline.localIdentity, identity);
    state.baseline.localIdentity = [identity[0], fs.statSync(w.mirror).dev + 1, identity[1]];
    write(file, JSON.stringify(state));
    assert.equal(cli(w, ["run"], runner).stdout, "pair=docs result=idle\n", "remount keeps the pair running");
    assert.deepEqual(pairState(w).baseline.localIdentity, identity);

    state.state = "initialization-required";
    state.lastError = { kind: state.state, reason: "identity-changed", at: state.lastAttempt, mayHaveChanged: false };
    write(file, JSON.stringify(state));
    status(w);
    assert.equal(pairState(w).lastError, null);
    runOk(w);
    assert.equal(jsonLines(path.join(w.stub, "confirm.calls")).length, 1);

    fs.renameSync(w.mirror, w.mirror + "-old");
    fs.mkdirSync(w.mirror);
    write(path.join(w.mirror, "RCLONE_TEST"), "access sentinel\n");
    const calls = rcloneCalls(w).length;
    runOk(w, undefined, "initialization-required");
    assert.equal(pairState(w).lastError.reason, "identity-changed");
    assert.ok(!rcloneCalls(w).slice(calls).some(call => call.argv[0] === "bisync"));
}

function caseMissingMount() {
    const w = twoWayWorld();
    initialize(w);
    // Give the empty mount point the recorded inode to exercise the access check alone.
    for (const name of fs.readdirSync(w.mirror)) fs.unlinkSync(path.join(w.mirror, name));
    runOk(w, undefined, "error");
    assert.ok(rcloneCalls(w).at(-1).argv.includes("--check-access"));
    assert.equal(fs.readdirSync(path.join(w.drive, "Docs")).length, 25);
}

function caseTwoWayConvergence(runner, only) {
    const rows = [
        { name: "local-delete", side: "local", action: "delete" },
        { name: "remote-delete", side: "remote", action: "delete" },
        { name: "local-rename", side: "local", action: "rename" },
        { name: "remote-rename", side: "remote", action: "rename" },
        { name: "remote-within-pair-move", side: "remote", action: "rename", to: "destination/renamed.txt" }
    ];
    for (const row of rows.filter(r => only === undefined || only === r.name)) {
        const w = twoWayWorld(runner);
        equalFile(w, "subject.txt", "unique exact subject bytes\n");
        initialize(w, runner);
        const origin = row.side === "local" ? w.mirror : path.join(w.drive, "Docs");
        const destination = row.side === "local" ? path.join(w.drive, "Docs") : w.mirror;
        const inode = fs.statSync(path.join(destination, "subject.txt")).ino;
        const to = row.to || "renamed.txt";
        if (row.action === "delete") fs.unlinkSync(path.join(origin, "subject.txt"));
        else {
            fs.mkdirSync(path.dirname(path.join(origin, to)), { recursive: true });
            fs.renameSync(path.join(origin, "subject.txt"), path.join(origin, to));
        }
        const out = runOk(w, runner);
        assert.equal(out.status, 0, out.stderr);
        for (const root of [origin, destination]) {
            assert.equal(fs.existsSync(path.join(root, "subject.txt")), false, row.name + ": old path absent");
            if (row.action === "rename") assert.equal(read(path.join(root, to)), "unique exact subject bytes\n", row.name);
        }
        const notes = status(w, runner).conflicts;
        if (row.action === "rename") {
            assert.equal(fs.statSync(path.join(destination, to)).ino, inode, row.name + ": physical rename");
            assert.ok(notes.some(c => c.kind === "renamed" && c.operation === "two-way" && c.to === to), row.name + ": truthful rename");
        } else if (row.side === "remote") {
            const kept = notes.find(c => c.kind === "removed-on-drive" && c.path === "subject.txt");
            assert.ok(kept && kept.storedPath, "remote-delete: recovery exists");
            assert.equal(read(kept.storedPath), "unique exact subject bytes\n", "remote-delete: exact recovery");
            assert.equal(kept.operation, "two-way");
            assert.equal(kept.recovery, "local-recovery");
        } else assert.ok(notes.some(c => c.kind === "removed-locally" && c.recovery === "drive-trash"), "local-delete: outcome");
        const outcome = notes.find(c => c.path === "subject.txt" && c.kind === (row.action === "rename"
            ? "renamed" : row.side === "remote" ? "removed-on-drive" : "removed-locally"));
        assert.ok(outcome && outcome.operation === "two-way" && outcome.outcome === "completed",
            row.name + ": ordinary completed outcome");
        runOk(w, runner);
        assert.equal(fs.existsSync(path.join(destination, "subject.txt")), false, row.name + ": stays absent");
        const calls = rcloneCalls(w).filter(c => c.argv[2] === "bisync" && !c.argv.includes("--resync"));
        assert.equal(calls.length, 3, row.name + ": setup's closing run and two normal bisync operations");
        for (const c of calls) {
            assert.ok(!c.argv.includes("--drive-use-trash=false"), "trash-default: no opt-out");
            assert.ok(!c.argv.includes("--backup-dir2"), "trash-default: no interception");
            assert.equal(c.env.RCLONE_CONFIG_VGSDRIVE_TYPE, "drive");
            assert.ok(c.argv.includes("--track-renames") && c.argv.includes("--drive-skip-gdocs"));
        }
    }
}

// A second pair holds the actual target. The old shortcut copy must
// never become a second folder on Drive, even after the shortcut is gone.
function caseShortcutCopies(runner) {
    const w = world({ ids: true });
    addPair(w, runner);
    const other = path.join(w.home, "other");
    addPair(w, runner, { id: "other", label: "Other", remote: "Other", local: other });
    fs.mkdirSync(path.join(w.drive, "Docs"));
    write(path.join(w.drive, "Other", "report"), "target");
    write(path.join(w.mirror, "OldFolder", "report"), "kept");
    write(path.join(w.mirror, "file"), "kept file");
    write(path.join(w.mirror, "Parent", "local"), "kept loop");
    const links = path.join(w.stub, "links");

    for (const names of [["OldFolder", "file", "broken", "Parent"], ["RenamedFolder"], []]) {
        write(links, JSON.stringify(names));
        const result = cli(w, ["run"], runner);
        assert.equal(result.status, 0, result.stderr);
        assert.deepEqual(mirrorFiles(w), ["OldFolder/report", "Parent/local", "file"]);
        assert.ok(!fs.existsSync(path.join(w.drive, "Docs", "Parent")));
        assert.equal(read(path.join(w.mirror, "OldFolder", "report")), "kept");
        assert.equal(read(path.join(other, "report")), "target");
        assert.ok(!fs.existsSync(path.join(w.drive, "Docs", "OldFolder")));
        assert.ok(!fs.existsSync(path.join(w.drive, "Docs", "file")));
    }
    assert.equal(status(w, runner).needsYou, 3);
    fs.rmSync(path.join(w.mirror, "Parent"), { recursive: true });
    drive(w, "OldFolder/new", "real");
    fs.unlinkSync(path.join(w.mirror, "file"));
    assert.equal(cli(w, ["run"], runner).status, 0);
    assert.equal(read(path.join(w.mirror, "OldFolder", "new")), "real");
    assert.equal(status(w, runner).needsYou, 0);
}

function caseShortcutSetup(runner) {
    const w = twoWayWorld(runner);
    equalFile(w, "RealFolder/report", "original");
    initialize(w, runner);
    const file = path.join(w.state, "pairs", "docs", "state.json");
    const old = JSON.parse(read(file));
    delete old.baseline.shortcuts;
    write(file, JSON.stringify(old));
    const links = path.join(w.stub, "links");
    write(links, JSON.stringify(["OldFolder"]));
    write(path.join(w.mirror, "OldFolder/report"), "kept");
    runOk(w, runner, "initialization-required");
    assert.equal(status(w, runner).pairs[0].initialization.reason, "shortcut-copy");
    initialize(w, runner);
    fs.rmSync(path.join(w.drive, "Docs", "RealFolder"), { recursive: true });
    write(links, JSON.stringify(["RealFolder", "NewFolder", "broken"]));
    runOk(w, runner);
    assert.equal(read(path.join(w.mirror, "OldFolder/report")), "kept");
    assert.ok(!fs.existsSync(path.join(w.drive, "Docs", "OldFolder")));
    assert.ok(!fs.existsSync(path.join(w.mirror, "RealFolder/report")));
    assert.ok(!fs.existsSync(path.join(w.mirror, "NewFolder")));
    assert.ok(status(w, runner).conflicts.some(c => c.kind === "shortcut-copy" && c.needs === "you"));
    for (const { argv } of rcloneCalls(w))
        assert.ok(argv.includes("--drive-skip-shortcuts") || argv[2] === "lsjson" && argv.includes("-R"));
}

function caseFolderConvergence(runner) {
    const w = twoWayWorld(runner);
    equalFile(w, "before/report", "folder bytes");
    const peer = world({ ids: true, user: ACCOUNT, twoWaySync: true, drive: w.drive });
    const second = peer.mirror;
    fs.cpSync(w.mirror, second, { recursive: true, preserveTimestamps: true });
    addPair(peer, runner);
    initialize(w, runner);
    initialize(peer, runner);
    fs.renameSync(path.join(w.mirror, "before"), path.join(w.mirror, "after"));
    runOk(w, runner);
    runOk(peer, runner);
    for (const root of [second, path.join(w.drive, "Docs")]) {
        assert.ok(!fs.existsSync(path.join(root, "before/report")));
        assert.equal(read(path.join(root, "after/report")), "folder bytes");
    }
    fs.rmSync(path.join(w.mirror, "after"), { recursive: true });
    runOk(w, runner);
    runOk(peer, runner);
    for (const root of [second, path.join(w.drive, "Docs")]) assert.ok(!fs.existsSync(path.join(root, "after/report")));
}

function caseCrossPairConvergence(runner) {
    const w = twoWayWorld(runner);
    const second = path.join(w.home, "mirror", "identity");
    seedEqual(w, "Identity", second);
    addPair(w, runner, { id: "identity", label: "Identity", remote: "Identity", local: second });
    equalFile(w, "moved.txt", "cross-pair bytes\n");
    initialize(w, runner);
    initialize(w, runner, "identity");
    fs.renameSync(path.join(w.drive, "Docs", "moved.txt"), path.join(w.drive, "Identity", "moved.txt"));
    const out = cli(w, ["run"], runner);
    assert.equal(out.status, 0, out.stderr);
    assert.equal(fs.existsSync(path.join(w.mirror, "moved.txt")), false);
    assert.equal(fs.existsSync(path.join(w.drive, "Docs", "moved.txt")), false);
    assert.equal(read(path.join(second, "moved.txt")), "cross-pair bytes\n");
    assert.equal(read(path.join(w.drive, "Identity", "moved.txt")), "cross-pair bytes\n");
}

// Only the recorded deletes pass once. The fixture runs a normal first
// stop, the preview and a separate attended invocation of the runner.
function deletionStop(runner, side = "drive", count = 20) {
    const w = twoWayWorld(runner);
    initialize(w, runner);
    const root = side === "drive" ? w.mirror : path.join(w.drive, "Docs");
    for (let i = 0; i < count; i++) fs.unlinkSync(path.join(root, "neutral-" + i + ".txt"));
    assert.equal(cli(w, ["run"], runner).status, 1);
    assert.equal(pairState(w).lastError.kind, "deletion-limit");
    return w;
}

// Enumerate the permitted calls from each reviewed invocation. Every
// other call in every fixture still has to carry the normal limit.
function recordApproval(w, start, approved) {
    if (!approvedPasses.has(w.stub)) approvedPasses.set(w.stub, new Map());
    const calls = rcloneCalls(w).map((call, index) => ({ call, index }))
        .filter(({ call, index }) => index >= start && call.argv[2] === "bisync");
    for (const [position, { index }] of calls.entries()) {
        if (position === 0 || approved !== undefined && position === 1) approvedPasses.get(w.stub).set(index, true);
        if (approved === true && position === 2) approvedPasses.get(w.stub).set(index, false);
    }
}

function deletionPreview(w, runner) {
    const start = rcloneCalls(w).length;
    const out = cli(w, ["deletion-preview", "--pair", "docs"], runner);
    recordApproval(w, start);
    assert.equal(out.status, 0, "stopped pair offers a preview: " + out.stderr.slice(-300));
    const plan = JSON.parse(out.stdout);
    assert.equal(plan.pair, "docs");
    assert.match(plan.digest, /^[0-9a-f]{64}$/);
    return plan;
}

function allowOnce(w, plan, approved = false) {
    const start = rcloneCalls(w).length;
    const env = Object.assign({}, w.env, {
        SHELL: HOST.bash,
        VGS_PLUGIN_DIR: path.dirname(path.dirname(RUNNER)),
        VGS_TUI_LIB: path.join(__dirname, "../bin/lib/tui.sh")
    });
    for (const tool of ["grep", "tail", "mkdir", "stty", "stat"]) {
        const dest = path.join(w.bin, tool);
        if (!fs.existsSync(dest)) fs.symlinkSync(which(tool), dest);
    }
    const args = [HOST.bash, path.join(env.VGS_PLUGIN_DIR, "tui/allow-once.sh"), plan.pair, plan.digest];
    const command = args.map(word => "'" + word.replaceAll("'", "'\\''") + "'").join(" ");
    const out = childProcess.spawnSync(HOST.script, ["-qec", command, "/dev/null"], {
        env, encoding: "utf8", stdio: ["ignore", "pipe", "pipe"]
    });
    assert.notEqual(out.status, null, "terminal did not finish");
    recordApproval(w, start, approved);
    // script(1) can lose the tail of a large PTY write. The public TUI
    // redirects diagnostics to its log and displays the plain result.
    out.log = read(path.join(w.state, "setup.log"));
    assert.equal(out.stdout.includes("Elapsed time"), false, "rclone diagnostics must stay off the terminal");
    assert.equal(out.stdout.includes("allow="), false, "diagnostic keys must stay off the terminal");
    return out;
}

function deletePasses(w) {
    return rcloneCalls(w).filter(c => c.argv[2] === "bisync").map(({ argv }) =>
        [argv[argv.indexOf("--max-delete") + 1], argv.includes("--dry-run")]);
}

// Real listings, 3,000 long names and a same-count change in the middle.
// The panel gets samples; the pager must receive every full name.
function caseAllowLarge(runner) {
    const w = twoWayWorld(runner);
    const names = Array.from({ length: 3000 }, (_, i) =>
        "folder-" + Math.floor(i / 500) + "/" + String(i).padStart(4, "0") + "-" + "é".repeat(110) + ".txt");
    for (const name of names) equalFile(w, name, "file\n");
    const replacement = "folder-3/retained.txt";
    equalFile(w, replacement, "retained\n");
    initialize(w, runner);
    for (const name of names) removeHere(w, name);
    for (let i = 0; i < 2; i++) fs.unlinkSync(path.join(w.drive, "Docs", "neutral-" + i + ".txt"));
    assert.equal(cli(w, ["run"], runner).status, 1);
    assert.equal(pairState(w).lastError.kind, "deletion-limit");
    const plan = deletionPreview(w, runner);
    assert.deepEqual(plan.sides, [
        { side: "drive", count: 3000, folderCount: 6,
            folders: [0, 1, 2, 3].map(i => ({ path: "folder-" + i, count: 500 })),
            files: names.slice(0, 4).map(name => Array.from(name).slice(0, 95).join("") + "…") },
        { side: "local", count: 2, folderCount: 1, folders: [{ path: ".", count: 2 }], files: ["neutral-0.txt", "neutral-1.txt"] }
    ]);
    assert.deepEqual(Object.keys(plan), ["pair", "digest", "sides"]);
    const pager = path.join(w.stub, "review");
    write(path.join(w.bin, "less"), "#!" + process.execPath + "\n" +
        "const fs = require('fs');\n" +
        "fs.writeFileSync(" + JSON.stringify(pager) + ", fs.readFileSync(0));\n" +
        "if (fs.existsSync(" + JSON.stringify(path.join(w.stub, "pager-failed")) + ")) process.exit(1);\n", 0o755);
    const start = deletePasses(w).length;
    const calls = jsonLines(path.join(w.stub, "confirm.calls")).length;
    write(path.join(w.stub, "pager-failed"), "");
    assert.equal(allowOnce(w, plan).status, 1);
    assert.equal(jsonLines(path.join(w.stub, "confirm.calls")).length, calls);
    fs.unlinkSync(path.join(w.stub, "pager-failed"));
    const middle = names[1500];
    write(path.join(w.stub, "swap-at-confirm"), JSON.stringify([middle, replacement]));
    const out = allowOnce(w, plan);
    assert.equal(out.status, 1);
    assert.ok(out.stdout.includes("The list changed"), "the refusal reaches the terminal");
    assert.equal((out.log.match(/Elapsed time/g) || []).length, 2, "both dry passes reached the log");
    assert.ok(out.log.includes("google-drive: refused: allow=changed"), "the second plan's refusal reached the log");
    assert.deepEqual(deletePasses(w).slice(start), [["100", true], ["100", true], ["100", true]]);
    const review = read(pager);
    assert.ok(review.includes(w.mirror) && review.includes("Docs"));
    const displayed = review.split("\n").filter(line => line.startsWith("    ")).map(line => line.slice(4));
    assert.deepEqual(displayed, names.map(name => path.basename(name)).concat("neutral-0.txt", "neutral-1.txt"), "every full name reaches the pager");
    for (let i = 0; i < 6; i++) assert.ok(review.includes("  folder-" + i + " (500)\n"));
    assert.ok(review.includes("Google Drive (3000)") && review.includes("This computer (2)"));
    assert.equal(jsonLines(path.join(w.stub, "confirm.calls")).length, calls + 1);
    const next = deletionPreview(w, runner);
    assert.deepEqual(next.sides, plan.sides, "the middle change leaves the whole summary identical");
    assert.notEqual(next.digest, plan.digest);
    assert.ok(onDrive(w, replacement) && onDrive(w, middle));
    assert.ok(deletePasses(w).slice(start).every(([, dry]) => dry));
    assertNoDeletingArgv(w);
}

function caseAllowOnce(runner, side = "drive") {
    const w = deletionStop(runner, side);
    const before = snapshot([w.mirror, w.drive]);
    const state = read(path.join(w.state, "pairs/docs/state.json"));
    const plan = deletionPreview(w, runner);
    const names = Array.from({ length: 20 }, (_, i) => "neutral-" + i + ".txt").sort();
    assert.deepEqual(plan.sides, [{ side, count: 20, folderCount: 1, folders: [{ path: ".", count: 20 }], files: names.slice(0, 4) }]);
    assert.deepEqual(snapshot([w.mirror, w.drive]), before);
    assert.equal(read(path.join(w.state, "pairs/docs/state.json")), state);
    const start = deletePasses(w).length;
    const out = allowOnce(w, plan, true);
    assert.equal(out.status, 0, out.stdout.slice(-300));
    for (const name of names) {
        assert.ok(out.stdout.includes(name), "the terminal shows " + name);
        assert.ok(!onDrive(w, name) && !here(w, name));
    }
    assert.ok(out.stdout.includes(w.mirror) && out.stdout.includes("Docs"));
    const question = jsonLines(path.join(w.stub, "confirm.calls")).at(-1);
    assert.equal(question[0], "confirm");
    assert.ok(question.includes("--default=false"));
    assert.ok(question.join(" ").replace(/\s+/g, " ").includes("Remove 20 files from " + (side === "drive" ? "Google Drive" : "this computer") + " and sync this pair once?"));
    assert.deepEqual(deletePasses(w).slice(start), [["100", true], ["100", true], ["100", false]]);
    assert.equal(status(w, runner).pairs[0].lastError, null);
    assert.equal(allowOnce(w, plan).status, 1, "no second use");
    for (let i = 20; i < 23; i++) removeHere(w, "neutral-" + i + ".txt");
    const next = snapshot([w.mirror, w.drive]);
    assert.equal(cli(w, ["run"], runner).status, 1);
    assert.equal(pairState(w).lastError.kind, "deletion-limit");
    assert.deepEqual(snapshot([w.mirror, w.drive]), next);
    assert.deepEqual(deletePasses(w).slice(start + 3), [["50", false]]);
    assertNoDeletingArgv(w);
}

function caseAllowRefusal(runner) {
    const w = deletionStop(runner, "local");
    const plan = deletionPreview(w, runner);
    assert.equal(plan.sides[0].side, "local");
    assert.equal(plan.sides[0].count, 20);
    const before = snapshot([w.mirror, w.drive]);
    const start = deletePasses(w).length;
    const args = ["allow-once", "--pair", "docs", "--digest", plan.digest];
    assert.equal(cli(w, args, runner).status, 1, "no unattended approval");
    for (const marker of ["decline", "closed-question"]) {
        write(path.join(w.stub, marker), "");
        const out = allowOnce(w, plan);
        assert.equal(out.status, marker === "decline" ? 0 : 1, marker);
        fs.unlinkSync(path.join(w.stub, marker));
        assert.deepEqual(snapshot([w.mirror, w.drive]), before);
    }
    assert.ok(deletePasses(w).slice(start).every(([, dry]) => dry));
    assert.equal(pairState(w).lastError.kind, "deletion-limit");
}

function caseAllowChanged(runner) {
    const w = deletionStop(runner);
    const plan = deletionPreview(w, runner);
    removeHere(w, "neutral-20.txt");
    const before = snapshot([w.mirror, w.drive]);
    const start = deletePasses(w).length;
    const calls = jsonLines(path.join(w.stub, "confirm.calls")).length;
    const stale = allowOnce(w, plan);
    assert.equal(stale.status, 1);
    assert.match(stale.log, /allow=changed/);
    assert.equal(jsonLines(path.join(w.stub, "confirm.calls")).length, calls);
    assert.deepEqual(snapshot([w.mirror, w.drive]), before);
    const next = deletionPreview(w, runner);
    assert.notEqual(next.digest, plan.digest);
    write(path.join(w.stub, "remove-at-confirm"), path.join(w.mirror, "neutral-21.txt"));
    const changed = allowOnce(w, next);
    assert.equal(changed.status, 1);
    assert.match(changed.log, /allow=changed/);
    assert.equal(jsonLines(path.join(w.stub, "confirm.calls")).length, calls + 1);
    assert.ok(onDrive(w, "neutral-21.txt"));
    assert.ok(deletePasses(w).slice(start).every(([, dry]) => dry));
    assert.equal(pairState(w).lastError.kind, "deletion-limit");
}

// An incomplete view, a hidden replacement and a missing access file
// must never lead to approval. All of these follow an ordinary stop.
function caseAllowEvidence(runner) {
    const w = deletionStop(runner);
    const plan = deletionPreview(w, runner);
    const start = deletePasses(w).length;
    for (const [marker, data, reason] of [
        ["links", JSON.stringify(["neutral-0.txt"]), "ambiguous"],
        ["duplicate-file-listing", "", "ambiguous"],
        ["fail-preview", OFFLINE_LINE, "preview-failed"],
        ["omit-queue", "", "incomplete"]
    ]) {
        write(path.join(w.stub, marker), data);
        const out = allowOnce(w, plan);
        assert.equal(out.status, 1, marker);
        assert.ok(out.log.includes("allow=" + reason), marker);
        fs.unlinkSync(path.join(w.stub, marker));
    }
    assert.equal(cli(w, ["pause", "--pair", "docs"], runner).status, 0);
    assert.match(allowOnce(w, plan).log, /allow=paused/);
    assert.equal(cli(w, ["resume", "--pair", "docs"], runner).status, 0);
    removeHere(w, "RCLONE_TEST");
    const out = allowOnce(w, plan);
    assert.equal(out.status, 1);
    assert.match(out.log, /allow=incomplete/);
    assert.ok(deletePasses(w).slice(start).every(([, dry]) => dry));
    assert.equal(pairState(w).lastError.kind, "deletion-limit");
    assert.ok(onDrive(w, "neutral-0.txt"));
    assertNoDeletingArgv(w);
}

// The first approved run can settle a Drive refusal. That settlement
// never lends its higher limit to the repeat.
function caseAllowRepeat(runner) {
    const rel = "theirs/x.txt";
    const w = refusedWorld(runner, { [rel]: {} });
    removeHere(w, rel);
    for (let i = 0; i < 20; i++) removeHere(w, "neutral-" + i + ".txt");
    assert.equal(cli(w, ["run"], runner).status, 1);
    assert.equal(pairState(w).lastError.kind, "deletion-limit");
    const plan = deletionPreview(w, runner);
    const start = deletePasses(w).length;
    const out = allowOnce(w, plan, true);
    assert.equal(out.status, 1, "the repeat hit the usual limit");
    assert.match(out.log, /allow=sync-failed/);
    assert.equal(pairState(w).lastError.kind, "deletion-limit");
    assert.equal(pairState(w).lastError.mayHaveChanged, true);
    assert.deepEqual(deletePasses(w).slice(start), [["100", true], ["100", true], ["100", false], ["50", false]]);
    assert.ok(!onDrive(w, rel) && fs.existsSync(path.join(w.second, "x.txt")));
    assertNoDeletingArgv(w);
}

function caseAllowAllFiles(runner) {
    const w = deletionStop(runner, "drive", 24);
    const before = snapshot([w.mirror, w.drive]);
    const start = rcloneCalls(w).length;
    const out = cli(w, ["deletion-preview", "--pair", "docs"], runner);
    recordApproval(w, start);
    assert.equal(out.status, 1);
    assert.match(out.stderr, /allow=all-files/);
    assert.equal(out.stdout, "");
    assert.deepEqual(snapshot([w.mirror, w.drive]), before);
    assertNoDeletingArgv(w);
}

function caseTwoWayModeAndSafety(runner) {
    const w = twoWayWorld(runner);
    const manifest = JSON.parse(read(path.join(path.dirname(RUNNER), "..", "manifest.json")));
    assert.equal(manifest.settings.twoWaySync, true);
    assert.equal(manifest.schema.twoWaySync.type, "boolean");
    assert.equal(status(w, runner).twoWaySync, true);
    initialize(w, runner);
    const baseline = read(path.join(w.state, "pairs", "docs", "state.json"));
    const roots = snapshot([w.mirror, w.drive]);
    const calls = rcloneCalls(w).length;
    assert.equal(cli(w, ["pause", "--pair", "docs"], runner).status, 0);
    for (const value of ["false", "true"]) assert.equal(cli(w, ["service-mode", value], runner).status, 0);
    assert.equal(read(path.join(w.state, "pairs", "docs", "state.json")), baseline, "switch retains baseline");
    assert.deepEqual(snapshot([w.mirror, w.drive]), roots, "switch changes no data");
    assert.equal(rcloneCalls(w).length, calls, "switch starts no rclone");
    assert.deepEqual(JSON.parse(read(path.join(w.state, "control.json"))).pausedPairs, ["docs"]);
    assert.equal(cli(w, ["run"], runner).stdout, "pair=docs result=paused\n");
    assert.equal(cli(w, ["resume", "--pair", "docs"], runner).status, 0);
    runOk(w, runner);
    assert.ok(rcloneCalls(w).at(-1).argv.includes("bisync"), "unused toggle reuses initialized history");
    fs.unlinkSync(path.join(w.mirror, "neutral-0.txt"));
    assert.equal(cli(w, ["service-mode", "false"], runner).status, 0);
    assert.equal(fs.existsSync(path.join(w.mirror, "neutral-0.txt")), false, "Off write does not restore");
    runOk(w, runner);
    assert.equal(read(path.join(w.mirror, "neutral-0.txt")), "unchanged neutral 0\n");
    assert.equal(JSON.parse(read(path.join(w.state, "pairs", "docs", "state.json"))).baseline, null, "copy attempt invalidates");
    assert.equal(cli(w, ["service-mode", "true"], runner).status, 0);
    assert.equal(cli(w, ["run"], runner).stdout, "pair=docs result=initialization-required\n");
    initialize(w, runner);
    for (const operation of ["delete", "rename"]) {
        const v = operation === "delete" ? w : twoWayWorld(runner);
        if (operation === "rename") initialize(v, runner);
        const lastSuccess = status(v, runner).lastSuccess;
        for (let i = 0; i < 20; i++) {
            const file = path.join(v.mirror, "neutral-" + i + ".txt");
            if (operation === "delete") fs.unlinkSync(file);
            else fs.renameSync(file, file + ".renamed");
        }
        const before = snapshot([v.mirror, v.drive]);
        const refused = cli(v, ["run"], runner);
        assert.equal(refused.status, 1);
        const s = status(v, runner);
        assert.equal(s.pairs[0].lastError.kind, "deletion-limit");
        assert.equal(s.pairs[0].lastError.mayHaveChanged, false);
        assert.equal(s.lastSuccess, lastSuccess);
        assert.deepEqual(snapshot([v.mirror, v.drive]), before, "safety abort changes neither root");
    }
}

function caseTwoWayConflictsAndNative(runner) {
    const w = twoWayWorld(runner);
    for (const rel of ["remote-wins.txt", "local-wins.txt", "undecidable.txt", "delete-edit.txt", "genuine.xlsx"])
        equalFile(w, rel, "original " + rel + "\n");
    initialize(w, runner);
    for (const row of [
        { rel: "remote-wins.txt", localTime: 1700000100, remoteTime: 1700000200 },
        { rel: "local-wins.txt", localTime: 1700000200, remoteTime: 1700000100 },
        { rel: "undecidable.txt", localTime: 1700000200, remoteTime: 1700000200 }
    ]) {
        write(path.join(w.mirror, row.rel), "local " + row.rel + "\n");
        fs.utimesSync(path.join(w.mirror, row.rel), row.localTime, row.localTime);
        drive(w, row.rel, "remote " + row.rel + "\n", row.remoteTime);
    }
    fs.unlinkSync(path.join(w.mirror, "delete-edit.txt"));
    drive(w, "delete-edit.txt", "simultaneous remote edit\n", 1700000200);
    drive(w, "Native.docx", "download-only export\n", 1700000200);
    write(path.join(w.stub, "exports"), "Native.docx\n");
    const filters = read(path.join(w.state, "pairs", "docs", "bisync-filters.txt"));
    runOk(w, runner);
    assert.equal(read(path.join(w.mirror, "remote-wins.txt")), "remote remote-wins.txt\n");
    assert.equal(read(path.join(w.drive, "Docs", "local-wins.txt")), "local local-wins.txt\n");
    assert.equal(read(path.join(w.mirror, "delete-edit.txt")), "simultaneous remote edit\n");
    const notes = status(w, runner).conflicts;
    const loser = notes.find(c => c.path === "remote-wins.txt" && c.storedPath);
    assert.ok(loser, "newer conflict retains local loser");
    assert.equal(read(loser.storedPath), "local remote-wins.txt\n");
    const variants = mirrorFiles(w).filter(rel => rel.startsWith("undecidable.txt.conflict"));
    assert.equal(variants.length, 2, "equal-time conflicts preserve both");
    assert.deepEqual(variants.map(rel => read(path.join(w.mirror, rel))).sort(), ["local undecidable.txt\n", "remote undecidable.txt\n"]);
    assert.equal(notes.filter(c => c.kind === "conflict-unresolved").length, 2);
    assert.equal(fs.existsSync(path.join(w.mirror, "Native.docx")), false, "native exports stay outside roots");
    const exportFile = path.join(w.state, "pairs", "docs", "exports", "Native.docx");
    assert.equal(read(exportFile), "download-only export\n");
    write(exportFile, "local export must never upload\n");
    runOk(w, runner);
    assert.equal(read(path.join(w.drive, "Docs", "Native.docx")), "download-only export\n");
    assert.equal(read(path.join(w.mirror, "genuine.xlsx")), "original genuine.xlsx\n");
    assert.equal(read(path.join(w.state, "pairs", "docs", "bisync-filters.txt")), filters, "native refresh keeps stable filters");
    for (const rel of EXCLUDED.filter(rel => !rel.includes(".git/"))) {
        drive(w, rel, "excluded remote bytes\n", 1700000000);
        write(path.join(w.mirror, rel), "excluded local bytes\n");
    }
    runOk(w, runner);
    for (const rel of EXCLUDED.filter(rel => !rel.includes(".git/"))) {
        assert.equal(read(path.join(w.mirror, rel)), "excluded local bytes\n", rel);
        assert.equal(read(path.join(w.drive, "Docs", rel)), "excluded remote bytes\n", rel);
    }
}

async function caseCopyAttemptInvalidation(runner) {
    const w = twoWayWorld(runner);
    initialize(w, runner);
    assert.equal(cli(w, ["service-mode", "false"], runner).status, 0);
    const first = startBlocked(w, runner);
    try {
        await waitFor(path.join(w.stub, "blocked"), "first Off copy");
        assert.equal(JSON.parse(read(path.join(w.state, "pairs", "docs", "state.json"))).baseline, null, "copy invalidates before child progress");
        assert.equal(cli(w, ["service-mode", "true"], runner).status, 0);
        assert.equal(status(w, runner).pairs[0].route, "copy", "active operation keeps pinned route");
    } finally {
        release(w);
        const out = await first.done;
        assert.equal(out.code, 0, out.stderr);
    }
    assert.equal(cli(w, ["run"], runner).stdout, "pair=docs result=initialization-required\n");
}

function caseTwoWayPartialFailure(runner) {
    const w = twoWayWorld(runner);
    equalFile(w, "removed.txt", "unchanged exact recovery bytes\n");
    initialize(w, runner);
    const lastSuccess = status(w, runner).lastSuccess;
    fs.unlinkSync(path.join(w.drive, "Docs", "removed.txt"));
    write(path.join(w.stub, "fail-after-bisync"), "");
    const before = rcloneCalls(w).length;
    const out = cli(w, ["run"], runner);
    assert.equal(out.status, 1);
    const s = status(w, runner);
    assert.equal(s.pairs[0].lastError.kind, "rclone-failed");
    assert.equal(s.pairs[0].lastError.mayHaveChanged, true);
    assert.equal(s.lastSuccess, lastSuccess, "nonzero bisync cannot become copy partial success");
    const kept = s.conflicts.find(c => c.kind === "local-recovery");
    assert.ok(kept && kept.outcome === "partial");
    assert.equal(read(kept.storedPath), "unchanged exact recovery bytes\n");
    assert.ok(!s.conflicts.some(c => c.kind === "removed-on-drive"), "failure does not promote queued removal");
    assert.ok(!rcloneCalls(w).slice(before).some(c => c.argv[2] === "copy" || c.argv.includes("--resync")), "failure has no fallback");
}

function caseTwoWayBinding(runner) {
    const rows = [
        { name: "filters changed", change: w => write(path.join(w.state, "pairs", "docs", "bisync-filters.txt"), "- *.txt\n") },
        { name: "history missing", change: w => fs.rmSync(path.join(w.state, "pairs", "docs", "bisync"), { recursive: true }) },
        { name: "local root replaced", change: w => {
            fs.renameSync(w.mirror, w.mirror + "-before");
            seedEqual(w, "Docs", w.mirror);
        } },
        { name: "remote root replaced", change: w => {
            fs.renameSync(path.join(w.drive, "Docs"), path.join(w.drive, "OldDocs"));
            seedEqual(w, "Docs", w.mirror);
        } },
        { name: "account replaced", change: w => fs.renameSync(path.join(w.stub, "secrets", "token.user." + ACCOUNT),
            path.join(w.stub, "secrets", "token.user.other@example.com")) },
        { name: "native colliding upload", change: w => {
            drive(w, "Sheet.xlsx", "native export\n", 1700000000);
            write(path.join(w.stub, "exports"), "Sheet.xlsx\n");
            write(path.join(w.mirror, "Sheet.xlsx"), "local upload would target the Sheet\n");
        } }
    ];
    for (const row of rows) {
        const w = twoWayWorld(runner);
        initialize(w, runner);
        const success = status(w, runner).lastSuccess;
        const beforeCalls = rcloneCalls(w).length;
        row.change(w);
        const before = snapshot([w.mirror, w.drive]);
        const out = cli(w, ["run"], runner);
        assert.equal(out.status, 1, row.name);
        assert.equal(out.stdout, "pair=docs result=initialization-required\n", row.name);
        assert.equal(status(w, runner).lastSuccess, success, row.name);
        assert.deepEqual(snapshot([w.mirror, w.drive]), before, row.name);
        assert.ok(!rcloneCalls(w).slice(beforeCalls).some(c => ["bisync", "copy"].includes(c.argv[2])), row.name);
    }
    const w = twoWayWorld(runner);
    initialize(w, runner);
    runOk(w, runner);
    const workdir = path.join(w.state, "pairs", "docs", "bisync");
    // Remove only rclone-produced history, never write a fabricated listing.
    for (const name of fs.readdirSync(workdir)) fs.unlinkSync(path.join(workdir, name));
    const success = status(w, runner).lastSuccess;
    const out = cli(w, ["run"], runner);
    assert.equal(out.status, 1, out.stderr);
    assert.equal(status(w, runner).pairs[0].lastError.kind, "bisync-recovery-required");
    assert.equal(status(w, runner).lastSuccess, success);
    assert.ok(!rcloneCalls(w).at(-1).argv.includes("--resync"), "unsupported recovery never resyncs");
    assert.equal(cli(w, ["run"], runner).stdout, "pair=docs result=initialization-required\n");
}

// ------------------------------------------------- what Google refuses

function google(w, rule) {
    write(path.join(w.stub, "google"), JSON.stringify(Object.assign({ files: {} }, rule)));
    fs.rmSync(path.join(w.stub, "google.count"), { force: true });
}

// The calls to Google since call FROM: token, read, inside, remove or verify.
function googleCalls(w, from = 0) {
    return jsonLines(path.join(w.stub, "curl.calls")).slice(from).map(call => {
        const url = call.argv[call.argv.length - 1];
        return url === TOKEN_URL ? "token" : call.argv.includes("--request") ? "remove"
            : new URL(url).searchParams.get("fields") === "id,parents" ? "verify" : url.startsWith(FILES_URL) ? "read" : "inside";
    });
}

function normalBisyncs(w) {
    return rcloneCalls(w).filter(c => c.argv[2] === "bisync" && !c.argv.includes("--resync")).length;
}

function pairState(w) {
    return JSON.parse(read(path.join(w.state, "pairs", "docs", "state.json")));
}

// The notes the last run left, as [kind, paths, owners].
function notes(w) {
    const state = pairState(w);
    return (state.notes || []).filter(n => n.kind === "waiting" || n.since === state.lastAttempt).map(n => [n.kind, n.paths.slice().sort(), n.owners]);
}

// An initialized pair whose Docs/theirs holds the FILES of another
// account, each with its rule for the Google stand-in, and refuses their
// trash. Setup ran just before, so rclone's first normal run is the test's.
function refusedWorld(runner, files, options = {}) {
    const w = twoWayWorld(runner);
    // Store rclone's Standard spelling on both sides. The default Linux
    // local backend (lib/encoder/os_other.go) uses Base and would quote it again.
    if (options.standardNames) write(path.join(w.stub, "standard-names"), "");
    for (const rel of Object.keys(files)) equalFile(w, rel, "bytes of " + rel + "\n");
    for (const rel of options.own || []) equalFile(w, rel, "own " + rel + "\n");
    google(w, { files });
    initialize(w, runner);
    write(path.join(w.stub, "refuse-trash"), JSON.stringify({ folders: options.folders || ["theirs"], once: options.once, reason: options.reason }));
    return w;
}

function removeHere(w, ...rels) {
    for (const rel of rels) fs.rmSync(path.join(w.mirror, rel), { recursive: true });
}

function onDrive(w, rel) {
    return fs.existsSync(path.join(w.drive, "Docs", rel));
}

function here(w, rel) {
    return fs.existsSync(path.join(w.mirror, rel));
}

const VIEW_ONLY = { get: { capabilities: { canTrash: false, canRemoveMyDriveParent: true, canEdit: false } } };

function changeHere(w, rel, seconds) {
    write(path.join(w.mirror, rel), "changed here " + rel + "\n");
    if (seconds) fs.utimesSync(path.join(w.mirror, rel), seconds, seconds);
}

// A file changed on both sides, newer here: rclone wants to trash the
// Drive's version, which Google refuses.
function caseRefusedConflict(runner) {
    const names = ["theirs/x.txt", "theirs/y.txt"];
    const w = refusedWorld(runner, { "theirs/x.txt": {}, "theirs/y.txt": {}, "theirs/view.txt": VIEW_ONLY }, { own: ["own.txt"] });
    for (const rel of names.concat("theirs/view.txt")) {
        changeHere(w, rel, 1700000900);
        drive(w, rel, "changed on Drive " + rel + "\n", 1700000500);
    }
    removeHere(w, "own.txt");
    const before = rcloneCalls(w).length;
    runOk(w, runner);
    for (const rel of names) for (const root of [w.mirror, path.join(w.drive, "Docs")]) assert.equal(read(path.join(root, rel)), "changed here " + rel + "\n", rel + ": the newer version is on both sides");
    assert.ok(!googleCalls(w).includes("remove"), "a conflict takes nothing out of the folder");
    const copies = rcloneCalls(w).slice(before).map(c => c.argv).filter(a => a[2] === "copyto" && a[4].startsWith(REMOTE_PREFIX));
    assert.deepEqual(copies.map(a => [a[4], a.includes("--update")]), names.map(rel => ["vgsdrive:Docs/" + rel, true]), "each goes over as an update");
    const rows = pairState(w).records.filter(r => r.kind === "both-changed").map(r => [r.path, r.recovery, r.operation, r.outcome]);
    assert.deepEqual(rows, names.map(rel => [rel, "drive-revisions", "two-way", "completed"]));
    for (const root of [w.mirror, path.join(w.drive, "Docs")]) assert.equal(read(path.join(root, "theirs/view.txt")), "changed on Drive theirs/view.txt\n");
    assert.deepEqual(notes(w), [["view-only", ["theirs/view.txt"], [THEIRS]]]);
    assert.ok(!onDrive(w, "own.txt"), "the rest syncs");
    const [passes, calls] = [normalBisyncs(w), googleCalls(w).length];
    runOk(w, runner);
    assert.deepEqual([normalBisyncs(w) - passes, googleCalls(w).length], [1, calls], "the next run is quiet");
}

function caseViewOnly(runner) {
    const files = { "theirs/x.txt": VIEW_ONLY, "theirs/deep/y.txt": VIEW_ONLY };
    const names = ["theirs/deep/y.txt", "theirs/x.txt"];
    const w = refusedWorld(runner, files, { folders: ["theirs", "theirs/deep"], own: ["own.txt"] });
    for (const rel of names) changeHere(w, rel);
    removeHere(w, "own.txt");
    write(path.join(w.mirror, "new.txt"), "new here\n");
    // While the Drive's version cannot come, nothing here changes.
    write(path.join(w.stub, "fail-copyback"), OFFLINE_LINE);
    const before = snapshot([w.mirror]);
    assert.equal(cli(w, ["run"], runner).status, 1);
    assert.deepEqual([snapshot([w.mirror]), pairState(w).lastError.kind, plainBaseline(w)], [before, "offline", true]);
    fs.unlinkSync(path.join(w.stub, "fail-copyback"));
    google(w, { files, limit: { at: 1, code: 429, reason: "rateLimitExceeded" } });
    runOk(w, runner);
    // rclone ends an attempt at its first refused copy, so a pass can name one file alone.
    const waiting = notes(w);
    assert.ok(waiting.length === 1 && waiting[0][0] === "waiting" && waiting[0][1].every(rel => names.includes(rel)));
    assert.deepEqual(snapshot([w.mirror]), before, "waiting changes nothing");
    google(w, { files });
    runOk(w, runner);
    const note = pairState(w).notes.find(n => n.kind === "view-only");
    assert.deepEqual(notes(w), [["view-only", names, [THEIRS]]], "one note for both");
    for (const rel of names) {
        for (const root of [w.mirror, path.join(w.drive, "Docs")]) assert.equal(read(path.join(root, rel)), "bytes of " + rel + "\n", rel + ": the Drive's version is here");
        assert.equal(read(path.join(w.state, "pairs/docs/conflicts", note.stored, rel)), "changed here " + rel + "\n", rel + ": the version from here is kept");
    }
    assert.ok(!onDrive(w, "own.txt") && onDrive(w, "new.txt"), "the rest syncs");
    assert.deepEqual(mirrorFiles(w).filter(rel => rel.includes("partial")), []);
    const [passes, calls] = [normalBisyncs(w), googleCalls(w).length];
    runOk(w, runner);
    assert.deepEqual([normalBisyncs(w) - passes, googleCalls(w).length, notes(w)], [1, calls, []], "the next run neither tries nor names them");
    assert.equal(cli(w, ["service-mode", "false"], runner).status, 0);
    runOk(w, runner);
    assert.equal(read(path.join(w.state, "pairs/docs/conflicts", note.stored, names[0])), "changed here " + names[0] + "\n");
    assert.ok(!pairState(w).records.some(r => r.stored !== undefined && r.stored.startsWith(note.stored)), "copy-only claims no second row for it");
}

function caseFolderRefuses(runner) {
    const w = refusedWorld(runner, { "theirs/x.txt": {} });
    write(path.join(w.mirror, "theirs/new.txt"), "new here\n");
    let key = null;
    for (const at of ["first", "second"]) {
        assert.equal(cli(w, ["run"], runner).status, 1, at);
        const record = status(w, runner);
        assert.deepEqual([record.lastError.kind, record.lastError.detail, plainBaseline(w)], ["folder-refused", "theirs/new.txt", true], at);
        if (key !== null) assert.equal(record.attention.key, key, "one notice, not one an hour");
        key = record.attention.key;
    }
    assert.deepEqual(googleCalls(w), []);
    fs.unlinkSync(path.join(w.stub, "refuse-trash"));
    runOk(w, runner);
    assert.ok(onDrive(w, "theirs/new.txt"));
    // What no rule explains ends as before.
    for (const row of [{ name: "may edit", files: { "theirs/x.txt": {} } }, { name: "a full Drive", files: { "theirs/x.txt": VIEW_ONLY }, reason: "storageQuotaExceeded" }]) {
        const v = refusedWorld(runner, row.files, { reason: row.reason });
        changeHere(v, "theirs/x.txt");
        assert.equal(cli(v, ["run"], runner).status, 1, row.name);
        assert.equal(pairState(v).lastError.kind, "bisync-recovery-required", row.name);
        assert.equal(read(path.join(v.mirror, "theirs/x.txt")), "changed here theirs/x.txt\n", row.name);
    }
}

function caseExportRefused(runner) {
    const w = twoWayWorld(runner);
    initialize(w, runner);
    for (const rel of ["Plan.docx", "Closed.docx"]) drive(w, rel, "native " + rel + "\n", 1700000200);
    write(path.join(w.stub, "exports"), "Plan.docx\nClosed.docx\n");
    write(path.join(w.stub, "unreadable-export"), "Closed.docx");
    let rows = null;
    for (const at of ["first", "second"]) {
        runOk(w, runner);
        const record = status(w, runner);
        assert.deepEqual([record.lastError, record.conflicts.map(c => [c.kind, c.path, c.operation])], [null, [["unreadable-on-drive", "Closed.docx", "exports"]]], at);
        if (rows !== null) assert.deepEqual(record.conflicts, rows, "the row stands");
        rows = record.conflicts;
    }
    assert.equal(read(path.join(w.state, "pairs/docs/exports/Plan.docx")), "native Plan.docx\n");
    fs.unlinkSync(path.join(w.stub, "unreadable-export"));
    runOk(w, runner);
    assert.deepEqual(status(w, runner).conflicts, []);
}

// One row and one notice for each run and kind, however many files it has
// and whatever other notice comes and goes.
function caseNotes(runner) {
    const kept = { get: { capabilities: { canTrash: false, canRemoveMyDriveParent: false } } };
    const files = Object.fromEntries(Array.from({ length: 9 }, (_, i) => ["theirs/f" + i + ".txt", i < 6 ? {} : kept]));
    const w = refusedWorld(runner, files);
    removeHere(w, ...Object.keys(files));
    runOk(w, runner);
    let record = status(w, runner);
    assert.deepEqual(record.conflicts.map(c => [c.kind, c.paths.length, c.owners, c.needs]), [["taken-out", 6, [THEIRS], "nothing"], ["refused", 3, [THEIRS], "nothing"]]);
    assert.deepEqual([record.state, record.needsYou], ["idle", 0]);
    const told = [];
    const tell = () => {
        while (record.attention !== null && !record.attention.notified) {
            const row = record.conflicts.find(c => c.key === record.attention.key);
            told.push(row === undefined ? record.attention.reasons.join() : row.kind);
            assert.equal(cli(w, ["attention-seen", record.attention.key], runner).status, 0);
            record = status(w, runner);
            assert.ok(told.length < 9, "a notice comes again: " + told);
        }
    };
    tell();
    assert.deepEqual(told, ["taken-out", "refused"], "one notice each");
    assert.equal(record.attention, null);
    // Another cause comes, is told, and goes.
    write(path.join(w.stub, "mode"), "auth");
    cli(w, ["run"], runner);
    record = status(w, runner);
    tell();
    assert.deepEqual([told, record.attention.notified], [["taken-out", "refused", "authorization-required"], true]);
    // A note that comes while that cause stands is told, and the cause is not
    // told again.
    const file = path.join(w.state, "pairs/docs/state.json");
    const state = JSON.parse(read(file));
    state.notes.push(Object.assign({}, state.notes[0], { since: new Date().toISOString() }));
    write(file, JSON.stringify(state));
    record = status(w, runner);
    tell();
    assert.deepEqual([told.slice(3), record.attention.reasons], [["taken-out"], ["authorization-required"]]);
    fs.unlinkSync(path.join(w.stub, "mode"));
    runOk(w, runner);
    record = status(w, runner);
    tell();
    assert.deepEqual([told.length, record.attention], [4, null], "nothing is told again");
    assert.equal(cli(w, ["dismiss", record.conflicts[0].key], runner).status, 0);
    assert.deepEqual(status(w, runner).dismissed, [record.conflicts[0].key]);
    // A pause and its end keep what was told.
    for (const verb of ["pause", "resume"]) assert.equal(cli(w, [verb], runner).status, 0);
    assert.equal(status(w, runner).attention, null);
    const aged = JSON.parse(read(file));
    for (const n of aged.notes) n.since = new Date(Date.now() - 31 * 24 * 3600 * 1000).toISOString();
    write(file, JSON.stringify(aged));
    assert.deepEqual(status(w, runner).conflicts, [], "a note goes after 30 days");
    runOk(w, runner);
    assert.deepEqual([pairState(w).notes, JSON.parse(read(path.join(w.state, "control.json"))).told], [[], []], "with its mark");
    // A pair and a pause record of the build before have neither list.
    const bare = JSON.parse(read(file));
    delete bare.notes;
    write(file, JSON.stringify(bare));
    const control = JSON.parse(read(path.join(w.state, "control.json")));
    delete control.told;
    write(path.join(w.state, "control.json"), JSON.stringify(control));
    runOk(w, runner);
    assert.equal(status(w, runner).pairs[0].state, "idle");
}

// The build before VGS-2950, which this copy of the runner restores for a
// refused trash: any critical error drops the binding, and only setup makes
// a new one.
function buildBefore() {
    return mutantOf(mutant("the build before", "    report.refused = refusals(result, lines, report);\n", ""),
        " && !releaseStuck(pair, state, env, secrets, lock, address, values)", "");
}

// A pair that build stopped: a file of THEIRS and an own file deleted here,
// the first refused. CLOSED is whether its setup left older listings.
function stuckWorld(closed = true, rel = "theirs/x.txt", rule = {}) {
    const old = buildBefore();
    if (!closed) mutantOf(old, "        if (result.ok) {\n            const closing", "        if (false) {\n            const closing");
    const w = refusedWorld(old, { [rel]: rule }, { own: ["a.txt", "b.txt", "c.txt", "d.txt"] });
    if (closed) runOk(w, old);
    removeHere(w, rel, "a.txt");
    assert.equal(cli(w, ["run"], old).stdout, "pair=docs result=error\n");
    assert.equal(cli(w, ["run"], old).stdout, "pair=docs result=initialization-required\n");
    assert.equal(pairState(w).baseline, null);
    return w;
}

function caseStuckPair(runner) {
    for (const closed of [true, false]) {
        const w = stuckWorld(closed);
        const remote = path.join(w.drive, "Docs");
        write(path.join(w.mirror, "later.txt"), "later here\n");
        removeHere(w, "b.txt");
        drive(w, "c.txt", "edited on Drive\n", 1700000500);
        fs.unlinkSync(path.join(remote, "d.txt"));
        drive(w, "new.txt", "new on Drive\n");
        const confirms = jsonLines(path.join(w.stub, "confirm.calls")).length;
        const resyncs = rcloneCalls(w).filter(c => c.argv.includes("--resync")).length;
        runOk(w, runner);
        for (const root of [w.mirror, remote]) {
            assert.equal(read(path.join(root, "later.txt")), "later here\n");
            assert.equal(read(path.join(root, "c.txt")), "edited on Drive\n");
            assert.equal(read(path.join(root, "new.txt")), "new on Drive\n");
            for (const rel of ["a.txt", "b.txt", "d.txt", "theirs/x.txt"]) assert.ok(!fs.existsSync(path.join(root, rel)), rel + " stays deleted");
        }
        assert.ok(fs.existsSync(path.join(w.second, "x.txt")), "the refused file is out of the folder");
        assert.deepEqual(notes(w), [["taken-out", ["theirs/x.txt"], [THEIRS]]]);
        const record = status(w, runner);
        assert.deepEqual([record.pairs[0].state, record.pairs[0].initialization.state, record.lastError], ["idle", "ready", null]);
        assert.equal(jsonLines(path.join(w.stub, "confirm.calls")).length, confirms, "no question");
        assert.equal(rcloneCalls(w).filter(c => c.argv.includes("--resync")).length, resyncs, "no resync");
        const before = snapshot([w.mirror, w.drive]);
        const calls = googleCalls(w).length;
        const passes = normalBisyncs(w);
        runOk(w, runner);
        assert.deepEqual([snapshot([w.mirror, w.drive]), googleCalls(w).length, normalBisyncs(w) - passes, notes(w)], [before, calls, 1, []], "the next run is quiet");
    }
}

// Each row breaks one condition, which keeps the stop, and is put right
// again; the pair comes out in the end.
function caseStuckPairStays(runner, only) {
    const w = stuckWorld();
    const dir = path.join(w.state, "pairs", "docs");
    const [one, two] = [1, 2].map(n => path.join(dir, "bisync", fs.readdirSync(path.join(dir, "bisync")).find(name => name.endsWith(".path" + n + ".lst-err"))));
    const filters = path.join(dir, "bisync-filters.txt");
    const inventory = path.join(dir, "inventory.json");
    const x = path.join(w.drive, "Docs", "theirs/x.txt");
    const theirs = { "theirs/x.txt": {} };
    // FILE with TEXT, its own time kept, and back.
    const changed = (file, text) => {
        const [old, st] = [read(file), fs.statSync(file)];
        const put = bytes => { fs.writeFileSync(file, bytes); fs.utimesSync(file, st.atimeMs / 1000, st.mtimeMs / 1000); };
        return [() => put(text(old)), () => put(old)];
    };
    const rules = rule => [() => google(w, rule), () => google(w, { files: theirs })];
    const token = path.join(w.stub, "secrets", "token.user.");
    const rows = [
        ["a listing stands", () => fs.copyFileSync(one, one.slice(0, -4)), () => fs.unlinkSync(one.slice(0, -4))],
        ["a listing is missing", () => fs.renameSync(two, two + "-away"), () => fs.renameSync(two + "-away", two)],
        ["a line is no listing line", ...changed(one, text => text + "- 12 md5:x\n")],
        ["the filters changed", ...changed(filters, text => text + "- *.tmp\n")],
        ["a copy-only run since", () => write(inventory, JSON.stringify({ entries: {} })), () => fs.unlinkSync(inventory)],
        ["another file on Drive", ...changed(x, () => "other bytes\n")],
        ["the file is here again", () => write(path.join(w.mirror, "theirs/x.txt"), "here\n"), () => removeHere(w, "theirs/x.txt")],
        ["the file is his own", ...rules({ files: {} })],
        ["Google allows the trash", ...rules({ files: { "theirs/x.txt": { get: { capabilities: { canTrash: true, canRemoveMyDriveParent: true } } } } })],
        ["Google asks to wait", ...rules({ files: theirs, limit: { at: 1, code: 429, reason: "rateLimitExceeded" } })],
        ["no answer", ...rules({ files: { "theirs/x.txt": { getCode: 0 } } })],
        ["another account signed in", () => fs.renameSync(token + ACCOUNT, token + THEIRS), () => fs.renameSync(token + THEIRS, token + ACCOUNT)]
    ];
    const listings = () => fs.readdirSync(path.join(dir, "bisync")).sort();
    for (const [name, make, undo] of rows.filter(row => only === undefined || only === row[0])) {
        make();
        const before = [snapshot([w.mirror, w.drive]), listings()];
        assert.equal(cli(w, ["run"], runner).stdout, "pair=docs result=initialization-required\n", name + ": the stop stays");
        assert.deepEqual([snapshot([w.mirror, w.drive]), listings()], before, name + ": nothing changes");
        undo();
    }
    runOk(w, runner);
    assert.ok(fs.existsSync(path.join(w.second, "x.txt")));
}

function caseRefusedTrash(runner) {
    // Names rclone quotes in its bisync lines and names it does not.
    const names = ["theirs/x.pdf", "theirs/deep/y.pdf", "theirs/deep/Shot 2.26\u202fPM.png", "theirs/deep/a \"b\" \\ c.txt", "theirs/deep/caf\u00e9 [1].txt"];
    const files = Object.fromEntries(names.map(rel => [rel, {}]));
    const plant = r => {
        const w = refusedWorld(r, files, { folders: ["theirs", "theirs/deep"], own: ["own.txt", "edited.txt"] });
        removeHere(w, "theirs", "own.txt");
        write(path.join(w.mirror, "new.txt"), "new here\n");
        write(path.join(w.mirror, "edited.txt"), "edited here\n");
        return w;
    };
    if (runner === undefined) {
        const old = buildBefore();
        const w = plant(old);
        assert.equal(cli(w, ["run"], old).status, 1);
        assert.equal(status(w, old).pairs[0].lastError.kind, "bisync-recovery-required", "the build before locks the pair");
        assert.equal(cli(w, ["run"], old).stdout, "pair=docs result=initialization-required\n");
        const out = cli(w, ["initialize", "--pair", "docs"], old);
        assert.match(out.stderr, /initialize=folders-differ/, "and its setup refuses");
        assert.ok(onDrive(w, "theirs/x.pdf"));
    }
    const w = plant(runner);
    const success = status(w, runner).lastSuccess;
    const passes = normalBisyncs(w);
    runOk(w, runner);
    assert.ok(names.every(rel => !onDrive(w, rel) && !here(w, rel)), "each refused file left the shared folder");
    for (const rel of names) assert.equal(read(path.join(w.second, path.basename(rel))), "bytes of " + rel + "\n", "it lies in its owner's Drive");
    assert.ok(!onDrive(w, "theirs") && !onDrive(w, "own.txt"), "the emptied own folder and the own file are gone");
    assert.equal(read(path.join(w.drive, "Docs", "new.txt")), "new here\n");
    assert.equal(read(path.join(w.drive, "Docs", "edited.txt")), "edited here\n");
    assert.deepEqual(notes(w), [["taken-out", names.slice().sort(), [THEIRS]]], "one note for the run");
    const state = pairState(w);
    const rows = state.records.filter(r => r.kind === "removed-locally").map(r => [r.path, r.recovery, r.outcome]).sort();
    assert.deepEqual(rows.filter(r => r[0] === "own.txt"), [["own.txt", "drive-trash", "completed"]], "the trashed file keeps its row");
    assert.ok(!rows.some(r => names.includes(r[0])), "no file taken out reads as trashed");
    assert.ok(state.lastSuccess > success && state.lastError === null && state.open === undefined);
    assert.equal(normalBisyncs(w) - passes, 2, "one pass and one repeat");
    assert.deepEqual(googleCalls(w), ["token"].concat(...names.map(() => ["read", "remove", "verify"])), "one token and one verified write per file");
    const calls = jsonLines(path.join(w.stub, "curl.calls"));
    const secret = JSON.parse(SECRETS.token);
    assert.deepEqual(Object.fromEntries(new URLSearchParams(calls[0].stdin)), { client_id: SECRETS["client-id"], client_secret: SECRETS["client-secret"],
        refresh_token: secret.refresh_token, grant_type: "refresh_token" });
    assert.ok(calls.every(c => c.argv[0] === "-q" && c.argv[c.argv.indexOf("--proto") + 1] === "=https" && c.argv.includes("--max-time")));
    assert.ok(calls.slice(1).every(c => c.stdin === "Authorization: Bearer " + FRESH_ACCESS + "\n"));
    runOk(w, runner);
    assert.equal(normalBisyncs(w) - passes, 3, "the next run is one quiet pass");
    assert.equal(googleCalls(w).length, calls.length, "and calls Google no more");
    assert.deepEqual(pairState(w).notes, state.notes, "and adds no note");
}

// Each file fails one condition, so it stays on the Drive and comes back
// here, while the one good file leaves and the own change goes over. The
// control of a row drops its condition and takes the file out.
const KEPT_ROWS = [
    { name: "own", rule: { get: { ownedByMe: true } }, from: "file.ownedByMe === false && ", to: "" },
    { name: "own-address", rule: { get: { owners: [{ emailAddress: ACCOUNT.toUpperCase() }] } }, from: "validAddress(o) && o.toLowerCase() !== address.toLowerCase()", to: "validAddress(o)" },
    { name: "own-among-two", rule: { get: { owners: [{ emailAddress: THEIRS }, { emailAddress: ACCOUNT }] } }, from: "owners.every(o => validAddress(o) &&", to: "owners.some(o => validAddress(o) &&" },
    { name: "no-owner", rule: { get: { owners: [] } }, from: "owners.length > 0 && ", to: "" },
    { name: "owner-unnamed", rule: { get: { owners: [{ displayName: "x" }] } } },
    { name: "may-trash", rule: { get: { capabilities: { canTrash: true, canRemoveMyDriveParent: true } } }, from: " && file.capabilities.canTrash === false", to: "" },
    { name: "trash-unknown", rule: { get: { capabilities: { canRemoveMyDriveParent: true } } } },
    { name: "may-not-remove", rule: { get: { capabilities: { canTrash: false, canRemoveMyDriveParent: false } } }, from: "if (read.body.capabilities.canRemoveMyDriveParent !== true) return", to: "if (false) return", owner: true },
    { name: "no-rights", rule: { get: { capabilities: null } } },
    { name: "trashed", rule: { get: { trashed: true } }, from: "file.trashed === false && ", to: "" },
    { name: "a-folder", rule: { get: { mimeType: "application/vnd.google-apps.folder" } }, from: " && item.IsDir === (file.mimeType === FOLDER_MIME)", to: "" },
    { name: "renamed", rule: { get: { name: "other.txt" } }, from: " && name === item.Name", to: "" },
    { name: "edited", rule: { get: { md5Checksum: "0123456789abcdef0123456789abcdef" } }, from: "listedMd5(item) !== null && file.md5Checksum === listedMd5(item)", to: "true" },
    { name: "other-id", rule: { get: { id: "another" } }, from: "file.id === item.ID && ", to: "" },
    { name: "two-parents", rule: { get: { parents: "TWO-PARENTS" } }, from: "file.parents.length === 1 && ", to: "" },
    { name: "parent-above", rule: { get: { parents: "FOLDER-PARENT" } }, from: " && file.parents[0] === parent", to: "" },
    { name: "read-404", rule: { getCode: 404 } },
    { name: "read-lost", rule: { getCode: 0 } },
    { name: "write-refused", rule: { patchCode: 403 }, owner: true },
    { name: "write-still-there", rule: { keepInFolder: true }, owner: true }
];

async function caseRefusedConditions(runner) {
    const rel = row => "theirs/" + row.name + ".txt";
    const files = Object.fromEntries(KEPT_ROWS.map(row => [rel(row), row.rule]).concat([["theirs/good.txt", {}], ["once/saved-again.txt", { recreate: "saved here again\n" }]]));
    // Half of a folder is the deletion limit.
    const w = refusedWorld(runner, files, { once: ["once"], own: Array.from({ length: 10 }, (_, i) => "more-" + i + ".txt") });
    removeHere(w, ...Object.keys(files));
    write(path.join(w.mirror, "new.txt"), "new here\n");
    const passes = normalBisyncs(w);
    runOk(w, runner);
    for (const row of KEPT_ROWS) {
        assert.ok(onDrive(w, rel(row)), row.name + ": stays in the shared folder");
        assert.equal(read(path.join(w.mirror, rel(row))), "bytes of " + rel(row) + "\n", row.name + ": is back here");
    }
    assert.ok(!onDrive(w, "theirs/good.txt") && !here(w, "theirs/good.txt"), "the other file leaves");
    for (const root of [w.mirror, path.join(w.drive, "Docs")]) {
        assert.equal(read(path.join(root, "once/saved-again.txt")), "saved here again\n", "a file saved here again wins");
        assert.equal(read(path.join(root, "new.txt")), "new here\n");
    }
    const kinds = Object.fromEntries(notes(w).map(n => [n[0], n]));
    assert.deepEqual(kinds["taken-out"][1], ["theirs/good.txt"]);
    assert.deepEqual(kinds.refused, ["refused", KEPT_ROWS.map(rel).sort(), [THEIRS]], "one note for all that came back");
    assert.equal(normalBisyncs(w) - passes, 2);
    const count = pairState(w).notes.length;
    const calls = googleCalls(w).length;
    runOk(w, runner);
    assert.deepEqual([pairState(w).notes.length, googleCalls(w).length], [count, calls], "the hourly run names and asks for none again");
    if (runner !== undefined) return;
    // A row without a control is a second value of a rule another row's
    // control removes, or an answer that carries no permission at all.
    for (const row of KEPT_ROWS.filter(r => r.from !== undefined)) {
        const broken = mutant("condition " + row.name, row.from, row.to);
        removeHere(w, rel(row));
        cli(w, ["run"], broken);
        assert.ok(!onDrive(w, rel(row)), "control " + row.name + ": the file stayed without its condition");
    }
}

function caseRefusedRateLimit(runner, only) {
    const names = ["theirs/a.txt", "theirs/b.txt", "theirs/c.txt"];
    const rows = [
        { name: "token", limit: { at: 1, code: 429, reason: "rateLimitExceeded" }, done: 0 },
        { name: "read", limit: { at: 5, code: 403, reason: "userRateLimitExceeded" }, done: 1 },
        { name: "write", limit: { at: 6, code: 429, reason: "x" }, done: 1 }
    ];
    for (const row of rows.filter(r => only === undefined || only === r.name)) {
        const files = Object.fromEntries(names.map(rel => [rel, {}]));
        const w = refusedWorld(runner, files);
        const success = status(w, runner).lastSuccess;
        // Only the most recent successful listings know the late file.
        if (row.name === "write") {
            equalFile(w, "theirs/late.txt", "bytes of late\n");
            fs.unlinkSync(path.join(w.mirror, "theirs/late.txt"));
            runOk(w, runner);
            files["theirs/late.txt"] = {};
        }
        const last = status(w, runner).lastSuccess;
        const all = Object.keys(files);
        google(w, { files, limit: row.limit });
        removeHere(w, ...all);
        const before = { calls: googleCalls(w).length, passes: normalBisyncs(w) };
        runOk(w, runner);
        assert.equal(googleCalls(w).length - before.calls, row.limit.at, row.name + ": no call after Google asked to wait");
        assert.equal(normalBisyncs(w) - before.passes, 1, row.name + ": no repeat");
        const waiting = notes(w).find(n => n[0] === "waiting");
        assert.deepEqual(waiting[1], all.slice(row.done), row.name);
        const record = status(w, runner);
        assert.deepEqual([record.pairs[0].state, record.lastError, record.lastSuccess], ["idle", null, last], row.name + ": no error and no new success");
        const told = record.attention === null ? null : record.conflicts.find(c => c.key === record.attention.key).kind;
        assert.equal(told, row.done === 0 ? null : "taken-out", row.name + ": waiting raises no notice");
        assert.ok(plainBaseline(w), row.name + ": the binding stays");
        google(w, { files });
        const since = pairState(w).notes.find(n => n.kind === "waiting").since;
        const calls = googleCalls(w).length;
        runOk(w, runner);
        const asked = all.slice(row.done);
        assert.deepEqual(googleCalls(w, calls), ["token"].concat(...asked.map(() => ["read", "remove", "verify"])), row.name + ": only what was left is asked for");
        assert.ok(all.every(rel => !onDrive(w, rel) && !here(w, rel)), row.name + ": deletions stay on both sides");
        assert.ok(!notes(w).some(n => n[0] === "waiting") && status(w, runner).lastSuccess > success, row.name);
        assert.ok(Number.isFinite(Date.parse(since)));
    }
    if (only !== undefined) return;
    // rclone's own refusal by a rate limit is no refused trash.
    const w = refusedWorld(runner, { "theirs/a.txt": {} }, { reason: "userRateLimitExceeded" });
    removeHere(w, "theirs/a.txt");
    assert.equal(cli(w, ["run"], runner).status, 1);
    assert.deepEqual(googleCalls(w), []);
    assert.ok(onDrive(w, "theirs/a.txt"));
}

function caseLargeRefusedRemoval(runner) {
    const removed = Array.from({ length: 8 }, (_, n) => "theirs/old-" + n + ".txt");
    const trashed = Array.from({ length: 14 }, (_, n) => "neutral-" + n + ".txt");
    const kept = Array.from({ length: 12 }, (_, n) => "new-" + n + ".txt");
    const files = Object.fromEntries(removed.map(name => [name, {}]));
    const w = refusedWorld(runner, files);
    for (const name of kept) drive(w, name, "keep " + name + "\n");
    runOk(w, runner);
    assert.ok(kept.every(name => here(w, name)), "the latest good pass grew the folder");
    const last = status(w, runner).lastSuccess;
    const passes = normalBisyncs(w);
    google(w, { files, limit: { at: 1, code: 429, reason: "rateLimitExceeded" } });
    removeHere(w, ...removed, ...trashed);
    runOk(w, runner);
    assert.deepEqual(notes(w), [["waiting", removed, []]], "the batch passed the deletion limit and reached Google");
    assert.ok(removed.every(name => onDrive(w, name) && !here(w, name)), "Google asked to wait before any removal");
    assert.ok(trashed.every(name => !onDrive(w, name) && !here(w, name)), "the first pass handled its own trashes");
    google(w, { files });
    const out = cli(w, ["run"], runner);
    assert.equal(out.status, 0, "the batch is under half of the latest listing: " + JSON.stringify(status(w, runner).pairs[0].lastError));
    assert.equal(normalBisyncs(w) - passes, 3, "the settling pass still runs");
    assert.ok(removed.every(name => !onDrive(w, name) && !here(w, name)));
    assert.ok(kept.every(name => onDrive(w, name) && here(w, name)));
    assert.ok(status(w, runner).lastSuccess > last);
}

function caseRefusedHistoryUnproved(runner) {
    const rows = [
        ["another failure", 0],
        ["older report", 0],
        ["incomplete report", 0],
        ["missing listing", 0]
    ];
    for (const [damage, exit] of rows) {
        const rel = "theirs/x.txt";
        const w = refusedWorld(runner, { [rel]: {} });
        const listings = path.join(w.state, "pairs", "docs", "bisync");
        const older = () => fs.readdirSync(listings).filter(name => name.endsWith(".lst-old")).sort().map(name => read(path.join(listings, name)));
        drive(w, "latest.txt", "added on the latest good pass\n");
        runOk(w, runner);
        const before = older();
        assert.equal(before.length, 2);
        assert.ok(before.every(list => !list.includes('"latest.txt"')));
        write(path.join(w.stub, "refused-history"), damage);
        google(w, { files: { [rel]: {} }, limit: { at: 1, code: 429, reason: "rateLimitExceeded" } });
        removeHere(w, rel);
        assert.equal(cli(w, ["run"], runner).status, exit, damage);
        assert.ok(onDrive(w, rel) && !here(w, rel), damage);
        assert.ok(!fs.readdirSync(listings).some(name => name.endsWith(".lst")), damage + ": neither current listing was restored");
        assert.deepEqual(older(), before, damage + ": neither older listing was replaced");
    }
}

function plainBaseline(w) {
    const baseline = pairState(w).baseline;
    return baseline !== null && typeof baseline === "object";
}

function caseRemovalVerification(runner, only) {
    const rel = "theirs/verify.txt";
    const rows = [
        { name: "lost access", kind: "taken-out" },
        { name: "direct sharing", kind: "taken-out", rule: { patchCode: 200, verifyCode: 200 } },
        { name: "accepted without body", kind: "taken-out", rule: { patchCode: 202 } },
        { name: "lost write answer", kind: "taken-out", rule: { patchLost: true } },
        { name: "lost answer still in folder", kind: "refused", rule: { patchLost: true, keepInFolder: true } },
        { name: "read forbidden", kind: "removal-unverified", rule: { verifyCode: 403 } },
        { name: "write claims removal", kind: "refused", rule: { patchCode: 200, keepInFolder: true } },
        { name: "still in folder", kind: "refused", rule: { keepInFolder: true } },
        { name: "read failed", kind: "removal-unverified", rule: { verifyCode: 0 } },
        { name: "read omitted parents", kind: "taken-out", rule: { verifyCode: 200, verifyWithoutParents: true } },
        { name: "read malformed parents", kind: "removal-unverified", rule: { verifyCode: 200, verifyFields: { parents: null } } },
        { name: "read another id", kind: "removal-unverified", rule: { verifyCode: 200, verifyWithoutParents: true, verifyFields: { id: "another" } } },
        { name: "read rate limited", kind: "waiting", rule: { verifyCode: 429 } }
    ];
    for (const row of rows.filter(row => only === undefined || only === row.name)) {
        const files = { [rel]: row.rule || {} };
        const w = refusedWorld(runner, files);
        const last = status(w, runner).lastSuccess;
        const passes = normalBisyncs(w);
        removeHere(w, rel);
        const out = cli(w, ["run"], runner);
        const record = status(w, runner);
        assert.ok(plainBaseline(w), row.name + ": the binding stays");
        const remains = row.kind === "refused";
        assert.equal(onDrive(w, rel), remains, row.name);
        if (row.kind === "removal-unverified") {
            assert.equal(out.status, 1, row.name);
            assert.deepEqual([record.pairs[0].state, record.lastError.kind, record.lastError.detail], ["error", row.kind, rel], row.name);
            assert.equal(record.lastSuccess, last, row.name);
            assert.deepEqual(notes(w), [], row.name + ": no claim of removal or return");
        } else {
            assert.equal(out.status, 0, row.name);
            assert.deepEqual(notes(w), [[row.kind, [rel], row.kind === "waiting" ? [] : [THEIRS]]], row.name);
            assert.equal(record.lastError, null, row.name);
            if (row.kind === "waiting") {
                assert.equal(record.lastSuccess, last, row.name);
                assert.equal(record.conflicts.find(c => c.kind === "waiting").unverified, rel, row.name);
                assert.equal(record.attention, null, row.name);
            }
        }
        assert.equal(here(w, rel), remains, row.name + ": copy back only if the folder still holds it");
        assert.deepEqual(googleCalls(w), ["token", "read", "remove", "verify"], row.name + ": one verification by ID");
        assert.equal(normalBisyncs(w) - passes, row.kind === "taken-out" || remains ? 2 : 1, row.name);
        assert.equal(rcloneCalls(w).some(c => c.argv[2] === "copyto" && c.argv[3] === REMOTE_PREFIX + "Docs/" + rel), remains, row.name + ": copy back only when the folder still holds the file");
        if (row.kind === "taken-out") {
            runOk(w, runner);
            assert.deepEqual(notes(w), [], row.name + ": no second removal");
            assert.equal(status(w, runner).conflicts.filter(c => c.kind === "taken-out" && c.path === rel).length, 1, row.name);
            assert.deepEqual(googleCalls(w), ["token", "read", "remove", "verify"], row.name + ": no second write");
        }
    }
}

function caseRemovalBatch(runner, only) {
    const first = "theirs/a.txt", second = "theirs/b.txt";
    const other = "another@example.com";
    const rows = [
        { name: "two removals" },
        { name: "unverified", rule: { verifyCode: 403 }, error: "removal-unverified" },
        { name: "copy back fails", rule: { patchCode: 403 }, error: "copy-back-failed" },
        { name: "metadata sign-in ends", rule: { getCode: 401 }, error: "authorization-refused", stop: true, calls: ["token", "read"] },
        { name: "write sign-in ends", rule: { patchCode: 401 }, error: "authorization-refused", stop: true, calls: ["token", "read", "remove"] },
        { name: "authentication ends", rule: { verifyCode: 401 }, error: "removal-unverified", stop: true },
        { name: "connection ends", rule: { verifyCode: 0 }, error: "removal-unverified", stop: true },
        { name: "late limit", rule: { verifyCode: 403 }, limit: { at: 5, code: 429, reason: "rateLimitExceeded" } }
    ];
    for (const row of rows.filter(row => only === undefined || only === row.name)) {
        const files = { [first]: row.rule || {}, [second]: { get: { owners: [{ emailAddress: other }] } } };
        const w = refusedWorld(runner, files);
        const last = status(w, runner).lastSuccess;
        google(w, { files, limit: row.limit });
        if (row.error === "copy-back-failed") write(path.join(w.stub, "fail-copyback"), "no space left on device");
        removeHere(w, first, second);
        const passes = normalBisyncs(w);
        const out = cli(w, ["run"], runner);
        const record = status(w, runner);
        assert.equal(out.status, row.error ? 1 : 0, row.name);
        assert.equal(normalBisyncs(w) - passes, row.rule ? 1 : 2, row.name);
        assert.equal(record.lastSuccess === last, Boolean(row.rule), row.name);
        assert.equal(onDrive(w, second), Boolean(row.limit || row.stop), row.name + ": the second file is pending only on a stop");
        assert.deepEqual([here(w, first), here(w, second)], [false, false], row.name);
        if (row.limit) {
            assert.equal(record.lastError, null, row.name);
            assert.equal(googleCalls(w).length, row.limit.at, row.name + ": stop at the limit");
            assert.deepEqual(notes(w), [["waiting", [first, second], []]], row.name);
            assert.equal(record.conflicts.find(c => c.kind === "waiting").unverified, first, row.name);
        } else if (row.stop) {
            assert.deepEqual([record.lastError.kind, record.lastError.detail], [row.error, first], row.name);
            assert.deepEqual(googleCalls(w), row.calls || ["token", "read", "remove", "verify"], row.name + ": stop before the next file");
        } else {
            if (row.error) assert.deepEqual([record.lastError.kind, record.lastError.detail], [row.error, first], row.name);
            assert.deepEqual(notes(w), [["taken-out", row.error ? [second] : [first, second], row.error ? [other] : [THEIRS, other]]], row.name);
            if (row.error === "copy-back-failed") fs.unlinkSync(path.join(w.stub, "fail-copyback"));
            const calls = googleCalls(w).length;
            runOk(w, runner);
            assert.ok(!googleCalls(w, calls).includes("remove") || row.error === "copy-back-failed", row.name + ": no repeated write");
            assert.equal(status(w, runner).conflicts.filter(c => c.kind === "taken-out").length, 1, row.name);
        }
    }
}

function caseCopyBackFails(runner) {
    for (const row of [
        { line: "2026/12/28 14:55:31 ERROR : theirs/a.txt: Failed to copy: no space left on device", kind: "copy-back-failed", state: "error" },
        { line: OFFLINE_LINE, kind: "offline", state: "offline" },
        { line: AUTH_LINE, kind: "authorization-refused", state: "authorization-required" }
    ]) {
        const kept = { get: { capabilities: { canTrash: false, canRemoveMyDriveParent: false } } };
        const w = refusedWorld(runner, { "theirs/a.txt": kept, "theirs/b.txt": kept });
        const last = status(w, runner).lastSuccess;
        removeHere(w, "theirs/a.txt", "theirs/b.txt");
        write(path.join(w.stub, "fail-copyback"), row.line);
        const passes = normalBisyncs(w);
        const out = cli(w, ["run"], runner);
        assert.equal(out.status, 1, row.kind);
        const pair = status(w, runner).pairs[0];
        assert.deepEqual([pair.state, pair.lastError.kind, pair.lastError.detail, pair.lastSuccess], [row.state, row.kind, "theirs/a.txt", last], row.kind);
        assert.equal(normalBisyncs(w) - passes, 1, row.kind + ": no repeat");
        assert.equal(rcloneCalls(w).filter(c => c.argv[2] === "copyto").length, row.kind === "copy-back-failed" ? 2 : 1, row.kind + ": stop on connection or sign-in failure");
        assert.ok(plainBaseline(w), row.kind + ": the binding stays");
        assert.ok(onDrive(w, "theirs/a.txt") && onDrive(w, "theirs/b.txt"), row.kind + ": nothing left the Drive");
        fs.unlinkSync(path.join(w.stub, "fail-copyback"));
        runOk(w, runner);
        assert.ok(here(w, "theirs/a.txt") && here(w, "theirs/b.txt"), row.kind + ": the next run brings them back");
        assert.deepEqual(notes(w), [["refused", ["theirs/a.txt", "theirs/b.txt"], [THEIRS]]], row.kind);
    }
}

// A kill at the write itself, and one between the two passes.
function caseRefusedKilled(runner) {
    for (const at of ["write", "pass"]) {
        const files = { "theirs/a.txt": {}, "theirs/b.txt": {} };
        const w = refusedWorld(runner, files);
        removeHere(w, "theirs/a.txt", "theirs/b.txt");
        if (at === "write") google(w, { files, killAt: "theirs/a.txt" });
        else write(path.join(w.stub, "kill-at-bisync"), "2");
        const out = childProcess.spawnSync(process.execPath, [runner || RUNNER, "run"], { env: w.env, encoding: "utf8", timeout: 120000 });
        assert.equal(out.signal, "SIGKILL", at);
        fs.rmSync(path.join(w.stub, "kill-at-bisync"), { force: true });
        assert.ok(plainBaseline(w), at + ": the binding stays");
        if (at === "pass") assert.deepEqual((pairState(w).notes || []).map(n => n.paths), [["theirs/a.txt", "theirs/b.txt"]], "what was done is on record");
        google(w, { files });
        runOk(w, runner);
        assert.ok(["theirs/a.txt", "theirs/b.txt"].every(rel => !onDrive(w, rel) && !here(w, rel)), at + ": the next run recovers the pair");
        const passes = normalBisyncs(w);
        runOk(w, runner);
        assert.equal(normalBisyncs(w) - passes, 1, at + ": and the one after is quiet");
    }
}

// A repeat whose pass meets new refusals goes on, up to the limit.
function caseRefusedRepeats(runner) {
    const names = ["a", "b", "c", "d", "e", "f", "g", "h"].map(n => "theirs/" + n + ".txt");
    const files = Object.fromEntries(names.map(rel => [rel, {}]));
    const w = refusedWorld(runner, files);
    // Each write is answered after the user deletes the next file.
    google(w, { files, removeNext: names });
    removeHere(w, names[0]);
    const last = status(w, runner).lastSuccess;
    let passes = normalBisyncs(w);
    runOk(w, runner);
    assert.equal(normalBisyncs(w) - passes, 6, "five repeats after the first pass");
    assert.deepEqual(names.filter(rel => onDrive(w, rel)), names.slice(5), "each pass settled one file");
    assert.equal(status(w, runner).lastSuccess, last, "the limit is no success");
    assert.equal(status(w, runner).pairs[0].state, "idle");
    google(w, { files });
    passes = normalBisyncs(w);
    runOk(w, runner);
    assert.equal(normalBisyncs(w) - passes, 2);
    assert.ok(status(w, runner).lastSuccess > last && !onDrive(w, names[5]));
}

// A deletion stop protects the second pass only. The first pass already
// uploaded a file and the runner took a refused file out of the shared folder.
function caseDeletionLimitAfterRefusal(runner) {
    const rel = "theirs/x.txt";
    const files = { [rel]: {} };
    const w = refusedWorld(runner, files);
    const batch = Array.from({ length: 20 }, (_, i) => "neutral-" + i + ".txt");
    google(w, { files, removeNext: [rel, batch] });
    removeHere(w, rel);
    write(path.join(w.mirror, "new.txt"), "uploaded on the first pass\n");
    const last = status(w, runner).lastSuccess;
    const passes = normalBisyncs(w);
    assert.equal(cli(w, ["run"], runner).status, 1);
    assert.equal(normalBisyncs(w) - passes, 2);
    assert.equal(read(path.join(w.drive, "Docs", "new.txt")), "uploaded on the first pass\n");
    assert.ok(!onDrive(w, rel) && fs.existsSync(path.join(w.second, "x.txt")));
    assert.ok(batch.every(name => !here(w, name) && onDrive(w, name)));
    const report = status(w, runner);
    assert.equal(report.lastSuccess, last);
    assert.equal(report.pairs[0].lastError.kind, "deletion-limit");
    assert.equal(report.pairs[0].lastError.mayHaveChanged, true);
}

function caseRefusedFolders(runner, only) {
    const rows = [
        { name: "with content", rule: {}, content: true },
        { name: "incomplete search", rule: { children: { files: [], incompleteSearch: true } }, content: true },
        { name: "another page", rule: { children: { files: [], nextPageToken: "next" } }, content: true },
        { name: "taken out", rule: {}, gone: true },
        { name: "folder lost answer", rule: { patchLost: true }, gone: true },
        { name: "not allowed", rule: { get: { capabilities: { canTrash: false, canRemoveMyDriveParent: false } } }, back: true },
        { name: "own", rule: undefined }
    ];
    for (const row of rows.filter(row => only === undefined || only === row.name)) {
        const w = twoWayWorld(runner);
        for (const root of [w.mirror, path.join(w.drive, "Docs")]) fs.mkdirSync(path.join(root, "box", "empty", "inner"), { recursive: true });
        equalFile(w, "box/keep.txt", "keep\n");
        initialize(w, runner);
        google(w, { files: row.rule === undefined ? {} : { "box/empty": row.rule, "box/empty/inner": row.rule } });
        write(path.join(w.stub, "refuse-trash"), JSON.stringify({ folders: ["box", "box/empty"], always: true }));
        // A native document is hidden from bisync, so rclone wants the folder gone.
        if (row.content) {
            drive(w, "box/empty/inner/Plan.docx", "native\n", 1700000000);
            write(path.join(w.stub, "exports"), "box/empty/inner/Plan.docx\n");
        }
        removeHere(w, "box/empty");
        runOk(w, runner);
        assert.equal(onDrive(w, "box/empty"), !row.gone, row.name);
        assert.equal(here(w, "box/empty/inner"), row.back === true, row.name);
        const expected = row.gone ? [["taken-out", ["box/empty", "box/empty/inner"], [THEIRS]]] : row.back ? [["refused", ["box/empty/inner"], [THEIRS]]] : [];
        assert.deepEqual(notes(w), expected, row.name);
        if (row.gone) {
            assert.deepEqual(googleCalls(w), ["token", "read", "inside", "remove", "verify", "read", "inside", "remove", "verify"], row.name);
            assert.equal(status(w, runner).conflicts.filter(c => c.kind === "taken-out" && c.folders).length, 1, row.name);
        }
        assert.ok(!pairState(w).records.some(r => r.kind === "removed-locally" && r.path.startsWith("box/")), row.name + ": a folder that stands is not in the trash");
        if (row.content) assert.ok(!googleCalls(w).includes("remove"), row.name + ": no folder removal without a complete empty search");
        if (!row.gone && !row.back) continue;
        const passes = normalBisyncs(w);
        runOk(w, runner);
        assert.equal(here(w, "box/empty"), row.back === true, row.name + ": the next run changes nothing");
        assert.deepEqual([normalBisyncs(w) - passes, notes(w)], [1, []], row.name);
    }
}

function caseFolderRateLimit(runner, only) {
    const rows = [
        { name: "token", at: 1 },
        { name: "metadata", at: 2 },
        { name: "children", at: 3 },
        { name: "write", at: 4 },
        { name: "verify", at: 5 },
        { name: "deletion limit after folder removal", at: 1, deletionLimit: true },
        { name: "deletion limit after folder restoration", at: 1, deletionLimit: true, restore: true },
        { name: "deletion limit after folder replacement", at: 1, deletionLimit: true, replaced: true },
        { name: "replacement", at: 3 },
        { name: "local folder returns", at: 3 },
        { name: "folder gains content", at: 3 }
    ];
    for (const row of rows.filter(row => only === undefined || only === row.name)) {
        const rel = "box/empty";
        const w = twoWayWorld(runner);
        const remote = path.join(w.drive, "Docs", rel);
        for (const folder of [path.join(w.mirror, rel), remote]) fs.mkdirSync(folder, { recursive: true });
        equalFile(w, "box/keep.txt", "keep\n");
        initialize(w, runner);
        drive(w, "Plan.docx", "native\n");
        write(path.join(w.stub, "exports"), "Plan.docx\n");
        write(path.join(w.stub, "refuse-trash"), JSON.stringify({ folders: ["box"], always: true }));
        const files = { [rel]: {} };
        google(w, { files, limit: { at: row.at, code: 429, reason: "rateLimitExceeded" } });
        const last = status(w, runner).lastSuccess;
        removeHere(w, rel);
        runOk(w, runner);
        const record = status(w, runner);
        assert.equal(record.lastSuccess, last, row.name + ": no new success");
        assert.deepEqual([record.pairs[0].state, record.lastError, record.attention], ["idle", null, null], row.name);
        const waiting = record.conflicts.find(c => c.kind === "waiting");
        assert.deepEqual([waiting.paths, waiting.folders, waiting.unverified], [[rel], true, row.name === "verify" ? rel : undefined], row.name);
        assert.equal(googleCalls(w).length, row.at, row.name + ": no direct calls after the rate limit");
        assert.ok(!rcloneCalls(w).some(c => c.argv[2] === "copy" && c.argv[4].endsWith("/exports")), row.name + ": no export after the rate limit");
        if (row.name === "replacement" || row.replaced) {
            fs.renameSync(remote, path.join(w.second, "original"));
            fs.mkdirSync(remote);
        }
        if (row.name === "local folder returns") fs.mkdirSync(path.join(w.mirror, rel));
        if (row.name === "folder gains content") drive(w, rel + "/new.txt", "new\n");
        if (row.restore) files[rel] = { get: { capabilities: { canTrash: false, canRemoveMyDriveParent: false } } };
        google(w, { files });
        if (row.deletionLimit) {
            for (let i = 0; i < 20; i++) removeHere(w, "neutral-" + i + ".txt");
            const passes = normalBisyncs(w);
            assert.equal(cli(w, ["run"], runner).status, 1, row.name);
            assert.equal(normalBisyncs(w) - passes, 1, row.name);
            assert.equal(onDrive(w, rel), !!(row.replaced || row.restore), row.name);
            assert.equal(here(w, rel), !!row.restore, row.name);
            const error = status(w, runner).pairs[0].lastError;
            assert.equal(error.kind, "deletion-limit", row.name);
            assert.equal(error.mayHaveChanged, !row.replaced, row.name);
            continue;
        }
        runOk(w, runner);
        const retry = googleCalls(w, row.at);
        const stands = ["replacement", "local folder returns", "folder gains content"].includes(row.name);
        assert.equal(onDrive(w, rel), stands, row.name);
        if (!stands) assert.ok(!here(w, rel), row.name + ": the folder does not come back");
        assert.equal(retry.includes("remove"), !stands && row.name !== "verify", row.name + ": remove only the original empty folder");
        assert.ok(status(w, runner).lastSuccess > last, row.name);
    }
}

function caseDriveNameEncoding(runner, only) {
    const rows = [
        ["slash", "Budget／2026.txt", "Budget/2026.txt", true],
        ["literal fullwidth slash", "Budget‛／2026.txt", "Budget／2026.txt", true],
        ["different slash", "Budget／2026.txt", "Budget／2026.txt", false],
        ["quote and control", "Plan‛‛␁.txt", "Plan‛‛\u0001.txt", true],
        ["literal control picture", "Plan‛␁.txt", "Plan␁.txt", true],
        ["encoded byte", "Budget／2026.txt", "Budget‛2F2026.txt", true],
        ["invalid byte", "Plan�.txt", "Plan‛FF.txt", false],
        ["unpaired surrogate", "Plan�.txt", "Plan\ud800.txt", false],
        ["encoded NUL", "Plan␀.txt", "Plan‛00.txt", true],
        ["dot", "．．", "..", true]
    ];
    for (const [name, standard, driveName, removed] of rows.filter(row => only === undefined || only === row[0])) {
        const rel = "theirs/" + standard;
        const w = refusedWorld(runner, { [rel]: { get: { name: driveName } } }, { standardNames: true });
        removeHere(w, rel);
        runOk(w, runner);
        assert.equal(onDrive(w, rel), !removed, name);
        assert.equal(here(w, rel), !removed, name);
        assert.equal(googleCalls(w).includes("remove"), removed, name);
    }
    if (only === undefined) {
        const rel = "theirs/Budget／2026.txt";
        const w = stuckWorld(true, rel, { get: { name: "Budget/2026.txt" } });
        runOk(w, runner);
        assert.ok(!onDrive(w, rel) && !here(w, rel), "the slash name alone releases the stopped pair");
    }
}

function caseRefusedMoves(runner) {
    // Google allows the move: rclone renames, and nobody is asked.
    const w = refusedWorld(runner, { "theirs/x.txt": {} }, { folders: [] });
    const inode = fs.statSync(path.join(w.drive, "Docs", "theirs/x.txt")).ino;
    fs.renameSync(path.join(w.mirror, "theirs/x.txt"), path.join(w.mirror, "moved.txt"));
    runOk(w, runner);
    assert.equal(fs.statSync(path.join(w.drive, "Docs", "moved.txt")).ino, inode, "the same Drive file moved");
    assert.deepEqual([googleCalls(w), pairState(w).notes], [[], undefined]);
    // Google refuses the move: rclone uploads an own copy, and the old file
    // leaves. The folder holds files of both owners.
    const v = refusedWorld(runner, { "theirs/x.txt": {} }, { own: ["theirs/own/mine.txt"] });
    fs.renameSync(path.join(v.mirror, "theirs/x.txt"), path.join(v.mirror, "moved.txt"));
    fs.rmSync(path.join(v.mirror, "theirs"), { recursive: true });
    runOk(v, runner);
    assert.equal(read(path.join(v.drive, "Docs", "moved.txt")), "bytes of theirs/x.txt\n");
    assert.ok(!onDrive(v, "theirs") && !here(v, "theirs"), "the folder of both owners is gone");
    assert.deepEqual(notes(v), [["taken-out", ["theirs/x.txt"], [THEIRS]]]);
    assert.ok(pairState(v).records.some(r => r.kind === "removed-locally" && r.path === "theirs/own/mine.txt"));
    // From one pair to another.
    const u = twoWayWorld(runner);
    const second = path.join(u.home, "mirror", "identity");
    seedEqual(u, "Identity", second);
    addPair(u, runner, { id: "identity", label: "Identity", remote: "Identity", local: second });
    equalFile(u, "theirs/x.txt", "crossing\n");
    initialize(u, runner);
    initialize(u, runner, "identity");
    google(u, { files: { "theirs/x.txt": {} } });
    write(path.join(u.stub, "refuse-trash"), JSON.stringify({ folders: ["theirs"] }));
    fs.renameSync(path.join(u.mirror, "theirs/x.txt"), path.join(second, "x.txt"));
    const out = cli(u, ["run"], runner);
    assert.equal(out.status, 0, out.stderr);
    assert.ok(!onDrive(u, "theirs/x.txt"));
    assert.equal(read(path.join(u.drive, "Identity", "x.txt")), "crossing\n");
}

// ----------------------------------------------------------- the controls

// A copy of the runner with FROM replaced by TO, COUNT times.
function mutant(name, from, to, count) {
    const text = read(RUNNER);
    const found = text.split(from).length - 1;
    assert.equal(found, count === undefined ? 1 : count, "control " + name + " matches " + found + " times");
    const dir = fs.mkdtempSync(path.join(scratch, "control-"));
    const file = path.join(dir, "google-drive");
    fs.writeFileSync(file, text.split(from).join(to), { mode: 0o755 });
    fs.mkdirSync(path.join(dir, "..", "tui"), { recursive: true });
    fs.copyFileSync(path.join(path.dirname(RUNNER), "..", "tui", "initialize-confirm.sh"), path.join(dir, "..", "tui", "initialize-confirm.sh"));
    assert.notEqual(read(file), text);
    return file;
}

// RUNNER, itself a copy, with one more rule changed.
function mutantOf(runner, from, to) {
    const text = read(runner);
    assert.equal(text.split(from).length, 2, "control matches " + from);
    fs.writeFileSync(runner, text.replace(from, () => to), { mode: 0o755 });
    return runner;
}

async function mustFail(name, runner, fn) {
    let failedWith = null;
    try {
        await fn(runner);
    } catch (e) {
        failedWith = e;
    }
    assert.ok(failedWith !== null, "control " + name + ": the case passed against the broken runner");
}

async function twoWayControl(name, from, to, fn, assertion) {
    const runner = mutant(name, from, to);
    let rejected = null;
    try { await fn(runner); } catch (error) { rejected = error; }
    assert.ok(rejected && rejected.code === "ERR_ASSERTION", name + ": not a guarantee assertion failure");
    assert.ok(rejected.message.includes(assertion), name + ": failed a neighboring gate: " + rejected.message);
}

async function controls() {
    await twoWayControl("device number changes on remount",
        "localIdentity: [real(pair.local), st.ino]", "localIdentity: [real(pair.local), st.dev, st.ino]",
        caseLocalIdentity, "remount keeps the pair running");
    await twoWayControl("no session before login",
        'lingering: "none"', 'lingering: "open"',
        caseLoginWait, "lingering: waits");
    await twoWayControl("an unknown session reading keeps the sign-in need",
        'SESSION_STATES[word] : "unknown"', 'SESSION_STATES[word] : "none"',
        caseLoginWait, "an unknown word: needs a sign-in");
    await twoWayControl("status starts the owed pass",
        "        startOwedPass();\n", "",
        caseLoginWait, "lingering: the first status in the session starts the owed pass");
    await twoWayControl("an owed pass starts once",
        "        delete stored.waitingForLogin;\n", "",
        caseLoginWait, "lingering: an owed pass starts once");
    await twoWayControl("setup attention includes the stopped pair set",
        'pairs.filter(p => p.initialization.state === "required")',
        'pairs.filter(p => false)',
        caseInitializationAttention, "stopped pair set changes attention");
    await twoWayControl("ordinary run keeps setup attention",
        'pairs.filter(p => p.initialization.state === "required")',
        'pairs.filter(p => p.state === "initialization-required")',
        caseInitializationAttention, "ordinary run keeps setup attention");
    await twoWayControl("planned comparison ignores directory metadata",
        'items.map(list => view(list, true))',
        'items.map(list => list.map(i => [i.Path, i.IsDir, i.Size, listedMd5(i), i.IsDir ? null : Date.parse(i.ModTime)]))',
        r => caseInitializationPreparation(r, "download"), "download:");
    await twoWayControl("preserving setup needs matching download time",
        'base.export === true && base.mtimeMs === Math.floor(st.mtimeMs)', 'base.export === true',
        r => caseInitializationPreparation(r, "historical-edited"), "historical-edited:");
    await twoWayControl("setup creates access files only after consent",
        'if (confirmed.status === 1) return;', 'if (false) return;',
        r => caseInitializationPreparation(r, "decline"), "decline:");
    await twoWayControl("setup plans follow no listing order",
        ".concat(evidence.exports))).sort()) {", ".concat(evidence.exports)))) {",
        caseInitializationOrder, "another order is no change");
    await twoWayControl("the recheck covers planned folders",
        '["moves", "folders", "access"].some(plan => JSON.stringify(before[plan]) !== JSON.stringify(rechecked[plan]))', "false",
        r => caseInitializationFolders(mutantOf(r, "before.fingerprint !== rechecked.fingerprint", "false"), "changed at confirm"), "changed at confirm");
    await twoWayControl("setup ends with a normal run",
        "        if (result.ok) {\n            const closing", "        if (false) {\n            const closing",
        caseInitializationClosingRun, "the closing run fails the setup");
    await twoWayControl("only a deleted file is in the trash",
        "(result.ok || report.deleted.has(rel))", "true",
        caseRefusedTrash, "no file taken out reads as trashed");
    await twoWayControl("names in rclone's quotes",
        'if (!/^".*"$/.test(text)) return text;', 'if (!/^".*"$/.test(text) || text.includes("theirs")) return text;',
        caseRefusedTrash, "pair=docs result=");
    await twoWayControl("a wait ends the calls",
        'if (failure.kind === "waiting" || out.stop || failureState(failure.result.kind) !== "error")',
        'if (failure.kind !== "waiting" && failureState(failure.result.kind) !== "error")',
        r => caseRefusedRateLimit(r, "read"), "read: no call after Google asked to wait");
    await twoWayControl("a failed copy back ends the run",
        'if (end.kind === "failed") return rcloneFailed(state, end.result);', "",
        caseCopyBackFails, "copy-back-failed");
    await twoWayControl("each outcome is written as it stands",
        "        counts[out.kind] += 1;\n        saveState(sync);", "        counts[out.kind] += 1;",
        caseRefusedKilled, "what was done is on record");
    for (const [name, from, to] of [
        ["a listing stands", " || files.some(exists)", ""],
        ["a line is no listing line", "if (found === null) return null;", "if (found === null) continue;"],
        ["the filters changed", 'if (readText(bisyncFilters(pair)) !== syncFilters(shortcuts || [])) return false;', ""],
        ["a copy-only run since", "stats.some(s => copied.mtimeMs >= s.mtimeMs)", "false"],
        ["another file on Drive", " && listedMd5(sync.items.get(rel)) === lists[1].get(rel)", ""],
        ["the file is his own", "foreignOwner(read.body, place.item, place.holder, address) !== null", "true"],
        ["Google asks to wait", 'if (read.kind === "limited" || read.kind === "unread" || token.kind !== "read") return null;\n            if (read.kind === "read" &&',
            'if (read.kind !== "read" ||']
    ]) await twoWayControl("a stopped pair stays: " + name, from, to, r => caseStuckPairStays(r, name), name + ": the stop stays");
    await twoWayControl("a conflict is no refused trash",
        'report.queued.get(file[1]) === "Path2" ? "trashes"', 'true ? "trashes"',
        caseRefusedConflict, "pair=docs result=");
    await twoWayControl("a view-only file keeps the version from here",
        "fs.copyFileSync(target, kept, fs.constants.COPYFILE_EXCL);", 'fs.copyFileSync(fresh, kept);',
        caseViewOnly, "one note for both");
    await twoWayControl("only a view-only file takes the Drive's version",
        "rights === false", "rights !== undefined",
        caseFolderRefuses, "may edit");
    await twoWayControl("a note is told once",
        "&& !control.told.includes(c.key) &&", "&&",
        caseNotes, "a notice comes again");
    await twoWayControl("a note leaves the standing notice alone",
        "note ? { told:", "false ? { told:",
        caseNotes, "a notice comes again");
    await twoWayControl("a folder with content stays",
        'if (!inside.empty) return { kind: "content" };', "",
        caseRefusedFolders, "with content");
    await twoWayControl("existing pairs need Settings admission",
        'modeAdmitted: pairs.pairs.length === 0', 'modeAdmitted: true',
        caseModeAdmission, "existing pairs need Settings admission");
    await twoWayControl("copy mode withdraws the former setup hold",
        '!control.twoWaySync && state === "initialization-required"', 'false',
        caseModeAdmission, "copy mode withdraws the former setup hold");
    await twoWayControl("ordinary operation attribution",
        "        bisyncRecords(pair, state, result, report, backup);",
        "        bisyncRecords(pair, state, result, report, backup, \"initialize\");",
        r => caseTwoWayConvergence(r, "remote-delete"), "remote-delete: recovery exists");
    await twoWayControl("normal resync restores removals",
        "const result = rclone(bisyncArgs(pair, backup, bisyncFilters(pair), false, allow), env, secrets, lock);",
        "const result = rclone(bisyncArgs(pair, backup, bisyncFilters(pair), false, allow).concat([\"--resync\", \"--resync-mode\", \"newer\"]), env, secrets, lock);",
        r => caseTwoWayConvergence(r, "local-delete"), "local-delete: old path absent");
    await twoWayControl("local recovery",
        '"--conflict-resolve", "newer", "--conflict-loser", "delete", "--backup-dir1", backup,',
        '"--conflict-resolve", "newer", "--conflict-loser", "delete",',
        r => caseTwoWayConvergence(r, "remote-delete"), "remote-delete: recovery exists");
    await twoWayControl("native rename ownership",
        '"--compare", "size,modtime,checksum", "--track-renames", "--track-renames-strategy", "hash",',
        '"--compare", "size,modtime,checksum",',
        r => caseTwoWayConvergence(r, "remote-rename"), "remote-rename: physical rename");
    await twoWayControl("Drive Trash default",
        '"--resilient", "--recover",',
        '"--resilient", "--recover", "--drive-use-trash=false",',
        r => caseTwoWayConvergence(r, "local-delete"), "trash-default: no opt-out");
    await mustFail("copy", mutant("copy", "[\"copy\", \"--update\", remotePath(pair), pair.local,", "[\"copy\", \"--dry-run\", remotePath(pair), pair.local,"), caseCopy);
    await mustFail("upload copy", mutant("upload copy", "[\"copy\", \"--update\", pair.local, remotePath(pair)]", "[\"copy\", \"--dry-run\", pair.local, remotePath(pair)]"), caseLocalAdd);
    await mustFail("removed-locally", mutant("removed-locally", "addRecord(records, { kind: \"removed-locally\", path: rel });", ""), caseRemovedLocally);
    await mustFail("removed-on-drive", mutant("removed-on-drive", "addRecord(records, { kind: to === null ? \"removed-on-drive\" : \"renamed\", path: rel, to: to });", ""), caseRemovedOnDriveReturns);
    await mustFail("local-newer both-changed", mutant("local-newer both-changed", "if (local.mtimeMs > driveTime) addRecord(records, { kind: \"both-changed\", path: rel });", ""), caseBothChangedLocalNewer);
    await mustFail("both-changed gone from both sides", mutant("both-changed gone from both sides", "\n            || record.kind === \"both-changed\" && typeof record.stored !== \"string\")", ")"), caseBothChangedGoneBothSides);
    await mustFail("export no upload", mutant("export no upload", "if (excludes !== null) uploadArgs.push(\"--exclude-from\", excludes);", ""), caseExportNoUpload);
    await mustFail("prune conflict storage", mutant("prune conflict storage", "const cutoff = Date.now() - KEEP_MS;", "const cutoff = 0;"), casePruneConflictStorage);
    await mustFail("credential migration", mutant("credential migration", "migrateCredentialsIfNeeded();\n    const read = readPairs();", "const read = readPairs();"), caseCredentialMigration);
    await mustFail("credential migration in probe", mutant("credential migration in probe", "migrateCredentialsIfNeeded();\n    const tool = which(\"secret-tool\");\n    const needed", "const tool = which(\"secret-tool\");\n    const needed"), caseCredentialMigrationProbe);
    await mustFail("pair list migration", mutant("pair list migration", "if (read.kind !== \"ok\" || !oldPairList(read.value)) return;", "return;"), caseCredentialMigration);
    await mustFail("missing remote keeps the error", mutant("missing remote keeps the error", "(listed.kind !== \"source-missing\" || hasBaseline)", "listed.kind !== \"source-missing\""), caseMissingRemoteWithBaseline);
    await mustFail("missing remote creates", mutant("missing remote creates", "const emptyRemote = !listed.ok && listed.kind === \"source-missing\";", "const emptyRemote = false;"), caseMissingRemoteFirstSync);
    await mustFail("edit during the legs", mutant("edit during the legs", "const baseline = { size: item.Size, mtimeMs: modTime, hash: md5, id: item.ID || null, export: exportItem || undefined };", "const baseline = item.Size === st.size && modTime === Math.floor(st.mtimeMs) || exportItem ? { size: item.Size, mtimeMs: modTime, hash: md5, id: item.ID || null, export: exportItem || undefined } : old;\n        if (baseline === undefined) continue;"), caseEditDuringCopy);
    await mustFail("export filter escape", mutant("export filter escape", "return \"/\" + rel.replace(/[\\\\*?\\[\\]{}]/g, \"\\\\$&\");", "return \"/\" + rel;"), caseExportNoUpload);
    await mustFail("export kept after rename", mutant("export kept after rename", "        entries[rel] = before[rel];\n", ""), caseExportRenamedOnDrive);
    await mustFail("baseline after download", mutant("baseline after download", "writeJson(path.join(pairDir(pair.id), \"inventory.json\"), { entries: nextInventory(pair, listing, inventory, held).entries });", ""), caseFailedUploadKeepsBaseline);
    await mustFail("record per stored copy", mutant("record per stored copy", "(record.stored || \"\") + \"\\n\" + (record.operation || \"copy\")", "\"\" + \"\\n\" + (record.operation || \"copy\")"), caseRepeatedConflict);
    await mustFail("same path no baseline", mutant("same path no baseline", "if (differs) addRecord(records, { kind: \"both-changed\", path: item.Path });", ""), caseSamePathNoBaseline);
    await mustFail("pair list migration never refuses", mutant("pair list migration never refuses", "        writeJson(pairsFile, { pairs: pairs });\n        log(\"migration=pairs", "        if (pairsError(pairs) !== null) refuse(pairsError(pairs));\n        writeJson(pairsFile, { pairs: pairs });\n        log(\"migration=pairs"), casePairListMigrationRefused);
    await mustFail("migrated copies kept", mutant("migrated copies kept", "const renamed = slash === -1 ? edit.stored : migratedStamp + edit.stored.slice(slash);", "const renamed = edit.stored;"), caseStateMigrationKeepsCopies);
    await mustFail("one old client", mutant("one old client", "const source = pull.every(row => row[1].kind === \"found\") ? pull : upload.every(row => row[1].kind === \"found\") ? upload : null;", "const source = pull.every(row => row[1].kind === \"found\") ? pull : upload;"), caseCredentialMigrationMixed);
    await mustFail("clear only when complete", mutant("clear only when complete", "log(\"migration=held reason=credential-incomplete\");\n        return;", "log(\"migration=held reason=credential-incomplete\");"), caseCredentialMigrationMixed);
    await mustFail("rename", mutant("rename", "const renamed = migrateRenameIfNeeded();", "const renamed = false;"), caseRenameMigration);
    await mustFail("rename holds while the previous service syncs", mutant("rename holds while the previous service syncs", "if (busy !== null) holdRename(\"reason=old-service-\" + busy);", ""), r => caseRenameMigration(r, "previous service syncing"));
    await mustFail("rename keeps the timer of a sync it raced", mutant("rename keeps the timer of a sync it raced", "const restored = systemctlFailure([\"enable\", \"--now\", OLD_TIMER]);", "const restored = null;"), r => caseRenameMigration(r, "previous timer starts a sync as it is disabled"));
    await mustFail("rename held exit", mutant("rename held exit", "    process.exit(EXIT_BUSY);\n}", "    process.exit(1);\n}"), r => caseRenameMigration(r, "previous service syncing"));
    await mustFail("rename held account reads held", mutant("rename held account reads held", "function renameHeldPresence(account) {\n", "function renameHeldPresence(account) {\n    return null;\n"), r => caseRenameMigration(r, "keyring locked"));
    await mustFail("rename pending before the first move", mutant("rename pending before the first move", "if (!exists(RENAME_PENDING)) writeJson(RENAME_PENDING, { held: {} });", ""), caseRenameConcurrent);
    await mustFail("rename keeps the account", mutant("rename keeps the account", "old.user === null ? [] : [\"user\", old.user]", "[]"), r => caseRenameMigration(r, "previous service idle"));
    await mustFail("rename keeps the previous setup log", mutant("rename keeps the previous setup log", "if (path.basename(to) === \"setup.log\")", "if (false)"), r => caseRenameMigration(r, "previous service idle"));
    await mustFail("rename installs the units", mutant("rename installs the units", "const installed = writeInstall(false, scheduling);", "const installed = { changed: 0, failure: null };"), r => caseRenameMigration(r, "previous service idle"));
    await mustFail("disabled rename never enables timers", mutant("disabled rename never enables timers", 'if (scheduling === "enabled" && failure === null', 'if (failure === null'), r => caseDisabledMigration(r, "disabled"));
    await mustFail("disabled rename suppresses installed stop-post", mutant("disabled rename suppresses installed stop-post", 'const DISABLED_STOP_POST = "[Service]\\nExecStopPost=\\n";', 'const DISABLED_STOP_POST = "[Service]\\n# ExecStopPost=\\n";'), r => caseDisabledMigration(r, "partial new install"));
    await mustFail("disabled failed stop clears overrides", mutant("disabled failed stop clears overrides", '    } finally {\n        clearDisabledStopPost("disabled");\n    }', '    } finally {\n        if (failures.length === 0) clearDisabledStopPost("disabled");\n    }'), r => caseDisabledMigration(r, "stop-fail"));
    await mustFail("rename resumes a held keyring", mutant("rename resumes a held keyring", "writeJson(RENAME_PENDING, { held: keyring.held });", "fs.rmSync(RENAME_PENDING, { force: true });"), r => caseRenameMigration(r, "keyring locked"));
    await mustFail("stale units refresh", mutant("stale units refresh", "if (verb !== \"install\" && verb !== \"service-mode\" && verb !== \"initialize\") refreshStaleInstallIfNeeded();", ""), caseStaleUnitsRefresh);
    await mustFail("stale refresh never refuses", mutant("stale refresh never refuses", "if (done.failure !== null) log(\"units=stale refresh=failed \" + done.failure);", "if (done.failure !== null) refuse(done.failure);"), caseStaleUnitsRefresh);
    await mustFail("shortcut upload", mutant("shortcut upload", "shortcutRules(state.shortcuts || [])", "shortcutRules([])"), caseShortcutCopies);
    await mustFail("forbidden argv", mutant("forbidden argv", "const uploadArgs = [\"copy\", \"--update\", pair.local, remotePath(pair)].concat(filters);", "const uploadArgs = [\"copy\", \"--update\", pair.local, remotePath(pair), \"--delete-after\"].concat(filters);"), caseForbiddenRcloneArgv);
    await mustFail("attention key", mutant("attention key", "needing.map(c => [c.kind, c.pair, c.path, c.since]), cause])", "needing.map(c => [c.kind, c.pair, c.path, c.since]), lastError])"), caseFailures);
    await mustFail("orphaned copy lock", mutant("orphaned copy lock", "stdio: [\"ignore\", \"pipe\", \"pipe\", lock] });", "stdio: [\"ignore\", \"pipe\", \"pipe\"] });"), caseInterrupted);
    await mustFail("TERM stop-post settles the run", mutant("TERM stop-post settles the run", 'process.env.EXIT_STATUS === "TERM"', 'process.env.EXIT_STATUS === "INT"'), r => caseInterrupted(r, "SIGTERM"));
    await mustFail("stop-post distinguishes forced kill", mutant("stop-post distinguishes forced kill", 'process.env.EXIT_STATUS === "TERM"', 'process.env.EXIT_STATUS !== "INT"'), r => caseInterrupted(r, "SIGTERM"));
    await mustFail("both-changed", mutant("both-changed", "const unedited = base !== undefined", "const unedited = true || base !== undefined"), caseBothChangedKept);
    await mustFail("lock", mutant("lock", "if (out.status === 0) return fd;", "if (out.status === 0 || true) return fd;"), caseBusy);
    await mustFail("pause", mutant("pause", "if (isPaused(control, pair.id)) return \"paused\";", "", 2), casePause);
    await mustFail("exclusions", mutant("exclusions", "return [].concat(...EXCLUDES.map(pattern => [\"--exclude\", pattern]));", "return [];"), caseExclusions);
    await mustFail("renamed", mutant("renamed", "if (item.ID) pathOfId[item.ID] = item.Path;", ""), caseRemovedAndRenamed);
    await mustFail("file errors alone end synced", mutant("file errors alone end synced", "if (review === null) return rcloneFailed(state, downloaded);", "if (!downloaded.ok) return rcloneFailed(state, downloaded);"), caseUnreadableOnDrive);
    await mustFail("one record per file", mutant("one record per file", "if (error !== null) reasons.set(error[1], error[2]);", "if (error !== null) reasons.set(error[1] + reasons.size, error[2]);"), caseUnreadableOnDrive);
    await mustFail("the last attempt counts", mutant("the last attempt counts", "ends.length > 1 ? ends[ends.length - 2] + 1 : 0, last)", "0, last)"), caseUnreadableOnDrive);
    await mustFail("drive records cleared", mutant("drive records cleared", "const kept = records.filter(r => DRIVE_KINDS.indexOf(r.kind) === -1);", "const kept = records.slice();"), caseUnreadableClears);
    await mustFail("a standing record keeps its time", mutant("a standing record keeps its time", "{ since: old.since, operation: old.operation }", "{ since: now(), operation: old.operation }"), caseUnreadableClears);
    await mustFail("a network cause stays a failure", mutant("a network cause stays a failure", "if (result.kind !== \"rclone-failed\" || result.exit === 7) return null;", "if (result.exit === 7) return null;"), r => caseDownloadFailures(r, "network cause"));
    await mustFail("every counted error names a file", mutant("every counted error names a file", "if (reasons.size !== Number(ATTEMPT_END.exec(lines[last])[1])) return null;", "if (false) return null;"), r => caseDownloadFailures(r, "error naming no file"));
    await mustFail("a fatal exit stays a failure", mutant("a fatal exit stays a failure", "if (result.kind !== \"rclone-failed\" || result.exit === 7) return null;", "if (result.kind !== \"rclone-failed\") return null;"), r => caseDownloadFailures(r, "fatal exit"));
    await mustFail("a clean download records a doubled name", mutant("a clean download records a doubled name", "if (result.ok) return found;", "if (result.ok) return { unreadable: [], doubled: [] };"), caseDuplicateOnCleanRun);
    await mustFail("the not-owned flag", mutant("the not-owned flag", "if (typeof record.mine === \"boolean\") kept.mine = record.mine;", ""), r => caseDuplicateRecords(r, "different copies another account owns"));
    await mustFail("mine needs the account's own copy", mutant("mine needs the account's own copy", "const mine = address !== null && owners.some(o => o !== null && o.toLowerCase() === address.toLowerCase());", "const mine = owners.some(o => o !== null);"), r => caseDuplicateRecords(r, "different copies another account owns"));
    await mustFail("mine needs a known account", mutant("mine needs a known account", "const mine = address !== null && owners.some(", "const mine = address === null || owners.some("), r => caseDuplicateRecords(r, "the token names no account"));
    await mustFail("identical needs an md5", mutant("identical needs an md5", "md5s.every(m => m !== null && /^[0-9a-f]{32}$/.test(m) && m === md5s[0])", "md5s.every(m => m === md5s[0])"), r => caseDuplicateRecords(r, "Google-native documents"));
    await mustFail("identical needs one size", mutant("identical needs one size", " && copies.every(c => c.Size === copies[0].Size);", ";"), r => caseDuplicateRecords(r, "same md5, another size"));
    await mustFail("folder listing only for a doubled name", mutant("folder listing only for a doubled name",
        "const folders = new Map();\n    for (const rel of doubled)",
        "const folders = new Map([[\"\", []]]);\n    for (const rel of doubled)"), caseDuplicateListing);
    await mustFail("a dangling shortcut needs nothing", mutant("a dangling shortcut needs nothing", "return DANGLING.test(record.reason) ? \"nothing\" : \"you\";", "return \"you\";"), caseNeedsAttention);
    await mustFail("dismiss keeps the key", mutant("dismiss keeps the key", "if (control.dismissed.indexOf(key) === -1) writeJson(controlFile, Object.assign(control, { dismissed: control.dismissed.concat([key]) }));", ""), caseDismiss);
    await mustFail("dismiss refuses a row that needs the user", mutant("dismiss refuses a row that needs the user", "if (row.needs === \"you\") refuse(", "if (false) refuse("), caseDismiss);
    await mustFail("a stale key is dropped", mutant("a stale key is dropped", "if (control.dismissed.length !== status.dismissed.length || control.told.length !== told.length)\n", "if (false)\n"), caseDismiss);
    await mustFail("an unreadable pair list drops nothing", mutant("an unreadable pair list drops nothing", "const dismissed = read.error !== null ? control.dismissed : ", "const dismissed = false ? control.dismissed : "), caseDismiss);
    await mustFail("a pause keeps the dismissals", mutant("a pause keeps the dismissals", "writeJson(controlFile, Object.assign(next, { dismissed: control.dismissed, told: control.told, twoWaySync: control.twoWaySync, modeAdmitted: control.modeAdmitted }));", "writeJson(controlFile, Object.assign(next, { twoWaySync: control.twoWaySync }));"), caseDismiss);
    await mustFail("the key follows the copies", mutant("the key follows the copies", "mine: mine, version: version };", "mine: mine };"), caseDismiss);
    await mustFail("a dismissal carries to the versioned record", mutant("a dismissal carries to the versioned record", "if (carried.length > 0) writeJson(", "if (false) writeJson("), caseDismiss);
    await mustFail("dismiss all keeps the keys", mutant("dismiss all keeps the keys", "if (keys.length > 0) writeJson(controlFile, Object.assign(control, { dismissed: control.dismissed.concat(keys) }));", ""), caseDismissAll);
    await mustFail("dismiss all keeps no row that needs the user", mutant("dismiss all keeps no row that needs the user", "filter(c => c.needs === \"nothing\" && control.dismissed", "filter(c => control.dismissed"), caseDismissAll);
    await mustFail("dismiss all keeps a key once", mutant("dismiss all keeps a key once", "c.needs === \"nothing\" && control.dismissed.indexOf(c.key) === -1)", "c.needs === \"nothing\")"), caseDismissAll);
    await mustFail("only needs-you rows ask for attention", mutant("only needs-you rows ask for attention", "if (needing.length > 0) reasons.push(\"conflicts\");", "if (conflicts.length > 0) reasons.push(\"conflicts\");"), caseNeedsAttention);
    await mustFail("the key hashes needs-you rows", mutant("the key hashes needs-you rows", "needing.map(c => [c.kind, c.pair, c.path, c.since]), cause])", "conflicts.map(c => [c.kind, c.pair, c.path, c.since]), cause])"), caseNeedsAttention);
    await mustFail("the earlier doubled-name kind is dropped", mutant("the earlier doubled-name kind is dropped", "    if (oldDuplicates(state)) {", "    if (false) {"), r => caseDuplicateMigration(r, "not notified"));
    await mustFail("a notified record stays notified", mutant("a notified record stays notified", "&& after.reasons.every(r => earlier.reasons.indexOf(r) !== -1))", "&& false)"), r => caseDuplicateMigration(r, "notified"));
    await mustFail("a failed download keeps the baseline", mutant("a failed download keeps the baseline", "if (held.has(item.Path)) {", "if (false) {"), caseUnreadableKeepsBaseline);
    await mustFail("no download clears the drive records", mutant("no download clears the drive records", "state.records = withDriveRecords(state.records, []);", "void 0;"), caseUnreadableDriveFolderGone);
    await mustFail("drive records outlive the age cut", mutant("drive records outlive the age cut", "if (DRIVE_KINDS.indexOf(r.kind) === -1 && Date.parse(r.since) < cutoff && typeof r.stored !== \"string\") return false;", "if (Date.parse(r.since) < cutoff) return false;"), caseUnreadableClears);
    await mustFail("no copy here names no folder", mutant("no copy here names no folder", "if (r.kind !== \"unreadable-on-drive\" || fs.existsSync(localPath)) out.localPath = localPath;", "out.localPath = localPath;"), caseUnreadableOnDrive);
    await mustFail("failure table", mutant("failure table", "const row = FAILURES.find(r => r.pattern.test(stderr));", "const row = undefined;"), caseFailures);
    await mustFail("authorize store", mutant("authorize store", "{ input: value, encoding", "{ input: value + \"\\n\", encoding"), caseAuthorize);
    await mustFail("authorize scope", mutant("authorize scope", "RCLONE_DRIVE_SCOPE: DRIVE_SCOPE", "RCLONE_DRIVE_SCOPE: \"drive.file\""), caseAuthorize);
    await mustFail("full drive shared folder", mutant("full drive shared folder", "const DRIVE_SCOPE = \"drive\";", "const DRIVE_SCOPE = \"drive.file\";"), caseFullDriveSharedFolder);
    await mustFail("token off curl's argv", mutant("token off curl's argv", "googleRequest(BEARER, ABOUT_URL, bearer(access))", "googleRequest([\"--header\", \"Authorization: Bearer \" + access], ABOUT_URL, \"\")"), caseAuthorize);
    await mustFail("user attribute", mutant("user attribute", ", read.kind === \"read\" ? [\"user\", read.address] : []);", ", []);"), caseAuthorize);
    await mustFail("one token item", mutant("one token item", "clearAccount(tool, account);\n    const stored", "const stored"), caseAuthorize);
    await mustFail("unread logged", mutant("unread logged", "if (read.kind === \"unread\") log(\"account=unread reason=\" + read.reason);", ""), caseAuthorize);
    await mustFail("address judge", mutant("address judge", "function validAddress(value) {\n    return ", "function validAddress(value) {\n    return typeof value === \"string\" || "), caseAuthorize);
    await mustFail("probe user", mutant("probe user", "if (part === \"token\" && probed.user !== null) row.user = probed.user;", ""), caseProbe);
    await mustFail("sign-out clears", mutant("sign-out clears", "clearAccount(tool, account);\n    const left", "const left"), caseSignOut);
    await mustFail("sign-out locked", mutant("sign-out locked", "if (left === \"locked\") refuse(\"credential=locked account=\" + account);", ""), caseSignOut);
    await mustFail("notified", mutant("notified", "notified: control.notifiedKey === key", "notified: false"), caseAttention);
    await mustFail("attention-seen writes", mutant("attention-seen writes", ": { notifiedKey: words[0] }));", ": {}));"), caseAttention);
    await mustFail("nothing to clear", mutant("nothing to clear", "if (out.status === 1 && out.stderr === \"\") return;", ""), caseAuthorize);
    await mustFail("running pair stands", mutant("running pair stands", "p.state === \"running\" && p.lastError !== null ? failureState(p.lastError.kind) : p.state", "p.state"), caseRunKey);
    await mustFail("cause by pair id", mutant("cause by pair id",
        'const failing = standing.filter(s => s.state === "authorization-required" || s.state === "error").map(s => s.pair)\n        .sort((a, b) => a.id < b.id ? -1 : a.id > b.id ? 1 : 0);',
        'const failing = standing.filter(s => s.state === "authorization-required" || s.state === "error").map(s => s.pair)\n        .sort((a, b) => String(b.lastError.at).localeCompare(String(a.lastError.at))).slice(0, 1);'),
        caseRunKey);
    await mustFail("re-arm", mutant("re-arm", "if (control.notifiedKey !== null) writeJson(controlFile, Object.assign(control, { notifiedKey: null }));", ""), caseAttention);
    await mustFail("sign-out notified", mutant("sign-out notified", "if (after !== null && (before === null || before.notified || before.reasons.includes(\"files\"))) writeJson(", "if (false) writeJson("), caseSignOut);
    await mustFail("sign-in resets", mutant("sign-in resets", "if (state.state === \"authorization-required\") writePairState(", "if (false) writePairState("), caseSignOut);
    await mustFail("pause keeps notified", mutant("pause keeps notified", "paused ? control.pausedPairs : [], notifiedKey: control.notifiedKey }", "paused ? control.pausedPairs : [] }"), caseAttention);
    await mustFail("child environment", mutant("child environment", "const env = { LANG: \"C.UTF-8\" };", "const env = Object.assign({ LANG: \"C.UTF-8\" }, process.env);"), caseCopy);
    await mustFail("secret attributes", mutant("secret attributes", "return verb.concat([\"service\", service, \"account\", account], extra);", "return verb.concat([\"service\", service, \"user\", account], extra);"), caseAuthorize);
    await mustFail("unit backslash", mutant("unit backslash", ".replace(/\\\\/g, \"\\\\\\\\\")", ""), caseUnitWords);
    await mustFail("unit quote", mutant("unit quote", ".replace(/\"/g, \"\\\\\\\"\")", ""), caseUnitWords);
    await mustFail("unit dollar in ExecStart", mutant("unit dollar in ExecStart", "quoted.replace(/\\$/g, \"$$$$\")", "quoted"), caseUnitWords);
    await mustFail("unit dollar in Environment", mutant("unit dollar in Environment", "directive === \"Environment\" ? quoted : ", ""), caseUnitWords);
    await mustFail("unit percent", mutant("unit percent", ".replace(/%/g, \"%%\")", ""), caseUnitWords);
    await mustFail("unit control character", mutant("unit control character", "if (CONTROL.test(s)) refuse(\"unit-argument=control-character\");", ""), caseUnitWords);
    await mustFail("pair-add installs the units", mutant("pair-add installs the units", "if (unitsState() === \"absent\") installed = writeInstall(false);", ""), casePairAddInstalls);
    await mustFail("pair-add keeps installed units", mutant("pair-add keeps installed units", "if (unitsState() === \"absent\") installed = writeInstall(false);", "installed = writeInstall(false);"), casePairAddInstalls);
    await mustFail("a failed install keeps the pair", mutant("a failed install keeps the pair", "if (unitsState() === \"absent\") installed = writeInstall(false);", "if (unitsState() === \"absent\") installed = writeInstall(false);\n        if (installed !== null && installed.failure !== null) refuse(installed.failure);"), casePairAddInstalls);
    await mustFail("a failed install leaves no unit", mutant("a failed install leaves no unit", "if (earlier[name] === null) fs.rmSync(path.join(unitDir, name), { force: true });", "if (earlier[name] === null) continue;"), casePairAddInstalls);
    await mustFail("status publishes the local folder", mutant("status publishes the local folder", "local: pair.local, state: state,", "state: state,"), casePairAddInstalls);
    await mustFail("pairs-reset keeps the damaged file", mutant("pairs-reset keeps the damaged file", "fs.renameSync(pairsFile, kept);\n        fs.renameSync(temp, pairsFile);", "fs.renameSync(temp, pairsFile);"), casePairsReset);
    await mustFail("pairs-reset refuses a valid list", mutant("pairs-reset refuses a valid list", "if (read.error === null) refuse(\"pairs=valid\");", "if (false) refuse(\"pairs=valid\");"), casePairsReset);
    const rules = [...new Set(validationRows(world()).map(row => row.rule).filter(rule => rule !== null))];
    for (const rule of rules) {
        const text = read(RUNNER);
        const target = ["duplicate-id", "local-overlap", "remote-overlap"].indexOf(rule) !== -1 ? "return refusal(a, \"" + rule + "\")" : "return refusal(pair, \"" + rule + "\")";
        await mustFail("rule " + rule, mutant("rule " + rule, target, "(0)", text.split(target).length - 1 || 1), r => caseValidation(r, rule));
    }
}

async function main() {
    caseModeAdmission();
    caseInitializationAttention();
    caseInitializationPreparation();
    caseInitializationPreview();
    caseInitializationFolders();
    caseSharedFolderShortcut();
    caseInitializationOrder();
    caseInitializationClosingRun();
    caseInitializationAdmission();
    caseLocalIdentity();
    caseMissingMount();
    caseTwoWayConvergence();
    caseShortcutCopies();
    caseShortcutSetup();
    caseFolderConvergence();
    caseCrossPairConvergence();
    caseTwoWayModeAndSafety();
    caseAllowLarge();
    caseAllowOnce();
    caseAllowOnce(undefined, "local");
    caseAllowRefusal();
    caseAllowChanged();
    caseAllowAllFiles();
    caseAllowEvidence();
    caseAllowRepeat();
    caseTwoWayBinding();
    caseTwoWayConflictsAndNative();
    await caseCopyAttemptInvalidation();
    caseTwoWayPartialFailure();
    caseRefusedTrash();
    await caseRefusedConditions();
    caseRefusedRateLimit();
    caseLargeRefusedRemoval();
    caseRefusedHistoryUnproved();
    caseRemovalVerification();
    caseRemovalBatch();
    caseCopyBackFails();
    caseRefusedKilled();
    caseRefusedRepeats();
    caseDeletionLimitAfterRefusal();
    caseRefusedFolders();
    caseFolderRateLimit();
    caseDriveNameEncoding();
    caseRefusedMoves();
    caseNotes();
    caseRefusedConflict();
    caseViewOnly();
    caseFolderRefuses();
    caseExportRefused();
    caseStuckPair();
    caseStuckPairStays();
    caseCopy();
    caseLocalAdd();
    caseRemovedLocally();
    caseRemovedOnDriveReturns();
    caseBothChangedLocalNewer();
    caseBothChangedGoneBothSides();
    caseExportNoUpload();
    casePruneConflictStorage();
    caseForbiddenRcloneArgv();
    caseBothChangedKept();
    caseEditDuringCopy();
    caseRemovedAndRenamed();
    await caseBusy();
    await caseInterrupted();
    casePause();
    caseFailures();
    caseLoginWait();
    caseExclusions();
    caseValidation();
    caseInstall();
    casePairAddInstalls();
    caseUnitWords();
    caseProbe();
    caseAuthorize();
    caseSignOut();
    casePairsReset();
    caseAttention();
    caseRunKey();
    caseNoLeak();
    caseFullDriveSharedFolder();
    caseCredentialMigration();
    caseCredentialMigrationProbe();
    caseCredentialMigrationMixed();
    caseExportRenamedOnDrive();
    caseFailedUploadKeepsBaseline();
    caseRepeatedConflict();
    caseUnreadableOnDrive();
    caseUnreadableClears();
    caseDownloadFailures();
    caseDuplicateOnCleanRun();
    caseDuplicateRecords();
    caseDuplicateListing();
    caseNeedsAttention();
    caseDismiss();
    caseDismissAll();
    caseDuplicateMigration();
    caseUnreadableKeepsBaseline();
    caseUnreadableDriveFolderGone();
    caseSamePathNoBaseline();
    casePairListMigrationRefused();
    caseStateMigrationKeepsCopies();
    caseStaleUnitsRefresh();
    caseRenameMigration();
    caseDisabledMigration();
    await caseRenameConcurrent();
    caseMissingRemoteFirstSync();
    caseMissingRemoteWithBaseline();
    assertNoDeletingArgvAnywhere();
    await controls();
    console.log("test-google-drive-runner: ok");
}

main().catch(e => {
    console.error(e);
    process.exit(1);
});
