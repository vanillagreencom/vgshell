#!/usr/bin/env node
// Stand-ins for one world of prepare-test.js: paru, makepkg, git, pacman,
// bsdtar, sudo, codex and the installed Quickshell. Each reads its answers from the
// world's plan.json and logs its call to tools.jsonl. None reaches the
// network, the host's packages or a real account.
"use strict";
const fs = require("node:fs"), path = require("node:path"), cp = require("node:child_process");
const root = process.env.REVIEW_WORLD, name = path.basename(process.argv[1]), args = process.argv.slice(2);
const plan = JSON.parse(fs.readFileSync(path.join(root, "plan.json"), "utf8"));
const log = extra => fs.appendFileSync(path.join(root, "tools.jsonl"), JSON.stringify({ name, args, ...extra }) + "\n");
const targets = () => args.slice(args.indexOf("--") + 1);
const fail = (text, status = 1) => { process.stderr.write(text + "\n"); process.exit(status); };
// The base plan.order says builds a package, its own name by default.
const baseOf = item => plan.order[item]?.find(row => row.startsWith("AUR TARGET ")).split(" ")[2] || item;
const installed = () => new Map(fs.readFileSync(path.join(root, "installed"), "utf8").trim().split("\n").map(row => row.split(" ")));
const recipeNames = clone => fs.readFileSync(path.join(clone, ".SRCINFO"), "utf8").match(/^pkgname = .+$/gm).map(row => row.slice(10));
// What every unattended child must hold: no terminal and no input.
function alone() {
    let terminal = true;
    try { fs.closeSync(fs.openSync("/dev/tty", "r+")); } catch (_) { terminal = false; }
    return { terminal, input: fs.readFileSync(0).length };
}

if (name === "git") {
    if (args.includes("ls-remote")) {
        const head = plan.heads[args.at(-2)];
        log({ head });
        if (!head) fail("fatal: unreachable", 128);
        console.log(head + "\t" + args.at(-1));
    } else process.exit(cp.spawnSync("/usr/bin/git", args, { stdio: "inherit" }).status ?? 1);
} else if (name === "pacman") {
    if (args.includes("-Qql")) {
        if (!plan.engine) fail("error: package 'vgshell-quickshell' was not found");
        console.log(path.join(root, "engine/bin/quickshell"));
    } else if (args[0] === "-T") {
        const unmet = targets().filter(item => !installed().has(/^[^<>=]*/.exec(item)[0]));
        log({ unmet });
        for (const item of unmet) console.log(item);
        process.exit(unmet.length ? 127 : 0);
    } else if (args.includes("-Q")) {
        const rows = installed(), wanted = args.includes("--") ? targets() : [...rows.keys()];
        for (const item of wanted) if (rows.has(item)) console.log(item + " " + rows.get(item));
        process.exit(wanted.every(item => rows.has(item)) ? 0 : 1);
    } else fail("unexpected pacman");
} else if (name === "quickshell") {
    if (plan.engine === "mismatch") {
        process.stdout.write("\x1b[31mCOMPATIBILITY WARNING: Quickshell was built against Qt 6.9.0 but the system has updated to Qt 6.9.1 without rebuilding the package. This is likely to cause crashes, so you must rebuild the quickshell package.\n\x1b[0m");
        process.exit(1);
    }
} else if (name === "bsdtar") {
    // A stand-in package file is its own .PKGINFO.
    if (args[0] !== "-xOqf" || args[2] !== ".PKGINFO") fail("unexpected bsdtar");
    process.stdout.write(fs.readFileSync(args[1], "utf8"));
} else if (name === "sudo") {
    if (args[0] === "-k" || args[0] === "-n") process.exit(0);
    // Only paru's pacman -U at the press installs.
    log();
    const rows = installed();
    for (const file of args.slice(args.indexOf("-U") + 1)) {
        const words = path.basename(file).split("-");
        if (!fs.existsSync(file)) fail("error: missing " + file);
        rows.set(words.slice(0, -3).join("-"), words.slice(-3, -1).join("-"));
    }
    fs.writeFileSync(path.join(root, "installed"), [...rows].map(row => row.join(" ")).join("\n") + "\n");
} else if (name === "codex") {
    if (args.join(" ") === "login status") fail(plan.signedOut ? "Not logged in" : "Logged in using ChatGPT", plan.signedOut ? 1 : 0);
    const folder = /The review directory is `([^`]+)`/.exec(args.at(-1))[1], [base] = fs.readdirSync(path.join(folder, "build"));
    const packages = fs.readFileSync(path.join(folder, "packages.txt"), "utf8").split("\n");
    log({ base, ...alone(), recipe: packages.find(row => row.startsWith("recipe ")), diff: fs.existsSync(path.join(folder, "recipe", base + ".diff")) });
    if (plan.agentFails) process.exit(4);
    if (plan.agentSleeps) cp.spawnSync("sleep", ["60"]);
    const flagged = fs.readFileSync(path.join(folder, "build", base, "PKGBUILD"), "utf8").includes("UNEXPECTED");
    fs.writeFileSync(path.join(folder, "verdict"), flagged ? "verdict flagged\nflag " + base + " It sends files away.\n" : "verdict clean\n", { mode: 0o600 });
} else if (name === "makepkg") {
    // makepkg's own folders: PKGDEST, else the recipe's.
    const base = path.basename(process.cwd()), dest = process.env.PKGDEST || process.cwd(), how = plan.builds?.[base];
    const files = recipeNames(".").map(item => path.join(dest, item + "-" + (plan.versions[base] || "2-1") + "-any.pkg.tar.zst"));
    if (args.includes("--packagelist")) { console.log(files.join("\n")); process.exit(0); }
    // Only the unattended build names a folder for its downloads.
    const attended = process.env.SRCDEST === undefined;
    log({ base, recipe: fs.statSync("PKGBUILD").mode & 0o777, attended, downloads: process.env.SRCDEST ?? null, confined: process.env.FIXTURE_NO_NEW_PRIVS === "1", ...(attended ? {} : alone()) });
    if (args.includes("--verifysource") || args.some(word => /^-of/.test(word))) process.exit(0);
    if (how === "fails") fail("==> ERROR: A failure occurred in check().\n    Aborting...", 4);
    if (how === "sleeps") {
        const child = cp.spawn("sleep", ["60"]);
        fs.appendFileSync(path.join(root, "sleepers"), process.pid + "\n" + child.pid + "\n");
        return;
    }
    // A build's leftover daemon keeps its output open.
    if (how === "daemon") cp.spawn("sleep", ["8"], { detached: true, stdio: ["ignore", "inherit", "inherit"] }).unref();
    // Go's module cache holds folders without the write bit.
    if (!attended) {
        fs.mkdirSync("src/cache", { recursive: true });
        fs.writeFileSync("src/cache/file", "");
        fs.chmodSync("src/cache", 0o555);
    }
    for (const [at, file] of files.entries()) fs.writeFileSync(file, "# built\n" + (plan.info?.[recipeNames(".")[at]] || []).join("\n") + "\n");
} else if (name === "paru") {
    if (args.includes("-Po")) {
        log();
        if (plan.offline) fail("error: could not reach the AUR");
        const rows = new Set(targets().flatMap(item => plan.order[item] || ["AUR TARGET " + item + " " + item]));
        console.log([...rows].join("\n"));
    } else if (args.includes("-G")) {
        log();
        for (const item of targets()) {
            const base = baseOf(item.replace(/^aur\//, ""));
            if (!fs.existsSync(base)) cp.execFileSync("/usr/bin/git", ["clone", "--quiet", path.join(root, "aur", base), base]);
        }
    } else if (args.includes("-S")) {
        // paru 2.2.1: a conflict stops before the download, then the clone
        // takes the AUR's commit, and makepkg runs in it (install.rs:520-660).
        const at = args.indexOf("--makepkg"), guard = args[at + 1], names = targets().map(item => item.replace(/^aur\//, ""));
        const base = baseOf(names[0]), clone = path.join(process.env.XDG_CACHE_HOME, "paru/clone", base);
        log({ base, words: args.filter((_, index) => index !== at + 1), targets: targets() });
        if (plan.conflicts?.includes(base)) fail("error: can not install conflicting packages with --noconfirm");
        if (plan.cancels?.includes(base)) process.kill(process.pid, "SIGINT");
        fs.rmSync(clone, { recursive: true, force: true });
        cp.execFileSync("/usr/bin/git", ["clone", "--quiet", path.join(root, "aur", base), clone]);
        const make = (words, output) => cp.spawnSync(guard, words, { cwd: clone, encoding: "utf8", stdio: ["inherit", output ? "pipe" : "inherit", "inherit"] });
        if (make(["--verifysource", "-Af", "-Cc"]).status !== 0) fail("error: failed to download sources for '" + base + "'");
        if (make(["-ofA", "-C"]).status !== 0) fail("error: failed to build '" + base + "'");
        // A failed listing ends the base too (exec.rs command_output).
        const listing = make(["--packagelist", "--ignorearch"], true), list = listing.stdout.trim().split("\n");
        if (listing.status !== 0) fail("error: failed to list '" + base + "'");
        const files = list.filter(file => names.some(item => path.basename(file).startsWith(item + "-")));
        if (!files.every(file => fs.existsSync(file)) && make(["-feA", "--noconfirm", "--noprepare", "--holdver", "-c"]).status !== 0) fail("error: failed to build '" + base + "'");
        process.exit(cp.spawnSync("sudo", ["pacman", "-U", ...files], { stdio: "inherit" }).status);
    } else { log(); fail("unexpected paru"); }
} else fail("unexpected " + name);
