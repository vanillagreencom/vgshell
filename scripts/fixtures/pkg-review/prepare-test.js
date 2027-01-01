// The packages Auto update builds ahead (bin/lib/pkg-prepare.js) and the
// press that installs them, over prepare-tools.js's stand-ins:
//   prepare-test.js TREE [ROW...]
// TREE is a disposable copy of the runtime files. Prints one line per row
// and exits 1 when one fails.
"use strict";
const assert = require("node:assert/strict");
const fs = require("node:fs"), os = require("node:os"), path = require("node:path"), cp = require("node:child_process");
const worlds = require("./world.js");
const [tree, ...only] = process.argv.slice(2);
const scratch = fs.mkdtempSync(path.join(os.tmpdir(), "pkg-prepare-"));
const TOOLS = ["paru", "makepkg", "git", "pacman", "bsdtar", "sudo", "codex"];
const REVIEWED = { enabled: true, agent: "codex", command: "" };
const URL = "https://example.invalid/dev.git";

function recipe(base, { names = [base], source = null, text = "" } = {}) {
    return { PKGBUILD: "pkgbase=" + base + "\n" + text + "\n",
        ".SRCINFO": "pkgbase = " + base + "\n\tpkgver = 2\n\tpkgrel = 1\n" + (source ? "\tsource = " + source + "\n" : "") + names.map(name => "\npkgname = " + name + "\n").join("") };
}
function commit(world, base, files) {
    const dir = path.join(world.root, "aur", base);
    if (!fs.existsSync(dir)) { fs.mkdirSync(dir, { recursive: true }); worlds.git(dir, "init", "--quiet", "--template="); }
    for (const [file, text] of Object.entries(files)) fs.writeFileSync(path.join(dir, file), text);
    worlds.git(dir, "add", "--all");
    worlds.git(dir, "commit", "--quiet", "-m", "recipe");
    return worlds.git(dir, "rev-parse", "HEAD^{tree}");
}
let count = 0;
function create({ recipes, review = REVIEWED, plan = {}, conf = "Devel\n", agents = true }) {
    const root = path.join(scratch, "world-" + count++), world = worlds.create(root, { settings: review, agents });
    for (const tool of TOOLS) {
        if (tool === "codex" && !agents) continue;
        fs.rmSync(path.join(root, "tools", tool), { force: true });
        fs.symlinkSync(path.join(__dirname, "prepare-tools.js"), path.join(root, "tools", tool));
    }
    // A test world can already run under no_new_privs, so the build's own flag
    // is read from the call that sets it, not from /proc.
    fs.rmSync(path.join(root, "tools/setpriv"));
    fs.writeFileSync(path.join(root, "tools/setpriv"), '#!/bin/sh\n[ "$1" != --no-new-privs ] || export FIXTURE_NO_NEW_PRIVS=1\nexec /usr/bin/setpriv "$@"\n', { mode: 0o755 });
    fs.mkdirSync(path.join(root, "engine/bin"), { recursive: true });
    fs.symlinkSync(path.join(__dirname, "prepare-tools.js"), path.join(root, "engine/bin/quickshell"));
    fs.writeFileSync(path.join(root, "home/.codex/auth.json"), "{}");
    fs.writeFileSync(path.join(root, "config/paru/paru.conf"), "[options]\nPacmanConf = " + world.config + "\n" + conf);
    Object.assign(world, { order: {}, versions: {}, builds: {}, heads: {}, ...plan });
    for (const [base, options] of Object.entries(recipes)) commit(world, base, recipe(base, options));
    const names = Object.entries(recipes).flatMap(([base, { names: own = [base] }]) => own);
    fs.writeFileSync(path.join(root, "installed"), ["qt6-base 6.9.1-1", ...names.map(name => name + " 1-1")].join("\n") + "\n");
    fs.writeFileSync(path.join(root, "tools.jsonl"), "");
    world.pending = names;
    return world;
}
const file = (world, ...parts) => path.join(world.env.XDG_CACHE_HOME, "vgshell/package-build/prepared", ...parts);
function save(world) {
    const { order, versions, builds, heads, engine, offline, signedOut, agentFails, agentSleeps, conflicts, cancels, info } = world;
    fs.writeFileSync(path.join(world.root, "plan.json"), JSON.stringify({ order, versions, builds, heads, engine, offline, signedOut, agentFails, agentSleeps, conflicts, cancels, info }));
}
// The user's settings: the review and the AUR command.
const configure = (world, { review = REVIEWED, aurCommand = "" }) => fs.writeFileSync(path.join(world.root, "config/vgshell/shell.json"),
    JSON.stringify({ version: 6, disabledPlugins: ["vgs.updates"], plugins: [{ id: "vgs.updates", aurCommand }], packages: { review } }));
const env = world => ({ ...world.env, PATH: path.join(world.root, "tools") });
// One night's preparation as Auto update calls it, with what it logged.
function night(world, run, { battery = false, rebuild = [], names = world.pending, command = "", at = tree, cancelCheck = 0 } = {}) {
    save(world);
    const before = logged(world).length;
    const ran = cp.spawnSync(process.execPath, ["-e", `
        const { prepare } = require(process.argv[1]), fs = require("node:fs");
        const versions = () => new Map(fs.readFileSync(process.env.REVIEW_WORLD + "/installed", "utf8").trim().split("\\n").map(row => row.split(" ")));
        const { run, wanted, command, battery, cancelCheck } = JSON.parse(process.argv[2]);
        // Deliver a stop to the fixture owner after it has taken ownership
        // of the selected status child. No signal goes to an outside PID.
        if (cancelCheck) {
            const cp = require("node:child_process"), spawn = cp.spawn;
            let checks = 0;
            cp.spawn = function (file, args, options) {
                const child = spawn(file, args, options);
                if (args.at(-1) === "status" && ++checks === cancelCheck)
                    child.once("spawn", () => process.emit("SIGTERM"));
                return child;
            };
        }
        process.umask(0o077);
        prepare(run, wanted, command, versions, () => battery).catch(error => { console.error(error); process.exit(1); });`,
    path.join(at, "bin/lib/pkg-prepare.js"), JSON.stringify({ run, battery, command, cancelCheck, wanted: names.map(name => ({ name, rebuild: rebuild.includes(name) })) })],
    { env: env(world), encoding: "utf8", timeout: 120000, input: "typed by nobody" });
    assert.equal(ran.status, 0, run + ": " + ran.stderr);
    return logged(world).slice(before);
}
const logged = world => fs.readFileSync(path.join(world.root, "tools.jsonl"), "utf8").trim().split("\n").filter(Boolean).map(row => JSON.parse(row));
const bases = (calls, name) => calls.filter(row => row.name === name && row.base).map(row => row.base).sort();
function call(world, ...words) {
    save(world);
    return cp.spawnSync(path.join(tree, "bin/vgshell-pkg"), words, { env: env(world), encoding: "utf8", timeout: 60000 });
}
function report(world) {
    const answer = call(world, "prepared");
    assert.equal(answer.status, 0, answer.stderr);
    assert.equal(answer.stdout.split("\n").length, 2);
    return JSON.parse(answer.stdout);
}
const listed = rows => rows.map(row => row.base).sort();
const waits = (world, name) => report(world).waiting.find(row => row.names.includes(name))?.reason;
// The press in a terminal of its own, with what it logged.
function press(world, ...words) {
    save(world);
    const before = logged(world).length, quoted = [path.join(tree, "bin/vgshell-pkg"), "install-prepared", ...words].map(word => "'" + word + "'").join(" ");
    const ran = cp.spawnSync("/usr/bin/script", ["-qec", quoted, "/dev/null"], { env: { ...env(world), SHELL: "/bin/bash" }, encoding: "utf8", timeout: 60000, input: "" });
    const lines = Object.fromEntries(ran.stdout.replaceAll("\r", "").split("\n").map(row => /^(\S+) (installed\.|was not installed\. .+)$/.exec(row)).filter(Boolean).map(row => [row[1], row[2]]));
    return { status: ran.status, text: ran.stdout, lines, calls: logged(world).slice(before) };
}
const version = (world, name) => new RegExp("^" + name + " (.+)$", "m").exec(fs.readFileSync(path.join(world.root, "installed"), "utf8"))?.[1];
const setVersion = (world, name, to) => {
    const at = path.join(world.root, "installed"), rows = fs.readFileSync(at, "utf8").split("\n").filter(row => row && !row.startsWith(name + " "));
    fs.writeFileSync(at, [...rows, name + " " + to].join("\n") + "\n");
};
const flags = ["-S", "--redownload=yes", "--skipreview", "--noconfirm", "--nouseask", "--nosudoloop"];

const ROWS = {
    // One night over each kind of base, and what the prompt then lists.
    night() {
        const world = create({
            recipes: { foo: {}, split: { names: ["split-a", "split-b"] }, "vgshell-git": {}, flag: { text: "UNEXPECTED" }, repodep: {}, aurdep: {}, broken: {}, daemon: {} },
            plan: { builds: { broken: "fails", daemon: "daemon" }, order: {
                "split-a": ["AUR TARGET split split-a"], "split-b": ["AUR TARGET split split-b"],
                flag: ["REPO MAKE extra libflag", "AUR TARGET flag flag"], repodep: ["REPO DEP extra libx", "AUR TARGET repodep repodep"],
                aurdep: ["AUR DEP other other", "AUR TARGET aurdep aurdep"] } }
        });
        // paru's own clone of foo names the commit it last accepted.
        const own = path.join(world.env.XDG_CACHE_HOME, "paru/clone/foo");
        cp.execFileSync("/usr/bin/git", ["clone", "--quiet", path.join(world.root, "aur/foo"), own]);
        worlds.git(own, "update-ref", "AUR_SEEN", "HEAD");
        commit(world, "foo", { PKGBUILD: "pkgbase=foo\nnext\n" });
        const started = Date.now(), calls = night(world, "night-1");
        assert.ok(Date.now() - started < 60000);
        const shown = report(world);
        assert.deepEqual([shown.run, shown.open, shown.reviewed], ["night-1", true, true]);
        assert.deepEqual(listed(shown.ready), ["daemon", "foo", "split", "vgshell-git"]);
        assert.deepEqual(shown.ready.find(row => row.base === "split"), { base: "split", tree: worlds.git(path.join(world.root, "aur/split"), "rev-parse", "HEAD^{tree}"), names: ["split-a", "split-b"], version: "2-1", reviewed: true });
        assert.deepEqual(shown.flagged.map(row => [row.base, row.brings, row.concerns.length, Object.keys(row)]), [["flag", ["libflag"], 1, ["base", "tree", "names", "version", "reviewed", "concerns", "brings"]]]);
        assert.match(waits(world, "repodep"), /libx/);
        assert.match(waits(world, "aurdep"), /other/);
        assert.match(waits(world, "broken"), /check\(\)/);
        // The agent reads every recipe, VGS's own included, and compares only
        // with the commit paru accepted.
        assert.deepEqual(bases(calls, "codex"), ["broken", "daemon", "flag", "foo", "repodep", "split", "vgshell-git"]);
        for (const row of calls.filter(row => row.name === "codex"))
            assert.deepEqual([row.recipe, row.diff], ["recipe " + row.base + (row.base === "foo" ? " compared" : " unbased"), row.base === "foo"]);
        assert.deepEqual(bases(calls, "makepkg"), ["broken", "daemon", "foo", "split", "vgshell-git"]);
        for (const row of calls.filter(row => ["codex", "makepkg"].includes(row.name))) assert.deepEqual([row.terminal, row.input], [false, 0], row.name);
        for (const row of calls.filter(row => row.name === "makepkg")) {
            assert.deepEqual(row.args, ["-C", "--noconfirm"]);
            // The recipe's own files are readable to every user once packed.
            assert.equal(row.recipe, 0o644);
            assert.equal(row.confined, true);
            assert.equal(row.downloads, file(world, "sources", row.base));
        }
        assert.equal(calls.some(row => row.name === "sudo"), false);
        assert.equal(version(world, "foo"), "1-1");
        assert.equal(fs.statSync(file(world)).mode & 0o777, 0o700);
        assert.equal(fs.existsSync(file(world, "clones")), false);
    },
    // A later night repeats no review and no build that still holds.
    kept() {
        const world = create({ recipes: { foo: {}, bar: {}, flag: { text: "UNEXPECTED" }, broken: {} }, plan: { builds: { broken: "fails" } } });
        night(world, "night-1");
        let calls = night(world, "night-2");
        assert.deepEqual([bases(calls, "codex"), bases(calls, "makepkg")], [[], ["broken"]]);
        assert.equal(report(world).run, "night-2");
        // A changed recipe is judged and built again; the rest is not.
        commit(world, "foo", { PKGBUILD: "pkgbase=foo\nnext\n" });
        calls = night(world, "night-3");
        assert.deepEqual([bases(calls, "codex"), bases(calls, "makepkg")], [["foo"], ["broken", "foo"]]);
        // Another Qt needs another build of the reviewed recipe.
        setVersion(world, "qt6-base", "6.9.2-1");
        assert.deepEqual(listed(report(world).ready), []);
        calls = night(world, "night-4", { names: ["foo", "bar", "flag"] });
        assert.deepEqual([bases(calls, "codex"), bases(calls, "makepkg")], [[], ["bar", "foo"]]);
        // A night that reads nothing drops nothing.
        world.offline = true;
        night(world, "night-5");
        assert.deepEqual([listed(report(world).ready), listed(report(world).flagged)], [["bar", "foo"], ["flag"]]);
        world.offline = false;
        calls = night(world, "night-6", { battery: true });
        assert.deepEqual([bases(calls, "codex"), bases(calls, "makepkg"), listed(report(world).ready)], [[], [], ["bar", "foo"]]);
    },
    // Closing ends the prompt of one run; leaving out ends with the recipe.
    answers() {
        const world = create({ recipes: { foo: {}, flag: { text: "UNEXPECTED" } } });
        assert.deepEqual(report(world), { run: null, open: false, reviewed: true, ready: [], flagged: [], waiting: [] });
        assert.equal(call(world, "prepared-close", "night-1").status, 1);
        assert.equal(fs.existsSync(file(world)), false);
        night(world, "night-1");
        const { tree: flagged } = report(world).flagged[0];
        assert.match(call(world, "prepared-close", "night-0").stderr, /^vgshell: refused: prepared=unknown run=night-0$/m);
        assert.match(call(world, "prepared-leave", "flag", "0".repeat(40)).stderr, /^vgshell: refused: prepared=unknown base=flag /m);
        assert.equal(report(world).open, true);
        assert.equal(call(world, "prepared-leave", "flag", flagged).stdout, "ok\n");
        assert.deepEqual([listed(report(world).ready), report(world).flagged, report(world).waiting], [["foo"], [], []]);
        assert.equal(call(world, "prepared-close", "night-1").stdout, "ok\n");
        assert.deepEqual([report(world).open, listed(report(world).ready)], [false, ["foo"]]);
        // The user can open the prompt again from Updates and close it again.
        assert.equal(call(world, "prepared-close", "night-1").stdout, "ok\n");
        let calls = night(world, "night-2");
        assert.deepEqual([bases(calls, "codex"), report(world).open, report(world).flagged], [[], true, []]);
        commit(world, "flag", { PKGBUILD: "pkgbase=flag\nUNEXPECTED again\n" });
        calls = night(world, "night-3");
        assert.deepEqual([bases(calls, "codex"), listed(report(world).flagged)], [["flag"], ["flag"]]);
        fs.writeFileSync(file(world, "record.json"), "{");
        const refused = call(world, "prepared");
        assert.deepEqual([refused.status, refused.stdout], [1, ""]);
        assert.match(refused.stderr, /^vgshell: refused: prepared=unparseable /m);
    },
    // Who may judge a recipe with nobody at the desk.
    cancelledReview() {
        for (const cancelCheck of [1, 2]) {
            const world = create({ recipes: { foo: {} }, review: {}, plan: { signedOut: true } });
            fs.rmSync(path.join(world.root, "tools/claude"));
            fs.mkdirSync(path.join(world.root, "home/.codex-work"));
            fs.writeFileSync(path.join(world.root, "home/.codex-work/auth.json"), "{}");
            const calls = night(world, "night-1", { cancelCheck });
            assert.deepEqual([bases(calls, "codex"), bases(calls, "makepkg"), report(world).ready], [[], [], []]);
            assert.match(waits(world, "foo"), /review stopped/);
        }
    },
    automatic() {
        const recipes = { foo: {}, "vgshell-git": {} }, expected = ["foo", "vgshell-git"];
        const automatic = create({ recipes, review: {} });
        fs.rmSync(path.join(automatic.root, "tools/claude"));
        const calls = night(automatic, "night-1");
        assert.deepEqual(bases(calls, "codex"), expected);
        assert.deepEqual(bases(calls, "makepkg"), expected);
        assert.deepEqual(listed(report(automatic).ready), expected);
        assert.ok(report(automatic).ready.every(row => row.reviewed));
        for (const row of calls.filter(row => row.name === "codex")) {
            assert.deepEqual([row.terminal, row.input], [false, 0]);
            assert.ok(row.args.includes("read-only"));
            assert.ok(row.args.includes("--output-last-message=verdict"));
        }
        assert.ok(!calls.some(row => row.name === "pacman" && row.args.includes("-U")));
        const first = create({ recipes, review: {} });
        first.env.REVIEW_STATUS = JSON.stringify({ "claude/default": true });
        fs.mkdirSync(path.join(first.root, "home/.claude"));
        fs.writeFileSync(path.join(first.root, "home/.claude/.credentials.json"), "{}");
        assert.deepEqual(bases(night(first, "night-1"), "codex"), []);
        assert.deepEqual(first.calls().filter(row => row.kind === "agent").map(row => row.name), ["claude", "claude"]);
        assert.deepEqual(listed(report(first).ready), expected);
        const alternate = create({ recipes: { foo: {} }, review: {} });
        alternate.env.REVIEW_STATUS = JSON.stringify({ "claude/default": false });
        fs.mkdirSync(path.join(alternate.root, "home/.claude"));
        fs.writeFileSync(path.join(alternate.root, "home/.claude/.credentials.json"), "{}");
        assert.deepEqual(bases(night(alternate, "night-1"), "codex"), ["foo"]);
        assert.deepEqual(listed(report(alternate).ready), ["foo"]);
        for (const [name, agents, reason] of [["absent", false, /No review agent is installed/], ["signed out", true, /not signed in/]]) {
            const waiting = create({ recipes, review: {}, agents, plan: { signedOut: true } });
            if (agents) fs.rmSync(path.join(waiting.root, "tools/claude"));
            const tried = night(waiting, "night-1");
            assert.deepEqual([bases(tried, "codex"), bases(tried, "makepkg"), report(waiting).ready], [[], [], []], name);
            for (const base of expected) assert.match(waits(waiting, base), reason, name);
        }
    },
    review() {
        const world = create({ recipes: { foo: { text: "UNEXPECTED" } }, review: { ...REVIEWED, enabled: false } });
        let calls = night(world, "night-1");
        assert.deepEqual([bases(calls, "codex"), listed(report(world).ready), report(world).reviewed], [[], ["foo"], false]);
        // Turning the review on judges what nobody has reviewed.
        configure(world, { review: REVIEWED });
        calls = night(world, "night-2");
        assert.deepEqual([bases(calls, "codex"), report(world).ready, listed(report(world).flagged), report(world).reviewed], [["foo"], [], ["foo"], true]);
        // Each package says if it was reviewed; the whole says no only for none.
        const mixed = create({ recipes: { foo: {}, bar: {} }, review: { ...REVIEWED, enabled: false } });
        night(mixed, "night-1", { names: ["foo"] });
        assert.deepEqual([report(mixed).ready.map(row => row.reviewed), report(mixed).reviewed], [[false], false]);
        configure(mixed, { review: REVIEWED });
        night(mixed, "night-2", { names: ["bar"] });
        assert.deepEqual([Object.fromEntries(report(mixed).ready.map(row => [row.base, row.reviewed])), report(mixed).reviewed], [{ foo: false, bar: true }, true]);
        for (const [why, review, plan] of [
            ["a custom command", { enabled: true, agent: "", command: "codex exec" }, {}],
            ["a signed-out agent", REVIEWED, { signedOut: true }],
            ["a failed agent", REVIEWED, { agentFails: true }]
        ]) {
            const other = create({ recipes: { foo: {} }, review, plan });
            calls = night(other, "night-1");
            assert.deepEqual([bases(calls, "makepkg"), report(other).ready, report(other).open], [[], [], false], why);
            assert.ok(waits(other, "foo"), why);
        }
    },
    // The paru.conf settings that change a build or an install.
    settings() {
        for (const [conf, setting] of [["Chroot", "Chroot"], ["LocalRepo", "LocalRepo"], ["NoCheck", "NoCheck"], ["MakepkgConf = /x", "MakepkgConf"], ["FutureSetting", "FutureSetting"],
            ["[bin]\nPreBuildCommand = true", "PreBuildCommand"], ["[bin]\nMFlags = --nocheck", "MFlags"], ["[bin]\nSudo = doas", "Sudo"], ["[env]\nCFLAGS = -O0", "CFLAGS"], ["[mine]\nUrl = https://example.invalid", "Url"]]) {
            const world = create({ recipes: { foo: {} }, conf: conf + "\n" });
            assert.deepEqual(bases(night(world, "night-1"), "makepkg"), [], conf);
            assert.match(waits(world, "foo"), new RegExp("\\b" + setting + "\\b"), conf);
        }
        const world = create({ recipes: { foo: {} }, conf: "Devel\nPgpFetch\nProvides\nUseAsk\nSudoLoop\nDevelSuffixes = -git\nCloneDir = " + path.join(scratch, "clones") + "\n" });
        night(world, "night-1");
        assert.deepEqual(listed(report(world).ready), ["foo"]);
        const yay = create({ recipes: { foo: {} } });
        fs.renameSync(path.join(yay.root, "tools/paru"), path.join(yay.root, "tools/yay"));
        assert.deepEqual(night(yay, "night-1", { names: ["foo", "vgs"] }), []);
        assert.match(waits(yay, "foo"), /paru/);
        assert.notEqual(waits(yay, "vgs"), waits(yay, "foo"));
    },
    // Only the automatic AUR command builds ahead, at night and at the press.
    command() {
        const other = "paru -Sua --chroot --ignore foo", world = create({ recipes: { foo: {} } });
        for (const command of [other, "yay -Sua", "paru -Sua --config /x"]) {
            assert.deepEqual(night(world, "night-1", { command }), [], command);
            assert.ok(waits(world, "foo"), command);
        }
        night(world, "night-2", { command: " paru  -Sua " });
        assert.deepEqual(listed(report(world).ready), ["foo"]);
        night(world, "night-3", { command: other });
        assert.deepEqual(report(world).ready, []);
        assert.ok(waits(world, "foo"));
        night(world, "night-4");
        configure(world, { aurCommand: other });
        const ran = press(world);
        assert.deepEqual([ran.status, ran.calls.filter(row => row.name === "paru"), version(world, "foo")], [1, [], "1-1"], ran.text);
        assert.match(ran.lines.foo, /^was not installed\./);
        configure(world, { aurCommand: "paru -Sua" });
        assert.equal(press(world).status, 0);
        assert.equal(version(world, "foo"), "2-1");
    },
    // Quickshell after a Qt update, at its unchanged version.
    engine() {
        const world = create({ recipes: { "vgshell-quickshell": {} }, plan: { engine: "mismatch", versions: { "vgshell-quickshell": "1-1" } } });
        night(world, "night-1", { rebuild: ["vgshell-quickshell"] });
        assert.deepEqual(listed(report(world).ready), ["vgshell-quickshell"]);
        world.engine = "match";
        assert.deepEqual(report(world).ready, []);
        world.engine = "mismatch";
        assert.equal(press(world).status, 0);
        assert.deepEqual(report(world).ready, []);
    },
    // One paru call for each base, over the files the night built.
    press() {
        const world = create({ recipes: { foo: {}, clash: {}, split: { names: ["split-a", "split-b"] }, still: { source: "git+" + URL + "#branch=main" }, moved: { source: "dev::git+" + URL + "?signed" }, pinned: { source: "git+" + URL + "#tag=v1" }, flag: { text: "UNEXPECTED" } },
            plan: { conflicts: ["clash"], heads: { [URL]: "a".repeat(40) }, order: { "split-a": ["AUR TARGET split split-a"], "split-b": ["AUR TARGET split split-b"] } } });
        night(world, "night-1");
        assert.deepEqual(logged(world).filter(row => row.name === "git").map(row => row.args.slice(-3)).sort(), [["--", URL, "HEAD"], ["--", URL, "main"]]);
        // Only moved's remote changes: both share one URL, so drop still first.
        const record = JSON.parse(fs.readFileSync(file(world, "record.json"), "utf8"));
        record.entries.find(row => row.base === "moved").sources[0].commit = "b".repeat(40);
        fs.writeFileSync(file(world, "record.json"), JSON.stringify(record));
        let ran = press(world);
        assert.equal(ran.status, 1, ran.text);
        assert.deepEqual(Object.entries(ran.lines).map(([base, text]) => [base, text === "installed."]).sort(), [["clash", false], ["foo", true], ["moved", true], ["pinned", true], ["split", true], ["still", true]]);
        const calls = ran.calls.filter(row => row.name === "paru" && row.args.includes("-S"));
        for (const row of calls) assert.deepEqual(row.words, [...flags, ...(row.base === "moved" ? ["--nodevel"] : []), "--makepkg", "--", ...(row.base === "split" ? ["aur/split-a", "aur/split-b"] : ["aur/" + row.base])]);
        assert.equal(calls.length, 6);
        assert.equal(ran.calls.some(row => row.name === "makepkg" || row.args.includes("--gendb")), false);
        for (const row of ran.calls.filter(row => row.name === "sudo")) for (const built of row.args.slice(2)) assert.equal(path.dirname(path.dirname(built)), file(world, "packages"));
        assert.deepEqual(["foo", "split-a", "split-b", "clash", "flag"].map(name => version(world, name)), ["2-1", "2-1", "2-1", "1-1", "1-1"]);
        assert.deepEqual([listed(report(world).ready), listed(report(world).flagged)], [["clash"], ["flag"]]);
        world.conflicts = [];
        ran = press(world);
        assert.deepEqual([ran.status, ran.lines], [0, { clash: "installed." }], ran.text);
        assert.match(press(world).text, /prepared=none/);
    },
    // What changed since the night installs nothing and names its reason.
    stale() {
        const names = ["recipe", "installed", "file", "extra", "fine"], world = create({ recipes: Object.fromEntries(names.map(name => [name, {}])) });
        night(world, "night-1");
        commit(world, "recipe", { PKGBUILD: "pkgbase=recipe\nnext\n" });
        setVersion(world, "installed", "3-1");
        fs.rmSync(file(world, "packages/file/file-2-1-any.pkg.tar.zst"));
        world.order.extra = ["REPO DEP extra libnew", "AUR TARGET extra extra"];
        assert.deepEqual(listed(report(world).ready), ["extra", "fine", "recipe"]);
        const ran = press(world);
        assert.equal(ran.status, 1);
        assert.equal(ran.lines.fine, "installed.");
        assert.equal(new Set(names.map(name => ran.lines[name])).size, names.length, ran.text);
        assert.match(ran.lines.extra, /libnew/);
        assert.match(ran.text, /refused base=recipe cause=recipe/);
        assert.deepEqual(ran.calls.filter(row => row.name === "paru" && row.args.includes("-S")).map(row => row.base).sort(), ["fine", "recipe"]);
        assert.deepEqual(names.map(name => version(world, name)), ["1-1", "3-1", "1-1", "1-1", "2-1"]);
        const qt = create({ recipes: { foo: {} } });
        night(qt, "night-1");
        setVersion(qt, "qt6-base", "6.9.2-1");
        assert.equal(press(qt).status, 1);
        assert.equal(version(qt, "foo"), "1-1");
    },
    // paru's makepkg in its own right: each refusal holds without the checks
    // the press makes before its call.
    guard() {
        const world = create({ recipes: { foo: {}, other: {} } });
        night(world, "night-1");
        const run = fs.mkdtempSync(path.join(world.env.XDG_RUNTIME_DIR, "vgshell/updates/prepared-")), clones = path.join(world.env.XDG_CACHE_HOME, "paru/clone");
        fs.mkdirSync(clones, { recursive: true });
        for (const base of ["foo", "other"]) cp.execFileSync("/usr/bin/git", ["clone", "--quiet", path.join(world.root, "aur", base), path.join(clones, base)]);
        cp.execFileSync("/usr/bin/git", ["clone", "--quiet", path.join(world.root, "aur/foo"), path.join(world.root, "home/foo")]);
        const { tree: own } = report(world).ready.find(row => row.base === "foo");
        fs.writeFileSync(path.join(run, "press.json"), JSON.stringify({ base: "foo", tree: own, anyway: false, clones }));
        const guard = cwd => {
            fs.rmSync(path.join(run, "refused"), { force: true });
            const ran = cp.spawnSync(path.join(tree, "bin/vgshell-pkg"), ["prepared-build", "--run", run, "--", "--packagelist", "--ignorearch"], { cwd, env: env(world), encoding: "utf8" });
            return [ran.status, ran.stdout, fs.existsSync(path.join(run, "refused")) ? fs.readFileSync(path.join(run, "refused"), "utf8") : null];
        };
        const foo = path.join(clones, "foo"), built = file(world, "packages/foo/foo-2-1-any.pkg.tar.zst");
        assert.deepEqual(guard(foo), [0, built + "\n", null]);
        assert.deepEqual(guard(path.join(clones, "other")), [1, "", "base"]);
        assert.deepEqual(guard(path.join(world.root, "home/foo")), [1, "", "base"]);
        setVersion(world, "qt6-base", "6.9.2-1");
        assert.deepEqual(guard(foo), [1, "", "qt"]);
        setVersion(world, "qt6-base", "6.9.1-1");
        setVersion(world, "foo", "3-1");
        assert.deepEqual(guard(foo), [1, "", "installed"]);
        setVersion(world, "foo", "1-1");
        fs.renameSync(built, built + ".gone");
        assert.deepEqual(guard(foo), [1, "", "file"]);
        fs.renameSync(built + ".gone", built);
        fs.appendFileSync(path.join(foo, "PKGBUILD"), "next\n");
        worlds.git(foo, "commit", "--quiet", "--all", "-m", "next");
        assert.deepEqual(guard(foo), [1, "", "recipe"]);
    },
    // Update anyway builds the one flagged tree the prompt showed.
    anyway() {
        const world = create({ recipes: { foo: {}, flag: { text: "UNEXPECTED" } }, plan: { order: { flag: ["REPO DEP extra libflag", "AUR TARGET flag flag"] } } });
        night(world, "night-1");
        const { tree: shown } = report(world).flagged[0];
        assert.match(press(world, "--anyway", "flag", "0".repeat(40)).text, /prepared=unknown base=flag/);
        assert.match(press(world, "--anyway", "foo", report(world).ready[0].tree).text, /prepared=unknown base=foo/);
        world.order.flag.unshift("REPO DEP extra libnew");
        let ran = press(world, "--anyway", "flag", shown);
        assert.deepEqual([ran.status, bases(ran.calls, "makepkg")], [1, []]);
        assert.match(ran.lines.flag, /libnew/);
        assert.doesNotMatch(ran.lines.flag, /libflag/);
        world.order.flag.shift();
        commit(world, "flag", { PKGBUILD: "pkgbase=flag\nUNEXPECTED again\n" });
        ran = press(world, "--anyway", "flag", shown);
        assert.deepEqual([ran.status, bases(ran.calls, "makepkg"), version(world, "flag")], [1, [], "1-1"], ran.text);
        night(world, "night-2");
        ran = press(world, "--anyway", "flag", report(world).flagged[0].tree);
        assert.deepEqual([ran.status, ran.lines], [0, { flag: "installed." }], ran.text);
        assert.ok(bases(ran.calls, "makepkg").every(base => base === "flag") && ran.calls.some(row => row.name === "makepkg" && row.args.includes("-feA")));
        assert.deepEqual(ran.calls.find(row => row.name === "paru" && row.args.includes("-S")).words, [...flags, "--makepkg", "--", "aur/flag"]);
        assert.deepEqual([version(world, "flag"), version(world, "foo"), report(world).flagged], ["2-1", "1-1", []]);
    },
    // What the built files themselves need, beyond what the recipe declares.
    needs() {
        const world = create({ recipes: { foo: {}, late: {}, split: { names: ["split-a", "split-b"] }, soname: {}, flag: { text: "UNEXPECTED" } }, plan: {
            order: { "split-a": ["AUR TARGET split split-a"], "split-b": ["AUR TARGET split split-b"], flag: ["REPO DEP extra libflag", "AUR TARGET flag flag"] },
            info: { foo: ["depend = glib>=2"], late: ["depend = glib", "depend = libnew>=2"], "split-a": ["depend = split-b=2", "depend = libown.so=1-64", "depend = virtual"],
                "split-b": ["provides = libown.so=1-64", "provides = virtual=2"], soname: ["provides = libz.so=1-64", "depend = libz.so=2-64"], flag: ["depend = libflag", "depend = libhidden"] } } });
        setVersion(world, "glib", "2-1");
        night(world, "night-1");
        assert.deepEqual(listed(report(world).ready), ["foo", "split"]);
        assert.match(waits(world, "late"), /libnew>=2/);
        assert.doesNotMatch(waits(world, "late"), /glib/);
        assert.match(waits(world, "soname"), /libz\.so=2-64/);
        // The next night builds what it can install by then, reviewed once.
        setVersion(world, "libnew", "2-1");
        assert.deepEqual(bases(night(world, "night-2"), "codex"), []);
        assert.deepEqual(listed(report(world).ready), ["foo", "late", "split"]);
        // A dependency removed since stops that base alone at the press.
        const at = path.join(world.root, "installed");
        fs.writeFileSync(at, fs.readFileSync(at, "utf8").replace("libnew 2-1\n", ""));
        let ran = press(world);
        assert.deepEqual([ran.status, ran.lines.foo, ran.lines.split], [1, "installed.", "installed."], ran.text);
        assert.match(ran.lines.late, /libnew>=2/);
        assert.equal(ran.calls.some(row => row.name === "paru" && row.args.includes("-S") && row.base === "late"), false);
        // Update anyway: the prompt named libflag and not libhidden. The
        // second press finds the files the first one built.
        const { tree: shown, brings } = report(world).flagged[0];
        assert.deepEqual(brings, ["libflag"]);
        world.env.PKGDEST = path.join(world.root, "built");
        fs.mkdirSync(world.env.PKGDEST);
        for (const builds of [true, false]) {
            ran = press(world, "--anyway", "flag", shown);
            assert.equal(ran.status, 1, ran.text);
            assert.match(ran.lines.flag, /libhidden/);
            assert.doesNotMatch(ran.lines.flag, /libflag/);
            assert.equal(ran.calls.some(row => row.name === "makepkg" && row.args.includes("-feA")), builds);
            assert.equal(ran.calls.some(row => row.name === "sudo"), false);
        }
        setVersion(world, "libhidden", "1-1");
        ran = press(world, "--anyway", "flag", shown);
        assert.deepEqual([ran.status, ran.lines, version(world, "flag")], [0, { flag: "installed." }, "2-1"], ran.text);
    },
    // Who may press, and a press the user stops.
    terminal() {
        const world = create({ recipes: { foo: {}, bar: {} }, plan: { cancels: ["foo"] } });
        night(world, "night-1");
        save(world);
        const outside = cp.spawnSync("/usr/bin/setsid", ["-w", path.join(tree, "bin/vgshell-pkg"), "install-prepared"], { env: env(world), encoding: "utf8", input: "" });
        assert.match(outside.stderr, /install-prepared=no-terminal/);
        const lock = path.join(world.env.XDG_RUNTIME_DIR, "vgs-tui-updates.lock"), held = fs.openSync(lock, "a");
        assert.equal(cp.spawnSync("/usr/bin/flock", ["-n", "3"], { stdio: ["ignore", "ignore", "ignore", held] }).status, 0);
        assert.match(press(world).text, /updates=running/);
        fs.closeSync(held);
        const ran = press(world);
        assert.deepEqual([ran.status, ran.calls.filter(row => row.name === "paru" && row.args.includes("-S")).length], [1, 1], ran.text);
        assert.deepEqual([version(world, "foo"), version(world, "bar")], ["1-1", "1-1"]);
        assert.deepEqual(listed(report(world).ready), ["bar", "foo"]);
    },
    // An hour for a package, its agent included, and three for the night, in
    // a copy whose hour is six seconds.
    limits() {
        const fast = path.join(scratch, "fast-tree"), source = path.join(fast, "bin/lib/pkg-prepare.js");
        fs.cpSync(tree, fast, { recursive: true, verbatimSymlinks: true });
        const text = fs.readFileSync(source, "utf8");
        assert.equal(text.split("3600 * 1000").length, 2);
        fs.writeFileSync(source, text.replace("3600 * 1000", "6000"));
        const slow = ["slow-1", "slow-2", "slow-3"], world = create({ recipes: Object.fromEntries(["quick", ...slow, "late"].map(name => [name, {}])),
            review: { ...REVIEWED, enabled: false }, plan: { builds: Object.fromEntries(slow.map(name => [name, "sleeps"])) } });
        const calls = night(world, "night-1", { at: fast });
        assert.deepEqual(listed(report(world).ready), ["quick"]);
        assert.deepEqual(bases(calls, "makepkg"), ["quick", ...slow]);
        assert.ok(waits(world, "slow-1") && waits(world, "late") && waits(world, "late") !== waits(world, "slow-1"));
        for (const pid of fs.readFileSync(path.join(world.root, "sleepers"), "utf8").trim().split("\n")) assert.equal(fs.existsSync("/proc/" + pid), false, "a build outlived its limit");
        const agent = create({ recipes: { foo: {} }, plan: { agentSleeps: true } });
        assert.deepEqual(bases(night(agent, "night-1", { at: fast }), "makepkg"), []);
        assert.equal(waits(agent, "foo"), waits(world, "slow-1"));
    }
};
let failed = false;
try {
    for (const [name, row] of Object.entries(ROWS)) {
        if (only.length && !only.includes(name)) continue;
        try { row(); console.log("  ok    " + name); }
        catch (error) { failed = true; console.log("  FAIL  " + name + ": " + (error.stack || error)); }
    }
} finally {
    cp.spawnSync("/usr/bin/chmod", ["-R", "u+rwX", "--", scratch]);
    fs.rmSync(scratch, { recursive: true, force: true });
}
process.exitCode = failed ? 1 : 0;
