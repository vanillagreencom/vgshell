// The packages Auto update builds ahead of the user's press, and the one
// writer and judge of their record, prepared/record.json: { run, closed,
// entries }, closed once that run's prompt was answered. Each entry is one
// base: { state, base, names, installed, rebuild }, with tree, version,
// sources, concerns and reviewed once its recipe was judged.
//   ready    files, qt    built; waits for the press
//   flagged  brings       not built; the packages it would bring
//   waiting  reason       nothing to install
// left marks a tree the user left out. Any program of the user's account can
// change this folder, so the record never proves where the files come from.
"use strict";
const fs = require("node:fs"), path = require("node:path"), cp = require("node:child_process");
const { refuse, lockFile, readJson, replaceFile, onPath } = require("./judge-files.js");
const review = require("./pkg-review.js");
const { judge, managers } = review;
const HOUR = 3600 * 1000;
const at = (...parts) => path.join(process.env.XDG_CACHE_HOME || path.join(process.env.HOME, ".cache"), "vgshell/package-build/prepared", ...parts);
// Why a prepared package cannot be installed as it is.
const STALE = {
    installed: "Its installed version changed after the build.",
    rebuild: "Quickshell already works with this Qt version.",
    qt: "Qt changed after the build.",
    file: "A built file is missing.",
    recipe: "Its recipe changed after the build.",
    base: "Paru asked to build a different package."
};

function read() {
    const record = readJson(at("record.json"), "prepared", true) || { run: null, closed: true, entries: [] };
    if (!Array.isArray(record.entries)) refuse("prepared=malformed");
    return record;
}
function update(edit) {
    if (!fs.existsSync(at())) refuse("prepared=absent");
    const lock = lockFile(at("record.lock"), 30);
    if (lock.state !== "held") refuse("prepared=locked error=" + (lock.error || "busy"));
    try {
        const record = read();
        edit(record);
        replaceFile(at("record.json"), JSON.stringify(record) + "\n", "prepared", 0o600);
    } finally { lock.release(); }
}
const shares = (entry, names) => entry.names.some(name => names.includes(name));
function put(entry) {
    update(record => { record.entries = record.entries.filter(row => !shares(row, entry.names)).concat(entry); });
}
// The STALE key of ENTRY against INSTALLED, every installed package's
// version, or null while it holds.
function stale(entry, installed) {
    if (entry.names.some(name => (installed.get(name) ?? null) !== entry.installed[name])) return "installed";
    if (entry.rebuild && require("./engine.js").checkArchQt().state !== "mismatch") return "rebuild";
    if (entry.state !== "ready") return null;
    if ((installed.get("qt6-base") ?? null) !== entry.qt) return "qt";
    return entry.files.every(file => fs.existsSync(at("packages", entry.base, file))) ? null : "file";
}

// `vgshell pkg prepared`: what the prompt shows.
function report(versions) {
    const { run, closed, entries } = read(), installed = entries.length ? versions() : null;
    const live = entries.filter(entry => !entry.left && stale(entry, installed) === null);
    const rows = (state, more) => live.filter(entry => entry.state === state)
        .map(({ base, tree, names, version, reviewed, ...entry }) => ({ base, tree, names, version, reviewed, ...more(entry) }));
    const ready = rows("ready", () => ({})), flagged = rows("flagged", ({ concerns, brings }) => ({ concerns, brings }));
    const waiting = new Map();
    for (const { state, reason, names } of live) if (state === "waiting") waiting.set(reason, [...(waiting.get(reason) || []), ...names]);
    const shown = [...ready, ...flagged];
    return { run, open: !closed && shown.length > 0, reviewed: !shown.length || shown.some(entry => entry.reviewed), ready, flagged,
        waiting: [...waiting].map(([reason, names]) => ({ names, reason })) };
}
const close = run => update(record => {
    if (record.run !== run) refuse("prepared=unknown run=" + run);
    record.closed = true;
});
const leave = (base, tree) => update(record => {
    const entry = record.entries.find(row => row.base === base && row.tree === tree && row.state !== "waiting");
    if (!entry) refuse("prepared=unknown base=" + base + " tree=" + tree);
    entry.left = true;
});

// paru's own plan for NAMES of one base: { base, brings }, brings each row
// of another package it would build or install with them.
function order(names) {
    const answer = review.query(managers.prepareStep("order", names));
    const rows = answer.status === 0 ? managers.parseBuildOrder(answer.stdout) : { ok: false };
    const own = rows.ok && rows.packages.find(row => row.origin === "AUR" && row.name === names[0]);
    if (!own) throw new Error("Paru could not plan this AUR package.");
    return { base: own.base, brings: rows.packages.filter(row => !names.includes(row.name)) };
}
// paru's clone folder, or BLOCKED, why nothing can be built ahead, with the
// AUR command setting COMMAND, which Update all runs as it is written.
function helper(command) {
    const { answer, cause } = review.helperConfig("paru", "--prepare"), setting = /^paru-setting=(.+)$/.exec(cause || "");
    return { clones: answer?.clones, blocked: managers.presentManager("aur", onPath).binary !== "paru" ? "VGS builds AUR packages ahead only with paru."
        : !["", managers.plan("aur", "upgrade", [], onPath).plan.steps[0].join(" ")].includes(judge.commandWords(command).join(" ")) ? "VGS builds ahead only with the automatic AUR command. Use Update all."
        : setting ? "The paru.conf setting " + setting[1] + " can change this build. Use Update all." : answer === null ? "VGS could not read paru.conf." : null };
}
const needs = rows => "It needs " + rows.map(row => row.name).join(", ") + " first.";
// Each dependency that the built FILES of NAMES record and that no installed
// package, no other of those files and none of NAMED meets.
function missing(files, names, named = []) {
    const ask = (step, words) => review.query(managers.prepareStep(step, words)), nameOf = value => /^[^<>=]*/.exec(value)[0];
    const infos = files.filter(file => names.includes(Object.keys(review.packageList(file) || {})[0])).map(file => ask("info", [file]));
    const values = key => infos.flatMap(info => judge.srcinfoFields(info.stdout)).filter(field => field.key === key).map(field => field.value);
    const met = value => [...names, ...named].includes(nameOf(value)) || values("provides").some(own => own === value || nameOf(own) === value);
    const depends = values("depend").filter(value => !met(value));
    const answer = depends.length ? ask("missing", depends) : { status: 0, stdout: "" };
    if (infos.some(info => info.status !== 0) || ![0, 127].includes(answer.status)) throw new Error("VGS could not check what this package needs.");
    return judge.failureLines(answer.stdout).map(name => ({ name }));
}
// Runs ARGV until UNTIL with no terminal and closed input; its whole process
// group ends with it. Files take the output, so a process the build leaves
// behind cannot hold this wait and the Updates lock.
async function limited(argv, until, options) {
    const dir = fs.mkdtempSync(at("clones", "output-")), names = ["stdout", "stderr"].map(name => path.join(dir, name));
    const streams = names.map(name => fs.openSync(name, "wx", 0o600));
    try {
        const ended = await review.runOwnedQuery(argv, until - performance.now(), { env: process.env, own: () => () => null, ...options, streams });
        if (ended.error?.code === "ETIMEDOUT") throw new Error("VGS stopped at the time limit.");
        const [stdout, stderr] = names.map(name => fs.readFileSync(name, "utf8"));
        return { ...ended, stdout, stderr };
    } finally { for (const fd of streams) fs.closeSync(fd); }
}
// The sentence WHAT with the last line that says why.
function failure(what, { stdout, stderr }) {
    const lines = judge.failureLines(stderr.trim() || stdout), line = lines.filter(row => row.startsWith("==> ")).at(-1) || lines.at(-1) || "";
    return new Error(what + " " + line.replace(/^==> (?:ERROR: )?/, ""));
}
// The commit SOURCE's remote names now, or null when it cannot be read.
function head({ url, branch }) {
    const answer = review.query(["git", "ls-remote", "--", url, branch || "HEAD"], { GIT_TERMINAL_PROMPT: "0" });
    return answer.status === 0 && answer.stdout ? answer.stdout.split("\t")[0] : null;
}
// A build can leave folders its owner may not write, as Go's module cache.
function clear(dir) {
    cp.spawnSync("chmod", ["-R", "u+rwX", "--", dir], { stdio: "ignore" });
    fs.rmSync(dir, { recursive: true, force: true });
}

// Forgets every package whose source OFF says is switched off.
function drop(off) {
    const gone = read().entries.filter(row => row.names.some(off));
    if (gone.length) update(record => { record.entries = record.entries.filter(row => !row.names.some(off)); });
    for (const { base } of gone) if (base) clear(at("packages", base));
}

// Judges and builds ENTRY's base and records it. An error leaves it waiting
// with what was already judged, so no night reviews that tree again.
async function prepareBase(entry, brings, clones, installed, until) {
    const { base, names } = entry, aur = brings.filter(row => row.origin === "AUR");
    if (aur.length) throw new Error(needs(aur));
    const view = fs.mkdtempSync(at("clones", "view-")), clone = path.join(view, base);
    // A recipe can pack its own files with the mode the download gave them.
    const mask = process.umask(0o022), fetching = limited(managers.prepareStep("recipe", names), until, { cwd: view });
    process.umask(mask);
    const fetched = await fetching;
    entry.tree = fetched.status === 0 ? review.cloneTree(clone).tree : undefined;
    if (!entry.tree) throw failure("Paru could not download the recipe.", fetched);
    const known = read().entries.find(row => row.base === base && row.tree === entry.tree);
    if (known?.left) return;
    const judged = known?.concerns && (known.reviewed || review.settingsRead().settings.enabled === false);
    if (judged && known.state === "ready" && names.every(name => known.names.includes(name)) && stale(known, installed) === null) return;
    if (!judged) review.copyAccepted(path.join(clones, base), clone);
    const { version, sources, concerns, reviewed } = judged ? known : await review.reviewAlone(view, (argv, options) => limited(argv, until, options));
    Object.assign(entry, { version, sources, concerns, reviewed });
    if (concerns.length) return put({ ...entry, state: "flagged", brings: brings.map(row => row.name) });
    if (brings.length) throw new Error(needs(brings));
    // Read before the build: a commit that lands during it counts as newer.
    entry.sources = sources.map(source => ({ ...source, commit: head(source) }));
    const packages = at("packages", base), downloads = at("sources", base);
    clear(packages);
    for (const dir of [packages, downloads]) fs.mkdirSync(dir, { recursive: true });
    const built = await limited(managers.prepareStep("build"), until, { cwd: clone, env: { ...process.env, PKGDEST: packages, SRCDEST: downloads } });
    if (built.error || built.status !== 0) throw failure("The build or its tests failed.", built);
    const files = fs.readdirSync(packages).filter(file => /\.pkg\.tar(?:\.\w+)?$/.test(file)), made = review.packageList(files.join("\n"));
    if (!made || !names.every(name => Object.hasOwn(made, name))) throw new Error("The build did not make this package.");
    if (brings.push(...missing(files.map(file => path.join(packages, file)), names))) throw new Error(needs(brings));
    put({ ...entry, state: "ready", version: made[names[0]], files, qt: installed.get("qt6-base") ?? null });
}
// Auto update's last part, under the Updates lock its run holds. WANTED is
// each pending { name, rebuild }, COMMAND helper's, VERSIONS reads the
// installed packages and ONBATTERY the power source. Each base is recorded
// as it ends.
async function prepare(run, wanted, command, versions, onBattery) {
    review.buildRoot();
    fs.mkdirSync(at(), { recursive: true, mode: 0o700 });
    review.ownedDirectory(fs.realpathSync(at()));
    clear(at("clones"));
    for (const dir of ["clones", "packages"]) fs.mkdirSync(at(dir), { recursive: true });
    const night = performance.now() + 3 * HOUR, names = wanted.map(row => row.name), start = versions();
    update(record => Object.assign(record, { run, closed: false,
        entries: record.entries.filter(row => shares(row, names) || (row.state !== "waiting" && stale(row, start) === null)) }));
    const { clones, blocked } = helper(command), bases = new Map();
    // Runs STEP over a new entry for OWN; an error is why it waits. A night
    // that could not read the recipe, as offline, drops no earlier work.
    const attempt = async (base, own, step) => {
        const installed = versions(), entry = { state: "waiting", base, names: own, rebuild: wanted.some(row => row.rebuild && own.includes(row.name)),
            installed: Object.fromEntries(own.map(name => [name, installed.get(name) ?? null])) };
        try {
            if (performance.now() >= night) throw new Error("VGS reached its 3-hour limit for one night.");
            await step(entry, installed);
        } catch (error) {
            if (!blocked && !entry.tree && read().entries.some(row => row.tree && shares(row, own) && stale(row, installed) === null)) return;
            const known = /^[A-Z].*\.$/s.test(error.message);
            put({ ...entry, reason: judge.failureLines((known ? "" : "VGS could not prepare this package. ") + error.message).join(" ") });
        }
    };
    for (const name of names) await attempt(null, [name], () => {
        if (name === "vgs") throw new Error("This VGS installation is not a package. Use Update all.");
        if (blocked) throw new Error(blocked);
        const { base } = order([name]);
        bases.set(base, [...(bases.get(base) || []), name]);
    });
    for (const [base, own] of bases) await attempt(base, own, (entry, installed) => {
        if (onBattery()) throw new Error("The computer is running on battery.");
        return prepareBase(entry, order(own).brings, clones, installed, Math.min(night, performance.now() + HOUR));
    });
    clear(at("clones"));
    for (const base of fs.readdirSync(at("packages"))) if (!read().entries.some(entry => entry.base === base)) clear(at("packages", base));
}

// The press: installs every ready base, or builds and installs the flagged
// ANYWAY, { base, tree }, through RUNSTEP, one paru call for each, so a
// conflict stops that base alone. Answers the exit status.
async function install(anyway, command, versions, runStep) {
    const installed = versions();
    const asked = read().entries.filter(row => !row.left && (anyway ? row.state === "flagged" && row.base === anyway.base && row.tree === anyway.tree : row.state === "ready"));
    if (!asked.length) refuse(anyway ? "prepared=unknown base=" + anyway.base + " tree=" + anyway.tree : "prepared=none");
    const { clones, blocked } = helper(command), run = review.createRun("prepared-"), refused = path.join(run, "refused");
    let done = 0, failed = 0, stopped = false;
    const attempt = async entry => {
        const old = stale(entry, installed);
        if (old) return STALE[old];
        failed++;
        if (stopped || blocked) return stopped ? "You stopped the installation." : blocked;
        const plan = order(entry.names), brings = plan.brings.filter(row => !(entry.brings || []).includes(row.name));
        if (plan.base !== entry.base) return STALE.recipe;
        if (anyway === null) brings.push(...missing(entry.files.map(file => at("packages", entry.base, file)), entry.names));
        if (brings.length) return needs(brings);
        fs.writeFileSync(path.join(run, "press.json"), JSON.stringify({ base: entry.base, tree: entry.tree, anyway: anyway !== null, clones }), { mode: 0o600 });
        fs.rmSync(refused, { force: true });
        const moved = anyway === null && entry.sources.some(source => source.commit === null || head(source) !== source.commit);
        const status = await runStep(managers.prepareStep("install", entry.names, guard, moved));
        stopped = status >= 128;
        if (status !== 0) return fs.existsSync(refused) ? STALE[fs.readFileSync(refused, "utf8")] || fs.readFileSync(refused, "utf8") : "Paru stopped with status " + status + ".";
        failed--, done++;
        update(record => { record.entries = record.entries.filter(row => row.base !== entry.base); });
        clear(at("packages", entry.base));
        return null;
    };
    const guard = review.launcher(run, "guard", ["prepared-build", "--run", run, "--"]);
    try {
        for (const entry of asked) {
            const reason = await attempt(entry).catch(error => error.message);
            process.stdout.write(entry.base + (reason === null ? " installed.\n" : " was not installed. " + reason + "\n"));
        }
    } finally { fs.rmSync(run, { recursive: true, force: true }); }
    return done > 0 && failed === 0 ? 0 : 1;
}
// paru's makepkg at the press. It answers with the recorded files, or runs
// the real makepkg for Update anyway, only in paru's clone of the pressed
// base, on the recorded tree, while the record holds.
async function build(run, words, versions) {
    const press = readJson(path.join(review.reviewRun(run), "press.json"), "press"), clone = fs.realpathSync(process.cwd());
    const entry = read().entries.find(row => row.base === press.base && row.tree === press.tree);
    const old = !entry || clone !== path.join(fs.realpathSync(press.clones), press.base) ? "base"
        : review.cloneTree(clone).tree !== press.tree ? "recipe" : stale(entry, versions());
    if (old) {
        fs.writeFileSync(path.join(run, "refused"), old);
        process.stderr.write("vgshell: prepared-build: refused base=" + press.base + " cause=" + old + "\n");
        return 1;
    }
    if (press.anyway) {
        const listing = words.includes("--packagelist"), list = path.join(run, "built"), ended = await review.interactive(["makepkg", ...words], { cwd: clone, output: listing });
        process.stdout.write(ended.stdout);
        if (ended.error || ended.signal || ended.status !== 0) return ended.status || 1;
        if (listing) fs.writeFileSync(list, ended.stdout);
        // paru installs the listed files next, built now or by an earlier run.
        const built = fs.existsSync(list) ? fs.readFileSync(list, "utf8").split("\n").filter(file => file && fs.existsSync(file)) : [];
        const lacks = missing(built.map(file => path.resolve(file)), entry.names, entry.brings);
        if (lacks.length) fs.writeFileSync(path.join(run, "refused"), needs(lacks));
        return lacks.length ? 1 : 0;
    }
    if (words.includes("--packagelist")) for (const file of entry.files) process.stdout.write(at("packages", entry.base, file) + "\n");
    return 0;
}
module.exports = { report, close, leave, drop, prepare, install, build };
