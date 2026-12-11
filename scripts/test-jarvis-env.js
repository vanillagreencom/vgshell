#!/usr/bin/env node
// Behavioral tests and one-rule mutations of scripts/lib/jarvis-env.sh.
// All cases, including mutations, run inside an outer user/network/PID
// namespace. Its synthetic 192.0.2.1 listener is the outbound control:
// removing the inner network namespace reaches it, never the real network.
// Missing host tools or namespaces exit 77, including during a control.
// loads: shell/plugins/vgs.jarvis/* -- the controls copy the plugin files they list
// loads: scripts/smoke/startup-controls.py scripts/smoke/mutate.py scripts/smoke/mutation_core.py scripts/qml_controls.py scripts/qml_source.py -- the generated launcher control and daemon preparation use the structural editor
"use strict";
const assert = require("node:assert/strict");
const cp = require("node:child_process");
const fs = require("node:fs");
const net = require("node:net");
const path = require("node:path");
const os = require("node:os");
const vm = require("node:vm");

const helper = path.join(__dirname, "lib/jarvis-env.sh");
const probe = path.join(__dirname, "fixtures/jarvis-env/probe.py");
const systemPath = "/usr/bin:/usr/sbin:/bin:/sbin";
class Unavailable extends Error {}

function run(command, args, env, timeout = 60000, options = {}) {
    const result = cp.spawnSync(command, args,
        { ...options, env, cwd: env.HOME, encoding: "utf8", timeout, killSignal: "SIGTERM" });
    if (result.error?.code === "ENOENT") throw new Unavailable("missing=" + command);
    if (result.error) throw result.error;
    if (result.signal) throw new Error("test-jarvis-env: child-signal=" + result.signal);
    if (result.status === 77) throw new Unavailable(result.stderr);
    return result;
}

// short is a fresh directory under /tmp, so the runtime parent and the
// socket-limit edge cases do not grow with the checkout path.
function explicitEnv(root, short) {
    return { PATH: systemPath, HOME: path.join(root, "parent-home"), TMPDIR: root, LC_ALL: "C",
        XDG_RUNTIME_DIR: path.join(short, "run"),
        JARVIS_TEST_SCRATCH_ROOT: root, JARVIS_PARENT_ONLY: "scrub-me", VGS_TEST_RUN: "1" };
}

// This is the suite's namespace supervisor, not a CLI world owner with TERM
// traps. SIGKILL is required because unshare --fork ignores TERM while waiting.
function runNamespace(args, env, timeout = 180000) {
    return cp.spawnSync("/usr/bin/unshare",
        ["-rn", "--pid", "--fork", "--mount-proc", "--kill-child", "--", ...args],
        { env, cwd: env.HOME, encoding: "utf8", timeout, killSignal: "SIGKILL" });
}

function namespaceTimeout(root, short) {
    const env = explicitEnv(root, short);
    const lock = path.join(root, "timeout.lock");
    const started = process.hrtime.bigint();
    // A real timeout: the fixture has a live descendant and output pipe, and
    // must be cancelled before it emits its natural-expiration marker.
    const result = runNamespace(["/usr/bin/python3", probe, "timeout-world", lock], env, 1000);
    assert.equal(result.error?.code, "ETIMEDOUT");
    assert.match(result.stdout, /"root": null/, "the descendant must start before timeout");
    assert.equal(result.signal, "SIGKILL");
    assert.doesNotMatch(result.stdout, /fixture=expired/, "timeout must stop the running fixture");
    assert.equal(run("/usr/bin/python3", [probe, "acquire", lock], env).status, 0, "timeout must end the descendant");
    console.log("  ok    namespace-timeout elapsed-ms=" + Number(process.hrtime.bigint() - started) / 1e6);
}

async function main() {
    if (process.argv[2] === "--namespace-timeout") {
        namespaceTimeout(process.argv[3], process.argv[4]);
        return;
    }
    if (process.argv[2] !== "--inside") {
        const parent = os.tmpdir();
        fs.mkdirSync(parent, { recursive: true });
        const root = fs.realpathSync(fs.mkdtempSync(path.join(parent, "je-")));
        const short = fs.realpathSync(fs.mkdtempSync("/tmp/je-"));
        fs.mkdirSync(path.join(root, "parent-home"));
        fs.mkdirSync(path.join(short, "run"), { mode: 0o700 });
        try {
            const result = runNamespace([process.execPath, __filename, "--inside", root, short], explicitEnv(root, short));
            if (result.error?.code === "ENOENT") throw new Unavailable("missing=unshare");
            if (result.error) throw result.error;
            process.stdout.write(result.stdout);
            process.stderr.write(result.stderr);
            if (result.signal) throw new Error("test-jarvis-env: child-signal=" + result.signal);
            // The inner suite writes this only after namespace creation.
            if (!fs.existsSync(path.join(root, "started"))) throw new Unavailable("reason=namespaces-unavailable");
            process.exitCode = result.status;
        } finally {
            fs.rmSync(root, { recursive: true, force: true });
            fs.rmSync(short, { recursive: true, force: true });
        }
        return;
    }

    const root = process.argv[3];
    const short = process.argv[4];
    const env = explicitEnv(root, short);
    const runtimeParent = env.XDG_RUNTIME_DIR;
    fs.writeFileSync(path.join(root, "started"), "");
    for (const args of [["link", "set", "lo", "up"], ["addr", "add", "192.0.2.1/32", "dev", "lo"]]) {
        const result = run("/usr/bin/ip", args, env);
        assert.equal(result.status, 0, result.stderr);
    }
    const server = net.createServer(stream => stream.end());
    await new Promise((resolve, reject) => { server.once("error", reject); server.listen(0, "192.0.2.1", resolve); });
    const port = String(server.address().port);
    const standins = path.join(root, "standins");
    const missing = path.join(root, "missing");
    fs.mkdirSync(standins);
    fs.mkdirSync(missing);
    fs.writeFileSync(path.join(standins, "jarvis-standin"), "#!/bin/sh\nprintf 'standin=ok\\n'\n", { mode: 0o700 });
    // A harmless host-command fixture, outside the world's PATH. Appending
    // the caller's PATH must make the missing-stand-in case turn red.
    const hostTools = path.join(root, "parent-tools");
    fs.mkdirSync(hostTools);
    fs.writeFileSync(path.join(hostTools, "jarvis-standin"), "#!/bin/sh\nprintf 'standin=host-fallback\\n'\n", { mode: 0o700 });
    fs.writeFileSync(path.join(hostTools, "sudo"), "#!/bin/sh\nprintf 'auth=parent-standin\\n'\n", { mode: 0o700 });
    env.PATH = hostTools + ":" + systemPath;
    const parentNamespaces = ["user", "net", "pid"].map(kind => fs.readlinkSync("/proc/self/ns/" + kind));
    const source = fs.readFileSync(helper, "utf8");
    let controls = 0;
    let cases = 0;

    function cli(file, directory, ...args) {
        return run("/bin/bash", ["--noprofile", "--norc", file, directory, "--", ...args], env);
    }
    function good(file, mode, ...args) {
        const result = cli(file, standins, "python3", probe, mode, ...args);
        assert.equal(result.status, 0, mode + ": " + result.stderr);
        cases++;
        return result;
    }
    function missingStandin(file) {
        const result = cli(file, missing, "bash", "-c", "jarvis-standin");
        assert.equal(result.status, 127, result.stdout + result.stderr);
    }
    function missingAuth(file) {
        // Lookup only. A broken PATH must never execute a host auth program.
        const result = cli(file, missing, "bash", "-c", "command -v sudo");
        assert.equal(result.status, 1, result.stdout + result.stderr);
        assert.equal(result.stdout, "");
    }
    function outbound(file) {
        const result = cli(file, standins, "python3", probe, "outbound", port);
        assert.equal(result.status, 1, result.stdout + result.stderr);
        assert.equal(result.stderr.trim(), "outbound=blocked errno=101");
    }
    function mutationFile(name, old, replacement, count = 1) {
        assert.equal(source.split(old).length - 1, count, name + ": mutation match");
        const changed = source.split(old).join(replacement);
        assert.notEqual(changed, source);
        const file = path.join(root, name + ".sh");
        fs.writeFileSync(file, changed);
        assert.equal(run("/bin/bash", ["-n", file], env).status, 0, name + ": syntax");
        return file;
    }
    function mutation(name, old, replacement, check, count = 1) {
        const file = mutationFile(name, old, replacement, count);
        assert.throws(() => check(file), assert.AssertionError, name + ": test must turn red");
        controls++;
        console.log("  ok    control=" + name);
    }
    function refusal(directory, key, file = helper) {
        const result = cli(file, directory, "true");
        assert.equal(result.status, 1, result.stderr);
        assert.equal(result.stderr.trim(), key);
    }
    function scratchLocation(file, parent, overrides = {}) {
        const result = run("/bin/bash", [file, standins, "--", "python3", probe, "scratch-parent", parent],
            { ...env, ...overrides });
        assert.equal(result.status, 0, result.stderr);
        const allocated = result.stdout.trim();
        assert.equal(path.dirname(allocated), fs.realpathSync(parent));
        assert.equal(fs.existsSync(allocated), false, "owner removes the allocated world");
    }
    function scratchRefusal(file, parent, key) {
        const result = run("/bin/bash", [file, standins, "--", "true"],
            { ...env, JARVIS_TEST_SCRATCH_ROOT: parent });
        assert.equal(result.status, 1, result.stderr);
        assert.equal(result.stdout, "");
        assert.equal(result.stderr.trim(), key);
    }
    // A runtime parent whose session bus socket, PARENT/jv-XXXXXXXX/session.bus,
    // is BYTES long: the parent's length plus 24.
    function edgeParent(bytes) {
        const parent = path.join(short, "e".repeat(bytes - 24 - Buffer.byteLength(short) - 1));
        fs.rmSync(parent, { recursive: true, force: true });
        fs.mkdirSync(parent, { mode: 0o700 });
        assert.equal(Buffer.byteLength(parent) + 24, bytes);
        return parent;
    }
    function socketRefusal(file) {
        const scratch = fs.mkdtempSync(path.join(root, "refused-"));
        const parent = edgeParent(100);
        const result = run("/bin/bash", [file, standins, "--", "true"],
            { ...env, JARVIS_TEST_SCRATCH_ROOT: scratch, XDG_RUNTIME_DIR: parent });
        assert.equal(result.status, 1, result.stderr);
        assert.equal(result.stdout, "");
        assert.match(result.stderr, /^jarvis-env: scratch=socket-path-too-long bytes=100 max=99 path=.+\/jv-[^/]{8}\/session\.bus\n$/);
        assert.deepEqual(fs.readdirSync(scratch), [], "refusal removes the fresh allocated world");
        assert.deepEqual(fs.readdirSync(parent), [], "refusal removes the fresh runtime directory");
    }
    function socketEdge(file) {
        const parent = edgeParent(99);
        const result = run("/bin/bash", [file, standins, "--", "python3", probe, "runtime", "XDG_RUNTIME_DIR", parent, env.HOME],
            { ...env, XDG_RUNTIME_DIR: parent });
        assert.equal(result.status, 0, result.stderr);
        assert.deepEqual(fs.readdirSync(parent), []);
    }
    function longScratchStarts(file) {
        const scratch = path.join(root, "long-" + "x".repeat(107));
        assert.ok(Buffer.byteLength(scratch) >= 120);
        fs.mkdirSync(scratch, { recursive: true });
        const result = run("/bin/bash", [file, standins, "--", "python3", probe, "buses"],
            { ...env, JARVIS_TEST_SCRATCH_ROOT: scratch });
        assert.equal(result.status, 0, result.stderr);
        assert.deepEqual(fs.readdirSync(scratch), []);
    }
    function defaultRuntime(file) {
        const unset = { ...env };
        delete unset.XDG_RUNTIME_DIR;
        const result = run("/bin/bash", [file, standins, "--", "python3", probe, "runtime", "XDG_RUNTIME_DIR", "/tmp", unset.HOME], unset);
        assert.equal(result.status, 0, result.stderr);
    }
    function clearRuntime() {
        for (const name of fs.readdirSync(runtimeParent)) fs.rmSync(path.join(runtimeParent, name), { recursive: true, force: true });
    }
    function harnessIsolation(fragment, overrides, expected, sourceTree = path.resolve(__dirname, "..")) {
        const sandbox = path.join(root, "harness");
        fs.mkdirSync(path.join(sandbox, "jarvis-world/standins"), { recursive: true });
        const script = 'source_repo="$1"; sandbox="$2"\n' + fragment;
        const result = cp.spawnSync("/bin/bash", ["-c", script, "probe", sourceTree, sandbox],
            { env: { ...env, ...overrides }, cwd: env.HOME,
                encoding: "utf8", timeout: 60000 });
        assert.equal(result.error, undefined);
        assert.equal(result.signal, null);
        assert.equal(result.status, expected, result.stdout + result.stderr);
        assert.equal(result.stdout.trim(), expected === 77
            ? "qml-smoke: status=not-measured reason=jarvis-isolation"
            : "qml-smoke: jarvis-isolation=failed exit=1");
    }

    async function cancellation(file, signal) {
        const lock = path.join(root, "cancel.lock");
        const started = process.hrtime.bigint();
        // The owned group is a safety net for intentionally broken copies.
        // The assertion samples cleanup before this fallback removes anything.
        const launcher = cp.spawn("/bin/bash",
            ["--noprofile", "--norc", file, standins, "--", "python3", probe, "cancel", lock],
            { env, cwd: env.HOME, detached: true, stdio: ["ignore", "pipe", "pipe"] });
        let stdout = "", stderr = "", world, atExit, forced = false;
        const closed = new Promise((resolve, reject) => {
            launcher.once("error", reject);
            launcher.once("close", (code, received) => resolve({ code, signal: received }));
        });
        const ready = new Promise((resolve, reject) => {
            launcher.stdout.on("data", data => {
                stdout += data;
                if (!world && stdout.includes("\n")) {
                    try {
                        world = JSON.parse(stdout.split("\n")[0]).root;
                        resolve();
                    } catch (error) { reject(error); }
                }
            });
            launcher.once("error", reject);
            launcher.once("close", code => {
                if (!world) reject(code === 77 ? new Unavailable(stderr) : new Error("cancellation fixture did not start: " + stderr));
            });
        });
        launcher.stderr.on("data", data => { stderr += data; });
        launcher.once("exit", () => {
            atExit = { removed: world && !fs.existsSync(world),
                runtimeRemoved: fs.readdirSync(runtimeParent).length === 0,
                descendantEnded: run("/usr/bin/python3", [probe, "acquire", lock], env).status === 0 };
        });
        const watchdog = setTimeout(() => {
            forced = true;
            try { process.kill(-launcher.pid, "SIGKILL"); } catch (error) {
                if (error.code !== "ESRCH") throw error;
            }
        }, 5000); // Bounds a deliberately broken cleanup control, never a pass.
        try {
            await ready;
            assert.equal(launcher.kill(signal), true, "signal the exact CLI PID");
            const result = await closed; // close also proves both output pipes reached EOF.
            assert.equal(forced, false, "cancellation must not need the test watchdog");
            assert.equal(atExit.removed, true, "scratch must be removed before the CLI exits");
            assert.equal(atExit.runtimeRemoved, true, "the runtime directory must be removed before the CLI exits");
            assert.equal(atExit.descendantEnded, true, "descendant must end before the CLI exits");
            assert.doesNotMatch(stdout, /fixture=expired/, "cancelled fixture must not run to natural expiry");
            assert.equal(result.code, { SIGTERM: 143, SIGINT: 130, SIGHUP: 129 }[signal], stderr);
            assert.equal(result.signal, null, "the CLI must handle cancellation");
            console.log("  ok    cancellation=" + signal + " elapsed-ms=" + Number(process.hrtime.bigint() - started) / 1e6);
        } finally {
            clearTimeout(watchdog);
            // Never leave the disabled-cleanup control's process group alive.
            try { process.kill(-launcher.pid, "SIGKILL"); } catch (error) {
                if (error.code !== "ESRCH") throw error;
            }
            await closed;
            if (world) fs.rmSync(world, { recursive: true, force: true });
            clearRuntime();
        }
    }

    function cliTimeout(file) {
        const lock = path.join(root, "cli-timeout.lock");
        const record = path.join(root, "cli-timeout.json");
        fs.rmSync(record, { force: true });
        const started = process.hrtime.bigint();
        // Use the shipped synchronous caller's actual timeout path. Its TERM
        // must reach the CLI owner and close the descendant's inherited pipe.
        assert.throws(() => run("/bin/bash",
            [file, standins, "--", "python3", probe, "cli-timeout", lock, record], env, 1000),
        error => error.code === "ETIMEDOUT");
        const result = JSON.parse(fs.readFileSync(record, "utf8"));
        assert.equal(result.expired, undefined, "CLI timeout must cancel, not wait for natural expiry");
        assert.equal(fs.existsSync(result.root), false, "CLI timeout must remove scratch");
        assert.deepEqual(fs.readdirSync(runtimeParent), [], "CLI timeout must remove the runtime directory");
        assert.equal(run("/usr/bin/python3", [probe, "acquire", lock], env).status, 0, "CLI timeout must end descendants");
        console.log("  ok    cli-timeout elapsed-ms=" + Number(process.hrtime.bigint() - started) / 1e6);
    }

    function generatedLaunchers() {
        const checkout = path.resolve(__dirname, "..");
        const tree = path.join(root, "generated-tree");
        const plugin = "shell/plugins/vgs.jarvis";
        const scratch = path.join(root, "generated scratch's");
        const daemon = path.join(root, "generated-daemon.js");
        const startup = path.join(__dirname, "smoke/startup-controls.py");
        const preparer = path.join(__dirname, "fixtures/jarvis/prepare.js");
        fs.writeFileSync(daemon, 'console.log(process.env.JARVIS_TEST_ROOT);\n');
        fs.mkdirSync(path.join(tree, plugin), { recursive: true });
        // Each explicit clearEnvironment Process the fixture generator rewrites.
        const readers = {
            service: "Service.qml", keys: "Keys.qml", local: "LocalRuntime.qml", tier: "LocalTier.qml",
            clone: "CloneRuntime.qml", browser: "BrowserRuntime.qml", accounts: "Accounts.qml", models: "Accounts.qml"
        };
        for (const file of new Set(Object.values(readers)))
            fs.copyFileSync(path.join(__dirname, "..", plugin, file), path.join(tree, plugin, file));
        const decoy = '// command: ["node", root.daemon, "--tree", Quickshell.shellDir + "/.."]';
        fs.appendFileSync(path.join(tree, plugin, readers.service), "\n" + decoy + "\n");
        function prepare(fixtureTree, fixtureScratch) {
            const result = run(process.execPath, [preparer, checkout, fixtureTree, fixtureScratch], env);
            assert.equal(result.status, 0, result.stderr);
        }
        function readCommand(site, source) {
            return run("python3", ["-I", "-B", startup, "--jarvis-launcher-value", site], env,
                undefined, { input: source, maxBuffer: 64 * 1024 });
        }
        function evaluate(expression, fixtureTree) {
            return Array.from(vm.runInNewContext(expression, {
                root: { daemon, program: "fixture-keys" }, program: "fixture-accounts", wanted: "fixture-account",
                Quickshell: { shellDir: path.join(fixtureTree, "shell"), env: name => name === "FIXTURE_PRESENT" },
                Providers: { keyPresence: present => ({ generated: present("FIXTURE_PRESENT") }) }
            }));
        }
        prepare(tree, scratch);
        assert.ok(fs.readFileSync(path.join(tree, plugin, readers.service), "utf8").includes(decoy));
        const cleared = { PATH: systemPath, HOME: env.HOME, XDG_RUNTIME_DIR: runtimeParent, VGS_TEST_RUN: "1" };
        function check(command) {
            const result = run(command[0], command.slice(1), cleared);
            assert.equal(result.status, 0, result.stderr);
            const allocated = result.stdout.trim();
            assert.equal(path.dirname(allocated), fs.realpathSync(scratch));
            assert.equal(fs.existsSync(allocated), false, "generated launcher removes its J09 world");
        }
        function checkSessionLease(command) {
            // Two seeded homes: a row can switch between ready homes.
            const names = ["GeneratedHome", "GeneratedHomeTwo"];
            const commands = tree + ".commands";
            const seed = path.join(commands, ".jarvis-world-home");
            const standins = path.join(commands, ".jarvis-world-standins");
            const packageDir = path.join(tree, ".agents/skills/jarvis");
            const homeFixture = path.join(tree, "scripts/fixtures/jarvis");
            const seededDaemon = path.join(root, "seeded-daemon.js");
            const input = "generated service pipe\n";
            fs.mkdirSync(packageDir, { recursive: true });
            fs.writeFileSync(path.join(packageDir, "fixture"), "seeded package\n");
            // The mailbox library a ready home holds beside the package (fixtures/jarvis/home.js).
            fs.mkdirSync(path.join(tree, require("./fixtures/jarvis/home.js").MAILBOX_LIBRARY), { recursive: true });
            fs.mkdirSync(homeFixture, { recursive: true });
            fs.copyFileSync(path.join(__dirname, "fixtures/jarvis/home.js"), path.join(homeFixture, "home.js"));
            fs.mkdirSync(commands);
            fs.cpSync(path.join(scratch, "standins"), standins, { recursive: true });
            fs.writeFileSync(path.join(standins, "jarvis-generated-standin"), '#!/usr/bin/env sh\nprintf "private-standin\\n"\n',
                { flag: "wx", mode: 0o700 });
            fs.writeFileSync(seed, names.map(name => name + "\n").join(""), { flag: "wx", mode: 0o600 });
            fs.writeFileSync(seededDaemon, `
const fs = require("node:fs");
const path = require("node:path");
const folders = ${JSON.stringify(names)}.map(name => path.join(process.env.HOME, name));
const fixture = folders.map(folder => fs.readFileSync(path.join(folder, ".agents/skills/jarvis/fixture"), "utf8"));
const locked = folders.some(folder => fs.existsSync(path.join(folder, ".kendex-lock.json")));
const standin = require("node:child_process").execFileSync("jarvis-generated-standin", [], { encoding: "utf8" });
const input = fs.readFileSync(0, "utf8");
console.log(JSON.stringify({ home: process.env.HOME, allocated: process.env.JARVIS_TEST_ROOT,
    fixture, locked, standin, input, args: process.argv.slice(2) }));
`);
            const launch = command.map(word => word === daemon ? seededDaemon : word);
            const result = run(launch[0], launch.slice(1), cleared, undefined, { input });
            assert.equal(result.status, 0, result.stderr);
            const reading = JSON.parse(result.stdout);
            assert.deepEqual(reading, {
                home: path.join(reading.allocated, "home"), allocated: reading.allocated,
                fixture: ["seeded package\n", "seeded package\n"], locked: false, standin: "private-standin\n", input,
                args: ["--tree", path.join(tree, "shell") + "/.."]
            });
            assert.equal(path.dirname(reading.allocated), fs.realpathSync(scratch));
            assert.equal(fs.existsSync(reading.allocated), false, "session lease removes its J09 world");
            for (const name of names)
                assert.equal(fs.existsSync(path.join(cleared.HOME, name)), false, "session seed stays out of the outer home");
            cases++;

            fs.writeFileSync(seed, names[0] + "\n../" + names[1] + "\n");
            const refused = run(launch[0], launch.slice(1), cleared);
            assert.equal(refused.status, 2);
            assert.equal(refused.stdout, "");
            assert.match(refused.stderr, /^jarvis-lease: home=invalid$/m);
            controls++;
        }
        const prefix = ["env", "JARVIS_TEST_SCRATCH_ROOT=" + scratch, "bash"];
        const commands = [helper, path.join(scratch, "standins")];
        const packageTree = path.join(tree, "shell") + "/..";
        const status = path.join(__dirname, "fixtures/jarvis-setup/status.py");
        const accounts = ["node", path.join(__dirname, "fixtures/jarvis/accounts-world.js"),
            "fixture-accounts", path.join(scratch, "account-mode"), packageTree];
        const payloads = {
            keys: ["node", path.join(__dirname, "fixtures/jarvis/keys-world.js"), "fixture-keys", path.join(scratch, "key-mode")],
            local: ["python3", status, path.join(scratch, "local-mode")],
            tier: ["python3", status, "--choices", path.join(scratch, "local-tiers.json")],
            clone: ["python3", status, "--clone", path.join(scratch, "clone-status.json")],
            browser: ["node", path.join(__dirname, "fixtures/jarvis/browser-status.js"), path.join(scratch, "browser-mode")],
            accounts: [...accounts, '{"generated":true}'],
            models: [...accounts, "models", "fixture-account"]
        };
        for (const [site, file] of Object.entries(readers)) {
            const extracted = readCommand(site, fs.readFileSync(path.join(tree, plugin, file)));
            assert.equal(extracted.status, 0, extracted.stderr);
            const command = evaluate(extracted.stdout, tree);
            const service = site === "service";
            assert.deepEqual(command, service
                ? [...prefix, path.join(scratch, "lease.sh"), ...commands, daemon, packageTree]
                : [...prefix, ...commands, "--", ...payloads[site]], site + " argv");
            // Preserve the generated launch boundary. Only the reader payload is
            // a scratch probe; Service exercises its real stdin lease as well.
            if (!service) command.splice(command.indexOf("--") + 1, command.length, "node", daemon);
            check(command);
            cases++;
            if (service) {
                const missingScratch = command.filter(word => !word.startsWith("JARVIS_TEST_SCRATCH_ROOT="));
                assert.throws(() => check(missingScratch), assert.AssertionError);
                controls++;
                checkSessionLease(command);
            }
        }
        // A generated copy with the shape used before the local-tier,
        // cloned-voice and account-list readers were added.
        const older = fs.mkdtempSync(path.join(root, "je-"));
        const olderTree = path.join(older, "generated-tree");
        const olderScratch = path.join(older, "generated scratch's");
        const olderPlugin = path.join(olderTree, plugin);
        fs.mkdirSync(olderPlugin, { recursive: true });
        for (const site of ["keys", "local", "browser"])
            fs.copyFileSync(path.join(checkout, plugin, readers[site]), path.join(olderPlugin, readers[site]));
        const decoyProcess = 'Process { id: neighbor; command: ["neighbor"] }';
        const reflowedService = `Item {
    ${decoyProcess}
    Process {
        id: child
        ${decoy}
        command:
            [
                "node", root.daemon, "--tree",
                Quickshell.shellDir + "/.."
            ]
    }
}
`;
        const olderService = path.join(olderPlugin, readers.service);
        const olderAccounts = path.join(olderPlugin, readers.accounts);
        const appendedBrain = "probe.command = probe.command.concat([probeBrain]);";
        fs.writeFileSync(olderService, reflowedService);
        fs.writeFileSync(olderAccounts, `Item {
    id: root
    Process { id: probe }
    function refresh() {
        probe.command = /* launcher array */
            ["node", program, "--tree", Quickshell.shellDir + "/..", "presence", {}];
        ${appendedBrain}
        probe.running = true;
    }
}
`);
        prepare(olderTree, olderScratch);
        const preparedService = fs.readFileSync(olderService, "utf8");
        assert.ok(preparedService.includes(decoy));
        assert.ok(preparedService.includes(decoyProcess));
        const extracted = readCommand("service", preparedService);
        assert.equal(extracted.status, 0, extracted.stderr);
        assert.deepEqual(evaluate(extracted.stdout, olderTree), ["env", "JARVIS_TEST_SCRATCH_ROOT=" + olderScratch,
            "bash", path.join(olderScratch, "lease.sh"), helper, path.join(olderScratch, "standins"),
            daemon, path.join(olderTree, "shell") + "/.."]);
        const preparedAccounts = fs.readFileSync(olderAccounts, "utf8");
        assert.ok(preparedAccounts.includes(`\n        ${appendedBrain}\n        probe.running = true;`));
        const extractedAccounts = readCommand("accounts", preparedAccounts);
        assert.equal(extractedAccounts.status, 0, extractedAccounts.stderr);
        assert.deepEqual(evaluate(extractedAccounts.stdout, olderTree), ["env", "JARVIS_TEST_SCRATCH_ROOT=" + olderScratch,
            "bash", helper, path.join(olderScratch, "standins"), "--", "node",
            path.join(checkout, "scripts/fixtures/jarvis/accounts-world.js"), "fixture-accounts",
            path.join(olderScratch, "account-mode"), path.join(olderTree, "shell") + "/..", '{"generated":true}']);
        const arrayExpression = readCommand("accounts", preparedAccounts.replace(appendedBrain,
            'probe.command = ["neighbor"].concat([probeBrain]);'));
        assert.equal(arrayExpression.status, 0, arrayExpression.stderr);
        assert.equal(arrayExpression.stdout, extractedAccounts.stdout);
        const twoConstructors = readCommand("accounts", preparedAccounts.replace(appendedBrain,
            'probe.command = ["ambiguous"];'));
        assert.equal(twoConstructors.status, 2);
        assert.match(twoConstructors.stderr, /locator=Item#root\.refresh\.assignment-probe\.command matches=2/);
        const absentModels = readCommand("models", preparedAccounts);
        assert.equal(absentModels.status, 2);
        assert.match(absentModels.stderr, /locator=Item#root\.readList matches=0/);
        const ambiguous = readCommand("service", reflowedService + 'Process { id: child; command: ["ambiguous"] }\n');
        assert.equal(ambiguous.status, 2);
        assert.match(ambiguous.stderr, /locator=Process#child matches=2/);
        controls += 3;
        console.log("  ok    generated-launchers controls=missing-scratch,invalid-session-home,archived-accounts,ambiguous-accounts");
    }

    function generatedOutputGate() {
        const world = path.join(root, "gate world's");
        const sandbox = path.join(world, "tmp/vgshell-smoke.generated");
        const file = path.join(sandbox, "tree-jarvis-keys-generated/shell/plugins/vgs.jarvis/backend/jarvisd.js");
        const gate = path.join(sandbox, "jarvis-key-startup-gate");
        const seen = path.join(sandbox, "jarvis-key-startup-seen");
        const before = String.raw`#!/usr/bin/env node
// "use strict";
'use strict' /* directive */ ;
function decoy() { if (!process.stdout.write(wire + "\n")) process.stdin.pause(); }
if (wrongVersion) { refuseVersion(); }
else if (wrongArguments) { refuseArguments(); }
else {
    function write(message) {
        const wire = JSON.stringify(message);
        Protocol.accept(wire, "daemon");
        if (process.stdout.writableLength + Buffer.byteLength(wire + "\n") > Protocol.MAX_LINE_BYTES) {
            ioFailed("stdout", { code: "overflow" });
            return;
        }
        if (!process.stdout /* backpressure */ .write(wire + "\n"))
            process.stdin.pause();
    }
    process.stdin.on("end", () => release());
}
`;
        fs.mkdirSync(path.dirname(file), { recursive: true });
        fs.writeFileSync(file, before);
        const gateEnv = { ...env, VGSHELL_WORLD_ROOT: world };
        const prepare = record => run("python3", ["-I", "-B", path.join(__dirname, "smoke/mutate.py"),
            "--jarvis-gate-daemon", file, gate, record], gateEnv, undefined, { maxBuffer: 64 * 1024 });
        const prepared = prepare(seen);
        assert.equal(prepared.status, 0, prepared.stderr);
        const result = fs.readFileSync(file, "utf8");
        const needle = 'fixtureFs.appendFileSync(fixtureSeen, wire + "\\n");';
        assert.ok(result.includes("'use strict' /* directive */ ;\nconst fixtureFs"));
        assert.ok(result.includes("const fixtureGate = " + JSON.stringify(gate) + ";"));
        assert.ok(result.includes("const fixtureSeen = " + JSON.stringify(seen) + ";"));
        assert.ok(result.includes(String.raw`function decoy() { if (!process.stdout.write(wire + "\n")) process.stdin.pause(); }`));
        assert.ok(result.includes('Protocol.accept(wire, "daemon");'));
        assert.ok(result.includes('ioFailed("stdout", { code: "overflow" });\n            return;'));
        assert.ok(result.includes("        fixtureWrite(wire);\n    }"));
        assert.ok(result.includes(needle + "\n    fixturePending.push(wire);"));
        assert.ok(result.includes('process.stdin.once("end", () => clearInterval(fixtureTimer));'));
        assert.ok(result.includes('process.stdin.on("end", () => release());'));
        assert.equal(fs.existsSync(seen), false);
        cases++;

        const ambiguous = before.replace("    function write(message) {",
            "    function write(message) {}\n    function write(message) {");
        fs.writeFileSync(file, ambiguous);
        const refused = prepare(seen);
        assert.equal(refused.status, 2);
        assert.match(refused.stderr, /locator=JavaScript\.entry-else\.write matches=2/);
        assert.equal(fs.readFileSync(file, "utf8"), ambiguous);
        const outside = prepare(path.join(root, "jarvis-key-startup-seen"));
        assert.equal(outside.status, 2);
        assert.match(outside.stderr, /unsafe-path=jarvis-gate-records/);
        assert.equal(fs.readFileSync(file, "utf8"), ambiguous);
        controls += 2;
    }

    try {
        generatedLaunchers();
        generatedOutputGate();
        const standinResult = cli(helper, standins, "jarvis-standin");
        socketRefusal(helper);
        socketEdge(helper);
        mutation("socket-limit", "if size > 99:", "if False:", socketRefusal);
        mutation("socket-limit-edge", "if size > 99:", "if size > 98:", socketEdge);
        mutation("runtime-cleanup", 'if [[ -n $run ]]; then rm', 'if false; then rm', socketRefusal);
        longScratchStarts(helper);
        mutation("runtime-under-scratch", '_jarvis_env_mkdtemp "${XDG_RUNTIME_DIR:-/tmp}"', '_jarvis_env_mkdtemp "$root"',
            longScratchStarts);
        defaultRuntime(helper);
        mutation("runtime-default", '${XDG_RUNTIME_DIR:-/tmp}', '${XDG_RUNTIME_DIR:-$scratch}', defaultRuntime);
        const harness = fs.readFileSync(path.join(__dirname, "smoke/harness.sh"), "utf8");
        const start = 'if env JARVIS_TEST_SCRATCH_ROOT="$TMPDIR" "$BASH" "$source_repo/scripts/lib/jarvis-env.sh" "$sandbox/jarvis-world/standins" -- true; then';
        assert.equal(harness.split(start).length - 1, 1);
        const fragment = harness.slice(harness.indexOf(start), harness.indexOf("\nsandbox_env=(", harness.indexOf(start)));
        const overlong = { XDG_RUNTIME_DIR: edgeParent(100) };
        harnessIsolation(fragment, overlong, 1);
        const exit = 'exit "$jarvis_isolation_status"';
        assert.equal(fragment.split(exit).length - 1, 1);
        assert.throws(() => harnessIsolation(fragment.replace(exit, "exit 77"), overlong, 1), assert.AssertionError);
        controls++;
        const unavailableTree = path.join(root, "unavailable-tree");
        fs.mkdirSync(path.join(unavailableTree, "scripts/lib"), { recursive: true });
        const probeNeedle = '"${clean_env[@]}" "$root/bootstrap/unshare" -rn --pid --fork --mount-proc --kill-child -- \\\n    "$root/tools/true"';
        assert.equal(source.split(probeNeedle).length - 1, 1);
        fs.writeFileSync(path.join(unavailableTree, "scripts/lib/jarvis-env.sh"),
            source.replace(probeNeedle, '"${clean_env[@]}" "$root/tools/false"'));
        harnessIsolation(fragment, { JARVIS_TEST_SCRATCH_ROOT: root }, 77, unavailableTree);
        scratchLocation(helper, root);
        const defaultEnv = { ...env };
        delete defaultEnv.JARVIS_TEST_SCRATCH_ROOT;
        const defaultResult = run("/bin/bash",
            [helper, standins, "--", "python3", probe, "scratch-parent", defaultEnv.TMPDIR], defaultEnv);
        assert.equal(defaultResult.status, 0, defaultResult.stderr);
        assert.equal(fs.existsSync(defaultResult.stdout.trim()), false);
        const alias = path.join(root, "alias");
        fs.symlinkSync(root, alias);
        scratchLocation(helper, root, { JARVIS_TEST_SCRATCH_ROOT: alias });
        // The bus sockets sit under the runtime parent, so each name is both.
        const parents = name => {
            const parent = { JARVIS_TEST_SCRATCH_ROOT: path.join(root, name), XDG_RUNTIME_DIR: path.join(short, name) };
            fs.mkdirSync(parent.XDG_RUNTIME_DIR);
            return parent;
        };
        const special = parents("s & p");
        scratchLocation(helper, special.JARVIS_TEST_SCRATCH_ROOT, special);
        // dbus-daemon prints these with a hex letter, %2b and %7e.
        const escaped = parents("a+b~c");
        scratchLocation(helper, escaped.JARVIS_TEST_SCRATCH_ROOT, escaped);
        mutation("bus-escape-spelling", "unquote_to_bytes(value)", "value.encode()",
            file => scratchLocation(file, escaped.JARVIS_TEST_SCRATCH_ROOT, escaped));
        const busKey = "jarvis-env: bus=unexpected-address kind=system";
        const elsewhere = mutationFile("bus-elsewhere", '"$root/$bus.conf" "$XDG_RUNTIME_DIR/$bus.bus"',
            '"$root/$bus.conf" "$XDG_RUNTIME_DIR/$bus.elsewhere"');
        refusal(standins, busKey, elsewhere);
        const busCheck = "paths != [os.fsencode(sys.argv[2])])";
        const elsewhereSource = fs.readFileSync(elsewhere, "utf8");
        assert.equal(elsewhereSource.split(busCheck).length - 1, 1);
        const acceptedBus = path.join(root, "accepted-bus.sh");
        fs.writeFileSync(acceptedBus, elsewhereSource.replace(busCheck, "paths != [os.fsencode(sys.argv[2])] and False)"));
        assert.throws(() => refusal(standins, busKey, acceptedBus), assert.AssertionError);
        controls++;
        scratchRefusal(helper, "", "jarvis-env: scratch-parent=empty");
        const parentFile = path.join(root, "parent-file");
        fs.writeFileSync(parentFile, "");
        scratchRefusal(helper, parentFile, "jarvis-env: scratch-parent=create-failed path=" + parentFile);
        mutation("scratch-parent", 'scratch="${JARVIS_TEST_SCRATCH_ROOT-${TMPDIR:-/tmp}}"',
            'scratch="' + path.join(root, "other") + '"', file => scratchLocation(file, root));
        mutation("scratch-empty", '[[ -n $scratch ]]', '[[ -n $scratch ]] || true',
            file => scratchRefusal(file, "", "jarvis-env: scratch-parent=empty"));
        const allocatedTarget = path.join(root, "allocated-real");
        const allocatedAlias = path.join(root, "allocated-alias");
        fs.mkdirSync(allocatedTarget);
        fs.symlinkSync(allocatedTarget, allocatedAlias);
        const allocation = 'print(tempfile.mkdtemp(prefix="jv-", dir=sys.argv[1]))';
        const linked = mutationFile("allocated-link", allocation, 'print(sys.argv[1] + "/allocated-alias")');
        const linkedKey = "jarvis-env: scratch=not-a-directory value=[" + allocatedAlias + "]";
        scratchRefusal(linked, root, linkedKey);
        const linkGuard = "[[ -d $made && ! -L $made ]]";
        const linkSource = fs.readFileSync(linked, "utf8");
        assert.equal(linkSource.split(linkGuard).length - 1, 1);
        const acceptedLink = path.join(root, "accepted-link.sh");
        fs.writeFileSync(acceptedLink, linkSource.replace(linkGuard, linkGuard + " || [[ -d $made ]]"));
        assert.throws(() => scratchRefusal(acceptedLink, root, linkedKey), assert.AssertionError);
        controls++;
        assert.equal(standinResult.status, 0, standinResult.stderr);
        assert.equal(standinResult.stdout, "standin=ok\n");
        const sourced = run("/bin/bash", ["--noprofile", "--norc", "-c",
            'trap "printf caller-exit" EXIT; umask 022; before="$PWD"; source "$1"; jarvis_env_run "$2" -- jarvis-standin; [[ "$PWD" == "$before" && $(umask) == 0022 && "$JARVIS_PARENT_ONLY" == scrub-me ]]', "probe", helper, standins], env);
        assert.equal(sourced.status, 0, sourced.stderr);
        assert.equal(sourced.stdout, "standin=ok\ncaller-exit");
        missingStandin(helper);
        missingAuth(helper);
        const authStandins = path.join(root, "auth-standins");
        fs.mkdirSync(authStandins);
        fs.writeFileSync(path.join(authStandins, "sudo"), "#!/bin/sh\nprintf 'auth=world-standin\\n'\n", { mode: 0o700 });
        const authResult = cli(helper, authStandins, "sudo", "--fixture-only");
        assert.equal(authResult.status, 0, authResult.stderr);
        assert.equal(authResult.stdout, "auth=world-standin\n");
        outbound(helper);
        // Prove the synthetic outbound destination is reachable before
        // relying on it for the missing-namespace mutation.
        assert.equal(run("/usr/bin/python3", [probe, "outbound", port], env).status, 0);
        good(helper, "namespace", ...parentNamespaces);
        good(helper, "loopback");
        good(helper, "environment");
        good(helper, "path");
        good(helper, "buses");
        good(helper, "activation");
        good(helper, "tmux");
        const tmuxShapes = ["socket", "label", "config", "cluster-socket", "attached-socket",
            "cluster-config", "attached-config", "cluster-label", "post-feature-socket",
            "post-attached-feature-config", "post-cluster-feature-label", "post-command-socket"];
        for (const shape of tmuxShapes) {
            good(helper, "tmux-getopt", shape);
            good(helper, "tmux-override", shape);
        }
        for (const shape of ["unknown", "missing-value"]) good(helper, "tmux-override", shape);
        for (const options of [[], ["-u2"], ["-T", "256"], ["-T256"], ["-uT256"], ["-T", "-S"], ["--"]]) {
            good(helper, "tmux-safe", ...options);
        }
        good(helper, "tmux-command");
        for (const signal of ["SIGTERM", "SIGINT", "SIGHUP"]) await cancellation(helper, signal);
        cliTimeout(helper);
        namespaceTimeout(root, short);
        good(helper, "audio");
        const directories = [
            ["HOME", "home"], ["XDG_CONFIG_HOME", "config"], ["XDG_DATA_HOME", "data"],
            ["XDG_STATE_HOME", "state"], ["XDG_CACHE_HOME", "cache"],
            ["TMPDIR", "tmp"],
        ];
        for (const [key, suffix] of directories) good(helper, "directory", key, suffix);
        const runtimeKeys = ["TMUX_TMPDIR", "XDG_RUNTIME_DIR"];
        for (const key of runtimeKeys) good(helper, "runtime", key, runtimeParent, env.HOME);
        const lock = path.join(root, "orphan.lock");
        function lifetime(file) {
            const result = good(file, "orphan", lock);
            assert.equal(fs.existsSync(result.stdout.trim()), false, "scratch must be removed");
            assert.equal(run("/usr/bin/python3", [probe, "acquire", lock], env).status, 0, "descendant must end");
        }
        lifetime(helper);
        assert.deepEqual(fs.readdirSync(runtimeParent), [], "the owner removes its runtime directory");
        for (const status of [0, 1, 23, 77]) {
            const result = cp.spawnSync("/bin/bash", [helper, standins, "--", "bash", "-c", "exit " + status],
                { env, cwd: env.HOME, encoding: "utf8", timeout: 60000 });
            assert.equal(result.status, status, result.stderr);
        }
        mutation("scrub", "/usr/bin/env -i\n", "/usr/bin/env\n", file => good(file, "environment"));
        mutation("scratch-setting-leak", 'JARVIS_TEST_ROOT="$root")',
            'JARVIS_TEST_ROOT="$root" JARVIS_TEST_SCRATCH_ROOT="$scratch")', file => good(file, "environment"));
        for (const [key, suffix] of directories) {
            // All substituted paths remain inside the outer scratch world.
            mutation("scratch-" + key, key + '="$root/' + suffix + '"',
                key + '="' + path.join(root, "parent-home") + '"',
                file => good(file, "directory", key, suffix));
        }
        for (const key of runtimeKeys) {
            mutation("runtime-" + key, key + '="$run"', key + '="' + path.join(root, "parent-home") + '"',
                file => good(file, "runtime", key, runtimeParent, env.HOME));
        }
        mutation("path-fallback", 'PATH="$root/standins:$root/tools"', 'PATH="$root/standins:$root/tools:$PATH"', missingStandin);
        mutation("auth-path-fallback", 'PATH="$root/standins:$root/tools"', 'PATH="$root/standins:$root/tools:$PATH"', missingAuth);
        mutation("allow-list", "timeout gdbus)", "timeout gdbus uname)", file => good(file, "path"));
        mutation("flock-lookup", 'case "$tool" in',
            'case "$tool" in\n      flock) : ;;', file => good(file, "path"));
        mutation("network", "-rn --pid", "-r --pid", outbound, 2);
        mutation("child-namespace", "--pid --fork --mount-proc --kill-child --", "--",
            file => good(file, "namespace", ...parentNamespaces), 2);
        mutation("child-lifetime", "--pid --fork --mount-proc --kill-child --", "--", lifetime, 2);
        mutation("session-bus", 'export DBUS_SESSION_BUS_ADDRESS="$address"',
            'export DBUS_SESSION_BUS_ADDRESS="$DBUS_SYSTEM_BUS_ADDRESS"', file => good(file, "buses"));
        mutation("system-bus", 'export DBUS_SYSTEM_BUS_ADDRESS="$address"',
            'export DBUS_SYSTEM_BUS_ADDRESS="$DBUS_SESSION_BUS_ADDRESS"', file => good(file, "buses"));
        mutation("bus-activation", "</policy></busconfig>", "</policy><standard_session_servicedirs/></busconfig>",
            file => good(file, "activation"));
        mutation("tmux-socket", '-S "$JARVIS_TEST_TMUX_SOCKET"', '-S "$XDG_RUNTIME_DIR/wrong.sock"',
            file => good(file, "tmux"));
        mutation("tmux-config", "-f /dev/null -S", '-f "$JARVIS_TEST_ROOT/home/.tmux.conf" -S',
            file => good(file, "tmux"));
        for (const shape of tmuxShapes) {
            mutation("tmux-override-" + shape, 'echo "jarvis-env: tmux=override-refused" >&2; exit 2 ;;',
                'echo "jarvis-env: tmux=override-refused" >&2; : ;;',
                file => good(file, "tmux-override", shape));
        }
        for (const shape of ["cluster-socket", "cluster-config", "post-feature-socket", "post-attached-feature-config"]) {
            mutation("tmux-parsing-" + shape, 'case "$option" in', 'case "${1:1:1}" in',
                file => good(file, "tmux-override", shape));
        }
        // The world reads the owner's stop request and signals nothing.
        const termOwner = mutationFile("ignored-owner-signal", "kill -KILL -1", "kill -0 -1");
        await assert.rejects(cancellation(termOwner, "SIGTERM"), assert.AssertionError);
        assert.throws(() => cliTimeout(termOwner), error => error instanceof assert.AssertionError
            && error.actual === true && error.expected === undefined);
        console.log("  ok    control=ignored-owner-signal cli-timeout=expired");
        clearRuntime();
        controls++;
        // The stop path returns at once and leaves its world running. That
        // world can end no sooner than the fixture's own expiry, 2 s after it
        // starts, so its lock holder is alive at every CLI exit sample.
        const earlyReturn = mutationFile("early-return", "if [[ -n $stop ]]; then", "if [[ -n $stop ]] && false; then");
        await assert.rejects(cancellation(earlyReturn, "SIGTERM"), error => error instanceof assert.AssertionError
            && error.actual === false && error.expected === true);
        assert.throws(() => cliTimeout(earlyReturn), error => error instanceof assert.AssertionError
            && error.actual === 1 && error.expected === 0);
        // flock(1) returns once the leaked world's lock holder has ended.
        assert.equal(run("/usr/bin/flock", [path.join(root, "cli-timeout.lock"), "true"], env).status, 0);
        console.log("  ok    control=early-return cli-timeout=descendant-alive");
        clearRuntime();
        controls++;
        const wrongCli = mutationFile("cli-subshell", '    _jarvis_env_run "$@"', '    jarvis_env_run "$@"');
        await assert.rejects(cancellation(wrongCli, "SIGTERM"), assert.AssertionError);
        controls++;
        // Exercise the real suite supervisor's timeout through a copied suite.
        const nodeCopy = path.join(root, "node-control");
        fs.mkdirSync(path.join(nodeCopy, "fixtures/jarvis-env"), { recursive: true });
        fs.copyFileSync(probe, path.join(nodeCopy, "fixtures/jarvis-env/probe.py"));
        const suiteSource = fs.readFileSync(__filename, "utf8");
        const timeoutSignal = 'timeout, ' + 'killSignal: "SIGKILL"';
        assert.equal(suiteSource.split(timeoutSignal).length - 1, 1);
        const ignoredTimeout = suiteSource.replace(timeoutSignal, 'timeout, killSignal: "SIGTERM"');
        assert.notEqual(ignoredTimeout, suiteSource);
        const nodeMutant = path.join(nodeCopy, "test-jarvis-env.js");
        fs.writeFileSync(nodeMutant, ignoredTimeout);
        const timeoutResult = run(process.execPath, [nodeMutant, "--namespace-timeout", root, short], env);
        assert.equal(timeoutResult.status, 1);
        assert.match(timeoutResult.stderr, /AssertionError/);
        assert.match(timeoutResult.stderr, /SIGKILL/);
        controls++;
        for (const [key, value] of [
            ["PIPEWIRE_RUNTIME_DIR", '"$run"'], ["PIPEWIRE_REMOTE", "jarvis-test-no-pipewire"],
            ["PULSE_RUNTIME_PATH", '"$run"'], ["PULSE_SERVER", '"unix:$run/no-pulse"'],
        ]) {
            mutation("audio-" + key, key + "=" + value, key + "=wrong",
                file => good(file, "audio"));
        }
        const invalid = [
            ["link", () => fs.symlinkSync("/usr/bin/true", path.join(root, "link/tool"))],
            ["directory", () => fs.mkdirSync(path.join(root, "directory/tool"))],
            ["non-executable", () => fs.writeFileSync(path.join(root, "non-executable/tool"), "", { mode: 0o600 })],
        ];
        for (const [name, plant] of invalid) {
            const directory = path.join(root, name);
            fs.mkdirSync(directory);
            plant();
            const key = "jarvis-env: standin=not-executable-file name=tool";
            refusal(directory, key);
            const old = "[[ ! -f $entry || ! -x $entry || -L $entry ]]";
            // Preserve the matching condition, remove just its refusal.
            mutation("standin-" + name, old, old + " && false",
                file => refusal(directory, key, file));
        }
        const collision = path.join(root, "collision");
        fs.mkdirSync(collision);
        fs.writeFileSync(path.join(collision, "cat"), "#!/bin/sh\nexit 0\n", { mode: 0o700 });
        refusal(collision, "jarvis-env: standin=host-tool-collision name=cat");
        mutation("collision", "[[ -e $root/tools/$name || -e $root/bootstrap/$name ]]",
            "[[ -e $root/tools/$name || -e $root/bootstrap/$name ]] && false",
            file => refusal(collision, "jarvis-env: standin=host-tool-collision name=cat", file));
        // Namespace-unavailable handling: the probe cannot launch anything.
        const unavailable = path.join(root, "unavailable.sh");
        const needle = '"${clean_env[@]}" "$root/bootstrap/unshare" -rn --pid --fork --mount-proc --kill-child -- \\\n    "$root/tools/true"';
        assert.equal(source.split(needle).length - 1, 1);
        const unavailableSource = source.replace(needle, '"${clean_env[@]}" "$root/tools/false"');
        fs.writeFileSync(unavailable, unavailableSource);
        function unavailableCase(file) {
            const marker = path.join(root, "must-not-start");
            const result = cp.spawnSync("/bin/bash", [file, standins, "--", "bash", "-c", 'printf started >"$1"', "probe", marker],
                { env, cwd: env.HOME, encoding: "utf8", timeout: 60000 });
            assert.equal(result.status, 77, result.stderr);
            assert.equal(result.stderr.trim(), "jarvis-env: status=not-measured reason=namespaces-unavailable");
            assert.equal(fs.existsSync(marker), false);
        }
        unavailableCase(unavailable);
        const old = "cat -- \"$root/namespace.log\" >&2 || exit 1\n    exit 77";
        assert.equal(unavailableSource.split(old).length - 1, 1);
        const wrongStatus = path.join(root, "unavailable-status.sh");
        fs.writeFileSync(wrongStatus, unavailableSource.replace(old, old.replace("exit 77", "exit 1")));
        assert.throws(() => unavailableCase(wrongStatus), assert.AssertionError);
        controls++;
        console.log("test-jarvis-env: ok cases=" + cases + " controls=" + controls);
    } finally {
        server.close();
    }
}

main().catch(error => {
    if (error instanceof Unavailable) {
        console.error("test-jarvis-env: status=not-measured " + error.message.trim());
        process.exitCode = 77;
    } else {
        console.error(error);
        process.exitCode = 1;
    }
});
