// Paru owns the clone-to-build lifetime. VGS reviews tracked snapshots in
// its file-manager step and keeps decisions outside every agent write root.
"use strict";
const fs = require("node:fs");
const path = require("node:path");
const os = require("node:os");
const cp = require("node:child_process");
const { load } = require("./qml-library.js");
const files = require("./judge-files.js");
const { refuse, commandFile, onPath } = files;
const repo = path.resolve(__dirname, "../..");
const judge = load(path.join(repo, "shell/Core/PackageReview.js"));
const managers = load(path.join(repo, "shell/Core/PackageManagers.js"));
const configLogic = load(path.join(repo, "shell/Core/ConfigLogic.js"));
const MAX_DATA = 1024 * 1024;
const home = () => process.env.HOME || os.homedir();
const same = (a, b) => JSON.stringify(a) === JSON.stringify(b);
const object = v => v !== null && typeof v === "object" && !Array.isArray(v);
function privateFile(file) {
    const fd = fs.openSync(file, fs.constants.O_RDONLY | fs.constants.O_NOFOLLOW);
    try {
        const stat = fs.fstatSync(fd);
        if (!stat.isFile() || stat.nlink !== 1 || stat.uid !== process.getuid() || (stat.mode & 0o077) || stat.size > MAX_DATA) refuse("review=file-unsafe");
        return fs.readFileSync(fd, "utf8");
    } finally { fs.closeSync(fd); }
}
function ownedDirectory(dir, forbiddenMode = 0o077) {
    const stat = fs.lstatSync(dir);
    if (!stat.isDirectory() || stat.uid !== process.getuid() || (stat.mode & forbiddenMode) || fs.realpathSync(dir) !== dir) refuse("review=directory-unsafe");
    return { dev: stat.dev, ino: stat.ino };
}
function query(argv, env = {}) {
    // VGS-2482 read-only `paru -Po -- vgshell-git` on home, 2026-11-12:
    // 1.472 s. VGS-2487 `paru --config /etc/pacman.conf -Si --aur -- <foreign>`
    // on home, 2026-11-14, paru 2.2.0 +git: 33 installed foreign
    // packages from `pacman -Qmq`, 0.603, 0.546, 0.547 s wall time via
    // node spawnSync/performance.now, 31 records and two absent AUR names.
    // Keep the existing 120 s query bound for network variance.
    const answer = cp.spawnSync(argv[0], argv.slice(1), { cwd: home(), encoding: "utf8", timeout: 120000, maxBuffer: 16 * MAX_DATA,
        stdio: ["ignore", "pipe", "pipe"], env: { ...process.env, LC_ALL: "C", ...env } });
    return answer;
}
function output(argv, env) {
    const r = query(argv, env);
    if (r.error || r.status !== 0) throw new Error("query=" + path.basename(argv[0]) + " cause=" + (r.error?.code || r.status || r.signal));
    return r.stdout;
}

// Package checks and review account probes share one isolated query owner.
// The caller owns cancellation and consumes the captured buffers.
function runOwnedQuery(argv, timeout, { cwd, env, own, maxBytes = Infinity }) {
    const graceMs = 5000;
    return new Promise(resolve => {
        const child = cp.spawn("env", ["--default-signal=TERM,INT,HUP", "setpriv", "--pdeathsig", "TERM", "--", path.join(__dirname, "owned-group.py"), String(process.pid), String(graceMs / 1000), ...argv], {
            cwd, env, stdio: ["ignore", "pipe", "pipe"], detached: true
        });
        const chunks = [], errors = [];
        let error = null, bytes = 0, grace = null;
        const stop = () => {
            if (grace !== null || child.pid === undefined) return;
            // The owner alone delivers TERM so a second delivery cannot
            // interrupt responsive cleanup. KILL is the outer bound.
            child.kill("SIGTERM");
            grace = setTimeout(() => {
                try { process.kill(-child.pid, "SIGKILL"); }
                catch (error) { if (error.code !== "ESRCH") throw error; }
            }, graceMs);
        };
        const timer = setTimeout(() => { error ||= { code: "ETIMEDOUT" }; stop(); }, timeout);
        const release = own(child, stop);
        const receive = (into, chunk) => {
            bytes += chunk.length;
            if (bytes <= maxBytes && error === null) into.push(chunk);
            else {
                if (maxBytes !== Infinity) chunk.fill(0);
                error ||= { code: "ENOBUFS" };
                stop();
            }
        };
        child.stdout.on("data", chunk => receive(chunks, chunk));
        child.stderr.on("data", chunk => receive(errors, chunk));
        child.on("error", e => { error ||= e; });
        child.on("close", (status, signal) => {
            clearTimeout(timer);
            if (grace !== null) clearTimeout(grace);
            const interrupted = release();
            const stdout = Buffer.concat(chunks), stderr = Buffer.concat(errors);
            if (maxBytes !== Infinity) for (const chunk of [...chunks, ...errors]) chunk.fill(0);
            resolve({ status, signal, interrupted, error, stdout, stderr });
        });
    });
}

// The settings snapshot retains raw bytes for compare-before-write. Only
// ConfigLogic supplies the migrated/effective policy, including absence.
function settingsRead() {
    const shipped = files.readConfig(configLogic, path.join(repo, "config/shell.json"), "shipped-config");
    const file = path.join(process.env.XDG_CONFIG_HOME || path.join(home(), ".config"), "vgshell/shell.json");
    let text = null;
    try { text = fs.readFileSync(file, "utf8"); } catch (e) { if (e.code !== "ENOENT") refuse("user-config=unreadable"); }
    const user = files.readUserConfig(configLogic, file, "user-config", shipped);
    const effective = configLogic.effectiveConfig(shipped, user);
    const settings = effective.packages?.review || { agent: "", command: "" };
    return { version: 1, text, settings };
}
// The cause the terminal settings editor shows under its failed-save line,
// by the key and value that lead each refusal settingsWrite can end with;
// any other refusal takes SETTINGS_WRITE_UNKNOWN. Only
// review-settings=changed tells the user to reopen the editor: it alone
// means the editor's own read is out of date. The editor's snapshot and
// choices come from this owner, so review-settings=snapshot takes the
// general line.
const SHIPPED_UNREADABLE = "VGS could not read its default settings.";
const SETTINGS_WRITE_CAUSES = new Map([
    ["review-settings=changed", "The settings file changed after this editor read it. Cancel and reopen this editor to read it again."],
    ["review-settings=invalid", "VGS cannot save these choices because they are not valid."],
    ["review-settings=live-unconfirmed", "The running shell did not confirm that it saved the settings."],
    ["review-settings=live-unavailable", "VGS could not find out if the shell is running."],
    ["user-config=unreadable", "VGS could not read your settings file."],
    ["user-config=unparseable", "Your settings file contains an error, so VGS cannot read it."],
    ["user-config=malformed", "Your settings file contains a value that this version of VGS does not accept."],
    ["user-config=pre-conversion-unsaved", "VGS could not save a backup of your settings file, so it did not update the file to the new format."],
    ["user-config=unwritable", "VGS could not write your settings file."],
    ["user-config=changed", "Another program changed your settings file while VGS saved it."],
    ["shipped-config=unreadable", SHIPPED_UNREADABLE],
    ["shipped-config=unparseable", SHIPPED_UNREADABLE],
    ["shipped-config=malformed", SHIPPED_UNREADABLE]
]);
const SETTINGS_WRITE_UNKNOWN = "No further detail is available.";

// Save the editor's choices against its SNAPSHOT. A refusal carries the
// editor's cause as its detail, printed under the refusal line.
function settingsWrite(snapshot, settings) {
    try {
        return writeSettings(snapshot, settings);
    } catch (e) {
        if (!(e instanceof files.Refusal)) throw e;
        throw new files.Refusal(e.first, e.reason, e.status, SETTINGS_WRITE_CAUSES.get(e.first.split(" ")[0]) ?? SETTINGS_WRITE_UNKNOWN);
    }
}
function writeSettings(snapshot, settings) {
    if (!object(snapshot) || snapshot.version !== 1 || (snapshot.text !== null && typeof snapshot.text !== "string")) refuse("review-settings=snapshot");
    const latest = settingsRead();
    if (latest.text !== snapshot.text) refuse("review-settings=changed");
    const merged = configLogic.withPackageReview(latest.text === null ? null : JSON.parse(latest.text), settings);
    if (!merged.ok) refuse("review-settings=invalid error=" + merged.error);
    const endpoint = path.join(repo, "bin/vgshell");
    const live = query([endpoint, "ipc", "call", "config", "packageReviewRead"]);
    if (live.status === 0) {
        const write = query([commandFile("bash"), path.join(__dirname, "pkg-review.sh"), "settings-ipc", endpoint, JSON.stringify({ expectedText: snapshot.text, settings })]);
        if (write.error || write.status !== 0 || write.stdout.trim() !== "ok") {
            const reply = write.stdout.trim();
            const category = /^refused: [a-z-]+=[a-z-]+(?: |$)/.exec(reply);
            refuse("review-settings=live-unconfirmed status=" + write.status + " signal=" + (write.signal || "none") + " error=" + (write.error?.code || "none")
                + " reply=" + (reply === "ok" ? "ok" : category ? category[0].trim().replaceAll(" ", "_") : "unknown") + " bytes=" + Buffer.byteLength(write.stdout));
        }
    } else {
        // Only the runner's explicit no-shell result permits offline persistence.
        // A failed/unconfirmed IPC write never falls through to this branch.
        if (live.status !== 69 || !live.stderr.startsWith("vgshell: refused: shell=not-running ")) refuse("review-settings=live-unavailable");
        const file = path.join(process.env.XDG_CONFIG_HOME || path.join(home(), ".config"), "vgshell/shell.json");
        const shipped = files.readConfig(configLogic, path.join(repo, "config/shell.json"), "shipped-config");
        files.editUserConfig(configLogic, file, shipped, (config, text) => {
            if (text !== snapshot.text) refuse("review-settings=changed");
            const next = configLogic.withPackageReview(config, settings);
            if (!next.ok) refuse("review-settings=invalid error=" + next.error);
            return next.config;
        });
    }
    return settingsRead();
}
function available(command) {
    try {
        if (!path.isAbsolute(command)) return onPath(command);
        fs.accessSync(command, fs.constants.X_OK);
        return fs.statSync(command).isFile();
    } catch (e) {
        if (["ENOENT", "ENOTDIR", "EACCES"].includes(e.code)) return false;
        refuse("review=probe-unavailable command=" + JSON.stringify(command) + " error=" + e.code);
    }
}
function customMode(argv) {
    if (argv === null) return "table";
    const found = managers.presentManager("aur", onPath);
    if (!found.ok) return "unknown";
    const stripped = [];
    for (let i = 0; i < argv.length; i++) {
        if (argv[i] === "--config") { if (!argv[++i]) return "unknown"; }
        else if (!argv[i].startsWith("--config=")) stripped.push(argv[i]);
    }
    try {
        if (!stripped.length || fs.realpathSync(commandFile(stripped[0]) || stripped[0]) !== fs.realpathSync(commandFile(found.binary))) return "unknown";
    } catch (_) { return "unknown"; }
    const canonical = managers.plan("aur", "upgrade", [], onPath).plan.steps[0];
    return same(stripped.slice(1), canonical.slice(1)) ? "table" : "unknown";
}
function foundAgents(settings) {
    const words = judge.commandWords(settings.command || "");
    return [...new Set(judge.REVIEW_AGENTS.map(a => a.id).concat(words.slice(0, 1)))].filter(available);
}
// The one foreground child this process waits on, a package step, a review
// question or the review agent, with the signal that interrupted it. These
// handlers are its only signal owner. The terminal sends Ctrl-C and a
// hangup to its whole foreground group, the child included, so they are
// only recorded; this process outlives the child to report and exit with
// its status. A SIGTERM sent to this process alone, as logout sends, is
// passed on to the child, so the owner's cleanup still runs; one that
// arrives between children ends this process as TERM would, and its exit
// handlers run. Once installed, Ctrl-C between children ends only the
// command the terminal's group runs then.
let foreground = null;
let signalsOwned = false;
function ownForeground(child, stop = null) {
    if (!signalsOwned) {
        signalsOwned = true;
        for (const signal of ["SIGINT", "SIGHUP"]) process.on(signal, () => {
            if (foreground !== null) {
                foreground.interrupted ||= signal;
                foreground.stop?.();
            }
        });
        process.on("SIGTERM", () => {
            if (foreground === null) process.exit(143);
            foreground.interrupted ||= "SIGTERM";
            if (foreground.stop) foreground.stop();
            else foreground.child.kill("SIGTERM");
        });
    }
    foreground = { child, stop, interrupted: null };
    return foreground;
}
function releaseForeground(slot) { if (foreground === slot) foreground = null; }
function terminalChild(argv, cwd, { stderr, env } = {}) {
    return new Promise((resolve, reject) => {
        const child = cp.spawn(commandFile("bash"), argv, { stdio: ["inherit", "inherit", stderr === undefined ? "inherit" : "pipe"], cwd: cwd || process.env.HOME || "/", env });
        const slot = ownForeground(child);
        if (child.stderr) child.stderr.on("data", data => { process.stderr.write(data); stderr(data.toString()); });
        child.on("error", e => { releaseForeground(slot); reject(new files.Refusal("runner=failed error=" + e.code)); });
        child.on("close", (status, signal) => {
            releaseForeground(slot);
            resolve(status !== null ? status : 128 + os.constants.signals[signal]);
        });
    });
}
// Foreground interactive children keep the user's terminal and, unless
// OPTIONS.env names one, this process's environment. OPTIONS.streams, two
// open files, take stdout and stderr in the terminal's place: a file, not a
// pipe, so a process the child leaves behind cannot hold this wait. SIGNAL
// is the one this process recorded, INTERRUPTED, else the one that ended the
// child. A signal is never converted into a successful review decision, even
// if the child exits zero.
function interactive(argv, options = {}) {
    return new Promise(resolve => {
        let stdout = "", failed = null;
        const child = cp.spawn(argv[0], argv.slice(1), { cwd: options.cwd || home(), env: options.env, stdio: ["inherit", ...(options.streams || [options.output ? "pipe" : "inherit", "inherit"])] });
        const slot = ownForeground(child);
        if (child.stdout) child.stdout.on("data", data => {
            stdout += data.toString();
            if (Buffer.byteLength(stdout) > MAX_DATA) { failed = "output-bound"; child.kill("SIGTERM"); }
        });
        child.on("error", error => { failed = error.code; });
        child.on("close", (status, signal) => {
            releaseForeground(slot);
            resolve({ status, interrupted: slot.interrupted, signal: slot.interrupted || signal, stdout, error: failed });
        });
    });
}
// A question left without an answer is cancelled, and reports the status
// of a cancel, 128 or more, as PackageReview.packageOutcome judges it: its
// signal's, else 130, the user's cancel status fzf and gum give Ctrl-C.
// gum 2.0.2's choose exits 1 for Esc and 130 for Ctrl-C, and a question
// that could not be asked consents to nothing either.
async function ui(kind, ...args) {
    const result = await interactive([commandFile("bash"), path.join(__dirname, "pkg-review.sh"), kind, ...args], { output: true });
    if (result.error) refuse("review=ui-unavailable");
    if (result.status !== 0 || result.signal)
        return { cancelled: true, status: result.signal ? 128 + (os.constants.signals[result.signal] || 2) : result.status >= 128 ? result.status : 130 };
    return { value: result.stdout.trim() };
}

// The package owner's effective helper-config adapter's answer for
// BINARY: { answer: { config, explicit, chroot } }, or { answer: null,
// cause } with the adapter's refusal key when it refused.
function helperConfig(binary, automatic = false) {
    const r = query([process.execPath, path.join(__dirname, "pkg-config.js"), binary, ...(automatic ? ["--auto"] : [])]);
    if (!r.error && r.status === 0) return { answer: JSON.parse(r.stdout) };
    const key = /refused: (\S+(?: error=\S+)?)/.exec(r.stderr || "");
    return { answer: null, cause: key ? key[1] : "adapter=" + (r.error?.code || r.status || r.signal) };
}
function effectiveConfig(config, binary) {
    if (config !== undefined) return config;
    const { answer } = helperConfig(binary);
    if (answer === null) throw new Error("config=helper-unreadable");
    return answer.config;
}
// The step's named targets and pending upgrades withReview recorded in
// RUN, or null when it recorded none or could not read them.
function namedPackages(run) {
    try { return readJson(path.join(run, "named.json")).named; }
    catch (error) { if (error.code === "ENOENT") return null; throw error; }
}

// The package names VGS publishes: the pkgname lines of its Arch recipes'
// .SRCINFO files, which install-system.sh ships into the runtime tree, so a
// checkout and an installed tree read the same path. { names: null, cause }
// when a recipe cannot be read or none names a package.
function publishedPackages() {
    const dir = path.join(repo, "packaging/arch"), names = [], fields = [];
    try {
        // loads: packaging/arch/*/.SRCINFO -- each recipe folder's .SRCINFO
        for (const entry of fs.readdirSync(dir, { withFileTypes: true }))
            if (entry.isDirectory()) for (const field of judge.srcinfoFields(fs.readFileSync(path.join(dir, entry.name, ".SRCINFO"), "utf8"))) {
                fields.push({ ...field, recipe: entry.name });
                if (field.key === "pkgname") names.push(field.value);
            }
    } catch (e) { return { names: null, fields: null, cause: e.code || "read" }; }
    return names.length ? { names, fields, cause: null } : { names: null, fields: null, cause: "empty" };
}

function aurDependencyFields(text, name) {
    const fields = new Map();
    let key = null;
    for (const line of text.split(/\r?\n/)) {
        const field = /^([^\s:][^:]*?)\s*:\s*(.*)$/.exec(line);
        if (field) {
            key = field[1].trim();
            if (fields.has(key)) throw new Error("dependency=metadata-duplicate name=" + name);
            fields.set(key, field[2].trim());
        } else if (/^\s+\S/.test(line) && key !== null) fields.set(key, fields.get(key) + " " + line.trim());
    }
    if (fields.get("Repository") !== "aur" || fields.get("Name") !== name) throw new Error("dependency=metadata-identity name=" + name);
    for (const field of ["Depends On", "Make Deps", "Check Deps"]) {
        if (!fields.has(field) || !fields.get(field)) throw new Error("dependency=metadata-missing name=" + name);
        fields.set(field, fields.get(field) === "None" ? [] : fields.get(field).split(/\s+/));
    }
    return fields;
}
function dependencyName(entry) {
    const match = /^([A-Za-z0-9@_+.-]+)(?:(?:[<>]=?|=)[^\s\x00-\x1f\x7f]+)?$/.exec(entry);
    if (!match || !managers.validName(match[1])) throw new Error("dependency=entry-invalid");
    return match[1];
}

// pacman v7.1.0 lib/libalpm/be_local.c::_alpm_local_db_write omits make/check
// dependencies from the installed record. Use the
// shipped publisher declarations and the helper's current foreign metadata
// to keep declared build tools out of the orphan removal offer.
function orphanInfo(names) {
    const tools = new Map(), unavailable = [];
    let foreign = [];
    const add = (entry, owner) => {
        const name = dependencyName(entry);
        tools.set(name, [...new Set([...(tools.get(name) || []), owner])]);
    };
    const published = publishedPackages();
    if (published.fields === null) unavailable.push("publisher=" + published.cause);
    else for (const field of published.fields)
        if (/^(make|check)depends(?:_.+)?$/.test(field.key)) add(field.value, field.recipe);
    const found = managers.presentManager("aur", onPath);
    try {
        if (!found.ok) throw new Error("helper=absent");
        const config = effectiveConfig(undefined, found.binary);
        const installed = query(["pacman", "--config", config, "-Qmq"]);
        if (installed.error || installed.signal || installed.stderr || ![0, 1].includes(installed.status)
            || (installed.status === 1 && installed.stdout)) throw new Error("foreign=unreadable");
        foreign = installed.stdout.trim().split(/\s+/).filter(Boolean);
        if (foreign.some(name => !managers.validName(name))) throw new Error("foreign=malformed");
        // One helper request bounds network/process cost for the installed
        // collection. -Si separates records with their Repository field.
        // Paru 2.2.0 src/config.rs clears PKGBUILD repos in --aur mode.
        // Their metadata read can source recipes while Updates holds sudo.
        const metadata = new Map();
        if (foreign.length) {
            const answer = query([found.binary, "--config", config, "-Si", "--aur", "--", ...foreign]);
            // Paru 2.2.0 keeps complete records on stdout when a requested
            // foreign package is absent from AUR (VGS-2373 home receipt).
            // Admit only that failure, never a network or truncated read.
            const missingOnly = answer.status === 1 && answer.stderr
                && answer.stderr.replace(/\n$/, "").split("\n").every(line => {
                    const match = /^error: package '([^']+)' was not found$/.exec(line);
                    return match !== null && foreign.includes(match[1]);
                });
            if (answer.error || answer.signal || !((answer.status === 0 && !answer.stderr) || missingOnly))
                throw new Error("query=" + path.basename(found.binary) + " cause=" + (answer.error?.code || answer.status || answer.signal));
            for (const record of answer.stdout.split(/(?=^Repository\s*:)/m).filter(s => s.trim())) {
                const name = /^Name\s*:\s*(\S+)\s*$/m.exec(record)?.[1];
                if (!foreign.includes(name) || metadata.has(name)) throw new Error("foreign=metadata-collection");
                metadata.set(name, record);
            }
        }
        for (const name of foreign) {
            try {
                if (!metadata.has(name)) throw new Error("foreign=metadata-missing");
                const fields = aurDependencyFields(metadata.get(name), name);
                for (const field of ["Make Deps", "Check Deps"]) for (const entry of fields.get(field)) add(entry, name);
            } catch (e) { unavailable.push(name + ":" + e.message); }
        }
    } catch (e) {
        unavailable.push(e.message);
        for (const name of foreign) unavailable.push(name + ":foreign=metadata-unreadable");
    }
    return { packages: names.map(name => ({ name, builds: tools.get(name) || [] })), unavailable };
}
function inside(file, root) { return file === root || file.startsWith(root + path.sep); }
function writableTemporaryRoots() {
    return [...new Set(["/tmp", process.env.TMPDIR].filter(Boolean).map(p => fs.realpathSync(p)))];
}
function ownedFolder(dir, forbiddenMode = 0o077) {
    try { fs.mkdirSync(dir, { mode: 0o700 }); } catch (e) { if (e.code !== "EEXIST") throw e; }
    ownedDirectory(dir, forbiddenMode);
    return dir;
}
// D107: a folder other VGS producers make with the caller's umask, such as
// the update check and the shell's start under umask 002, or an older
// check's updates/, is repaired in place: FORBIDDEN bits cleared, the
// owner's kept whole. Only this owner judges them. Links and other users'
// folders are refused before chmod, also when the old mode grants no read
// or search permission.
function repairedFolder(dir, forbiddenMode) {
    try { fs.mkdirSync(dir, { mode: 0o700 }); } catch (e) { if (e.code !== "EEXIST") throw e; }
    ownedDirectory(dir, 0);
    const old = fs.lstatSync(dir).mode & 0o777, repaired = (old & ~forbiddenMode) | 0o700;
    if (repaired !== old) fs.chmodSync(dir, repaired);
    ownedDirectory(dir, forbiddenMode);
    return dir;
}
// <runtime>/vgshell. A review keeps its verdicts, outcome, agent home and
// evidence here, so REVIEWED also requires the resolved XDG_RUNTIME_DIR to
// be the user's own and outside /tmp and TMPDIR, which an agent may write.
// Retry records and build evidence (pkg-retry.js) belong to every presenter
// or AUR run, a repository package's included, and decide no review: a user
// whose TMPDIR holds the runtime folder still installs those packages, so
// that bookkeeping takes the folder without the placement check.
function runtimeFolder(reviewed) {
    const dir = process.env.XDG_RUNTIME_DIR;
    if (!dir || !path.isAbsolute(dir)) refuse("review=runtime-dir-unset");
    if (!reviewed) return repairedFolder(path.join(dir, "vgshell"), 0o022);
    const real = fs.realpathSync(dir);
    ownedDirectory(real);
    if (writableTemporaryRoots().some(root => inside(real, root))) refuse("review=runtime-dir-agent-writable");
    return repairedFolder(path.join(real, "vgshell"), 0o022);
}
function runtimeRoot() { return runtimeFolder(true); }
function workRoot(reviewed = false) { return ownedFolder(path.join(runtimeFolder(reviewed), "package-review")); }
function agentHome() { return ownedFolder(path.join(workRoot(true), "agent")); }
// Folder acquisition can fail before a private outcome exists. Keep its
// keyed refusal on stderr so the caller can report it without a stack or path.
function reviewRunStorage(operation) {
    try { return operation(); }
    catch (error) {
        if (error instanceof files.Refusal || typeof error.code !== "string") throw error;
        refuse("review=run-unavailable error=" + error.code);
    }
}
function createRun(prefix = "review-") {
    return reviewRunStorage(() => {
        const dir = fs.mkdtempSync(path.join(repairedFolder(path.join(runtimeRoot(), "updates"), 0o077), prefix));
        fs.chmodSync(dir, 0o700);
        return dir;
    });
}
// One review's private run: its verdict store by base and tree, which the
// build guard reads, the guard's records, and the review's outcome.
function newRun() {
    const run = createRun();
    writeJson(path.join(run, "verdicts.json"), {});
    return run;
}
function reviewRun(dir) {
    return reviewRunStorage(() => {
        if (!path.isAbsolute(dir) || path.dirname(dir) !== path.join(runtimeRoot(), "updates")) refuse("review=run-path");
        ownedDirectory(dir);
        return dir;
    });
}
function readJson(file) { return JSON.parse(privateFile(file)); }
function writeJson(file, value) { fs.writeFileSync(file, JSON.stringify(value) + "\n", { mode: 0o600 }); }
// The review's outcome. Each kind but a skip of named packages that paru
// can build around ends paru's step, so its file manager exits 1.
function outcome(dir, value) {
    const sentence = judge.failureLines(value.sentence || "").join(" ");
    writeJson(path.join(dir, "outcome.json"), { ...value, sentence });
    return 1;
}
const STOPPED = "You stopped the AUR packages at the review.";
function cancelled(dir, status) { return outcome(dir, { kind: "cancelled", status, sentence: STOPPED }); }
function readOutcome(dir) {
    try { return readJson(path.join(dir, "outcome.json")); }
    catch (error) { if (error.code === "ENOENT") return null; throw error; }
}
// One line Updates adds to its result list (pipeline.sh _updates_review_of),
// whatever the step's status; a terminal run shows it as it is.
function resultLine(sentence) {
    process.stderr.write("vgshell: package-result: " + judge.failureLines(sentence).join(" ") + "\n");
}
// Whether RESULT, a review outcome, skips every one of TARGETS.
function skipsAll(result, targets) {
    return result.kind === "skip-packages" && targets.length > 0 && targets.every(name => result.skipped.includes(name));
}
// The review's outcome, reported once. Its sentence is the step's cause
// when the step failed and, with status 0, the step's whole result
// (pipeline.sh _updates_review_of). The owner's Stop or Skip skips the step
// as a Skip of every one of TARGETS does: status 0, package-skipped.
function finalOutcome(manager, helper, result, targets) {
    process.stderr.write("vgshell: package-review: " + result.sentence + "\n");
    if (result.kind === "cancelled") return { status: result.status, outcome: { kind: "package-cancelled", manager, status: result.status } };
    if (result.kind === "skipped" || skipsAll(result, targets)) return { status: 0, outcome: { kind: "package-skipped", manager } };
    return { status: 1, outcome: { kind: "package-failed", manager, helper, status: 1, lines: judge.failureLines(result.sentence) } };
}
// The work root holds every agent home and evidence folder; its path is
// the same whichever check made it.
function assertCloneOutsideWriteRoots(clone, evidence) {
    if ([...writableTemporaryRoots(), evidence, workRoot()].some(root => inside(clone, root)))
        throw new Error("The AUR build folder is inside a folder the review agent can change.");
}
// aur-fetch 0.11.3 Fetch::make_view supplies clone symlinks, convenience
// .PKGBUILD/.SRCINFO links and optional .diff links; only clones are bases.
// https://docs.rs/crate/aur-fetch/0.11.3/source/src/fetch.rs
function copyView(view, evidence, single, automatic = false) {
    const sources = single ? [single] : fs.readdirSync(view)
        .filter(name => fs.statSync(path.join(view, name)).isDirectory()).map(name => [name, path.join(view, name)]);
    if (!sources.length) throw new Error("Paru supplied no AUR build files to review.");
    const published = automatic ? null : publishedPackages();
    const bases = [], links = [];
    fs.mkdirSync(path.join(evidence, "build"), { mode: 0o700 });
    fs.mkdirSync(path.join(evidence, "recipe"), { mode: 0o700 });
    fs.mkdirSync(path.join(evidence, "install"), { mode: 0o700 });
    for (const [base, source] of sources) {
        if (!managers.validName(base) || base.includes("/")) throw new Error("Paru supplied an invalid AUR package base.");
        const clone = fs.realpathSync(source);
        if (!fs.statSync(clone).isDirectory()) throw new Error("Paru supplied an unreadable AUR build folder.");
        assertCloneOutsideWriteRoots(clone, evidence);
        const folder = path.join(evidence, "build", base);
        fs.mkdirSync(folder, { mode: 0o700 });
        const delta = path.join(evidence, "recipe", base + ".diff");
        const copied = query([commandFile("python3"), path.join(__dirname, "pkg-review-copy.py"), clone, folder, ...(single ? [] : [delta])]);
        if (copied.error || copied.status !== 0)
            throw new Error("The tracked AUR build files could not be copied.", { cause: copied.error ? "copy=unstarted error=" + copied.error.code : copied.stderr.trim() || "copy=failed status=" + (copied.status ?? copied.signal) });
        const snapshot = JSON.parse(copied.stdout);
        const fields = judge.srcinfoFields(fs.readFileSync(path.join(folder, ".SRCINFO"), "utf8"));
        const declared = fields.filter(f => f.key === "pkgbase").map(f => f.value);
        const names = fields.filter(f => f.key === "pkgname").map(f => f.value);
        if (!same(declared, [base]) || !names.length || names.some(name => dependencyName(name) !== name)) throw new Error("An AUR recipe has unreadable package names.");
        if (!snapshot.files.includes("PKGBUILD")) throw new Error("An AUR recipe has no tracked PKGBUILD.");
        // A base is exempt only when every split package has the publisher.
        const own = !automatic && names.every(name => judge.publisher(name, true, published.names) === "vgs");
        if (own) {
            fs.rmSync(folder, { recursive: true });
            if (snapshot.compared) fs.unlinkSync(delta);
            bases.push({ base, names, fields, clone, tree: snapshot.tree, published: true });
            continue;
        }
        for (const link of snapshot.symlinks) links.push({ base, ...link });
        bases.push({ base, names, fields, clone, folder, tree: snapshot.tree, compared: snapshot.compared });
    }
    fs.writeFileSync(path.join(evidence, "symlinks.txt"), links.map(link => JSON.stringify(link)).join("\n") + "\n", { mode: 0o600 });
    return bases;
}
// The installed version of each of NAMES, from one `pacman -Q -- NAMES...`,
// as one `pacman -Q -- NAME` for each would answer it: the version, null
// when the package is not installed, and no entry when it could not be
// read. pacman v7.1.0 src/pacman/query.c:464-519 prints one `NAME VERSION`
// line (display, :324-344) for each target it finds, in target order, and
// exits 1 when any target is not found; a target that only a package
// providing it satisfies (alpm_find_satisfier) prints that package's line.
// So when status 1 and every line matched its target by name, the targets
// left are not installed. A line left over means a target was found under
// another name, which one alone would answer as unreadable; which target
// cannot be told, so every target left is unreadable.
function installedVersions(names, config) {
    const answer = query(["pacman", "--config", config, "-Q", "--", ...names]);
    const versions = new Map();
    if (answer.error || answer.signal || ![0, 1].includes(answer.status)) return versions;
    const rows = answer.stdout.split("\n");
    if (rows.at(-1) === "") rows.pop();
    const left = [];
    let next = 0;
    for (const name of names) {
        const row = next < rows.length ? /^(\S+) (\S+)$/.exec(rows[next]) : null;
        if (!row || row[1] !== name) { left.push(name); continue; }
        next++;
        if (!row[2].includes("/")) versions.set(name, row[2]);
    }
    if (answer.status === 1 && next === rows.length) for (const name of left) versions.set(name, null);
    return versions;
}
// DB is the configuration's DBPath and INSTALLED installedVersions' answer,
// each read once per review.
function recipeEvidence(pending, config, pristine) {
    const lines = [], deterministic = [];
    const db = output(["pacman-conf", "--config", config, "DBPath"]).trim();
    if (!path.isAbsolute(db)) throw new Error("The installed package scripts could not be located.");
    const installed = installedVersions(pending.flatMap(base => base.names), config);
    for (const base of pending) {
        lines.push(...base.names.map(name => "aur " + name + " ? ?"));
        const first = base.names.filter(name => installed.get(name) === null);
        lines.push("recipe " + base.base + " " + (first.length === base.names.length ? "new" : base.compared ? "compared" : "unbased"));
        if (first.length < base.names.length) lines.push(...first.map(name => "first-install " + name));
        const scripts = installEvidence(base, installed, db, pristine);
        lines.push(...scripts.lines);
        deterministic.push(...scripts.risks);
    }
    fs.writeFileSync(path.join(pristine, "packages.txt"), lines.join("\n") + "\n", { mode: 0o600 });
    return deterministic;
}

function installEvidence(base, installed, db, evidence) {
    const risks = [], lines = [];
    for (const name of base.names) {
        let section = "", inherited = "", own, script;
        for (const field of base.fields) {
            if (field.key === "pkgbase") section = "base";
            if (field.key === "pkgname") section = field.value === name ? "own" : "other";
            if (field.key === "install" && section === "base") inherited = field.value;
            if (field.key === "install" && section === "own") own = field.value;
        }
        script = own === undefined ? inherited : own;
        if (script && (script.includes("/") || script === "." || script === "..")) throw new Error("An AUR recipe names an unsafe install script.");
        const next = script ? fs.readFileSync(path.join(base.folder, script), "utf8") : null;
        const version = installed.get(name);
        if (version === undefined) throw new Error("An installed package version could not be read.");
        let previous = null;
        if (version !== null) {
            try { previous = fs.readFileSync(path.join(db, "local", name + "-" + version, "install"), "utf8"); }
            catch (error) { if (error.code !== "ENOENT") throw error; }
        }
        const change = judge.installScriptChange(previous, next);
        lines.push("install " + name + " " + change.state);
        if (change.risks.length) risks.push({ name, sentence: judge.installRiskSentence(name, change.state, change.risks) });
        if (change.state === "changed") {
            const old = path.join(evidence, "install", name + ".old");
            fs.writeFileSync(old, previous, { mode: 0o600 });
            const compared = query(["diff", "-u", "--", old, path.join(base.folder, script)]);
            if (compared.error || ![0, 1].includes(compared.status)) throw new Error("An installed package script could not be compared.");
            fs.writeFileSync(path.join(evidence, "install", name + ".diff"), compared.stdout, { mode: 0o600 });
        }
    }
    return { lines, risks };
}
// All pending bases come from the same paru view, including dependencies.
// .SRCINFO depends/make/checkdepends and provides connect split package names.
function skipDependents(bases, names) {
    const skipped = new Set(names);
    for (;;) {
        const before = skipped.size;
        const unavailable = new Set();
        for (const base of bases) if (base.names.some(name => skipped.has(name))) {
            unavailable.add(base.base);
            for (const name of base.names) { unavailable.add(name); skipped.add(name); }
            for (const field of base.fields) if (/^provides(?:_|$)/.test(field.key)) unavailable.add(dependencyName(field.value));
        }
        for (const base of bases)
            if (base.fields.some(field => /^(?:(?:make|check)?depends)(?:_|$)/.test(field.key) && unavailable.has(dependencyName(field.value))))
                for (const name of base.names) skipped.add(name);
        if (skipped.size === before) return [...skipped];
    }
}
// Whether BASE needs OTHER: one of its depends, makedepends or checkdepends
// entries names one of OTHER's packages or provides.
function needs(base, other) {
    if (base === other) return false;
    const offered = new Set([...other.names, ...other.fields.filter(field => /^provides(?:_|$)/.test(field.key)).map(field => dependencyName(field.value))]);
    return base.fields.some(field => /^(?:(?:make|check)?depends)(?:_|$)/.test(field.key) && offered.has(dependencyName(field.value)));
}
// SKIPPED, package names, with every pending base that only skipped
// packages need, transitively: a base none of NAMED holds, which a skipped
// base needs and no other base left in needs. NAMED is the step's targets
// and pending upgrades; null, unread, adds none.
function skipNeeded(bases, skipped, named) {
    const out = new Set(skipped), left = base => !base.names.some(name => out.has(name));
    if (named === null) return [...out];
    for (;;) {
        const added = bases.filter(base => left(base) && !base.names.some(name => named.includes(name))
            && bases.some(other => !left(other) && needs(other, base)) && !bases.some(other => left(other) && needs(other, base)));
        if (!added.length) return [...out];
        for (const base of added) for (const name of base.names) out.add(name);
    }
}
// paru v2.1.0 (70f66dc9) devel.rs::parse_url tracks a base's unpinned git
// sources from its SRCINFO, not package-name suffixes. FIELDS is one
// base's SRCINFO; its base fields precede the first pkgname.
const UNPINNED_GIT = /^git[^:]*:\/\/[^#]+(?:#(?!commit=|tag=).*)?$/;
function develBase(fields) {
    const first = fields.findIndex(field => field.key === "pkgname");
    const own = fields.slice(0, first < 0 ? fields.length : first);
    if (!own.some(field => /^source(?:_|$)/.test(field.key) && UNPINNED_GIT.test(field.value.split("::").pop()))) return null;
    return own.find(field => field.key === "pkgbase")?.value || null;
}
// The devel bases a run without a file-manager review builds: the
// VGS-published recipes that build one of TARGETS. null when the shipped
// recipes cannot be read.
function publishedTracking(targets) {
    if (!targets.length) return [];
    const published = publishedPackages();
    if (published.fields === null) return null;
    const recipes = new Map();
    for (const field of published.fields) recipes.set(field.recipe, [...(recipes.get(field.recipe) || []), field]);
    return [...recipes.values()].filter(fields => fields.some(field => field.key === "pkgname" && targets.includes(field.value)))
        .map(develBase).filter(base => base !== null);
}
// The devel bases of the last view paru handed RUN's review, less those a
// skip left out, which are the bases it built: [] when paru reviewed none,
// null when unreadable.
function viewTracking(run) {
    try { return readJson(path.join(run, "tracking.json")); }
    catch (error) { return error.code === "ENOENT" ? [] : null; }
}
// Why an agent's verdict file gives no verdict, or the verdict. The agent
// writes this file, so an unsafe one is no verdict either.
function readVerdict(file, names) {
    let text;
    try { text = privateFile(file); }
    catch (error) {
        if (error.code === "ENOENT") return { ok: false, problem: "is missing" };
        if (error instanceof files.Refusal || error.code === "ELOOP") return { ok: false, problem: "is unsafe to read" };
        return { ok: false, problem: "could not be read (" + (error.code || error.name) + ")" };
    }
    const parsed = judge.parseVerdict(text, names);
    if (parsed.ok) return parsed;
    const line = /^line=(\d+)$/.exec(parsed.error);
    return { ok: false, problem: line ? "is malformed at line " + line[1] : parsed.error === "control-character" ? "holds a control character" : "does not match its flags" };
}
async function unavailableCustom() {
    const answer = await ui("unavailable", "The custom AUR command does not support the package review.");
    if (answer.cancelled) return answer.status;
    if (answer.value === "Yes") return 0;
    // Updates reads a declined= refusal as the owner's own No.
    if (answer.value === "No") refuse("declined=review-unavailable", undefined, 1, "The AUR packages were not updated.");
    refuse("review=choice-invalid");
}
// This process as polkit names a subject: pid, start time and uid. The
// start time is /proc/<pid>/stat's field 22, which polkit's
// polkit_unix_process_get_start_time reads too, so a reused pid differs.
function processSubject() {
    const fields = fs.readFileSync("/proc/self/stat", "utf8").replace(/^.*\) /s, "").split(" ");
    return process.pid + "," + fields[19] + "," + process.getuid();
}
// The account discovery, loaded on the review's path alone: the other
// verbs that load this file, such as self.js's customMode and orphan-info,
// read no account.
let accounts = null;
function accountOwners() {
    return accounts ||= { rule: load(path.join(repo, "shell/Commons/AccountDirectories.js")), folders: require("./account-folders.js").accountFolders };
}
// The harness itself follows a linked account folder, so discovery does
// too; it reads no sign-in.
function discoveredFolders() {
    const h = home(), { rule: accountRule, folders: accountFolders } = accountOwners();
    return accountFolders({ home: h, config: process.env.XDG_CONFIG_HOME || path.join(h, ".config"),
        data: process.env.XDG_DATA_HOME || path.join(h, ".local/share"), env: accountRule.accountVariables(name => process.env[name]), followLinks: true });
}
// The environment AGENT starts with on ACCOUNT, from ENV: unchanged
// without an account, else without the variables its harness ranks above
// a chosen folder's sign-in, or only its strays on automatic, and with the
// harness's account variable naming the folder. Its default folder takes the variable unset: Claude Code keeps a
// default account's .claude.json, which holds its account details, in the
// home folder, and moves it under CLAUDE_CONFIG_DIR when the variable is set
// (code.claude.com/docs/en/claude-directory).
function agentEnvironment(agent, account, env) {
    if (account.state !== "account") return env;
    const row = accountOwners().rule.harness(agent), out = { ...env };
    for (const name of (account.chosen ? row.outranks : row.strays) || []) delete out[name];
    if (account.source === "default") delete out[row.variable];
    else out[row.variable] = account.directory;
    return out;
}
// As in Jarvis, the harness alone opens its login store. Bound each local
// status read; it can report identity, which never enters logs or results.
function folderStatus(directory) {
    try {
        return fs.statSync(directory, { throwIfNoEntry: false })?.isDirectory() ? "present" : "missing";
    } catch (error) {
        if (error.code === "ENOTDIR") return "missing";
        if (!error.code) throw error;
        return "unreadable";
    }
}
async function accountStatus(plan, account, deadline) {
    const rule = accountOwners().rule, row = rule.harness(plan.agent);
    // A saved command can name a different store or a local model. The
    // vendor's bare status call cannot establish that command's sign-in.
    if (plan.state !== "agent" || !row?.statusCommand) return { kind: "unchecked" };
    if (account.state === "missing") return { kind: "missing" };
    if (account.state !== "account") return { kind: "unchecked" };
    const env = agentEnvironment(plan.agent, account, process.env);
    // Automatic can name a gateway or cloud provider through the environment
    // instead of a folder sign-in. A local status read cannot rule it out.
    if (!account.chosen && row.outranks?.some(name => env[name])) return { kind: "unchecked" };
    if (plan.agent === "codex") {
        const folder = folderStatus(account.directory);
        if (folder === "missing") return { kind: "missing" };
        if (folder === "unreadable") return { kind: "unavailable", reason: "folder-unreadable" };
    }
    const command = commandFile(row.statusCommand[0]), remaining = Math.ceil(deadline - performance.now());
    if (command === null) return { kind: "unavailable", reason: "command-missing" };
    if (remaining <= 0) return { kind: "unavailable", reason: "command-timeout" };
    const result = await runOwnedQuery([command, ...row.statusCommand.slice(1)], remaining, {
        cwd: home(), env, maxBytes: 64 * 1024,
        own(child, stop) {
            const slot = ownForeground(child, stop);
            return () => { releaseForeground(slot); return slot.interrupted; };
        }
    });
    try {
        // A deadline can kill the group owner before it handles TERM.
        // Only a signal recorded on the review owner cancels the review.
        if (result.interrupted) return { kind: "cancelled", status: 128 + os.constants.signals[result.interrupted] };
        const { kind, reason } = rule.loginStatus(plan.agent, result);
        return { kind, reason };
    }
    finally { result.stdout?.fill(0); result.stderr?.fill(0); }
}
// How long one scan of the accounts' sign-ins may take, Jarvis's bound for
// one command, so a list of stale folders cannot stall the update.
const ACCOUNT_SCAN_MS = 5000;
// The accounts of AGENTS, in that order, whose harness reports them signed
// in, among the folders discovery lists and outside TRIED, or only the
// first with FIRST:
//   { kind: "accounts", found, reason }  each { plan, account }
//   { kind: "none" } or { kind: "unavailable", reason }  no such account,
//                                        after a complete or a partial scan
//   { kind: "cancelled", status }
// REASON names what a partial scan could not read; such an account is
// never reported signed in.
async function signedInAccounts({ folders, partial }, agents, tried, deadline, first) {
    const found = [];
    let reason = partial;
    for (const agent of agents) {
        const plan = judge.reviewPlan({ agent }, foundAgents({}));
        if (plan.state !== "agent") continue;
        for (const folder of folders) {
            if (folder.provider !== agent || tried.some(entry => entry.agent === agent && entry.directory === folder.directory)) continue;
            const state = folderStatus(folder.directory);
            if (state === "unreadable") reason ||= "folder-unreadable";
            if (state !== "present") continue;
            const account = judge.reviewAccount(agent, folder.directory, folders);
            const status = await accountStatus(plan, account, deadline);
            if (status.kind === "cancelled") return status;
            if (status.kind === "signed-in") found.push({ plan, account });
            if (first && found.length) return { kind: "accounts", found, reason };
            if (status.kind === "unavailable") reason ||= status.reason;
        }
    }
    return found.length ? { kind: "accounts", found, reason } : reason ? { kind: "unavailable", reason } : { kind: "none" };
}
// What the owner can review with after an attempt failed, each { label,
// plan, directory }: the signed-in accounts of the agents in TRIED, then
// each installed agent not in it, whose directory is "" for automatic.
// { cancelled } when a signal ended the scan.
async function reviewOffers(tried) {
    const wasTried = row => tried.some(entry => entry.agent === row.id);
    const installed = judge.REVIEW_AGENTS.filter(row => available(row.id));
    const scan = await signedInAccounts(discoveredFolders(), installed.filter(wasTried).map(row => row.id), tried, performance.now() + ACCOUNT_SCAN_MS, false);
    if (scan.kind === "cancelled") return { cancelled: true, status: scan.status };
    if (scan.reason) accountsUnread(scan.reason);
    const accounts = (scan.found || []).filter(({ account }) => printable(account.directory))
        .map(({ plan, account }) => ({ label: "Use " + accountLabel(plan, account), plan, directory: account.directory }));
    return { offers: accounts.concat(installed.filter(row => !wasTried(row))
        .map(row => ({ label: "Use " + row.label, plan: judge.reviewPlan({ agent: row.id }, foundAgents({})), directory: "" }))) };
}
// Why a sign-in could not be read, by the reason of an unavailable status or
// a partial discovery, in words that finish a sentence.
const UNREAD_CAUSES = {
    "command-timeout": "a sign-in check timed out",
    "entry-limit": "account discovery reached its limit",
    "parent-unreadable": "an account search folder could not be read",
    "folder-unreadable": "an account folder could not be read",
    "command-missing": "a sign-in check command was not found",
    "command-failed": "a sign-in check failed",
    "status-reply": "a sign-in check returned an unreadable reply",
    "status-identity": "a sign-in check returned unreadable account information"
};
function signedOutSentence(plan, account) { return plan.label + " is not signed in on the account in " + shownFolder(account.directory) + "."; }
function accountsUnread(reason) { process.stderr.write("vgshell: review-diagnostic: account-verification=" + reason + "\n"); }
function accountLabel(plan, account) { return plan.label + " account " + shownFolder(account.directory); }
// Whether a folder's name can be shown: a control character in it would act
// on the terminal.
function printable(text) { return !/[\u0000-\u001f\u007f-\u009f]/.test(text); }
// Whether signing in to ACCOUNT can help its review run, given STATUS,
// accountStatus' answer: never where VGS cannot tell the sign-in, as for a
// saved command or a cloud provider, nor in a folder that is gone. Codex
// makes its default folder as it signs in, and refuses any other missing one
// (codex-rs/utils/home-dir/src/lib.rs, rust-v0.180.0).
function signInHelps(account, status) {
    return account.state === "account" && status.kind !== "unchecked" && (status.kind !== "missing" || account.source === "default");
}
// Run the agent's own sign-in on ACCOUNT in this window, outside its
// recorder, as the review starts the agent: { well, login }, whether it
// ended well and accountStatus' answer after it, or { cancelled, status }
// when a signal reached this process. pkg-review.sh gives the sign-in its
// own Ctrl-C, so leaving it is only a sign-in that did not work. One that
// did not can still have ended the account's earlier sign-in: Codex clears
// that first (codex-rs/cli/src/login.rs, rust-v0.180.0).
async function signIn(plan, account) {
    dropReviewAuthorizations();
    const ended = await interactive([commandFile("bash"), path.join(__dirname, "pkg-review.sh"), "unrecorded",
        process.execPath, "-e", "require(process.argv[1]).signInHere(...process.argv.slice(2))", __filename, plan.agent, JSON.stringify(account)]);
    if (ended.interrupted) return { cancelled: true, status: 128 + os.constants.signals[ended.interrupted] };
    const status = await accountStatus(plan, account, performance.now() + ACCOUNT_SCAN_MS);
    if (status.kind === "cancelled") return { cancelled: true, status: status.status };
    if (status.kind === "unavailable") accountsUnread(status.reason);
    return { well: !ended.error && ended.status === 0, login: status };
}
// signIn's own process, on the terminal vgs_tui_unrecorded gives it. That
// can be another terminal than the review's, and sudo keeps an authorization
// per terminal, so this one's is ended too.
async function signInHere(agent, account) {
    const row = judge.reviewAgentRow(agent);
    let ended = { status: 1 };
    try {
        dropReviewAuthorizations();
        ended = await interactive([commandFile("bash"), path.join(__dirname, "pkg-review.sh"), "sign-in", signInLabel(row), ...row.signIn],
            { env: agentEnvironment(agent, JSON.parse(account), process.env) });
    } catch (error) { process.stderr.write(error.message + "\n"); }
    process.exitCode = ended.error || ended.signal ? 1 : ended.status;
}
const SIGN_IN_REPLACES = "Signing in again replaces the present sign-in. If you stop before it finishes, the account can be left signed out.";
function signInLabel(row) { return "Sign in to " + row.label; }
// Offer to save ACCOUNT, which the owner chose and the review just ran on,
// in the review settings read as SNAPSHOT, unless they already choose it,
// as after a sign-in to it. settingsWrite refuses when they changed since;
// the review goes on either way.
async function offerSave(snapshot, plan, account) {
    let settings = snapshot.settings;
    const ownAgent = judge.reviewPlan(settings, foundAgents(settings)).agent === plan.agent;
    if (ownAgent && judge.reviewAccount(plan.agent, settings.account || "", discoveredFolders().folders).directory === account.directory) return {};
    const answer = await ui("save-account", accountLabel(plan, account));
    if (answer.cancelled || answer.value !== "Yes") return answer;
    if (!ownAgent) settings = judge.reviewChange(settings, "agent", plan.agent);
    try { settingsWrite(snapshot, judge.reviewChange(settings, "account", account.directory)); }
    catch (error) {
        if (!(error instanceof files.Refusal)) throw error;
        process.stderr.write("vgshell: review-diagnostic: " + error.first + "\n");
        return ui("messages", "Account not saved", "VGS could not save this account. Set it in the review settings.");
    }
    return answer;
}
// The review settings' account offers for SETTINGS' agent, the one the
// review would start: each { directory, shown } discovery lists for it.
function accountChoices(settings) {
    const plan = judge.reviewPlan(settings, foundAgents(settings));
    return plan.agent === null ? [] : discoveredFolders().folders.filter(folder => folder.provider === plan.agent)
        .map(folder => ({ directory: folder.directory, shown: shownFolder(folder.directory) }));
}
// How the review would read SETTINGS' saved account, for the editor's
// summary: "chosen" or "missing" with that folder as shown, or
// "automatic", also for a folder another agent's discovery lists, which
// PackageReview.reviewAccount leaves this agent automatic for.
function savedAccount(settings) {
    const saved = settings.account || "";
    if (saved === "") return { state: "automatic" };
    const plan = judge.reviewPlan(settings, foundAgents(settings));
    const account = judge.reviewAccount(plan.agent, saved, discoveredFolders().folders);
    if (account.state === "missing") return { state: "missing", shown: shownFolder(saved) };
    return account.state === "account" && account.directory === saved ? { state: "chosen", shown: shownFolder(saved) } : { state: "automatic" };
}
// A folder as the owner reads it: under the home folder, from ~.
function shownFolder(dir) {
    const h = home();
    return dir === h ? "~" : dir.startsWith(h + "/") ? "~" + dir.slice(h.length) : dir;
}
// The one sentence for an agent that gave no verdict: why, on which
// account, and the next step. KIND is "unrun", the agent could not run or
// ended with a failed status, or "no-verdict", an exit 0 with no verdict. A
// shipped agent that is signed out ends with a failed status, so its sign-in
// is no cause of the second. A saved command can be an interactive agent the
// owner quits after its sign-in fails, which ends that way too.
function failureSentence(plan, account, kind) {
    if (plan.state === "agent" && kind === "no-verdict")
        return plan.label + " ran on the account in " + shownFolder(account.directory) + " but gave no verdict VGS can use. Choose another account or agent in the review settings.";
    const what = kind === "unrun" ? " could not run" : " gave no review verdict";
    if (account.state === "none") return plan.label + what + ". Check the review command in the review settings.";
    if (account.directory === null) return plan.label + " has no account VGS can find. Choose an account in the review settings.";
    const on = what + " on the account in " + shownFolder(account.directory);
    return kind === "unrun" ? plan.label + on + ". Sign in to it, or choose another account in the review settings."
        : plan.label + on + ". Check that you are signed in to it, or choose another account in the review settings.";
}
// The sentence when no review agent is left to offer.
const NO_AGENT = "No review agent could run.";
// The signals that stop a review: Ctrl-C, a hangup and TERM. Any other that
// ends an agent, such as the out-of-memory killer's or its own crash's, is a
// run that failed.
const STOP_SIGNALS = ["SIGINT", "SIGHUP", "SIGTERM"];
// The status of an agent ENDED, interactive's answer, that a stop signal
// ended, this process recorded, or the agent handled and then reported as 128
// plus its number; null for any other end.
function stoppedStatus(ended) {
    const signal = ended.interrupted || ended.signal, statuses = STOP_SIGNALS.map(name => 128 + os.constants.signals[name]);
    const status = signal ? 128 + os.constants.signals[signal] : ended.status;
    return ended.interrupted || statuses.includes(status) ? status : null;
}
// A prior paru step can leave an authorization this user's later
// processes reuse. Neither the status probe nor the reviewer runs while
// one is live. A failed drop passes only when its check finds none held.
function dropReviewAuthorizations() {
    for (const elevator of managers.ELEVATORS) {
        const drop = managers.CREDENTIAL_DROPS[elevator];
        if (drop === null || !onPath(elevator) || !onPath(drop.argv[0])) continue;
        const dropped = query([commandFile(drop.argv[0]), ...drop.argv.slice(1)]);
        const ran = result => !result.error && !result.signal;
        if (ran(dropped) && dropped.status === 0) continue;
        let failed = dropped, step = "drop";
        if (ran(dropped) && drop.unended !== null && dropped.stderr.startsWith(drop.unended.stderr)) {
            const check = drop.unended.check.map(word => word === "{process}" ? processSubject() : word);
            failed = query([commandFile(check[0]), ...check.slice(1)]);
            step = "check";
            if (ran(failed) && drop.unended.unheld.includes(failed.status)) continue;
        }
        throw new Error("VGS could not end the saved " + elevator + " authorization before the review.", { cause: step + "=" + (failed.error ? "unstarted error=" + failed.error.code
            : "status=" + (failed.status ?? failed.signal) + (failed.stderr.trim() ? " " + failed.stderr.trim().replace(/\s+/g, " ") : "")) });
    }
}
// { cancelled, status }, { verdict } or { failure, unrun },
// failureSentence's sentence and whether the agent could not run. The agent
// starts with the one variable of its ACCOUNT's harness set to that folder,
// beside the user's own environment. A shipped command asks nothing, so its
// output is held and only agentMessages' lines are shown; a saved one may
// be interactive and keeps the terminal. Shown messages say why a run
// failed, so the log line stands in only without them. The exit status is
// judged before the verdict, so a run that failed gives none.
async function agentAttempt(run, pristine, plan, names, account, automatic = false) {
    const diagnostic = fields => process.stderr.write("vgshell: review-diagnostic: agent=" + (plan.agent || "command") + " " + fields + "\n");
    if (account.state === "missing") {
        diagnostic("account=missing");
        return { failure: failureSentence(plan, account, "unrun"), unrun: true };
    }
    const evidence = fs.mkdtempSync(path.join(workRoot(true), "evidence-"));
    const held = plan.state === "agent" ? ["stdout", "stderr"].map(name => path.join(run, path.basename(evidence) + "." + name)) : [];
    const streams = held.map(file => fs.openSync(file, "wx", 0o600));
    try {
        fs.cpSync(pristine, evidence, { recursive: true });
        const prompt = fs.readFileSync(path.join(__dirname, "review/third-party.md"), "utf8").replaceAll("{review_dir}", evidence);
        const launch = judge.reviewCommand(plan, { home: agentHome(), evidence });
        const env = agentEnvironment(plan.agent, account, process.env);
        if (!automatic) {
            const shown = await ui("show", "Reviewing AUR build files as your user" + (account.state === "account" ? ", on the account in " + shownFolder(account.directory) : ""), ...launch.argv);
            if (shown.cancelled) return shown;
        }
        const ended = await interactive([...launch.argv, prompt + launch.promptEnd], { cwd: launch.cwd, env, streams: held.length ? streams : undefined });
        const stopped = stoppedStatus(ended);
        if (stopped !== null) return { cancelled: true, status: stopped };
        const unrun = Boolean(ended.error) || ended.status !== 0;
        const verdict = unrun ? null : readVerdict(path.join(evidence, "verdict"), names);
        const messages = held.length ? judge.agentMessages(plan.agent, ...held.map(file => fs.readFileSync(file, "utf8")), !verdict?.ok) : [];
        if (!automatic && messages.length) {
            const told = await ui("messages", "Messages from " + plan.label, messages.join("\n"));
            if (told.cancelled) return told;
        }
        if (verdict?.ok) return { verdict };
        if (!unrun || !messages.length) diagnostic(unrun ? "status=" + (ended.error ? "unstarted error=" + ended.error : ended.status ?? ended.signal) : "verdict=" + JSON.stringify(verdict.problem));
        return { failure: failureSentence(plan, account, unrun ? "unrun" : "no-verdict"), unrun, ...(automatic ? { problem: verdict?.problem || messages.join(" ") } : {}) };
    } finally {
        fs.rmSync(evidence, { recursive: true, force: true });
        for (const stream of streams) fs.closeSync(stream);
        for (const file of held) fs.rmSync(file, { force: true });
    }
}
// One flagged package's result line: its review SENTENCES, the pending
// packages skipped with it and the dependencies only skipped packages need.
function skipSentence(name, sentences, dependents, needed) {
    const alongside = dependents.length ? " " + dependents.join(", ") + (dependents.length === 1 ? " was" : " were") + " skipped with it." : "";
    const only = needed.length ? " " + needed.join(", ") + ", needed only by skipped packages, " + (needed.length === 1 ? "was" : "were") + " skipped too." : "";
    return name + " skipped. " + sentences.map(sentence => sentence.replace(/[.!?]*$/, ".")).join(" ") + alongside + only;
}
// NAMES as one plain list: a, b and c.
function listed(names) {
    return names.length > 1 ? names.slice(0, -1).join(", ") + " and " + names.at(-1) : names[0];
}
async function reviewFiles(run, view, config, bootstrapClone = null) {
    reviewRun(run);
    if (process.env.VGS_TUI_SUDO_SESSION && fs.existsSync("/proc/" + process.env.VGS_TUI_SUDO_SESSION))
        refuse("review=active-password-session");
    const previousUmask = process.umask(0o077);
    // This invocation's pristine source is never inside an agent write root.
    // A failed agent may change its copy; a fallback gets these bytes again.
    const pristine = fs.mkdtempSync(path.join(run, "snapshot-"));
    try {
        const bases = copyView(view, pristine, bootstrapClone ? ["paru", bootstrapClone] : null);
        writeJson(path.join(run, "view.json"), bases.map(base => ({ base: base.base, tree: base.tree, names: base.names, clone: base.clone })));
        const track = built => writeJson(path.join(run, "tracking.json"), built.map(base => develBase(base.fields)).filter(base => base !== null));
        track(bases);
        // The build guard builds only accepted base/tree pairs, so a
        // VGS-published base, which takes no review, is accepted here. A
        // decision this run already holds stands: a test-skipping retry's
        // view asks nothing again for a tree it skipped or accepted.
        const store = readJson(path.join(run, "verdicts.json"));
        const key = base => base.base + ":" + base.tree;
        for (const base of bases)
            if (base.published && !Object.hasOwn(store, key(base))) store[key(base)] = { decision: "accepted", names: base.names, published: true };
        writeJson(path.join(run, "verdicts.json"), store);
        const pending = bases.filter(base => !Object.hasOwn(store, key(base)));
        if (!pending.length) return 0;
        const names = pending.flatMap(base => base.names);
        const deterministic = recipeEvidence(pending, config, pristine);
        const snapshot = settingsRead(), settings = snapshot.settings;
        const initial = judge.initialChoice(settings, foundAgents(settings));
        let answer = !initial.ask ? { value: initial.action === "review" ? "Review" : "Install without review" }
            : await ui("offer", initial.action === "review" ? "Review" : "Install without review", "AUR packages: " + names.join(", "));
        if (answer.cancelled) return cancelled(run, answer.status);
        if (answer.value === "Install without review") {
            for (const base of pending) store[key(base)] = { decision: "accepted", names: base.names, reviewed: false };
            writeJson(path.join(run, "verdicts.json"), store);
            return 0;
        }
        if (answer.value !== "Review") refuse("review=choice-invalid");
        let plan = judge.reviewPlan(settings, foundAgents(settings));
        let saved = settings.account || "";
        let verdict = null;
        // Each { agent, directory } this review already tried, never offered
        // again until a sign-in to it worked, and what the owner chose after
        // a failure: null, an "agent" or an "account". A choice never moves
        // to another agent, nor an account to another account.
        const tried = [];
        let picked = null;
        for (;;) {
            // SIGNINTO is the account a sign-in is offered for, and LOGIN the
            // last known kind of its sign-in, as accountStatus names it.
            let failure, account = null, signInTo = null, login = null, noSignedIn = false;
            if (["agent", "command"].includes(plan.state)) {
                const discovery = discoveredFolders();
                account = judge.reviewAccount(plan.agent, saved, discovery.folders);
                dropReviewAuthorizations();
                const deadline = performance.now() + ACCOUNT_SCAN_MS;
                const status = await accountStatus(plan, account, deadline);
                if (status.kind === "cancelled") return cancelled(run, status.status);
                const agents = [plan.agent, ...(picked === null ? judge.REVIEW_AGENTS.map(row => row.id).filter(id => id !== plan.agent) : [])];
                const current = { agent: plan.agent, directory: account.directory };
                const fallback = !["found", "missing"].includes(status.kind) ? { kind: "unchecked" } : picked === "account" ? { kind: "none" }
                    : await signedInAccounts(discovery, agents, [...tried, current], deadline, true);
                if (fallback.kind === "cancelled") return cancelled(run, fallback.status);
                const unavailable = [status, fallback].find(result => result.kind === "unavailable");
                if (unavailable) accountsUnread(unavailable.reason);
                const moved = fallback.kind === "accounts";
                if (moved) {
                    tried.push(current);
                    ({ plan, account } = fallback.found[0]);
                }
                login = moved ? "signed-in" : status.kind;
                if (signInHelps(account, { kind: login })) signInTo = account;
                if (status.kind === "found" && fallback.kind === "unavailable") {
                    noSignedIn = true;
                    failure = "Review account verification was unavailable: " + UNREAD_CAUSES[fallback.reason] + ".";
                } else if (status.kind === "found" && !moved) {
                    noSignedIn = true;
                    failure = signedOutSentence(plan, account);
                } else if (status.kind === "missing" && !moved) {
                    account = { ...account, state: "missing" };
                }
                if (!noSignedIn) {
                    const attempt = await agentAttempt(run, pristine, plan, names, account);
                    if (attempt.cancelled) return cancelled(run, attempt.status);
                    if (attempt.verdict) {
                        if (fallback.kind === "accounts") resultLine("Review switched to " + plan.label + " on the signed-in account in " + shownFolder(account.directory) + ".");
                        // An account belongs to a shipped agent; a saved
                        // custom command would keep running in its place.
                        if (picked === "account" && judge.commandWords(settings.command || "").length === 0) {
                            const kept = await offerSave(snapshot, plan, account);
                            if (kept.cancelled) return cancelled(run, kept.status);
                        }
                        verdict = attempt.verdict;
                        break;
                    }
                    failure = attempt.failure;
                    if (!attempt.unrun) signInTo = null;
                }
            } else failure = plan.state === "missing" ? plan.label + " is not installed." : "No review agent is installed.";
            if (plan.agent !== null) tried.push({ agent: plan.agent, directory: account?.directory ?? null });
            // The first scan covered every agent and found no sign-in.
            const { offers, ...stopped } = noSignedIn && picked === null ? { offers: [] } : await reviewOffers(tried);
            if (stopped.cancelled) return cancelled(run, stopped.status);
            let exhausted;
            for (;;) {
                const none = offers.length === 0 && plan.state !== "none" ? NO_AGENT : "";
                exhausted = noSignedIn ? "" : none;
                // The first row is the best next step: signing in when the
                // account is signed out, else another account or agent. A
                // sign-in that can end one the account has now is never the
                // selected row, and the menu says what it does.
                const choices = offers.map(offer => offer.label);
                if (signInTo !== null) choices.splice(login === "found" ? 0 : choices.length, 0, signInLabel(plan));
                const replaces = signInTo !== null && !["found", "missing"].includes(login);
                answer = await ui("agent-failed", failure, exhausted, replaces ? SIGN_IN_REPLACES : "",
                    choices.length > (replaces ? 1 : 0) ? choices[0] : "Skip AUR packages", ...choices);
                if (answer.cancelled) return cancelled(run, answer.status);
                if (signInTo === null || answer.value !== signInLabel(plan)) break;
                const ended = await signIn(plan, signInTo);
                if (ended.cancelled) return cancelled(run, ended.status);
                // One that ended badly still worked on an account that was
                // signed out before it.
                if (ended.login.kind !== "signed-in" || (!ended.well && login !== "found")) {
                    login = ended.login.kind;
                    if (login === "found") failure = signedOutSentence(plan, signInTo);
                    if (login === "unavailable") failure = "VGS could not confirm the sign-in to " + plan.label + " on the account in " + shownFolder(signInTo.directory) + ": " + UNREAD_CAUSES[ended.login.reason] + ".";
                    continue;
                }
                // The agent stays tried, and its account does not.
                for (const entry of tried) if (entry.agent === plan.agent && entry.directory === signInTo.directory) entry.directory = null;
                offers.unshift({ label: "Use " + accountLabel(plan, signInTo), plan, directory: signInTo.directory });
                failure = plan.label + " is signed in on the account in " + shownFolder(signInTo.directory) + ". The AUR packages are not reviewed yet.";
                signInTo = null;
            }
            const offer = offers.find(offer => offer.label.trim() === answer.value);
            if (offer !== undefined) {
                plan = offer.plan;
                saved = offer.directory;
                picked = saved === "" ? "agent" : "account";
                continue;
            }
            if (answer.value === "Install without review") break;
            if (answer.value !== "Skip AUR packages") refuse("review=choice-invalid");
            // A line of its own: failureLines cuts one line at FAILURE_LINE_MAX.
            return outcome(run, { kind: "skipped", sentence: (exhausted || failure) + "\nYou chose to skip the AUR packages." });
        }
        // One plain sentence per flag: the install-script check's own, or
        // the agent's concern after its package name, with no spelled-out
        // terminal colour code.
        const concerns = new Map();
        for (const flag of [...(verdict?.flags || []), ...deterministic]) {
            const sentence = judge.failureLines(flag.sentence || flag.name + ": " + flag.concern.replace(/\\(?:e|033|x1b|u001b)\[[0-9;]*[A-Za-z]/gi, "")).join(" ");
            concerns.set(flag.name, [...(concerns.get(flag.name) || []), sentence]);
        }
        let skipped = [], results = [];
        if (concerns.size) {
            const flagged = [...concerns.keys()];
            answer = await ui("flagged", flagged.join(", "), [...concerns.values()].map(sentences => sentences.join(" ")).join("\n"));
            if (answer.cancelled) return cancelled(run, answer.status);
            if (answer.value === "Stop") return outcome(run, { kind: "skipped", sentence: STOPPED });
            if (answer.value === "Skip " + flagged.join(", ")) {
                const dependents = skipDependents(bases, flagged);
                skipped = skipNeeded(bases, dependents, namedPackages(run));
                // Each flagged package's line names the dependencies its own
                // skipped packages reach among those only skipped ones need.
                const neededBases = bases.filter(base => base.names.some(n => skipped.includes(n) && !dependents.includes(n)));
                results = flagged.map(name => {
                    const own = skipDependents(bases, [name]), reached = bases.filter(base => base.names.some(n => own.includes(n)));
                    for (let i = 0; i < reached.length; i++)
                        for (const base of neededBases) if (!reached.includes(base) && needs(reached[i], base)) reached.push(base);
                    return skipSentence(name, concerns.get(name), own.filter(other => other !== name), neededBases.filter(base => reached.includes(base)).flatMap(base => base.names));
                });
            } else if (answer.value !== "Install anyway") refuse("review=choice-invalid");
        } else if (verdict !== null) {
            const shown = await ui("result", "No concerns found: " + names.join(", ") + ".");
            if (shown.cancelled) return cancelled(run, shown.status);
        }
        // A skipped dependent is skipped whatever its own decision, a
        // VGS-published base's included.
        const isSkipped = base => base.names.some(name => skipped.includes(name));
        for (const base of pending) store[key(base)] = { decision: isSkipped(base) ? "skipped" : "accepted", names: base.names, verdict };
        for (const base of bases) if (isSkipped(base)) store[key(base)] = { ...store[key(base)], decision: "skipped" };
        writeJson(path.join(run, "verdicts.json"), store);
        if (skipped.length) {
            track(bases.filter(base => !isSkipped(base)));
            const shown = await ui("result", "Packages skipped after the review: " + skipped.join(", ") + ".");
            if (shown.cancelled) return cancelled(run, shown.status);
            // REVISIT(D155): under Chroot, paru 2.2.0 runs makechrootpkg -ofA,
            // a base's source download, pkgver() and prepare(), before its
            // first makepkg call (install.rs:547-549, :577), so the guard
            // comes too late; the skip ends the step and builds nothing. An
            // unread setting counts as Chroot. The table's reviewed steps
            // carry no --chroot, so paru.conf decides; the adapter reads only
            // a file's name, so "paru" stands for the binary. The helper
            // bootstrap builds with makepkg alone and builds nothing skipped.
            const chroot = bootstrapClone === null ? helperConfig("paru") : { answer: { chroot: false } };
            if (chroot.answer?.chroot !== false) {
                const unread = chroot.answer === null || chroot.answer.chroot === null;
                if (unread) process.stderr.write("vgshell: review-diagnostic: chroot=unread " + (chroot.cause || "chroot=null") + "\n");
                const why = unread ? "VGS could not read paru's Chroot setting, so it could not leave out " : "Paru builds in a chroot, where VGS cannot leave out ";
                const wait = bases.some(base => !isSkipped(base)) ? " The other AUR updates wait for the next run." : "";
                return outcome(run, { kind: "skip-packages", skipped, results, stopped: true, sentence: results.join(" ") + "\n" + why + listed(skipped) + ", so no AUR package was built." + wait });
            }
            // paru asks Accept changes once and builds; the build guard
            // refuses each skipped base, and paru builds and installs the rest.
            outcome(run, { kind: "skip-packages", skipped, results, sentence: results.join(" ") });
        }
        return 0;
    } catch (error) {
        if (error instanceof files.Refusal) throw error;
        // The sentence is the owner's; the keyed line keeps the failure's
        // own class for the log, never on the result list.
        const own = /^(?:The |An |Paru |VGS )/.test(error.message);
        const detail = own ? error.cause : error.code ? "error=" + error.code + (error.syscall ? " op=" + error.syscall : "") + (error.path ? " path=" + error.path : "") : "error=" + error.name;
        if (detail !== undefined) process.stderr.write("vgshell: review-diagnostic: " + detail + "\n");
        return outcome(run, { kind: "unavailable", sentence: "AUR packages skipped: " + (own ? error.message : "VGS could not prepare the AUR build files for this review.") });
    } finally {
        fs.rmSync(pristine, { recursive: true, force: true });
        process.umask(previousUmask);
    }
}
// Only VGS-published targets may take this shortcut. The full read-only
// resolver order includes make/check dependencies before any clone is built.
// { pending, covered }: pending the package names the step builds as VGS
// holds them, NAMES or an upgrade's pending list from the helper's own
// check, null when that list could not be read; covered those names, or
// null when the review stays.
function helperReviewCovered(action, names, ignored, config, binary) {
    const unread = { pending: null, covered: null };
    let targets = names;
    if (action === "upgrade") {
        const check = managers.checkFor("aur", binary).check;
        if (!check) return unread;
        const command = check.argv.slice();
        if (config) command.splice(1, 0, "--config", config);
        const read = query(command);
        if (read.error || read.signal) return unread;
        const result = managers.checkOutcome(check, read.status, read.stdout, read.stderr);
        if (result.error) return unread;
        targets = result.packages.map(pkg => pkg.name).filter(name => !ignored.includes(name));
    }
    const pending = targets.map(name => name.split("/").pop());
    const published = publishedPackages();
    if (published.names === null || !targets.length || targets.some(name => judge.publisher(name.split("/").pop(), true, published.names) !== "vgs"))
        return { pending, covered: null };
    const command = [binary, ...(config ? ["--config", config] : []), "-Po", "--", ...targets];
    const read = query(command);
    if (read.error || read.signal || read.status !== 0 || read.stderr) return { pending, covered: null };
    const order = managers.parseBuildOrder(read.stdout);
    const covered = order.ok && order.packages.some(pkg => pkg.origin === "AUR")
        && order.packages.filter(pkg => pkg.origin === "AUR").every(pkg => judge.publisher(pkg.name, true, published.names) === "vgs");
    return { pending, covered: covered ? pending : null };
}
// paru 2.2.0 install.rs:1699 puts FileManagerFlags before the view, so
// the launcher's call carries them as extra words after --.
function refuseFileManagerFlags(run) {
    reviewRun(run);
    outcome(run, { kind: "failed", sentence: "The FileManagerFlags setting in paru.conf adds options the AUR review cannot take. Remove it from paru.conf to review AUR packages." });
    refuse("review-files=file-manager-flags");
}
// Paru invokes FileManager and Makepkg each as one executable, then
// appends its own words. The launcher NAME in RUN encodes WORDS, the
// owner verb and its arguments, as data; foreign FileManagerFlags remain
// extra arguments after --, which review-files refuses.
function launcher(run, name, words) {
    const file = path.join(run, name);
    const endpoint = path.join(repo, "bin/vgshell-pkg");
    fs.writeFileSync(file, "#!" + process.execPath + "\nprocess.argv = " + JSON.stringify([process.execPath, endpoint, ...words]) + ".concat(process.argv.slice(2));\nrequire(" + JSON.stringify(endpoint) + ");\n", { mode: 0o700, flag: "wx" });
    return file;
}
// The build guard's record of each makepkg call paru makes in a reviewed
// step, one JSON line each, in RUN: a refusal with its cause, or a call it
// let through, written when it starts and again with its result.
function guardRecord(run, record) {
    fs.appendFileSync(path.join(run, "builds.jsonl"), JSON.stringify(record) + "\n", { mode: 0o600 });
}
function guardRecords(run) {
    try { return privateFile(path.join(run, "builds.jsonl")).split("\n").filter(Boolean).map(line => JSON.parse(line)); }
    catch (error) { if (error.code === "ENOENT") return []; throw error; }
}
// The bases of the last view paru handed RUN's review: { base, tree,
// names, clone }, clone the real path paru builds it in.
function viewBases(run) { return readJson(path.join(run, "view.json")); }

// The saved review command and the attended publisher exemption cannot
// authorize a background build. The only headless command with versioned
// evidence for the confinement flags is PackageReview's codex-cli 0.180.0.
function autoAgent() {
    const settings = settingsRead().settings;
    const plan = judge.reviewPlan(settings, foundAgents(settings));
    if (plan.state !== "agent") throw new Error(plan.state === "command" ? "Custom review commands need a terminal." : "The review agent is unavailable.");
    if (plan.agent !== "codex" || output([plan.agent, "--version"]).trim() !== "codex-cli 0.180.0")
        throw new Error("This version of " + plan.label + " is unavailable for Auto update.");
    const account = judge.reviewAccount(plan.agent, settings.account || "", discoveredFolders().folders);
    if (account.state !== "account") throw new Error("The review account is unavailable.");
    return { plan, account };
}

// paru 2.2.0 and 2.2.1 (f3448894 install.rs:1173–1190,1698–1709)
// run this fixed callback in the fetched clone. A nonzero exit stops the
// entire preparation before either repo_install or build_install_pkgbuilds.
async function autoHook(run) {
    reviewRun(run);
    const state = readJson(path.join(run, "auto.json"));
    const base = process.env.PKGBASE, clone = fs.realpathSync(process.cwd());
    const expected = state.order.filter(row => row.base === base);
    const names = expected.map(row => row.name);
    if (!managers.validName(base) || path.basename(clone) !== base || !process.env.VERSION ||
        !names.length || names.some(name => state.ignored.includes(name))) {
        writeJson(path.join(run, "rejected.json"), { reason: "The AUR build order changed." });
        return 1;
    }
    const pristine = fs.mkdtempSync(path.join(run, "snapshot-"));
    const store = readJson(path.join(run, "verdicts.json"));
    const record = { base, names, clone, tree: null, agent: null, verdict: "unavailable", concerns: [] };
    try {
        const [recipe] = copyView(null, pristine, [base, clone], true);
        record.names = recipe.names;
        record.tree = recipe.tree;
        if (!names.every(name => recipe.names.includes(name)) || recipe.names.some(name => state.ignored.includes(name)))
            throw new Error("The recipe's package names changed.");
        const key = base + ":" + recipe.tree;
        if (store[key]?.verdict === "clean" && store[key].clone === clone) return 0;
        const risks = recipeEvidence([recipe], state.config, pristine);
        dropReviewAuthorizations();
        const { plan, account } = autoAgent();
        record.agent = plan.agent;
        const answer = await agentAttempt(run, pristine, plan, recipe.names, account, true);
        record.verdict = answer.verdict?.verdict || "unavailable";
        record.concerns = [...risks.map(risk => risk.sentence), ...(answer.verdict?.flags || []).map(flag => flag.name + " " + flag.concern)]
            .map(text => judge.failureLines(text).join(" "));
        if (answer.cancelled) throw new Error("The review was interrupted.");
        if (!answer.verdict) throw new Error(answer.problem || answer.failure);
        if (record.concerns.length) throw new Error(record.concerns.join(" "));
        if (record.verdict !== "clean") throw new Error("The review did not give a clean verdict.");
        record.decision = "accepted";
        store[key] = record;
        writeJson(path.join(run, "verdicts.json"), store);
        writeJson(path.join(run, "view.json"), Object.values(store).filter(entry => entry.decision === "accepted"));
        const tracking = viewTracking(run);
        const devel = develBase(recipe.fields);
        if (devel !== null && !tracking.includes(devel)) writeJson(path.join(run, "tracking.json"), tracking.concat(devel));
        return 0;
    } catch (error) {
        record.reason = judge.failureLines(error.message).join(" ");
        record.decision = "skipped";
        store[base + ":" + record.tree] = record;
        writeJson(path.join(run, "verdicts.json"), store);
        writeJson(path.join(run, "rejected.json"), record);
        return 1;
    } finally {
        fs.rmSync(pristine, { recursive: true, force: true });
    }
}
// The tree of CLONE's HEAD commit, as pkg-review-copy.py reads the
// reviewed tree, with the same hardening: no inherited GIT_ variable, no
// system or global configuration, replacement object, hook or fsmonitor.
// { tree } or { cause }, git's failure as a key=value word.
function cloneTree(clone) {
    const git = commandFile("git");
    if (git === null) return { cause: "git=absent" };
    const env = Object.fromEntries(Object.entries(process.env).filter(([name]) => !name.startsWith("GIT_")));
    const read = cp.spawnSync(git, ["--no-replace-objects", "-C", clone, "-c", "core.fsmonitor=false", "-c", "core.hooksPath=/dev/null", "rev-parse", "--verify", "HEAD^{tree}"], {
        cwd: clone, encoding: "utf8", timeout: 30000, stdio: ["ignore", "pipe", "pipe"],
        env: { ...env, GIT_CONFIG_NOSYSTEM: "1", GIT_CONFIG_GLOBAL: "/dev/null", GIT_ALLOW_PROTOCOL: "", GIT_NO_LAZY_FETCH: "1" } });
    if (read.error) return { cause: "git-error=" + read.error.code };
    if (read.status !== 0) return { cause: read.status === null ? "git-signal=" + read.signal : "git-status=" + read.status };
    const tree = read.stdout.trim();
    return /^(?:[0-9a-f]{40}|[0-9a-f]{64})$/.test(tree) ? { tree } : { cause: "git-output=unreadable" };
}
// The packages one makepkg --packagelist names, name to version, as paru
// 2.2.0 parse_package_list reads each pkgname-pkgver-pkgrel-arch.pkgext
// line (install.rs:2155-2186); makepkg allows no hyphen in pkgver or
// pkgrel. null when a line does not read.
function packageList(text) {
    const packages = {};
    for (const line of text.trim().split("\n").filter(Boolean)) {
        const split = line.split("/").pop().split("-");
        if (split.length < 4) return null;
        packages[split.slice(0, -3).join("-")] = split.slice(-3, -1).join("-");
    }
    return Object.keys(packages).length ? packages : null;
}
// REVISIT(D155): paru lets a file manager drop bases from its build.
// Paru's Makepkg for a reviewed step. paru 2.2.0 runs it for each base it
// builds with that base's clone as the working folder (install.rs
// build_pkgbuild, parse_package_list), so the folder's name is the base.
// It runs makepkg with WORDS only for a base/tree pair RUN's review
// accepted, in a clone paru handed the review. Every other call refuses
// with its cause: name-invalid, outside-review (a folder the review never
// saw, such as a PKGBUILD repository's), tree-unreadable, not-reviewed or
// skipped. --packagelist's answer, which paru reads to install, is kept as
// the versions that base's build produces. Answers the exit status.
async function reviewBuild(run, words) {
    reviewRun(run);
    const clone = fs.realpathSync(process.cwd()), name = path.basename(clone);
    const base = managers.validName(name) ? name : null;
    let cause = null, tree = null, decision = null;
    if (base === null) cause = "name-invalid";
    else if (!reviewRunStorage(() => viewBases(run)).some(entry => entry.base === base && entry.clone === clone)) cause = "outside-review";
    else {
        const read = cloneTree(clone);
        if (read.tree === undefined) cause = "tree-unreadable " + read.cause;
        else {
            tree = read.tree;
            const entry = reviewRunStorage(() => readJson(path.join(run, "verdicts.json")))[base + ":" + tree];
            decision = typeof entry?.decision === "string" ? entry.decision : null;
            if (decision !== "accepted") cause = decision === "skipped" ? "skipped" : "not-reviewed";
            else if (fs.existsSync(path.join(run, "auto.json")) && (entry.verdict !== "clean" || entry.concerns.length ||
                words.some(word => ["--nocheck", "--skipinteg", "--skipchecksums", "--skippgpcheck", "--config", "-d", "--nodeps"].includes(word))))
                cause = "auto-guard";
        }
    }
    if (cause !== null) {
        guardRecord(run, { base, tree, result: "refused", cause, decision });
        process.stderr.write("vgshell: review-build: refused base=" + (base ?? "invalid") + " cause=" + cause + "\n");
        return 1;
    }
    const makepkg = commandFile("makepkg");
    if (makepkg === null) {
        guardRecord(run, { base, tree, result: "failed", status: null });
        refuse("review-build=makepkg-absent");
    }
    const listing = words.includes("--packagelist");
    guardRecord(run, { base, tree, result: "started" });
    const ended = await interactive([makepkg, ...words], { cwd: clone, output: listing });
    // paru captures this call's output; pass it on whole.
    if (listing) process.stdout.write(ended.stdout);
    const status = ended.signal ? 128 + (os.constants.signals[ended.signal] || 2) : ended.error ? 1 : ended.status;
    const packages = listing && status === 0 ? packageList(ended.stdout) : undefined;
    guardRecord(run, { base, tree, result: status === 0 && packages !== null ? "passed" : "failed", status, ...(packages ? { packages } : {}) });
    return status;
}
// Whether RUN's skip alone failed paru's build, judged on positive
// evidence: "all" when the skip left out every target, "partial" when it
// left out some, else false. The outcome skipped named packages; the guard
// refused at least one base and only skipped ones; every call it let
// through ended and passed; every base of the last view the review accepted
// was listed by its makepkg; and the local package database, read through
// CONFIG, holds its packages at the versions that listing names: each one
// WANTED names, or for a base that holds none of WANTED, which only a
// dependency brings, at least one. A read that fails is not the skip.
function skipOnly(run, config, wanted, targets) {
    try { return skipEvidence(run, config, wanted, targets); }
    catch (error) {
        if (error instanceof files.Refusal || error instanceof SyntaxError || typeof error.code === "string") return false;
        throw error;
    }
}
function skipEvidence(run, config, wanted, targets) {
    const result = readOutcome(run);
    if (result?.kind !== "skip-packages" || result.stopped) return false;
    const records = guardRecords(run), store = readJson(path.join(run, "verdicts.json"));
    const refused = records.filter(record => record.result === "refused");
    if (!refused.length || refused.some(record => record.cause !== "skipped")) return false;
    const open = new Map();
    for (const record of records) {
        if (record.result === "failed") return false;
        const key = record.base + ":" + record.tree;
        if (record.result === "started") open.set(key, (open.get(key) || 0) + 1);
        if (record.result === "passed") open.set(key, (open.get(key) || 0) - 1);
    }
    if ([...open.values()].some(count => count !== 0)) return false;
    const lists = new Map(records.filter(record => record.packages).map(record => [record.base + ":" + record.tree, record.packages]));
    const accepted = viewBases(run).filter(entry => store[entry.base + ":" + entry.tree]?.decision === "accepted");
    if (accepted.some(entry => !lists.has(entry.base + ":" + entry.tree))) return false;
    const names = accepted.flatMap(entry => Object.keys(lists.get(entry.base + ":" + entry.tree)));
    const installed = names.length ? installedVersions(names, config) : new Map();
    for (const entry of accepted) {
        const produced = lists.get(entry.base + ":" + entry.tree), own = Object.keys(produced).filter(name => wanted.includes(name));
        const at = name => installed.get(name) === produced[name];
        if (Object.keys(produced).some(name => !installed.has(name))) return false;
        if (own.length ? !own.every(at) : !Object.keys(produced).some(at)) return false;
    }
    return skipsAll(result, targets) ? "all" : "partial";
}
// The bases RUN's review skipped in its last view, for the build failure
// judge, which sets aside their lines in paru's output.
function skippedBases(run) {
    try {
        const store = readJson(path.join(run, "verdicts.json"));
        return viewBases(run).filter(entry => store[entry.base + ":" + entry.tree]?.decision === "skipped").map(entry => entry.base);
    } catch (error) { if (error.code === "ENOENT") return []; throw error; }
}
// The bases the guard refused because the review never saw their folder.
function outsideReview(run) {
    return [...new Set(guardRecords(run).filter(record => record.cause === "outside-review").map(record => record.base ?? "invalid"))];
}
// EXECUTE runs the package step; its admitted argument carries the review
// and build guard commands, the saved decline, tracking(), the devel bases
// the step built, which bin/vgshell-pkg checks after paru --gendb,
// skipOnly(), whether the review's skip alone failed the build, and
// pending, the package names helperReviewCovered read, which name an
// upgrade's failed package for its retry; null when unread or the review
// is turned off.
// A failed hook stops before mutation. Only a new exclusion may restart
// preparation, and only within the first complete native build order.
function autoExclusions(order, rejected, ignored, targets) {
    if (!rejected.base || !rejected.names?.length || rejected.names.some(name => ignored.includes(name)))
        throw new Error(rejected.reason || "The AUR build order changed.");
    const bases = [];
    for (const base of new Set(order.map(row => row.base))) {
        const names = order.filter(row => row.base === base).map(row => row.name);
        const file = path.join(path.dirname(rejected.clone), base, ".SRCINFO");
        const fields = judge.srcinfoFields(fs.readFileSync(file, "utf8"));
        if (!fields.some(field => field.key === "pkgbase" && field.value === base) ||
            !names.every(name => fields.some(field => field.key === "pkgname" && field.value === name)))
            throw new Error("The AUR dependency list is incomplete.");
        bases.push({ base, names, fields });
    }
    const skipped = skipDependents(bases, rejected.names);
    const excluded = skipNeeded(bases, skipped, targets);
    return excluded.filter(name => !ignored.includes(name)).map(name => ({
        name, result: "excluded", cause: rejected.names.includes(name) ? rejected.reason :
            skipped.includes(name) ? "Depends on " + rejected.base + "." : "Only needed by excluded packages."
    }));
}

// The release tag, not the version prefix, binds the native hook contract.
// paru 2.2.1 f3448894: config.rs:665–684,972–1000,1054–1061,
// exec.rs:96–101, install.rs:1169–1190,1226–1255,1698–1709,2320–2323.
// The fixed string is the only sh -c input. The path travels in the
// environment and the hook reads PKGBASE and VERSION as data.
async function autoAur(targets, ignored, action, execute, result) {
    const version = require("./pkg-retry.js").versionOf("paru", true);
    if (!["2.2.0", "2.2.1"].includes(version))
        throw new Error("Auto update cannot review packages with paru " + (version || "(unknown version)") + ".");
    const { answer, cause } = helperConfig("paru", true);
    if (!answer) throw new Error("AUR configuration unavailable. " + cause);
    const { config, selected } = answer;
    const run = newRun();
    try {
        const guard = launcher(run, "build", ["review-build", "--run", run, "--"]);
        const hook = launcher(run, "hook", ["auto-review", "--run", run]);
        const conf = path.join(run, "paru.conf");
        fs.writeFileSync(conf, (selected ? "Include = " + selected + "\n" : "") +
            '[bin]\nPreBuildCommand = "$VGS_AUTO_REVIEW"\n', { mode: 0o600, flag: "wx" });
        const env = { ...process.env, LC_ALL: "C", PARU_CONF: conf, VGS_AUTO_REVIEW: hook };
        const named = action === "engine-rebuild" ? [managers.ENGINE_REBUILD_TARGET] : targets;
        const command = ["paru", "--config", config, "-Po", "--", ...named];
        const read = query(command, env);
        const parsed = managers.parseBuildOrder(read.stdout || "");
        if (read.error || read.status !== 0 || read.stderr || !parsed.ok)
            throw new Error("Paru could not read the complete AUR build order.");
        const order = parsed.packages.filter(row => row.origin === "AUR");
        if (!targets.every(name => order.some(row => row.name === name)))
            throw new Error("Paru did not list every pending package.");
        const limit = new Set(order.map(row => row.base)).size;
        for (let attempt = 0; attempt <= limit; attempt++) {
            const plan = managers.autoAur(onPath, ignored, config, guard, action);
            if (!plan.ok) throw new Error(plan.error);
            const rejectedFile = path.join(run, "rejected.json");
            fs.rmSync(rejectedFile, { force: true });
            writeJson(path.join(run, "auto.json"), { config, order, ignored });
            const ended = await execute(plan.argv, env);
            const builds = guardRecords(run);
            if (fs.existsSync(rejectedFile)) {
                if (ended.status === 0 || builds.length !== 0) throw new Error("Paru continued after a refused review.");
                const rejected = readJson(rejectedFile);
                const excluded = autoExclusions(order, rejected, ignored, targets);
                if (!excluded.length) throw new Error("No new AUR package could be excluded.");
                result.exclusions.push(...excluded);
                ignored.push(...excluded.map(item => item.name));
                if (targets.every(name => ignored.includes(name))) return;
                continue;
            }
            const verdict = judge.classifyInstallFailure({ builder: "paru", env, status: ended.status, signal: ended.signal,
                versions: { paru: version, makepkg: require("./pkg-retry.js").versionOf("makepkg") },
                targets: order.map(row => row.name), skipped: ignored, interval: ended.interval });
            const failures = builds.filter(row => ["failed", "refused"].includes(row.result));
            for (const failure of failures) {
                const names = order.filter(row => row.base === failure.base).map(row => row.name);
                const tested = verdict.kind === "check-only" && verdict.base === failure.base;
                for (const name of names) result.exclusions.push({ name, result: tested ? "test-failed" : "build-failed",
                    cause: tested ? "The package tests failed." : failure.cause || ended.cause, status: failure.status ?? ended.status });
            }
            if (ended.status !== 0) {
                result.incomplete ||= !failures.length;
                throw new Error(ended.cause);
            }
            if (failures.length) throw new Error("A guarded build failed.");
            const accepted = Object.values(readJson(path.join(run, "verdicts.json"))).filter(entry => entry.decision === "accepted");
            if (!targets.every(name => ignored.includes(name) || accepted.some(entry => entry.names.includes(name))))
                throw new Error("Paru did not review every pending package.");
            const tracking = await execute(plan.completion, env);
            if (tracking.status !== 0 || tracking.errorLine) result.tracking = "Paru could not update its list of development packages.";
            return;
        }
        throw new Error("The AUR build order kept changing.");
    } finally {
        result.reviews.push(...Object.values(readJson(path.join(run, "verdicts.json"))).map(({ clone, ...entry }) => entry));
        fs.rmSync(run, { recursive: true, force: true });
    }
}

async function withReview(action, manager, names, ignored = [], installs = [], config, execute) {
    const original = { names, ignored, installs, config };
    if (manager !== "aur" || action === "remove") return execute(original);
    const found = managers.presentManager(manager, onPath);
    if (!found.ok || path.basename(found.binary) !== "paru") return execute(original);
    const effective = effectiveConfig(config, found.binary);
    const targets = names.concat(installs).map(name => name.split("/").pop());
    const settings = settingsRead().settings;
    const { pending, covered } = settings.enabled === false ? { pending: null, covered: null }
        : helperReviewCovered(action, names.concat(installs), ignored, effective, found.binary);
    if (settings.enabled === false || covered !== null) {
        // An upgrade with the review turned off reads no pending list, so
        // it names no target to check.
        const built = covered || (action === "upgrade" ? [] : targets);
        return execute({ ...original, pending, skipReview: true, tracking: () => publishedTracking(built) });
    }
    const run = newRun();
    const named = action === "upgrade" ? pending : targets.concat(pending || []);
    writeJson(path.join(run, "named.json"), { named });
    const reviewCommand = launcher(run, "review", ["review-files", "--run", run, "--config", effective, "--"]);
    const buildCommand = launcher(run, "build", ["review-build", "--run", run, "--"]);
    try {
        const ended = await execute({ ...original, pending, reviewCommand, buildCommand, skipReview: false,
            tracking: () => viewTracking(run), skipOnly: () => skipOnly(run, effective, named || [], targets), skipped: () => skippedBases(run) });
        const result = readOutcome(run);
        const skips = result?.kind === "skip-packages" && !result.stopped;
        // A base the guard refused because the review never saw its folder,
        // such as a PKGBUILD repository's, ends the step with that reason.
        const outside = outsideReview(run);
        if (outside.length) {
            if (skips) for (const line of result.results) resultLine(line);
            return finalOutcome(manager, "paru", { kind: "failed", sentence: "Paru asked to build " + listed(outside) + ", which it did not hand to the AUR review, such as a package from a PKGBUILD repository, so VGS did not build " + (outside.length === 1 ? "it" : "them") + "." }, targets);
        }
        if (!skips) return result === null ? ended : finalOutcome(manager, "paru", result, targets);
        // A Skip of every target skips the step, its sentence the review's
        // one result. Otherwise each skip is a result of its own, and a
        // build that also failed for another cause keeps that cause.
        if (ended.status === 0 && skipsAll(result, targets)) return finalOutcome(manager, "paru", result, targets);
        for (const line of result.results) resultLine(line);
        return ended;
    } finally { fs.rmSync(run, { recursive: true, force: true }); }
}
function buildRoot() {
    const cache = process.env.XDG_CACHE_HOME || path.join(home(), ".cache");
    const dir = path.join(cache, "vgshell/package-build");
    fs.mkdirSync(dir, { recursive: true, mode: 0o700 });
    const real = fs.realpathSync(dir);
    ownedDirectory(real);
    assertCloneOutsideWriteRoots(real, workRoot());
    return real;
}
// The helper bootstrap's review of its fetched clone, whose one target is
// paru: null when the build may go on, else the run's { status, outcome }.
async function bootstrap(tree) {
    if (settingsRead().settings.enabled === false) return null;
    const run = newRun();
    try {
        await reviewFiles(run, tree, effectiveConfig(undefined, "pacman"), tree);
        const result = readOutcome(run);
        return result === null ? null : finalOutcome("aur", "makepkg", result, ["paru"]);
    } finally { fs.rmSync(run, { recursive: true, force: true }); }
}
module.exports = { accountChoices, available, savedAccount, bootstrap, buildRoot, customMode, judge, settingsRead, settingsWrite, createRun, withReview, reviewFiles, reviewBuild, autoHook, autoAur,
    refuseFileManagerFlags, resultLine, runOwnedQuery, signInHere, terminalChild, workRoot, ownedDirectory, privateFile, ui, orphanInfo, unavailableCustom };
