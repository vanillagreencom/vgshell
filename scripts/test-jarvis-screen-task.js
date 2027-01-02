#!/usr/bin/env node
// The screen task executor (ScreenTask.js) through the real registration
// seam, desktop reader, router, Session, Policy, Audit and bwrap in the J09
// world. The client is a stand-in that prints the lines freefall prints.
// The ready commands below use v0.27.1 session.rs (9a9f327).
// The stand-in reaches only this suite's own loopback port. No
// provider, compositor, display, sign-in or real client is reached.
"use strict";
const crypto = require("node:crypto");
const cp = require("node:child_process");
const net = require("node:net");
const { assert, fs, path, tree, world, mutant } = require("./fixtures/jarvis/policy.js");
const { load } = require("../bin/lib/qml-library.js");
const { commandFile } = require("../bin/lib/judge-files.js");
const Desk = require("./fixtures/jarvis/desktop.js");
const { monitor, client, world: screenWorld } = require("./fixtures/jarvis/vision.js");
const plugin = path.join(tree, "shell/plugins/vgs.jarvis");
const backend = path.join(plugin, "backend");
const TASK = "Open the mail from Ann and answer that Tuesday works.";
const CALL = { task: TASK, name: "Answer Ann's mail" };
// A card that shows and picks, so another choice of the same kind is inside it.
const DAY = { task: "Show the calendar for June and select the first Monday.", name: "Select a day" };
const SHOW = { task: "Where do I change the export format?", name: "the export format" };
const pause = ms => new Promise(resolve => setTimeout(resolve, ms));

// Both stand-ins hold one connection to the suite for as long as they live:
// the kernel ends it with the process, so an open connection is a live
// process whatever process space it is in.
const CLIENT = `#!/usr/bin/python3 -I
import json, os, socket, subprocess, sys, time
port, mode = PORT, "MODE"
suite = socket.create_connection(("127.0.0.1", port))
def tell(**value): suite.sendall((json.dumps(value) + "\\n").encode())
if mode.startswith("then-"):
    tell(kind="attempt")
    first = suite.recv(1) == b"1"
    mode = ("takes-blocked" if mode == "then-takes" else "blocked") if first else mode[5:]
def say(line, out=sys.stdout): out.write(line + "\\n"); out.flush()
def fail(line): say("freefall: " + line, sys.stderr); sys.exit(17)
def standin(*args):
    ran = subprocess.run(args, capture_output=True, text=True)
    return [ran.returncode, ran.stdout, ran.stderr]
tell(kind="client", argv=sys.argv[1:], env=dict(os.environ), auth=os.path.exists(os.environ["CODEX_HOME"] + "/auth.json"),
     home=os.listdir(os.environ["HOME"]), run=sorted(os.listdir("/run/jarvis")), monitors=standin("hyprctl", "monitors", "-j"), window=standin("hyprctl", "activewindow", "-j"),
     move=standin("hyprctl", "dispatch", "hl.dsp.cursor.move({x=1,y=2})"), other=standin("hyprctl", "dispatch", "exit"))
FAILURES = {
    "signed-out": "Not signed in to Freefall. Sign in with freefall --login",
    "login": "Missing or invalid ChatGPT login: provider-secret-text",
    "expired": "Skydive offer failed (HTTP 401 Unauthorized): provider-secret-text",
    "allowance": "Skydive offer failed (HTTP 429 Too Many Requests): provider-secret-text (rate_limit_exceeded)",
    "http-limit": "Skydive offer failed (HTTP 429 Too Many Requests): provider-secret-text",
    "refused": "Skydive offer failed (HTTP 403 Forbidden): provider-secret-text",
    "no-session": "No session.created message: provider-secret-text",
    "offer": "Skydive offer failed: provider-secret-text",
    "offline": "Submitting the WebRTC offer: error sending request for url (provider-secret-text)",
    "crash": "provider-secret-text",
}
if mode in FAILURES: fail(FAILURES[mode])
if mode == "never-starts": time.sleep(60)
helper = subprocess.Popen(["/run/jarvis/programs/freefall-wayland"], stdin=subprocess.PIPE)
say('[ 0.67s] [SKYDIVE -> CLIENT] session.created: {"type":"session.created"}')
if mode == "takes-late-ready": tell(kind="waiting"); suite.recv(1)
say("[READY] Enter an instruction, /allow or /deny for confirmations, /overlay off or /overlay on to hide or show overlay ink, /clear to erase drawings, or /quit to disconnect.")
# The fixed prompt tells the model to wait for the typed request.
for _ in range(2): tell(kind="input", line=sys.stdin.readline().rstrip("\\n"))
if mode != "no-command":
    for batch in BATCHES:
        if mode == "paced":
            tell(kind="waiting")
            suite.recv(1)
        say("[ 1.84s] [SKYDIVE -> CLIENT] computer.commands: " + batch[:500])
        say("[ 1.84s] [CLIENT -> SKYDIVE] computer.command.results (1 cmds)")
def leave(line=None):
    if line: say(line)
    helper.stdin.close(); helper.wait(); sys.exit(0)
def report(line):
    say("[SKYDIVE TEXT] " + line)
def hangup():
    say("[DISCONNECTED] Remote hangup"); say("[DONE] Session ended by model"); leave()
if mode == "finished": report("DONE: Sent the answer to Ann."); hangup()
if mode == "paced": report("DONE: Selected the first Monday."); hangup()
if mode == "end-key": report("DONE: Pressed the End key."); hangup()
if mode == "blocked-crash": report("BLOCKED: Cannot send."); sys.exit(1)
if mode == "blocked": report("BLOCKED: The mail asks for a password."); hangup()
if mode == "silent-end": report("I think that is all."); hangup()
if mode == "time-limit-of-client": leave("[DISCONNECTED] Session time limit reached")
if mode == "late-crash": say("freefall: Peer closed: provider-secret-text", sys.stderr); sys.exit(1)
if mode == "confirm":
    say("[CONFIRM] Send the mail?"); say("[CONFIRM] Type /allow to go on")
    say("[CONFIRM] Type /allow (or y) to allow, or /deny (or n) to deny.")
if mode == "stays-after-report": report("DONE: Sent the answer to Ann.")
def capture():
    outputs = ["FIX-1", "FIX-2"] if "--monitors=all" in sys.argv else ["FIX-1"]
    for output in outputs:
        ran = standin("grim", "-c", "-t", "jpeg", "-q", "75", "-o", output, "-s", "1", "-")
        tell(kind="frame", output=output, captured=ran[2] != "", delivered=bool(ran[1]))
if mode == "captures-paced":
    tell(kind="waiting")
    if suite.recv(1) == b"1":
        capture()
        tell(kind="waiting")
        if suite.recv(1) == b"1":
            capture()
            capture()
if mode == "captures-guard":
    tell(kind="waiting")
    while suite.recv(1) == b"1": capture()
    report("DONE: Selected the first Monday."); hangup()
while mode == "captures": capture(); time.sleep(0.05)
def accepted(): say('[ 2.10s] [SKYDIVE -> CLIENT] input.accepted: {"type":"input.accepted"}')
if mode.startswith("takes"): accepted()
for line in sys.stdin:
    tell(kind="input", line=line.rstrip("\\n"))
    if mode == "takes-report": report("DONE: Selected the first Monday."); hangup()
    if mode.startswith("takes") and line.startswith("The user's correction: "): accepted()
    if mode == "takes-blocked": report("BLOCKED: No such day."); hangup()
    if mode == "takes-confirm" and line.startswith("The user's correction: "):
        say("[CONFIRM] Type /allow (or y) to allow, or /deny (or n) to deny.")
    if mode == "confirm" and line == "/deny\\n": report("BLOCKED: No permission to send."); hangup()
tell(kind="input", line=None)
if mode == "late-done": report("DONE: Sent the answer to Ann."); hangup()
while mode == "captures-on": time.sleep(0.02); capture()
if mode in ("ignores-stop", "helper-hangs"): time.sleep(60)
leave("[DISCONNECTED] Disconnected")
`;
const HELPER = `#!/usr/bin/python3 -I
import json, socket, sys, time
suite = socket.create_connection(("127.0.0.1", PORT))
suite.sendall((json.dumps({"kind": "helper"}) + "\\n").encode())
text = sys.stdin.read()
if "MODE" == "helper-hangs" and text == "": time.sleep(60)
suite.sendall((json.dumps({"kind": "released", "text": text}) + "\\n").encode())
`;

// This stand-in needs only the shell already in the drawing sandbox. With
// no compositor here, a synthetic grim supplies distinct before/after bytes.
const SHOW_CLIENT = `#!/bin/sh
set -eu
exec 7<>/dev/tcp/127.0.0.1/PORT
tell() { printf '{"kind":"%s"}\\n' "$1" >&7; }
for fd in /proc/self/fd/*; do
    if [ -d "$fd" ]; then tell leaked-directory; fi
done
if [ ! -x /proc/self/exe ] || [ ! /proc/self/exe -ef /usr/bin/sh ]; then tell missing-exe; fi
for bin in /usr/bin/* /run/jarvis/programs/* /run/jarvis/control/bin/*; do
    case "$bin" in
        /usr/bin/sh|/usr/bin/cat|/usr/bin/rm|/usr/bin/mv|/usr/bin/flock|/usr/bin/sleep|/usr/bin/grim|/run/jarvis/programs/freefall|/run/jarvis/programs/freefall-rtc|/run/jarvis/control/bin/grim|/run/jarvis/control/bin/hyprctl) ;;
        *) tell extra-program ;;
    esac
done
for tool in freefall-wayland ydotool wtype wlrctl xdotool dotool evemu-event; do
    if command -v "$tool" || [ -e "/usr/bin/$tool" ] || [ -e "/bin/$tool" ] || [ -e "/run/jarvis/programs/$tool" ]; then tell input-found; fi
done
if [ -e /dev/uinput ] || [ -e /dev/input ] || [ -e /run/jarvis/bus ] || [ -e /run/jarvis/hypr ] || [ -e /usr/bin/python3 ]; then tell input-found; fi
if ! hyprctl monitors -j >/dev/null; then tell missing-monitors; fi
if hyprctl activewindow -j || hyprctl dispatch 'hl.dsp.cursor.move({x=1,y=2})' || hyprctl dispatch movecursor 1 2; then tell move-worked; fi
if [ "MODE" != show-crash ]; then
    for action in click drag text move; do
        printf '[ 1.84s] [SKYDIVE -> CLIENT] computer.commands: {"updates":[{"op":"ready","command":{"type":"computer.%s"}}]}\\n' "$action"
        if freefall-wayland "$action" 2>/dev/null || ydotool "$action" 2>/dev/null || wtype "$action" 2>/dev/null; then tell input-worked; fi
    done
fi
echo '[ 0.67s] [SKYDIVE -> CLIENT] session.created: {}'
echo '[READY] Enter an instruction'
for n in 1 2; do
    read -r line
    printf '{"kind":"input","line":"%s"}\\n' "$line" >&7
done
tell ready
read -r run <&7
if [ "$run" = capture ]; then
    grim -o FIX-1 - > /tmp/before || { tell closed; exit 0; }
    tell before
    grim -o FIX-1 - > /tmp/after || exit 1
    if [ "$(cat /tmp/before)" = "$(cat /tmp/after)" ]; then tell same; else tell changed; fi
    if [ "MODE" = show-crash ]; then
        echo "freefall: Frame delivery stalled" >&2
        exit 1
    fi
    read -r run <&7
fi
printf '[SKYDIVE TEXT] %s\\n' "$run"
if [ "MODE" = show-hangup ]; then exit 0; fi
while read -r run <&7; do
    if grim -o FIX-1 - > /tmp/after; then
        if [ "$(cat /tmp/before)" = "$(cat /tmp/after)" ]; then tell same; else tell changed; fi
    else
        tell closed
    fi
done
`;

async function main() {
    if (!fs.existsSync("/usr/bin/bwrap") || !fs.existsSync("/usr/bin/grim") || process.arch !== "x64") {
        console.log("test-jarvis-screen-task: status=not-measured missing=bwrap, grim or x86-64");
        process.exitCode = 77;
        return;
    }
    // A confined resolver may point into a masked /run. Check the same
    // optional mounts as ScreenTask before waiting for a client that cannot start.
    const resolver = cp.spawnSync("/usr/bin/bwrap", ["--unshare-all", "--share-net",
        "--ro-bind", "/usr", "/usr", "--symlink", "usr/lib", "/lib64",
        "--ro-bind-try", "/etc/resolv.conf", "/etc/resolv.conf",
        "--ro-bind-try", "/run/systemd/resolve", "/run/systemd/resolve",
        "--", "/usr/bin/true"], { encoding: "utf8" });
    if (resolver.status === 1 && /^bwrap: Can't bind mount .* on \/etc\/resolv\.conf: Unable to mount source on destination: No such file or directory\s*$/.test(resolver.stderr)) {
        console.log("test-jarvis-screen-task: status=not-measured reason=resolver-bind path=/etc/resolv.conf");
        process.exitCode = 77;
        return;
    }
    assert.equal(resolver.status, 0, resolver.stderr);
    const Session = load(path.join(plugin, "Session.js"));
    const Protocol = load(path.join(plugin, "JarvisProtocol.js"));
    const Dispatch = load(path.join(tree, "shell/Core/Dispatch.js"));
    const Launch = load(path.join(tree, "shell/Commons/DesktopLaunch.js"));
    const root = process.env.JARVIS_TEST_ROOT;
    const runtime = process.env.XDG_RUNTIME_DIR;
    const directory = path.join(runtime, "vgshell/jarvis/screen");
    const screen = screenWorld(runtime, root);
    const CLOCK = { now: () => performance.now(), set: (fn, ms) => setTimeout(fn, ms), clear: timer => clearTimeout(timer) };
    fs.mkdirSync(path.join(process.env.HOME, ".codex"), { recursive: true });
    fs.writeFileSync(path.join(process.env.HOME, ".codex/auth.json"), "synthetic sign-in\n");
    const ENVIRONMENT = { ...process.env, WAYLAND_DISPLAY: "wayland-fixture", DISPLAY: ":9", OPENAI_API_KEY: "sk-fixture-secret" };
    // No compositor answers here: a grim that runs says so on stderr, and
    // one that the gate holds says nothing.
    const wayland = net.createServer(socket => socket.destroy()).listen(path.join(runtime, "wayland-fixture"));

    // What the stand-ins told, and how many of them live.
    const suite = { told: [], live: 0, client: null };
    const server = net.createServer(socket => {
        suite.live += 1;
        let tail = "";
        socket.on("data", chunk => {
            const lines = (tail + chunk).split("\n");
            tail = lines.pop();
            suite.told.push(...lines.map(JSON.parse));
            if (lines.some(line => ["ready", "waiting"].includes(JSON.parse(line).kind))) suite.client = socket;
            if (lines.some(line => JSON.parse(line).kind === "attempt"))
                socket.write(told("attempt").length === 1 ? "1" : "2");
        });
        socket.on("error", () => {});
        socket.on("close", () => { suite.live -= 1; });
    });
    await new Promise(resolve => server.listen(0, "127.0.0.1", resolve));
    const told = kind => suite.told.filter(value => value.kind === kind);
    async function until(check, label) {
        for (let i = 0; i < 1000; i++) { if (check()) return; await pause(10); }
        assert.fail("never: " + label);
    }

    // The three programs of one mode, and their digests.
    const ready = type => ({ op: "ready", command_id: type, command: { type: "computer." + type } });
    function programs(mode, batches = [[ready(mode === "confirm" ? "confirm" : "text")]]) {
        const folder = fs.mkdtempSync(path.join(root, "programs-"));
        const port = String(server.address().port);
        const pins = {};
        for (const [name, text] of [["freefall", mode.startsWith("show-") ? SHOW_CLIENT : CLIENT], ["freefall-rtc", "#!/bin/sh\n"], ["freefall-wayland", HELPER]]) {
            const lines = batches.map(updates => JSON.stringify({ type: "computer.commands", updates }));
            const bytes = text.replace("PORT", port).replaceAll("MODE", mode).replace("BATCHES", JSON.stringify(lines));
            fs.writeFileSync(path.join(folder, name), bytes, { mode: 0o755 });
            pins[name] = crypto.createHash("sha256").update(bytes).digest("hex");
        }
        return { folder, pins };
    }
    const plain = (values = {}) => client("0xb2", { class: "mail", title: "Inbox", at: [0, 0], size: [300, 200], pid: 77, xwayland: false, ...values });
    const secret = (values = {}) => client("0xa1", { class: "Bitwarden", title: "Vault", at: [20, 30], size: [100, 50], ...values });
    const MONITORS = [monitor(0, "FIX-1", { width: 320, height: 200, scale: 1 }), monitor(1, "FIX-2", { x: 320, width: 320, height: 200, scale: 1 })];
    // The windows whose no_screen_share is on, which hyprctl's getprop reads.
    const PROPS = path.join(runtime, "hidden.json");
    const RULES = path.join(runtime, "rules.json");
    const IDENTITY = path.join(runtime, "rules.identity");
    const REPL_FAULT = path.join(runtime, "repl.fault");
    const properties = () => JSON.parse(fs.readFileSync(PROPS, "utf8"));
    const hidden = () => [...new Set(properties().concat(JSON.parse(fs.readFileSync(RULES, "utf8"))))];
    let active = false, windows = [];
    function refresh() {
        fs.writeFileSync(RULES, JSON.stringify(active ? windows.filter(c => c.class === "Bitwarden").map(c => c.address) : []));
    }
    const show = (clients, monitors = MONITORS) => {
        windows = clients;
        refresh();
        screen.set({ monitors, clients, outputs: [], colors: {} });
        if (!fs.existsSync(PROPS)) fs.writeFileSync(PROPS, "[]");
    };

    // The shell's answer to input.observe, as Dispatch.inputTarget gives it.
    const MAIL = { target: { kind: "application", id: "mail", window: "0xb2" }, cursor: { x: 0, y: 0 } };
    function observe(kind, args, { focus, hides, locked, onRestore, onHide, onFocus }, done) {
        if (kind === "compositor.hideFromCapture" || kind === "screen.rules") {
            const refused = Protocol.lockedRefusal(kind, locked, args);
            if (refused !== "") { setImmediate(() => done({ kind: "answer", answer: refused, data: null })); return; }
            if (kind === "screen.rules") {
                if (args[0] === "set") {
                    assert.match(args[1], /^[0-9a-f]{32}$/);
                    assert.deepEqual(args.slice(2), ["bitwarden"]);
                } else assert.deepEqual(args, ["unset"]);
                fs.writeFileSync(IDENTITY, args[0] === "set" ? args[1] : "nil");
                active = hides && args[0] === "set";
                refresh();
            } else if (hides) fs.writeFileSync(PROPS, JSON.stringify(properties().filter(address => address !== args[0]).concat(args[1] === "set" ? [args[0]] : [])));
            if (args.includes("unset")) onRestore?.();
            if (args.includes("set")) onHide?.();
            setImmediate(() => done({ kind: "answer", answer: "ok", data: null }));
            return;
        }
        assert.deepEqual([kind, args], ["input.observe", []], "the other shell request");
        if (onFocus) return onFocus(done);
        setImmediate(() => done(typeof focus === "string" ? { kind: "answer", answer: focus, data: null }
            : { kind: "answer", answer: "ok", data: focus }));
    }

    /** The daemon's own wiring, with one conversation and a thinking turn. */
    async function make(folder, mode, { profile = "standard", cloudVision = "ask", sends = false, clock = CLOCK, installed = programs(mode),
        focus = MAIL, hides = true, environment = ENVIRONMENT, duplex = false, holdToTalk = true, typed = null } = {}) {
        suite.told.length = 0;
        const Router = require(path.join(folder, "ToolRouter.js"));
        const Executors = require(path.join(folder, "Executors.js"));
        const Audit = require(path.join(folder, "Audit.js"));
        const { SessionRunner, unavailable } = require(path.join(folder, "session-runner.js"));
        const auditRoot = fs.mkdtempSync(path.join(root, "screen-audit-"));
        const audit = Audit.create({ state: auditRoot, now: () => Date.UTC(2026, 11, 28) });
        const waiters = [], published = [], observed = [], judged = [], answers = [];
        const facts = { focus, hides, locked: false, skydive: true, skydiveDisplays: "focused" };
        // Session refuses a Yes until the card was drawn for its time.
        let transcript, drawn = 0;
        const ports = { ...unavailable(), transcript() {},
            capture: { open: (e, done) => done(), close: (e, done) => done(duplex ? { speech: true } : undefined),
                collect: (e, done) => { transcript = done; } },
            brain: { send() {}, cancel: (e, done) => done(), close() {},
                outcome: value => { waiters.splice(0).forEach(resolve => resolve(value)); } } };
        if (mode.startsWith("show-")) ports.playback.start = (_, done) => { facts.played = done; };
        if (duplex) ports.speech.open = (_, callbacks) => { facts.voice = callbacks; };
        const runner = new SessionRunner(Session, ports, { ...CLOCK, now: () => performance.now() + drawn },
            state => facts.observeSession?.(state));
        const router = Router.create({ session: Session, state: () => runner.state, dispatch: e => runner.dispatch(e),
            context: () => ({ profile, locked: facts.locked || facts.policyLocked === true, denied: null, allowed: [] }), audit, result: value => ports.brain.outcome(value) });
        Object.assign(ports, router.ports);
        let registered = false;
        const executors = Executors.register({ register(id, executor) {
            if (id === "screen-task") {
                registered = true;
                const { start } = executor;
                executor = { ...executor, start(call, done, authorize, options) {
                    start(call, answer => { answers.push(answer); done(answer); }, authorize, options);
                } };
            }
            router.register(id, executor);
        },
            observe(turn, labels) { observed.push(labels); router.observe(turn, labels); } },
        { find: commandFile, environment, clock,
            desktop: { Dispatch, Launch, request: (kind, args, ms, done) => { observe(kind, args, facts, done); }, clock: CLOCK, commands: [],
                environment: { PATH: process.env.PATH, LANG: "C.UTF-8", XDG_RUNTIME_DIR: runtime } },
            vision: { directory: path.join(runtime, "vgshell/jarvis/vision"), state: () => runner.state, route: () => "text", privateWindows: () => "" },
            screen: { directory, data: path.join(root, "data"), client: () => {
                if (told("client").length === 1) facts.between?.();
                return { programs: installed.folder, pins: installed.pins };
            }, state: () => runner.state, locked: () => facts.locked,
                bindSession: observe => { facts.observeSession = observe; },
                bindReload: reload => { facts.reload = reload; },
                request: (kind, args, ms, done) => {
                    if (facts.screenRequest && kind.startsWith("screen.")) return facts.screenRequest(kind, args, done);
                    observe(kind, args, facts, done);
                },
                settings: () => ({ skydive: facts.skydive, skydiveDisplays: facts.skydiveDisplays, privateWindows: "bitwarden", cloudVision, safetyLevel: profile }),
                released: item => { judged.push(item.labels); return facts.sends ?? sends; },
                publish: value => published.push(JSON.parse(JSON.stringify(value))) } });
        await until(() => registered, "registration");
        runner.dispatch({ type: "snapshot", locked: false, engine: duplex ? "duplex" : "chained", configured: true, settings: { holdToTalk } });
        runner.dispatch({ type: "indicator", gen: runner.state.gen, shown: true, bar: "gone" });
        if (typed !== null) runner.dispatch({ type: "say", text: typed });
        else if (duplex) {
            runner.dispatch({ type: "talk-down" });
            if (holdToTalk) {
                const capture = runner.state.capture.op;
                runner.dispatch({ type: "talk-up" });
                facts.voice.inputEnded({ capture, empty: false });
            }
            facts.voice.delegation({ id: "request", text: SHOW.task });
        } else {
            runner.dispatch({ type: "talk-down" });
            transcript("final", "fixture user");
        }
        const turn = { gen: runner.state.turn.gen, op: runner.state.turn.op };
        const w = { facts, runner, router, executors, published, observed, judged, answers, audit, turn, auditRoot,
            async propose(args = CALL, tool = "screen.task") {
                const answered = new Promise(resolve => waiters.push(resolve));
                return { routed: await router.route({ kind: "tool-call", id: "model-1", tool, arguments: args }, w.turn), answered };
            },
            advance(ms) {
                drawn += ms;
                runner.dispatch({ type: "deadline", gen: runner.state.gen, op: runner.state.action.op });
            },
            expire() {
                drawn += 61000;
                runner.dispatch({ type: "deadline", gen: runner.state.gen, op: runner.state.approval.op });
            },
            yes() {
                const held = runner.state.approval;
                runner.dispatch({ type: "shown", gen: runner.state.gen, op: held.op, id: held.id });
                drawn += 1000;
                runner.dispatch({ type: "confirm", gen: runner.state.gen, id: held.id, digest: held.digest, source: "button" });
            },
            /** One confirmed task to its answer: {outcome, text, labels}. */
            async run(args) {
                const { routed, answered } = await w.propose(args);
                assert.equal(routed.kind, "held", mode + ": the task waits for the user");
                w.yes();
                const value = await answered;
                return { outcome: value.outcome, text: value.results[0].item.content, labels: [...value.results[0].item.labels] };
            },
            lock(value) { facts.locked = value; },
            /** What the user says while the task runs, and what becomes of it. */
            correct(words, held = false) {
                const { gen, op } = runner.state.action.kind === "running" ? facts.task = runner.state.action : facts.task;
                return new Promise(resolve => router.correct(words, { gen, op, held }, resolve));
            },
            rows: () => fs.readFileSync(path.join(auditRoot, "audit/2026-12-28.jsonl"), "utf8").trim().split("\n").map(JSON.parse)
                .filter(row => row.correction !== undefined).map(row => [row.correction, row.outcome]),
            async close() { runner.close(); await executors.close(); audit.close(); } };
        return w;
    }
    async function within(folder, mode, options, check) {
        const w = await make(folder, mode, options);
        try { return await check(w); } finally { await w.close(); }
    }
    // Every case ends so: no process, no folder, no running task shown.
    async function clean(w, label) {
        await until(() => suite.live === 0, label + ": every process of the task ended");
        await until(() => w.published.at(-1) === null, label + ": no task is shown");
        await until(() => !fs.existsSync(directory) || fs.readdirSync(directory).length === 0, label + ": the control folder is gone");
    }

    // An end that leaves the task to the brain's own tools has it tell the user why first.
    const TELLS = /\. First tell the user this in one short sentence\. Then go on with your own tools if they can do it\.$/;
    const NO_REPEAT = /Do not repeat the task or any of its actions\./;
    // Whether text names the provider's words or the task's.
    const quotes = text => /provider-secret-text|Tuesday/.test(text);
    const working = w => until(() => told("helper").length === 1 && w.published.some(value => value?.phase === "working"), "the task works");

    // The brain speaks from the sentence. The audit and log need the end
    // and the specific cause even where two failures give the same sentence.
    const ENDS = [
        ["finished", "completed", /^Skydive finished the task\.$/, "done"],
        ["blocked", "failed", /^Skydive could not finish the task\./, "blocked"],
        ["confirm", "failed", /asked for a permission/, "denied"],
        // Status 0 and a hangup without a DONE line are not a success.
        ["silent-end", "unknown", /do not know/, "unconfirmed"],
        ["time-limit-of-client", "unknown", /do not know/, "unconfirmed"],
        ["signed-out", "failed", /sign in to Codex again/, "signed-out", "not-signed-in"],
        ["login", "failed", /sign in to Codex again/, "signed-out", "invalid-login"],
        ["expired", "failed", /sign in to Codex again/, "signed-out", "http-401"],
        ["allowance", "failed", /no allowance left/, "allowance", "rate-limit-exceeded"],
        ["http-limit", "failed", /no allowance left/, "allowance", "http-429"],
        ["refused", "failed", /OpenAI refused/, "refused", "http-403"],
        ["no-session", "failed", /OpenAI refused/, "refused", "no-session-created"],
        ["offer", "failed", /OpenAI refused/, "refused", "offer-failed"],
        ["offline", "failed", /could not be reached, so nothing started/, "offline", "submit-offer"],
        ["crash", "failed", /before it did anything/, "crashed", "unrecognized"],
        ["late-crash", "unknown", /ended with an error\. Part of the task/, "crashed-late"]
    ];

    async function logged(w, end, cause, exit, { beforeCard = false, change = () => {}, repeated = false } = {}) {
        const write = process.stderr.write;
        let log = "";
        process.stderr.write = line => { log += line; return true; };
        let value;
        try {
            const { routed, answered } = await w.propose();
            assert.equal(routed.kind, beforeCard ? "refuse" : "held", end);
            if (beforeCard) {
                assert.equal(w.runner.state.approval.kind, "none", end);
                assert.deepEqual(w.published, [], end);
            } else {
                change();
                w.yes();
            }
            const result = await answered;
            const { item, line } = result.results[0];
            value = { outcome: result.outcome, text: item.content, labels: [...item.labels], line };
        } finally { process.stderr.write = write; }
        const audited = fs.readFileSync(path.join(w.auditRoot, "audit/2026-12-28.jsonl"), "utf8");
        const rows = audited.trim().split("\n").map(JSON.parse).filter(row => row.tool === "screen.task");
        const final = { end, ...(cause ? { cause } : {}), ...(exit ? { exit } : {}), ...(repeated ? { repeated: true } : {}) };
        assert.deepEqual(rows.map(row => row.outcome), beforeCard ? ["failed"] : ["pending", "pending", value.outcome], end);
        assert.deepEqual(rows.map(row => row.screenTask), beforeCard ? [final] : [undefined, undefined, final], end);
        if (beforeCard) assert.deepEqual([rows[0].decision, rows[0].confirmed], ["refuse", "none"], end);
        assert.equal(log, "jarvis: info screen-task=" + end + (cause ? " cause=" + cause : "") + (exit ? " exit=" + exit : "") + (repeated ? " repeated=true" : "") + "\n");
        assert.doesNotMatch(audited + log, /provider-secret-text|Tuesday|Answer Ann|Sent the answer|mail asks|No permission to send|Inbox|FIX-1/);
        return value;
    }
    const ARGV = ["--mode", "linux", "--transport", "rust", "--interactive", "--no-mic", "--no-auto-update", "--no-wake-word",
        "--no-planner", "--no-task-memory", "--no-hyprland-bindings", "--monitors=FIX-1", "--timeout", "3610",
        "--prompt", "There is no sound. Wait for the next typed message, which contains the one task. Do not speak, act or end the session before it arrives."];

    const send = line => suite.client.write(line + "\n");
    const liveMarks = w => w.published.at(-1)?.marks;
    const explanation = "The field is on the right.";
    const report = "DONE: [360,72,180,72] | " + explanation;

    // Replace only the mounted grim binary. The actual wrapper, FIFO,
    // client supervisor and namespace remain in the path of every frame.
    async function drawing(folder, mode, options, check) {
        show([plain()]);
        const grim = path.join(root, "display-fixture");
        fs.writeFileSync(grim, `#!/bin/sh
[ "$1" = -o ] && [ "$2" = FIX-1 ] || exit 1
printf 'frame %s\n' "$$"
`, { mode: 0o700 });
        const child = require(path.join(folder, "Child.js"));
        const run = child.run;
        child.run = (file, args, ports) => {
            if (args.includes("/usr/bin/bwrap")) {
                const mount = args.indexOf("/usr/bin/grim");
                assert.equal(args[mount - 1], "--ro-bind");
                args = [...args];
                args[mount] = grim;
            }
            return run(file, args, ports);
        };
        try {
            await within(folder, mode, options, async w => {
                const requests = [];
                w.facts.screenRequest = (kind, args, done) => {
                    assert.deepEqual(args, ["FIX-1"]);
                    assert.equal(w.runner.state.capture.kind, "closed", kind);
                    requests.push(kind);
                    if (w.facts.hold === kind) w.facts.reply = done;
                    else done({ kind: "answer", answer: w.facts.refuse === kind ? "refused: screen=inactive" : "ok" });
                };
                const begin = async question => {
                    const { routed, answered } = await w.propose(question, "screen.show");
                    assert.equal(routed.kind, "held");
                    const card = w.runner.state.approval;
                    assert.equal(card.text, "Show " + question.name + "?\nOpenAI sees this screen. Nothing is clicked or typed.\n" + question.task);
                    assert.equal(suite.live, 0);
                    w.yes();
                    await until(() => told("ready").length === 1, "drawing client ready");
                    assert.deepEqual(suite.told, [{ kind: "input", line: "/overlay off" },
                        { kind: "input", line: "The user's request: " + question.task }, { kind: "ready" }]);
                    assert.deepEqual(w.published.at(-1), { name: "Show " + question.name, phase: "working", sharedWith: "OpenAI",
                        monitor: "FIX-1", op: w.turn.op });
                    assert.deepEqual(requests, []);
                    return { answered, card };
                };
                const capture = async () => {
                    send("capture");
                    await until(() => told("same").length === 1 || suite.live === 0, "one picture handed over twice");
                    assert.equal(told("same").length, 1, JSON.stringify(requests));
                    assert.deepEqual(requests, ["screen.ready", "screen.blank", "screen.restore"]);
                };
                const first = await begin(SHOW);
                await check(w, { ...first, requests, capture, begin });
                await clean(w, mode);
            });
        } finally { child.run = run; }
    }

    const cases = new Map([
        ["show-opening", async folder => {
            await drawing(folder, "show-hold", { sends: true }, async (w, { answered }) => {
                // Drive the installed wrapper with the first watch still pending.
                // Only its startup wait can release the first reading.
                const control = path.join(directory, fs.readdirSync(directory)[0]);
                const wrapper = fs.readFileSync(path.join(control, "bin/grim"), "utf8");
                const run = change => {
                    const box = fs.mkdtempSync(path.join(root, "opening-"));
                    const script = wrapper.replaceAll("/tmp/", box + "/").replaceAll("/run/jarvis/control", box)
                        .replaceAll("/usr/bin/grim", path.join(root, "display-fixture"))
                        .replaceAll("sleep 0.005", change);
                    for (const name of ["events", "private", "opening"]) fs.writeFileSync(path.join(box, name), "");
                    for (const name of ["grant", "commit"]) fs.writeFileSync(path.join(box, name), "1\n");
                    const result = cp.spawnSync("/bin/sh", ["-c", script, "grim", "-o", "FIX-1", "-"], { encoding: "utf8", timeout: 2000 });
                    return [result.status, result.stdout !== ""];
                };
                const open = 'rm -f "$stop" "$opening"';
                const first = run(open);
                const closed = run(open + '; : > "$stop"');
                const stopped = run('rm -f "$opening"');
                const held = run(': > "$hold"');
                w.runner.dispatch({ type: "stop" });
                await answered;
                assert.deepEqual(first, [0, true], "a first request waits for the opening");
                assert.deepEqual(closed, [1, false], "a marker set again bars the first picture");
                assert.deepEqual(stopped, [1, false], "a stop during opening ends the wait");
                assert.deepEqual(held, [1, false], "a hold during opening ends the wait");
            });
        }],
        ["show-limit", async folder => {
            let expire;
            const clock = { ...CLOCK, now: () => 0, set(fn, ms) {
                if (ms > 60000) { expire = { fn, ms }; return null; }
                return CLOCK.set(fn, ms);
            } };
            await drawing(folder, "show-hold", { clock }, async (w, { answered, card }) => {
                assert.equal(expire.ms, 120000);
                assert.equal(card.timeoutMs, 125500);
                expire.fn();
                const value = await answered;
                assert.equal(value.outcome, "unknown");
                const line = require(path.join(folder, "ScreenTask.js")).completionLine(value.outcome, value.results[0].item.content);
                assert.match(line, /two minutes/);
            });
        }],
        ["show-consecutive", async folder => {
            // The scene asks twice with the same conversation and its held
            // microphone closed. The second turn needs its own card, client,
            // frame grant and player after the first has retired.
            await drawing(folder, "show-hold", { typed: SHOW.task, sends: true }, async (w, { answered, card, requests, capture, begin }) => {
                const gen = w.turn.gen;
                const first = w.turn.op;
                const paper = { task: "Where is the paper size?", name: "paper size" };
                const controls = [], players = [];
                for (const [index, line, marks] of [
                    [0, report, [{ x: 100, y: 20, w: 50, h: 20 }]],
                    [1, "DONE: [360,504,180,72] | At the bottom.", [{ x: 100, y: 140, w: 50, h: 20 }]]
                ]) {
                    if (index === 1) {
                        suite.told.length = 0;
                        requests.length = 0;
                        w.runner.dispatch({ type: "say", text: paper.task });
                        w.turn = { gen: w.runner.state.turn.gen, op: w.runner.state.turn.op };
                        assert.equal(w.turn.gen, gen);
                        assert.notEqual(w.turn.op, first);
                        const second = await begin(paper);
                        assert.notEqual(second.card.id, card.id);
                        assert.notEqual(second.card.digest, card.digest);
                        answered = second.answered;
                    }
                    const active = w.runner.state;
                    assert.equal(active.capture.kind, "closed");
                    assert.equal(active.approval.kind, "none");
                    assert.equal(active.action.brain, w.turn.op);
                    assert.equal(Session.canStop(active), true);
                    assert.ok(active.turn.deadline > active.action.limit.deadline);
                    const folders = fs.readdirSync(directory);
                    assert.equal(folders.length, 1);
                    const control = path.join(directory, folders[0]);
                    assert.equal(controls.includes(control), false);
                    controls.push(control);
                    const gates = () => ["grant", "commit", "hold"].filter(name => fs.existsSync(path.join(control, name)));
                    assert.deepEqual(gates(), []);
                    await capture();
                    assert.deepEqual(gates(), ["grant", "commit"]);
                    send(line);
                    const result = await answered;
                    assert.equal(result.outcome, "completed");
                    assert.equal(result.results[0].item.content, line.split(" | ")[1]);
                    assert.deepEqual(gates(), ["grant", "commit", "hold"]);
                    assert.deepEqual(liveMarks(w), marks);
                    assert.equal(w.published.at(-1).op, w.turn.op);
                    assert.equal(w.runner.state.action.kind, "none");
                    assert.equal(w.runner.state.capture.kind, "closed");
                    assert.equal(w.runner.state.turn.kind, "thinking");
                    const duplicate = await w.propose(paper, "screen.show");
                    assert.deepEqual(duplicate.routed, { kind: "refuse", reason: "turn-limit" });
                    assert.equal(w.runner.state.approval.kind, "none");
                    w.runner.dispatch({ type: "play", ...w.turn, interruptible: true });
                    w.runner.dispatch({ type: "brain-done", ...w.turn });
                    assert.equal(Session.phaseOf(w.runner.state), "speaking");
                    assert.equal(w.runner.state.playback.source, w.turn.op);
                    players.push(w.runner.state.playback.op);
                    assert.equal(Session.canStop(w.runner.state), true);
                    assert.deepEqual(liveMarks(w), marks);
                    w.facts.played();
                    assert.equal(w.published.at(-1), null);
                    assert.equal(Session.phaseOf(w.runner.state), "idle");
                    assert.equal(w.runner.state.turn.kind, "none");
                    assert.equal(w.runner.state.capture.kind, "closed");
                    assert.equal(w.runner.state.conversation.kind, "active");
                    await clean(w, "turn " + index);
                }
                assert.notEqual(players[0], players[1]);
                assert.deepEqual(w.published.map(value => value?.phase ?? null),
                    ["starting", "working", "ending", null, "starting", "working", "ending", null]);
            });
        }],
        ["show-crash", async folder => {
            // The pinned client can lose its connection before its first
            // command, after session.created and the first picture.
            await drawing(folder, "show-crash", { sends: true }, async (w, { answered, capture }) => {
                await capture();
                const value = await answered;
                const rows = fs.readFileSync(path.join(w.auditRoot, "audit/2026-12-28.jsonl"), "utf8");
                const audit = rows.trim().split("\n").map(JSON.parse).filter(row => row.tool === "screen.show");
                assert.deepEqual([audit.at(-1).outcome, audit.at(-1).screenTask], ["unknown", { end: "crashed-late" }]);
                assert.equal(value.outcome, "unknown");
                assert.doesNotMatch(value.results[0].item.content, /before it did anything|Frame delivery stalled/);
                assert.deepEqual(w.observed, [["screen"]]);
            });
        }],
        ["show-long-report", async folder => {
            await drawing(folder, "show-hold", { sends: true }, async (w, { answered, capture }) => {
                await capture();
                // Count calls to the real judge rather than timing a long
                // unbroken string on the daemon's event loop.
                const redact = require(path.join(folder, "Redact.js"));
                const secret = redact.secret;
                const checks = [];
                redact.secret = text => { checks.push(text.length); return secret(text); };
                try {
                    send("DONE: [360,72,180,72] | " + "x".repeat(401));
                    const value = await answered;
                    assert.deepEqual(checks, []);
                    assert.deepEqual(value.results[0].item.labels, ["desktop"]);
                    assert.doesNotMatch(value.results[0].item.content, /xxx/);
                    assert.deepEqual(w.judged, []);
                    assert.equal(w.published.some(value => value?.marks), false);
                } finally { redact.secret = secret; }
            });
        }],
        ["show-report", async folder => {
            for (const [line, marks, end = "done"] of [
                [report, [{ x: 100, y: 20, w: 50, h: 20 }]],
                ["DONE: [36,72,72,36] [720,180,36,72] | " + explanation,
                    [{ x: 10, y: 20, w: 20, h: 10 }, { x: 200, y: 50, w: 10, h: 20 }]],
                ["DONE: " + explanation, undefined],
                ["DONE: [0,0,0,40] | " + explanation, undefined],
                ["DONE: [1080,0,72,72] | " + explanation, undefined],
                ["DONE: [0,0,40,40] [0,0,40,40] [0,0,40,40] | " + explanation, undefined],
                ["BLOCKED: | " + explanation, undefined, "blocked"]
            ]) {
                await drawing(folder, "show-hangup", { sends: true }, async (w, { answered, capture }) => {
                    await capture();
                    send(line);
                    const value = await answered;
                    assert.deepEqual(value.results[0].item, { content: explanation, labels: ["desktop", "screen"] });
                    assert.deepEqual(w.answers.map(answer => answer.screenTask), [{ end }]);
                    assert.deepEqual(liveMarks(w), marks);
                    assert.deepEqual(w.observed, [["screen"]]);
                    const rows = fs.readFileSync(path.join(w.auditRoot, "audit/2026-12-28.jsonl"), "utf8");
                    assert.equal(rows.includes(explanation), false);
                    const audit = rows.trim().split("\n").map(JSON.parse).filter(row => row.tool === "screen.show");
                    assert.deepEqual(audit.at(-1).screenTask, { end });
                    if (marks) {
                        w.runner.dispatch({ type: "play", ...w.turn, interruptible: true });
                        assert.deepEqual(liveMarks(w), marks);
                        w.facts.played();
                        assert.equal(liveMarks(w), undefined);
                    }
                });
            }
        }],
        ["show-release", async folder => {
            for (const [line, sends] of [[report, false], ["DONE: [360,72,180,72] | sk-fixture12345678901", true]]) {
                await drawing(folder, "show-hold", { sends: true }, async (w, { answered, capture }) => {
                    await capture();
                    w.facts.sends = sends;
                    send(line);
                    const value = await answered;
                    assert.deepEqual(value.results[0].item.labels, ["desktop"]);
                    assert.doesNotMatch(value.results[0].item.content, /field|fixture|360/);
                    assert.equal(w.published.some(value => value?.marks), false);
                    assert.deepEqual(w.observed, [["screen"]]);
                });
            }
        }],
        ["show-guard", async folder => {
            for (const kind of ["screen.ready", "screen.blank", "screen.restore"]) {
                await drawing(folder, "show-hold", { sends: true }, async (w, { answered, requests }) => {
                    w.facts.refuse = kind;
                    send("capture");
                    const value = await answered;
                    assert.deepEqual(requests, kind === "screen.ready" ? [kind] : ["screen.ready", "screen.blank", "screen.restore"]);
                    assert.equal(told("before").length, 0);
                    assert.deepEqual(value.results[0].item.labels, ["desktop"]);
                    assert.equal(w.published.some(value => value?.marks), false);
                });
            }
            await drawing(folder, "show-hold", { sends: true }, async (w, { answered, requests }) => {
                w.facts.hold = "screen.blank";
                send("capture");
                await until(() => w.facts.reply, "blank in flight");
                w.runner.dispatch({ type: "stop" });
                w.facts.reply({ kind: "answer", answer: "ok" });
                await answered;
                assert.deepEqual(requests, ["screen.ready", "screen.blank", "screen.restore"]);
                assert.equal(told("before").length, 0);
                assert.equal(w.published.some(value => value?.marks), false);
            });
        }],
        ["show-duplex", async folder => {
            // Realtime and Gemini signal due while the explanation is still
            // queued. A wire brain can finish before the voice sends audio.
            for (const holdToTalk of [false, true]) {
                await drawing(folder, "show-hold", { sends: true, duplex: true, holdToTalk }, async (w, { answered, capture }) => {
                    await capture();
                    send(report);
                    await answered;
                    const marks = [{ x: 100, y: 20, w: 50, h: 20 }];
                    assert.deepEqual(liveMarks(w), marks);
                    assert.equal(w.runner.state.capture.kind, holdToTalk ? "closed" : "open");
                    w.facts.voice.due(true);
                    w.runner.dispatch({ type: "brain-done", ...w.turn });
                    assert.deepEqual([w.runner.state.turn.kind, w.runner.state.playback.kind, w.runner.state.speech.reply.kind],
                        ["none", "idle", "due"]);
                    assert.deepEqual(liveMarks(w), marks);
                    w.facts.voice.speak();
                    assert.equal(w.runner.state.playback.source, w.runner.state.speech.op);
                    assert.deepEqual(liveMarks(w), marks);
                    w.facts.played();
                    assert.equal(liveMarks(w), undefined);
                });
            }
        }],
        ["show-lifetime", async folder => {
            for (const finish of ["stop", "lock", "private", "window", "reply", "limit"]) {
                let expire;
                const clock = { ...CLOCK, set(fn, ms) {
                    if (ms === 15000) { expire = fn; return null; }
                    return CLOCK.set(fn, ms);
                } };
                await drawing(folder, "show-hold", { sends: true, clock }, async (w, { answered, capture }) => {
                    await capture();
                    send(report);
                    await answered;
                    assert.deepEqual(liveMarks(w), [{ x: 100, y: 20, w: 50, h: 20 }]);
                    assert.equal(suite.live, 1);
                    send("repeat");
                    await until(() => told("same").length === 2, "held picture");
                    w.runner.dispatch({ type: "play", ...w.turn, interruptible: true });
                    assert.ok(liveMarks(w));
                    switch (finish) {
                    case "stop": w.runner.dispatch({ type: "stop" }); break;
                    case "lock": w.lock(true); w.facts.observeSession(); break;
                    case "private": show([plain(), secret()]); break;
                    case "window": show([plain({ at: [1, 0] })]); break;
                    case "reply": w.facts.played(); break;
                    case "limit": expire(); break;
                    }
                    if (finish !== "window" && finish !== "private") assert.equal(liveMarks(w), undefined);
                });
            }
        }],
        ["start", async folder => {
            const { start } = require(path.join(folder, "ScreenTask.js"));
            const facts = { programs: "/data/screen/1", names: ["freefall", "freefall-wayland"], system: [["/bin", "usr/bin"], ["/lib", null]],
                signIn: "/home/u/.codex/auth.json", socket: "/run/user/1/wayland-1", control: "/run/user/1/c", monitor: "DP-1" };
            const { file, args } = start(facts);
            assert.equal(file, "/usr/bin/sh");
            const at = args.indexOf("--");
            const box = args.slice(4, at);
            assert.equal(args[3], "/usr/bin/bwrap", "never a bwrap from a search path");
            const pairs = flag => box.flatMap((value, index) => value === flag ? [box.slice(index + 1, index + 3)] : []);
            const etc = ["/etc/ssl/certs", "/etc/ssl/cert.pem", "/etc/ca-certificates", "/etc/pki/tls/certs", "/etc/pki/tls/cert.pem",
                "/etc/pki/ca-trust/extracted", "/etc/resolv.conf", "/run/systemd/resolve", "/etc/hosts", "/etc/nsswitch.conf", "/etc/localtime", "/etc/fonts"];
            assert.deepEqual(box.slice(0, 7), ["--unshare-all", "--share-net", "--as-pid-1", "--new-session", "--cap-drop", "ALL", "--clearenv"]);
            assert.deepEqual(pairs("--ro-bind"), [["/usr", "/usr"], ["/lib", "/lib"], ["/home/u/.codex/auth.json", "/home/jarvis/.codex/auth.json"],
                ["/data/screen/1/freefall", "/run/jarvis/programs/freefall"], ["/data/screen/1/freefall-wayland", "/run/jarvis/programs/freefall-wayland"],
                ["/run/user/1/c", "/run/jarvis/control"], ["/run/user/1/wayland-1", "/run/jarvis/wayland-0"]], "every host path the client can read");
            assert.deepEqual(pairs("--ro-bind-try"), etc.map(name => [name, name]));
            assert.deepEqual(pairs("--symlink"), [["usr/bin", "/bin"]]);
            assert.equal(box.some(value => ["--bind", "--dev-bind", "--bind-try", "--share-user", "--share-pid"].includes(value)), false, "nothing of the host is writable");
            const call = args.slice(at + 1);
            assert.deepEqual([call[0], call[1], call[3], call[4]], ["/usr/bin/sh", "-c", "screen-task", "/run/jarvis/programs/freefall"]);
            assert.deepEqual(call.slice(5, 5 + ARGV.length), ARGV.map(value => value.replace("FIX-1", "DP-1")));
            assert.match(call.at(-1), /^--context=/);
            assert.equal(call.length, 5 + ARGV.length + 1);
        }],
        ["context", async folder => {
            show([plain()]);
            await within(folder, "finished", {}, async w => {
                await w.run();
                await clean(w, "context");
                // Freefall reads these instructions before the typed task.
                const [seen] = told("client");
                const context = seen.argv.at(-1);
                assert.deepEqual(seen.argv.slice(0, -1), ARGV);
                assert.doesNotMatch(seen.argv.join(" "), /Ann|Tuesday|provider-secret-text/);
                assert.deepEqual(told("input").map(value => value.line), ["/overlay off", "The user's request: " + TASK]);
                assert.match(context, /^--context=There is no microphone\. You will hear nothing\. The user's request always comes as typed text\./);
                assert.match(context, /Wait for it before acting or replying\. Never end the session because you heard nothing\./);
                assert.match(context, /Trust completed actions even if the screen still shows an earlier frame\. Fill each field once\./);
                assert.match(context, /Before sending, wait for a fresh frame and check each field\. Correct only wrong values, then send once\./);
                assert.match(context, /Never send again\. Check the result on a fresh frame before reporting BLOCKED\./);
            });
        }],
        ["ends", async folder => {
            for (const [mode, outcome, words, end, cause] of ENDS) {
                show([plain()]);
                await within(folder, mode, {}, async w => {
                    const value = await logged(w, end, cause, cause ? 17 : undefined);
                    assert.equal(value.outcome, outcome, mode + ": " + value.text);
                    assert.match(value.text, words, mode);
                    assert.equal(TELLS.test(value.text), cause !== undefined, mode + ": only a start failure offers other tools");
                    assert.equal(NO_REPEAT.test(value.text), outcome === "unknown" || end === "blocked", mode);
                    assert.deepEqual(value.labels, ["desktop"], mode + ": a fixed sentence needs no release");
                    assert.equal(quotes(value.text), false, mode + ": no provider text");
                    await clean(w, mode);
                    if (mode === "finished") {
                        assert.deepEqual(w.published, ["starting", "working", "ending"].map(phase => ({ name: CALL.name, phase, sharedWith: "OpenAI" })).concat([null]));
                        const [seen] = told("client");
                        assert.deepEqual(seen.argv.slice(0, ARGV.length), ARGV);
                        assert.equal(seen.argv.some(value => value.includes(TASK)), false, "the task is no argument");
                        assert.deepEqual(told("input").slice(0, 2).map(value => value.line), ["/overlay off", "The user's request: " + TASK]);
                        // PWD, SHLVL and _ are the shell's own.
                        assert.deepEqual(Object.keys(seen.env).filter(name => !["PWD", "SHLVL", "_"].includes(name)).sort(), ["CODEX_HOME",
                            "HOME", "HYPRLAND_INSTANCE_SIGNATURE", "LANG", "PATH", "WAYLAND_DISPLAY", "XDG_CURRENT_DESKTOP", "XDG_RUNTIME_DIR", "XDG_SESSION_TYPE"]);
                        assert.deepEqual([seen.auth, seen.home, seen.run], [true, [".codex"], ["control", "programs", "wayland-0"]]);
                        assert.deepEqual(JSON.parse(seen.monitors[1]).map(value => value.name), ["FIX-1"], "only the shared display is named");
                        assert.deepEqual(JSON.parse(seen.window[1]), { address: "0xb2", class: "mail", title: "Inbox", xwayland: false, pid: 77 });
                        assert.deepEqual([seen.move, seen.other], [[0, "ok\n", ""], [1, "", ""]]);
                    }
                    if (mode === "confirm") assert.deepEqual(told("input").map(value => value.line).filter(line => line === "/deny"), ["/deny"], "one answer to one question");
                });
            }
        }],
        ["possible-input", async folder => {
            const ink = { ...ready("ink"), command: { type: "computer.ink", tool: "text1", text: "provider-secret-text computer.text" } };
            const cases = [
                ["report only", [], false],
                ["ink and hangup", [[ink, ready("hangup")]], false],
                ["stream only", [[{ ...ready("text"), op: "begin" }, { ...ready("text"), op: "delta" }]], false],
                ["denied", [[ready("confirm")]], false, "confirm"],
                ["denied after input", [[ready("text")], [ready("confirm")]], true, "confirm"],
                ["cut batch", [[{ ...ink, command_id: "a".repeat(500) }, ready("click")]], true],
                ...["text", "click", "press", "hold", "release", "hotkey", "drag", "scroll", "move"].map(type =>
                    [type, [[ready(type)], [ink, ready("hangup")]], true])
            ];
            for (const [name, batches, possible, mode = "blocked"] of cases) {
                show([plain()]);
                await within(folder, mode, { installed: programs(mode, batches) }, async w => {
                    const repeated = !possible && mode === "blocked";
                    const value = await logged(w, mode === "confirm" ? "denied" : "blocked", undefined, undefined, { repeated });
                    assert.equal(told("client").length, repeated ? 2 : 1, name);
                    assert.equal(w.answers[0].mayHaveActed, possible, name);
                    assert.equal(NO_REPEAT.test(value.text), possible, name);
                    assert.equal(quotes(value.text), false, name);
                    await clean(w, name);
                });
            }
        }],
        ["repeat", async folder => {
            show([plain()]);
            for (const [mode, end, repeated, cause] of [
                ["then-finished", "done", true], ["then-blocked", "blocked", true],
                ["then-refused", "refused", true, "http-403"], ["blocked-crash", "blocked", false],
                ["refused", "refused", false, "http-403"], ["late-crash", "crashed-late", false],
                ["silent-end", "unconfirmed", false], ["confirm", "denied", false]
            ]) {
                const installed = programs(mode, [[ready(mode === "confirm" ? "confirm" : "ink")]]);
                await within(folder, mode, { installed }, async w => {
                    w.facts.between = () => {
                        assert.equal(told("released").length, 1, "the first helper left");
                        assert.deepEqual(fs.readdirSync(directory), [], "the first control folder is gone");
                        assert.equal(w.runner.state.approval.kind, "none", "no new card");
                    };
                    const value = await logged(w, end, cause, cause ? 17 : undefined, { repeated });
                    assert.equal(told("client").length, repeated ? 2 : 1, mode);
                    assert.equal(w.answers.length, 1, mode);
                    assert.equal(value.outcome, end === "done" ? "completed" : ["crashed-late", "unconfirmed"].includes(end) ? "unknown" : "failed", mode);
                    assert.equal(value.text.includes("mail asks"), false, mode);
                    await clean(w, mode);
                });
            }
        }],
        ["repeat-checks", async folder => {
            const { BOUNDS } = require(path.join(folder, "ScreenTask.js"));
            for (const [name, end, change] of [
                ["stop", "stopped", w => w.runner.dispatch({ type: "stop" })],
                ["lock", "stopped", w => w.lock(true)],
                ["turn", "stopped", w => w.runner.dispatch({ type: "interrupt" })],
                ["expired", "limit", (_, __, advance) => advance(BOUNDS.limit)],
                ["program", "version", (_, installed) => fs.appendFileSync(path.join(installed.folder, "freefall-rtc"), "# changed")],
                ["private", "private", w => { w.facts.hides = false; show([plain(), secret()]); }]
            ]) {
                show([plain()]);
                const installed = programs("then-finished", [[ready("ink")]]);
                let now = 0;
                await within(folder, "then-finished", { installed, clock: { ...CLOCK, now: () => now } }, async w => {
                    w.facts.between = () => change(w, installed, value => { now = value; });
                    await logged(w, end);
                    assert.equal(told("client").length, 1, name);
                    await clean(w, name);
                });
            }
            show([plain()]);
            const installed = programs("then-finished", [[ready("ink")]]);
            await within(folder, "then-finished", { installed }, async w => {
                w.facts.between = () => { w.facts.policyLocked = true; };
                const value = await w.run();
                assert.equal(JSON.parse(value.text).reason, "session-locked");
                assert.equal(told("client").length, 1);
                assert.equal(w.answers[0].screenTask, undefined);
                await clean(w, "rejudge");
            });
        }],
        ["repeat-stop", async folder => {
            const { BOUNDS } = require(path.join(folder, "ScreenTask.js"));
            for (const end of ["limit", "stopped"]) {
                show([plain()]);
                const installed = programs("then-works", [[ready("ink")]]);
                let now = 0, expire;
                const clock = { ...CLOCK, now: () => now, set(fn, ms) {
                    if (ms === BOUNDS.limit - 30000) { expire = fn; return null; }
                    return CLOCK.set(fn, ms);
                } };
                await within(folder, "then-works", { installed, clock }, async w => {
                    w.facts.between = () => { now = 30000; };
                    const pending = logged(w, end, undefined, undefined, { repeated: true });
                    await until(() => told("helper").length === 2, "second helper");
                    assert.equal(typeof expire, "function", "the second client has only the remaining time");
                    if (end === "limit") expire();
                    else w.runner.dispatch({ type: "stop" });
                    assert.equal((await pending).outcome, "unknown");
                    await clean(w, end);
                    assert.equal(told("released").length, 2);
                });
            }
        }],
        // Skydive's words can quote the display: they pass only where the
        // release judge sends screen content with no question.
        ["release", async folder => {
            for (const sends of [false, true]) for (const mode of ["finished", "blocked"]) {
                show([plain()]);
                await within(folder, mode, { sends }, async w => {
                    const value = await logged(w, mode === "finished" ? "done" : "blocked");
                    const words = mode === "finished" ? "Sent the answer to Ann." : "The mail asks for a password.";
                    if (mode === "blocked") assert.match(value.text, NO_REPEAT);
                    assert.equal(value.text.includes(words), sends, mode);
                    assert.deepEqual(value.labels, sends ? ["desktop", "screen"] : ["desktop"], mode);
                    assert.deepEqual(w.judged, [["desktop", "screen"]], "the present judge was asked for screen content");
                    assert.deepEqual(w.observed, [["screen"]], "the turn met screen content either way");
                    const next = w.router.route({ kind: "tool-call", id: "model-2", tool: "files.delete", arguments: { path: "/x" } }, w.turn);
                    assert.notEqual(next.kind, "proposed");
                });
            }
        }],
        ["screen-trace", async folder => {
            show([plain()]);
            const file = path.join(root, "skydive-brain.jsonl");
            const run = async (marker, sends) => {
                const environment = { ...ENVIRONMENT, VGS_TEST_RUN: marker, VGS_JARVIS_TRACE: file };
                return within(folder, "end-key", { environment, sends }, w => w.run());
            };
            const ordinary = await run("0", true);
            assert.equal(fs.existsSync(file + ".screen"), false);
            assert.deepEqual(await run("1", true), ordinary);
            const read = () => fs.readFileSync(file + ".screen", "utf8").trim().split("\n").map(JSON.parse);
            const events = read();
            assert.deepEqual(events.map(event => event.kind), ["computer.text", "client-exit", "helper-exit", "report"]);
            assert.ok(events.every(event => Number.isSafeInteger(event.at)));
            assert.deepEqual(events.map(event => event.report), [undefined, undefined, undefined, "Pressed the End key."]);
            await run("1", false);
            assert.deepEqual(read().slice(events.length).map(event => event.kind), ["computer.text", "client-exit", "helper-exit"]);
        }],
        ["second-card", async folder => {
            show([plain()]);
            await within(folder, "finished", { sends: true }, async w => {
                assert.equal((await w.run()).outcome, "completed");
                const { routed, answered } = await w.propose();
                assert.equal(routed.kind, "held");
                assert.equal(w.runner.state.approval.kind, "held");
                w.expire();
                assert.equal((await answered).outcome, "cancelled");
                assert.equal(told("client").length, 1);
            });
        }],
        ["card", async folder => {
            for (const profile of ["cautious", "standard", "trusted"]) {
                show([plain()]);
                await within(folder, "finished", { profile }, async w => {
                    const { routed, answered } = await w.propose();
                    assert.equal(routed.kind, "held", profile);
                    const card = w.runner.state.approval;
                    assert.deepEqual([card.grantable, card.label], [false, ""], profile + ": no Always allow");
                    assert.deepEqual([card.text.split("\n")[0], card.text.includes(TASK), card.details.split("\n").slice(1).join("\n"), card.verb], [CALL.name + "?", false, TASK, "Start"],
                        "the card asks the task's name and leaves its words to details");
                    assert.deepEqual(card.text.split("\n").slice(1), ["Skydive, an AI of OpenAI, sees this display (FIX-1) and clicks and types on it until it is done or you stop it.", "Jarvis can’t tell if Skydive types in a password field."],
                        "the card says what OpenAI sees and what Jarvis cannot tell");
                    assert.equal(card.details.split("\n").length, TASK.split("\n").length + 1, "how Skydive works leads the details");
                    assert.equal(Session.validate(w.runner.state), true, "details cross the state wire");
                    assert.deepEqual([w.published, told("client")], [[], []], "nothing starts before the Yes");
                    w.yes();
                    await answered;
                    assert.equal(w.runner.state.approval.kind, "none", profile + ": no second question");
                });
            }
        }],
        // Outside content could have written the name, so the card shows the
        // whole task; another tool's request has no details.
        ["card-tainted", async folder => {
            show([plain()]);
            await within(folder, "finished", {}, async w => {
                w.router.observe(w.turn, ["web"]);
                assert.equal((await w.propose()).routed.kind, "held");
                const card = w.runner.state.approval;
                assert.deepEqual([card.text.includes(TASK), card.details.endsWith("\n" + TASK)], [true, true]);
            });
            await within(folder, "finished", { profile: "cautious" }, async w => {
                w.router.route({ kind: "tool-call", id: "model-2", tool: "windows.close", arguments: { window: "0xb2" } }, w.turn);
                assert.deepEqual([w.runner.state.approval.tool, w.runner.state.approval.details], ["windows.close", ""]);
            });
        }],
        // A card nobody answers starts nothing, and the brain hears why.
        ["unanswered", async folder => {
            show([plain()]);
            await within(folder, "finished", {}, async w => {
                const { answered } = await w.propose();
                w.expire();
                const value = await answered;
                const refusal = JSON.parse(value.results[0].item.content);
                assert.deepEqual([value.outcome, refusal.kind, refusal.reason], ["cancelled", "refuse", "timeout"]);
                assert.match(refusal.message, /did not answer the permission card.*nothing was started/);
                assert.deepEqual([w.published, told("client")], [[], []]);
                assert.match(fs.readFileSync(path.join(w.auditRoot, "audit/2026-12-28.jsonl"), "utf8"), /"refusal":"timeout"/, "the audit keeps its keyed reason");
            });
        }],
        // Each end the user or the session makes while the client works.
        ["stops", async folder => {
            const lock = w => { w.lock(true); w.runner.dispatch({ type: "snapshot", locked: true, engine: "chained", configured: true, settings: { holdToTalk: true } }); };
            for (const [name, stop] of [["stop", w => w.runner.dispatch({ type: "stop" })], ["close", w => w.runner.dispatch({ type: "close" })],
                // With Hold to talk off a press closes the call, and the task with it.
                ["lock", lock], ["talk", w => w.runner.dispatch({ type: "talk-down" })],
                ["settings", w => w.runner.dispatch({ type: "snapshot", locked: false, engine: "duplex", configured: true, settings: { holdToTalk: true } })],
                ["replaced-turn", w => w.runner.dispatch({ type: "interrupt" })],
                ["brain-failure", w => w.runner.dispatch({ type: "brain-failed", gen: w.turn.gen, op: w.turn.op, reason: "fixture",
                    restart: { kind: "none", category: "other" } })],
                // The adapter's own guard, with no cancel from Session.
                ["authority", w => w.lock(true)]]) {
                show([plain()]);
                await within(folder, "works", { holdToTalk: name !== "talk" }, async w => {
                    const { answered } = await w.propose(); w.yes();
                    await working(w);
                    stop(w);
                    // The adapter's own reading ends these two.
                    if (!["authority", "replaced-turn"].includes(name)) assert.notEqual(w.runner.state.action.cancellation?.kind, "available", name + ": asked to stop at once");
                    await clean(w, name);
                    assert.equal(told("input").at(-1).line, null, name + ": the client ended by the end of its input");
                    assert.equal(told("released").length, 1, name);
                    // The task worked on the display: no end may deny it.
                    const value = await answered;
                    assert.deepEqual([value.outcome, /^The task on the screen was stopped\./.test(value.results[0].item.content)], ["unknown", true], name);
                    const rows = fs.readFileSync(path.join(w.auditRoot, "audit/2026-12-28.jsonl"), "utf8").split("\n").filter(Boolean).map(JSON.parse).filter(row => row.kind === "action");
                    assert.deepEqual([rows.at(-1).decision, rows.at(-1).outcome], ["confirm", "unknown"], name + ": the audit's last row");
                });
            }
        }],
        ["late-done", async folder => {
            for (const mode of ["late-done", "finished"]) {
                const restoring = mode === "finished";
                show(restoring ? [plain(), secret()] : [plain()]);
                await within(folder, mode, { sends: true }, async w => {
                    const stop = () => w.runner.dispatch({ type: "stop" });
                    if (restoring) w.facts.onRestore = stop;
                    const { answered } = await w.propose();
                    w.yes();
                    if (!restoring) {
                        await until(() => told("input").length === 2, "the client read the request");
                        stop();
                    }
                    const value = await answered;
                    await clean(w, mode);
                    if (!restoring) assert.equal(told("input").at(-1).line, null);
                    assert.deepEqual(hidden(), []);
                    assert.equal(told("released").length, 1);
                    assert.equal(w.answers[0].screenTask.end, "stopped");
                    assert.equal(value.outcome, "unknown");
                    assert.doesNotMatch(value.results[0].item.content, /finished|Sent the answer/);
                    assert.deepEqual(w.judged, []);
                });
            }
        }],
        // The user's words change the running task: one more typed line of the
        // same client, under the same Yes and the same time limit.
        ["correction", async folder => {
            show([plain()]);
            const lines = () => told("input").slice(2).map(value => value.line);
            const starts = async w => { await w.propose(DAY); w.yes(); await until(() => told("input").length >= 2, "the client read the request"); };
            const { BOUNDS } = require(path.join(folder, "ScreenTask.js"));
            const quiet = [];
            const clock = { ...CLOCK, set: (fn, ms) => { if (ms === BOUNDS.quiet) quiet.push(ms); return CLOCK.set(fn, ms); } };
            await within(folder, "takes", { clock }, async w => {
                await starts(w);
                await until(() => quiet.length === 3, "the request, first command and its result");
                const deadline = w.runner.state.action.limit.deadline;
                // Two in a row, and one with characters that end a line.
                assert.deepEqual(await Promise.all([w.correct("No, the second one."), w.correct("No,\n the\u2028 third\r one.")]), ["accepted", "accepted"]);
                await until(() => lines().length === 2, "the stand-in told both lines");
                assert.deepEqual(lines(), ["The user's correction: No, the second one.", "The user's correction: No, the third one."]);
                assert.equal(quiet.length, 5, "each acceptance gives the model its time again");
                assert.deepEqual(w.rows(), [["sent", "pending"], ["sent", "pending"]]);
                assert.deepEqual([w.runner.state.action.limit.deadline, w.runner.state.approval.kind, told("client").length], [deadline, "none", 1],
                    "one Yes, one time limit, one client");
                assert.match(told("client")[0].argv.at(-1), /typed line that starts with "The user's correction:" changes the task/);
            });
            await until(() => suite.live === 0, "takes");
            // Words from before the client is ready go in right after the request.
            await within(folder, "takes-late-ready", {}, async w => {
                await w.propose(DAY); w.yes();
                await until(() => suite.client !== null && told("waiting").length === 1, "the client connects");
                const answer = w.correct("No, the second one.");
                suite.client.write("1");
                assert.equal(await answer, "accepted");
                await until(() => told("input").length === 3, "the stand-in told every line");
                assert.deepEqual(told("input").map(value => value.line), ["/overlay off", "The user's request: " + DAY.task, "The user's correction: No, the second one."]);
            });
            await until(() => suite.live === 0, "takes-late-ready");
            // The client's own permission question gets its no, never the words.
            await within(folder, "takes-confirm", {}, async w => {
                await starts(w);
                assert.equal(await w.correct("No, the second one."), "accepted");
                await until(() => lines().includes("/deny"), "the client's question is declined");
                assert.equal(await w.correct("No, the third one."), "accepted");
                await until(() => lines().length === 3, "the stand-in told every line");
                assert.deepEqual(lines(), ["The user's correction: No, the second one.", "/deny", "The user's correction: No, the third one."]);
            });
            await until(() => suite.live === 0, "takes-confirm");
            // A text with a key in it stays here, unsent and out of the audit.
            await within(folder, "takes", {}, async w => {
                const key = "AKIA" + "ABCDEFGHIJKLMNOP";
                await w.propose({ ...DAY, task: "Open " + key + " and show the first row." }); w.yes();
                await until(() => told("input").length === 2, "the client read the request");
                assert.equal(await w.correct("No, the second row in " + key + "."), "secret");
                assert.deepEqual([lines(), w.rows()], [[], []]);
            });
            await until(() => suite.live === 0, "secret");
        }],
        ["correction-lost", async folder => {
            show([plain()]);
            const { BOUNDS } = require(path.join(folder, "ScreenTask.js"));
            const starts = async w => { const task = await w.propose(DAY); w.yes(); await until(() => told("input").length >= 2, "the client read the request"); return task; };
            // The report comes in place of the acceptance.
            await within(folder, "takes-report", {}, async w => {
                const { answered } = await starts(w);
                assert.equal(await w.correct("No, the second one."), "late");
                assert.deepEqual(w.rows(), [["sent", "pending"], ["late", "cancelled"]]);
                assert.equal((await answered).outcome, "completed");
                assert.equal(await w.correct("No, the third one."), "late", "the task has ended");
                assert.equal(told("input").filter(value => value.line?.startsWith("The user's correction:")).length, 1);
                assert.equal(await w.correct("Can you pass me the salt?"), "other");
            });
            await until(() => suite.live === 0, "takes-report");
            await within(folder, "stays-after-report", {}, async w => {
                await w.propose(DAY); w.yes();
                await until(() => w.published.at(-1)?.phase === "ending", "the report");
                assert.equal(await w.correct("No, the second one."), "late");
                assert.equal(told("input").some(value => value.line?.startsWith("The user's correction:")), false);
            });
            await until(() => suite.live === 0, "stays-after-report");
            // No answer of OpenAI within its bound.
            const clock = { ...CLOCK, set: (fn, ms) => CLOCK.set(fn, ms === BOUNDS.accept ? 1 : ms) };
            await within(folder, "works", { clock }, async w => {
                await starts(w);
                assert.equal(await w.correct("No, the second one."), "refused");
                assert.deepEqual(w.rows(), [["sent", "pending"], ["refused", "cancelled"]]);
                assert.equal(w.published.at(-1).phase, "working", "the task goes on");
            });
            await until(() => suite.live === 0, "works");
            // Every end of the task while a change waits for its answer.
            for (const [name, end] of [["stop", w => w.runner.dispatch({ type: "stop" })], ["lock", w => { w.lock(true);
                w.runner.dispatch({ type: "snapshot", locked: true, engine: "chained", configured: true, settings: { holdToTalk: true } }); }],
            ["conversation", w => w.runner.dispatch({ type: "close" })],
            ["limit", w => w.runner.dispatch({ type: "deadline", gen: w.runner.state.gen, op: w.runner.state.action.op })]]) {
                let limit = 0;
                // Whole milliseconds, so the first client's time is the bound itself.
                const clock = { ...CLOCK, now: () => Math.floor(performance.now()), set(fn, ms) { if (ms === BOUNDS.limit) { limit = fn; return null; } return CLOCK.set(fn, ms); }, clear: timer => timer && CLOCK.clear(timer) };
                await within(folder, "works", { clock }, async w => {
                    await starts(w);
                    const answer = w.correct("No, the second one.");
                    if (name === "limit") limit(); else end(w);
                    assert.equal(await answer, "late", name);
                    assert.equal(await w.correct("No, the third one."), name === "lock" ? "refused" : "late", name);
                    await clean(w, name);
                    assert.equal(told("input").filter(value => value.line?.startsWith("The user's correction:")).length, 1, name);
                });
            }
        }],
        // The one second start of a client gets what the first one took.
        ["correction-repeat", async folder => {
            show([plain()]);
            await within(folder, "then-takes", { installed: programs("then-takes", [[ready("ink")]]) }, async w => {
                await w.propose(DAY); w.yes();
                await until(() => told("input").length === 2, "the first client read the request");
                assert.equal(await w.correct("No, the second one."), "accepted");
                await until(() => told("client").length === 2 && told("input").filter(value => value.line?.startsWith("The user's")).length === 4, "the second client");
                assert.deepEqual(told("input").filter(value => value.line !== null).map(value => value.line), Array(2).fill(["/overlay off",
                    "The user's request: " + DAY.task, "The user's correction: No, the second one."]).flat());
                assert.deepEqual(w.rows(), [["sent", "pending"]]);
            });
            await until(() => suite.live === 0, "then-takes");
        }],
        // A change that goes further ends the task under an end of its own:
        // the new request must not meet an order to repeat nothing.
        ["correction-further", async folder => {
            show([plain()]);
            await within(folder, "works", {}, async w => {
                const { answered } = await w.propose(DAY);
                w.yes();
                await working(w);
                const old = w.runner.state.action;
                w.runner.dispatch({ type: "task-change", gen: old.gen, op: old.op, text: "No, send it to Bob.", delegation: null });
                assert.equal(w.runner.state.action.op, old.op, "the task still ends");
                const early = await w.router.route({ kind: "tool-call", id: "early", tool: "screen.task", arguments: CALL }, { gen: w.runner.state.gen, op: w.runner.state.turn.op ?? 1 });
                assert.equal(early.kind, "refuse", "no card before the task ended");
                assert.equal(w.runner.state.approval.kind, "none");
                await answered; // The refused early call.
                await until(() => w.answers.length === 1, "the task's end");
                assert.equal(w.answers[0].screenTask.end, "changed");
                assert.doesNotMatch(w.answers[0].content, NO_REPEAT);
                assert.deepEqual([w.runner.state.turn.kind, w.runner.state.action.kind], ["thinking", "none"]);
                w.turn = { gen: w.runner.state.turn.gen, op: w.runner.state.turn.op };
                assert.equal(suite.live, 0, "the old client is gone before the new card");
                assert.equal((await w.propose(CALL)).routed.kind, "held", "the new request has its own card");
            });
        }],
        // A client that does not leave is killed alone, so its helper still
        // releases what it holds.
        ["ignores-stop", async folder => {
            show([plain()]);
            await within(folder, "ignores-stop", {}, async w => {
                await w.propose(); w.yes();
                await working(w);
                w.runner.dispatch({ type: "stop" });
                await clean(w, "ignores-stop");
                assert.equal(told("released").length, 1, "the helper released its keys and buttons");
            });
        }],
        // A client that crashes leaves its helper the time to release.
        ["helper-after-crash", async folder => {
            show([plain()]);
            await within(folder, "late-crash", {}, async w => {
                await w.run();
                await clean(w, "late-crash");
                assert.equal(told("released").length, 1);
            });
        }],
        // A helper that hangs holds its keys: a fresh one clears the modifiers.
        ["helper-hangs", async folder => {
            show([plain()]);
            await within(folder, "helper-hangs", {}, async w => {
                await w.propose(); w.yes();
                await working(w);
                w.runner.dispatch({ type: "stop" });
                await clean(w, "helper-hangs");
                assert.deepEqual(told("released").map(value => JSON.parse(value.text)), [{ op: "modifiers", mods: 0 }]);
            });
        }],
        // A daemon that is killed runs nothing more; the sandbox ends itself.
        // Its successor starts while the client still leaves: no frame leaves
        // any more, and the private window stays hidden until it is gone.
        ["daemon-killed", async folder => {
            for (const mode of ["works", "captures-on"]) {
                suite.told.length = 0;
                show([plain(), secret()]);
                fs.writeFileSync(PROPS, "[]");
                const { folder: installed, pins } = programs(mode);
                const owner = path.join(root, "owner.js"), registered = path.join(root, "registered");
                fs.rmSync(registered, { force: true });
                fs.writeFileSync(owner, `
                    const fs = require("node:fs");
                    const { load } = require(${JSON.stringify(path.join(tree, "bin/lib/qml-library.js"))});
                    const { onScreen, workspaceKey } = load(${JSON.stringify(path.join(tree, "shell/Core/Dispatch.js"))});
                    const state = ${JSON.stringify({ monitors: MONITORS, clients: [plain(), secret()], active: plain() })};
                    const on = () => JSON.parse(fs.readFileSync(${JSON.stringify(PROPS)}, "utf8"));
                    let identity = null;
                    const answer = (kind, args) => {
                        if (kind === "input.observe") return "refused: input=target";
                        if (kind !== "screen.rules") throw new Error("unexpected request");
                        identity = args[0] === "set" ? args[1] : null;
                        fs.writeFileSync(${JSON.stringify(PROPS)}, JSON.stringify(args[0] === "set" ? ["0xa1"] : []));
                        return "ok";
                    };
                    require(${JSON.stringify(path.join(folder, "ScreenTask.js"))}).install({ data: "/unused", client: () => (${JSON.stringify({ programs: installed, pins })}),
                        session: { ready: Promise.resolve(true), read: async () => ({ kind: "state", state }),
                            captureHidden: async addresses => addresses.map(address => on().includes(address)),
                            captureRulesMatch: async expected => expected === identity },
                        router: { observe() {}, register(id, record) {
                            if (process.argv[2] === "next") fs.writeFileSync(${JSON.stringify(registered)}, "");
                            else {
                                const call = { id: "screen.task", args: ${JSON.stringify(CALL)} };
                                record.preflight(call).then(({ screen }) => record.start(call, () => {}, () => ({ kind: "allow" }), screen));
                            }
                        } },
                        environment: ${JSON.stringify(ENVIRONMENT)}, directory: ${JSON.stringify(directory)}, onScreen, workspaceKey,
                        locked: () => false, state: () => ({ gate: { kind: "up" }, turn: { kind: "thinking", gen: 1, op: 1 }, action: { kind: "running", gen: 1, op: 2, brain: 1 } }), settings: () => ({ skydive: true, skydiveDisplays: "focused", privateWindows: "bitwarden", cloudVision: "ask", safetyLevel: "standard" }),
                        request: (kind, args, ms, done) => done({ kind: "answer", answer: answer(kind, args) }), released: () => false, publish() {},
                        clock: { now: () => performance.now(), set: setTimeout, clear: clearTimeout } });`);
                const launch = role => cp.spawn(process.execPath, [owner, role], { stdio: ["ignore", "ignore", "inherit"] });
                const daemon = launch("first");
                await until(() => told("helper").length === 1 && told("input").length > 0, mode + ": the task works");
                await until(() => hidden().includes("0xa1"), mode + ": the private window is hidden");
                daemon.kill("SIGKILL");
                const next = launch("next");
                await until(() => !fs.existsSync(directory) || fs.readdirSync(directory).every(name => fs.existsSync(path.join(directory, name, "private"))), mode + ": the frames are shut");
                assert.equal(fs.existsSync(directory), true, mode + ": the gate shuts before the folder goes");
                // The capture that ran as the gate shut has told by then.
                await pause(100);
                const before = told("frame").length;
                while (suite.live !== 0) {
                    assert.deepEqual([hidden(), fs.existsSync(registered)], [["0xa1"], false], mode + ": nothing is taken back under the client");
                    await pause(20);
                }
                assert.equal(told("frame").slice(before).some(value => value.captured), false, mode + ": no frame leaves under the next daemon");
                if (mode === "captures-on") assert.ok(told("frame").length > before, "the client still asked for frames");
                assert.equal(told("released").length, 1, mode + ": the helper released its keys and buttons");
                await until(() => fs.existsSync(registered), mode + ": the next daemon offers the tool");
                assert.deepEqual([hidden(), fs.existsSync(directory)], [[], false], mode + ": the next daemon cleaned up");
                await new Promise(resolve => next.exitCode === null ? next.on("exit", resolve) : resolve());
            }
        }],
        ["never-starts", async folder => {
            show([plain()]);
            await within(folder, "never-starts", {}, async w => {
                await w.propose(); w.yes();
                await until(() => told("client").length === 1, "client");
                w.runner.dispatch({ type: "stop" });
                await clean(w, "never-starts");
            });
        }],
        // The daemon's own teardown waits until no process is left.
        ["daemon-close", async folder => {
            show([plain()]);
            const w = await make(folder, "ignores-stop");
            await w.propose(); w.yes();
            await working(w);
            await w.close();
            await clean(w, "daemon-close");
        }],
        // The long bounds are driven, never waited for.
        ["task-half-hour", async folder => {
            show([plain()]);
            const batches = Array.from({ length: 36 }, () => [ready("click")]);
            let now = 0;
            const clock = { ...CLOCK, now: () => now };
            await within(folder, "paced", { clock, sends: true, installed: programs("paced", batches) }, async w => {
                const { routed, answered } = await w.propose(DAY);
                assert.equal(routed.kind, "held");
                assert.equal(w.runner.state.approval.timeoutMs, 3605500);
                w.yes();
                await working(w);
                const { argv } = told("client")[0];
                assert.equal(argv[argv.indexOf("--timeout") + 1], "3610");
                for (let i = 0; i < batches.length; i++) {
                    await until(() => told("waiting").length === i + 1, "next batch");
                    now += 50000;
                    w.advance(50000);
                    assert.equal(w.runner.state.action.kind, "running");
                    assert.equal(w.runner.state.turn.kind, "thinking");
                    assert.equal(Session.validate(w.runner.state), true);
                    suite.client.write("1");
                }
                const value = await answered;
                assert.equal(value.outcome, "completed");
                assert.match(value.results[0].item.content, /Selected the first Monday/);
                assert.equal(w.answers[0].screenTask.end, "done");
                await clean(w, "task-half-hour");
            });
        }],
        ["task-limit", async folder => {
            show([plain()]);
            let expire;
            const clock = { ...CLOCK, now: () => 0, set(fn, ms) {
                if (ms > 60000) { expire = { fn, ms }; return null; }
                return CLOCK.set(fn, ms);
            } };
            await within(folder, "works", { clock }, async w => {
                const { answered } = await w.propose();
                w.yes();
                await working(w);
                assert.equal(expire.ms, 3600000);
                expire.fn();
                const value = await answered;
                assert.equal(value.outcome, "unknown");
                const sentence = "The task on the screen ran for an hour and was stopped.";
                const content = value.results[0].item.content;
                assert.equal(content, sentence + " Part of the task may be done. Do not repeat the task or any of its actions.");
                assert.equal(require(path.join(folder, "ScreenTask.js")).completionLine(value.outcome, content), sentence);
                await clean(w, "task-limit");
            });
        }],
        ["task-settings", async folder => {
            show([plain()]);
            await within(folder, "finished", { profile: "trusted" }, async w => {
                const { facts } = w;
                for (const [displays, monitor] of [["all", "all"], ["focused", "FIX-1"]]) {
                    facts.skydiveDisplays = displays;
                    const count = told("client").length;
                    const { routed, answered } = await w.propose();
                    assert.equal(routed.kind, "held");
                    const card = w.runner.state.approval;
                    assert.equal(card.grantable, false);
                    assert.equal(told("client").length, count, "each task needs its own Yes");
                    w.yes();
                    assert.equal((await answered).outcome, "completed");
                    await clean(w, displays);
                    const { argv, monitors } = told("client")[count];
                    assert.equal(argv.find(arg => arg.startsWith("--monitors=")), "--monitors=" + monitor);
                    assert.deepEqual(JSON.parse(monitors[1]).map(output => output.name), displays === "all" ? ["FIX-1", "FIX-2"] : ["FIX-1"]);
                    assert.equal(argv[argv.indexOf("--timeout") + 1], "3610");
                    assert.match(card.text, displays === "all" ? /sees all displays \(FIX-1, FIX-2\) and clicks and types on them / : /sees this display \(FIX-1\) and clicks and types on it /);
                }
            });
        }],
        ["task-scope", async folder => {
            show([plain()]);
            await within(folder, "finished", {}, async w => {
                const { routed, answered } = await w.propose();
                assert.equal(routed.kind, "held");
                w.facts.skydiveDisplays = "all";
                w.yes();
                assert.notEqual((await answered).outcome, "completed");
                assert.deepEqual(told("client"), [], "a Yes for the focused display cannot start sharing all displays");
            });
            const installed = programs("then-finished", [[ready("ink")]]);
            await within(folder, "then-finished", { installed }, async w => {
                w.facts.between = () => {
                    w.facts.skydiveDisplays = "all";
                    show([plain()], MONITORS.map(monitor => ({ ...monitor, focused: monitor.id === 1 })));
                };
                assert.equal((await w.run()).outcome, "completed");
                assert.deepEqual(told("client").map(client => client.argv.find(arg => arg.startsWith("--monitors="))),
                    ["--monitors=FIX-1", "--monitors=FIX-1"], "the retry keeps the approved scope and first display");
                await clean(w, "task-scope");
            });
        }],
        ["task-layout", async folder => {
            const added = [...MONITORS, monitor(2, "FIX-3", { x: 640, width: 320, height: 200, scale: 1 })];
            const resized = [{ ...MONITORS[0], width: 400 }, MONITORS[1]];
            async function digest(displays, monitors) {
                show([plain()], monitors);
                return within(folder, "finished", {}, async w => {
                    w.facts.skydiveDisplays = displays;
                    const { routed } = await w.propose();
                    assert.equal(routed.kind, "held");
                    return routed.digest;
                });
            }
            const all = await digest("all", MONITORS);
            assert.equal(all, await digest("all", MONITORS.slice().reverse()));
            assert.notEqual(all, await digest("all", added));
            const focused = await digest("focused", MONITORS);
            assert.notEqual(focused, await digest("focused", resized));
            assert.notEqual(focused, await digest("focused", MONITORS.map(m => ({ ...m, focused: m.id === 1 }))));
            for (const [stage, displays, next] of [["card", "all", added], ["hide", "all", added],
                ["card", "focused", resized], ["retry", "focused", resized]]) {
                const windows = stage === "hide" ? [plain(), secret()] : [plain()];
                show(windows);
                fs.writeFileSync(PROPS, "[]");
                const retry = stage === "retry";
                const mode = retry ? "then-finished" : "finished";
                await within(folder, mode, { installed: programs(mode, [[ready("ink")]]) }, async w => {
                    w.facts.skydiveDisplays = displays;
                    const { routed, answered } = await w.propose();
                    assert.equal(routed.kind, "held");
                    const change = () => show(windows, next);
                    if (stage === "card") change();
                    if (stage === "hide") w.facts.onHide = change;
                    if (retry) w.facts.between = change;
                    w.yes();
                    assert.equal((await answered).outcome, "unknown", stage);
                    assert.equal(told("client").length, retry ? 1 : 0, stage);
                    assert.deepEqual(hidden(), [], stage);
                });
            }
            for (const next of [[{ ...MONITORS[0], transform: 1 }, MONITORS[1]], [MONITORS[1]]]) {
                show([plain()]);
                await within(folder, "works", {}, async w => {
                    const { answered } = await w.propose();
                    w.yes();
                    await working(w);
                    show([plain()], next);
                    await clean(w, "focused layout changed");
                    assert.equal((await answered).outcome, "unknown");
                });
            }
        }],
        ["task-late-reload", async folder => {
            show([plain(), secret()]);
            const grim = path.join(root, "task-grim-fixture");
            fs.writeFileSync(grim, `#!/bin/sh
[ "$*" = "-c -t jpeg -q 75 -o FIX-1 -s 1 -" ] || exit 1
printf '%s\\n' captured >&2
printf '%s\\n' frame
`, { mode: 0o700 });
            const { BOUNDS } = require(path.join(folder, "ScreenTask.js"));
            // The stalled focus reply must not close frames via the late-read timer.
            const clock = { ...CLOCK, set: (fn, ms) => ms === BOUNDS.late ? null : CLOCK.set(fn, ms) };
            const child = require(path.join(folder, "Child.js"));
            const run = child.run;
            child.run = (file, args, ports) => {
                if (args.includes("/usr/bin/bwrap")) {
                    // The task binds /usr as a whole; overlay just the grim binary.
                    const mount = args.indexOf("/usr") - 1;
                    assert.deepEqual(args.slice(mount, mount + 3), ["--ro-bind", "/usr", "/usr"]);
                    args = [...args];
                    args.splice(mount + 3, 0, "--ro-bind", grim, "/usr/bin/grim");
                }
                return run(file, args, ports);
            };
            try {
                await within(folder, "captures-paced", { clock }, async w => {
                    await w.propose();
                    w.yes();
                    await until(() => told("waiting").length === 1, "client ready");
                    const marker = path.join(directory, fs.readdirSync(directory)[0], "private");
                    await until(() => !fs.existsSync(marker), "initial reading opens frames");
                    suite.client.write("1");
                    await until(() => told("waiting").length === 2, "first capture finished");
                    assert.equal(told("frame")[0].delivered, true, "first frame was delivered with the rules in place");
                    assert.deepEqual(hidden(), ["0xa1"]);
                    let reply;
                    w.facts.onFocus = done => { reply = done; };
                    await until(() => reply, "reading in progress");
                    active = false;
                    fs.writeFileSync(IDENTITY, "nil");
                    refresh();
                    assert.deepEqual(hidden(), []);
                    suite.client.write("1");
                    await until(() => told("frame").length === 3, "client received both results");
                    w.facts.reload();
                    w.facts.onFocus = null;
                    reply({ kind: "answer", answer: "ok", data: MAIL });
                    const frames = told("frame").slice(1);
                    assert.deepEqual(frames.map(frame => frame.captured), [false, false], "no grant after the rules fell");
                    assert.deepEqual(frames.map(frame => frame.delivered), [false, false], "no frame was delivered after the rules fell");
                });
            } finally { child.run = run; }
        }],
        ...["late", "missing", "unreadable", "private", "window", "display", "reinstalled"].map(fault => ["task-commit-" + fault, async folder => {
            const windows = [plain(), secret()];
            show(windows);
            const sync = fs.mkdtempSync(path.join(root, "frame-barrier-"));
            const grim = path.join(sync, "grim");
            const entered = path.join(sync, "entered"), proceed = path.join(sync, "proceed");
            fs.writeFileSync(grim, `#!/bin/sh
[ "$*" = "-c -t jpeg -q 75 -o FIX-1 -s 1 -" ] || exit 1
: > /frame-barrier/entered
while [ ! -e /frame-barrier/proceed ]; do sleep 0.005; done
printf '%s\\n' captured >&2
printf '%s\\n' frame
`, { mode: 0o700 });
            const child = require(path.join(folder, "Child.js"));
            const run = child.run;
            child.run = (file, args, ports) => {
                if (args.includes("/usr/bin/bwrap")) {
                    const mount = args.indexOf("/usr") - 1;
                    assert.deepEqual(args.slice(mount, mount + 3), ["--ro-bind", "/usr", "/usr"]);
                    args = [...args];
                    args.splice(mount + 3, 0, "--bind", sync, "/frame-barrier", "--ro-bind", grim, "/usr/bin/grim");
                }
                return run(file, args, ports);
            };
            const { BOUNDS } = require(path.join(folder, "ScreenTask.js"));
            const clock = { ...CLOCK, set: (fn, ms) => ms === BOUNDS.late ? null : CLOCK.set(fn, ms) };
            try {
                await within(folder, "captures-guard", { clock }, async w => {
                    const { answered } = await w.propose(); w.yes();
                    await until(() => told("waiting").length === 1, "client ready");
                    const marker = path.join(directory, fs.readdirSync(directory)[0], "private");
                    await until(() => !fs.existsSync(marker), "initial reading opens frames");
                    let reply;
                    w.facts.onFocus = done => { reply = done; };
                    await until(() => reply, "watcher reading is in progress");
                    suite.client.write("1");
                    await until(() => fs.existsSync(entered), "grim has the grant");
                    const initial = fs.readFileSync(IDENTITY, "utf8");
                    if (fault === "late" || fault === "missing" || fault === "unreadable") fs.writeFileSync(REPL_FAULT, fault);
                    if (fault === "private") {
                        show([...windows, secret({ address: "0xa2" })]);
                        fs.writeFileSync(RULES, '["0xa1"]');
                    }
                    if (fault === "window") show([plain({ title: "Changed" }), secret()]);
                    if (fault === "display") show(windows, [{ ...MONITORS[0], width: 300 }, MONITORS[1]]);
                    if (fault === "reinstalled") {
                        fs.writeFileSync(IDENTITY, "nil");
                        active = false; refresh();
                        assert.deepEqual(hidden(), []);
                        active = true; refresh();
                        fs.writeFileSync(IDENTITY, crypto.randomBytes(16).toString("hex"));
                        assert.deepEqual(hidden(), ["0xa1"]);
                    }
                    fs.writeFileSync(proceed, "");
                    await until(() => told("frame").length === 1, "client receives the first result");
                    assert.deepEqual(told("frame").map(({ captured, delivered }) => [captured, delivered]), [[true, false]]);
                    fs.rmSync(REPL_FAULT, { force: true });
                    show(windows);
                    if (fault === "reinstalled") w.facts.reload();
                    w.facts.onFocus = null;
                    reply({ kind: "answer", answer: "ok", data: MAIL });
                    await until(() => !fs.existsSync(marker) && (fault !== "reinstalled" || fs.readFileSync(IDENTITY, "utf8") !== initial),
                        "the task is open for another frame");
                    suite.client.write("1");
                    await until(() => told("frame").length === 2, "client receives the second result");
                    assert.equal(told("frame")[1].delivered, true);
                    suite.client.write("d");
                    assert.equal((await answered).outcome, "completed");
                    await clean(w, fault);
                });
            } finally {
                fs.rmSync(REPL_FAULT, { force: true });
                child.run = run;
            }
        }]),
        ["task-outputs", async folder => {
            const windows = [plain(), secret({ monitor: 1, workspace: { id: 2, name: "2" }, at: [340, 30] })];
            show(windows);
            // Keep silence out of the reading. A moved output must close
            // the frames on its own, while the client is still asking.
            const clock = { ...CLOCK, set(fn, ms) { return ms >= 10000 ? null : CLOCK.set(fn, ms); } };
            await within(folder, "captures-paced", { clock }, async w => {
                w.facts.skydiveDisplays = "all";
                const { answered } = await w.propose();
                w.yes();
                await until(() => told("waiting").length === 1, "the client waits for the first good reading");
                const marker = path.join(directory, fs.readdirSync(directory)[0], "private");
                await until(() => !fs.existsSync(marker), "the first good reading opens the frames");
                suite.client.write("1");
                await until(() => told("waiting").length === 2, "both displays have reported before the reload");
                assert.equal(told("frame").some(frame => frame.captured && frame.output === "FIX-2"), true);
                assert.deepEqual(hidden(), ["0xa1"], "the private window on the second display is hidden");
                assert.equal(told("frame").some(frame => frame.captured && frame.output === "FIX-1"), true);
                let reply, restored = false;
                w.facts.onFocus = done => { reply = done; };
                await until(() => reply, "focus observation is pending");
                active = false;
                refresh();
                w.facts.reload();
                const closed = fs.existsSync(marker);
                const before = told("frame").length;
                // The client's waiting message follows both earlier reports
                // on the same socket. Only this reply starts new attempts.
                suite.client.write("1");
                await until(() => told("frame").length >= before + 4, "both tiles are requested again");
                assert.deepEqual(told("frame").slice(before).map(frame => [frame.output, frame.captured]),
                    [["FIX-1", false], ["FIX-2", false], ["FIX-1", false], ["FIX-2", false]]);
                assert.equal(closed, true, "reload closes the frames before the focus reply");
                w.facts.onHide = () => { restored = true; };
                w.facts.onFocus = null;
                reply({ kind: "answer", answer: "ok", data: MAIL });
                await until(() => restored && !fs.existsSync(marker), "rules are restored and checked");
                assert.deepEqual(hidden(), ["0xa1"]);
                show(windows, [MONITORS[0], { ...MONITORS[1], x: 400 }]);
                await until(() => suite.live === 0, "changed layout ends the task");
                assert.equal((await answered).outcome, "unknown");
                await clean(w, "task-outputs");
                assert.deepEqual(hidden(), []);
            });
        }],
        // The client prints every batch and then its result. Advance only
        // the silence clock, leaving the desktop and cleanup clocks live.
        ...[["task-waits", "wait", 60000], ["task-silent", "click", 60000],
            ["task-stop", "stop", 10000], ["task-hangup", "hangup", 10000],
            ["task-correct-stop", "stop", 10000]].map(([name, command, limit]) => [name, async folder => {
            show([plain()]);
            const paced = command === "wait";
            const mode = paced ? "paced" : name === "task-correct-stop" ? "takes" : "works";
            const batches = paced ? [[ready("wait")], [ready("wait")], [ready("click")]] : [[ready(command)]];
            let timer, now = 0, armed = 0;
            const clock = { ...CLOCK, now: () => now, set(fn, ms) {
                if (ms < 10000 || ms > 60000) return CLOCK.set(fn, ms);
                armed++;
                timer = { fn, at: now + ms };
                return timer;
            }, clear(key) {
                if (key === timer) timer = undefined;
                else CLOCK.clear(key);
            } };
            await within(folder, mode, { clock, installed: programs(mode, batches) }, async w => {
                const { answered } = await w.propose(DAY);
                w.yes();
                for (let i = 0; i < batches.length; i++) {
                    if (paced) {
                        await until(() => told("waiting").length === i + 1, "client waiting for the next batch");
                        suite.client.write("1");
                    }
                    if (paced && i === batches.length - 1) break;
                    await until(() => armed >= 2 + 2 * i && timer !== undefined && timer.at > now, "silence timer");
                    assert.equal(timer.at - now, limit, command);
                    if (i + 1 < batches.length) now += 35000;
                }
                if (paced) {
                    assert.equal(now, 70000);
                    assert.equal((await answered).outcome, "completed");
                    assert.equal(w.answers[0].screenTask.end, "done");
                } else {
                    if (mode === "takes") {
                        now += 9000;
                        assert.equal(await w.correct("No, the second one."), "accepted");
                        assert.equal(timer.at - now, 60000, "the accepted correction clears the missing report");
                    }
                    now = timer.at - 1;
                    assert.equal(w.runner.state.action.kind, "running");
                    now++;
                    timer.fn();
                    const value = await answered;
                    assert.equal(value.outcome, "unknown");
                    assert.equal(w.answers[0].screenTask.end, "unconfirmed");
                    if (command === "click") {
                        const content = value.results[0].item.content;
                        assert.match(content, /60 seconds/);
                        assert.match(require(path.join(folder, "ScreenTask.js")).completionLine(value.outcome, content), /60 seconds/);
                    }
                }
                await clean(w, name);
            });
        }]),
        ["bounds", async folder => {
            const { BOUNDS } = require(path.join(folder, "ScreenTask.js"));
            for (const [mode, ms, outcome, words] of [["works", BOUNDS.quiet, "unknown", /60 seconds/],
                ["stays-after-report", null, "completed", /finished/]]) {
                show([plain()]);
                const armed = [];
                // Drive the deadline on an exact clock. Adding the limit to a
                // fractional performance.now() and subtracting it can miss ms.
                const clock = { ...CLOCK, now: () => 0, set: (fn, wanted) => wanted === ms ? (armed.push(fn), {}) : setTimeout(fn, wanted),
                    clear: timer => { if (timer?.hasRef !== undefined) clearTimeout(timer); } };
                await within(folder, mode, { clock }, async w => {
                    const { answered } = await w.propose(); w.yes();
                    if (ms !== null) { await working(w); await until(() => armed.length > 0, "armed"); armed.at(-1)(); }
                    const value = await answered;
                    assert.equal(value.outcome, outcome, mode + " " + ms);
                    assert.match(value.results[0].item.content, words, mode + " " + ms);
                    await clean(w, mode + " " + ms);
                });
            }
            show([plain()]);
            await within(folder, "works", {}, async w => {
                await w.propose();
                assert.ok(w.runner.state.approval.timeoutMs > BOUNDS.limit + BOUNDS.hard, "Session's limit never comes first");
            });
        }],
        // Off: the tool is not offered, a call gets one sentence with no card,
        // and a task that runs is stopped.
        ["switch", async folder => {
            show([plain()]);
            const offered = w => w.router.offer().some(tool => tool.id === "screen.task");
            await within(folder, "works", {}, async w => {
                assert.equal(offered(w), true);
                const { answered } = await w.propose(); w.yes();
                await working(w);
                w.facts.skydive = false;
                assert.match((await answered).results[0].item.content, /was stopped/);
                await clean(w, "switch");
                assert.equal(told("released").length, 1);
            });
            await within(folder, "finished", {}, async w => {
                w.facts.skydive = false;
                assert.equal(offered(w), false);
                const { routed, answered } = await w.propose();
                assert.deepEqual([routed.kind, w.runner.state.approval.kind], ["refuse", "none"]);
                const refusal = JSON.parse((await answered).results[0].item.content);
                assert.equal(refusal.reason, "executor-unavailable");
                assert.match(refusal.message, /^Skydive is off/);
                w.facts.skydive = true;
                assert.equal(offered(w), true);
                // Turned off between the card and the Yes.
                const late = await w.propose();
                w.facts.skydive = false;
                w.yes();
                assert.match(JSON.parse((await late.answered).results[0].item.content).message, /^Skydive is off/);
                assert.equal(told("client").length, 0);
            });
        }],
        // An unready client cannot earn a card. A change while a card waits
        // must still stop the task at the same end after a Yes.
        ["readiness", async folder => {
            show([plain()]);
            for (const monitors of [[], ...["all", "primary", "focused", "FIX\n2", "FIX-1, FIX-2", "sk-" + "x".repeat(20), "X".repeat(129)]
                .map(name => [{ ...MONITORS[0], name }]), [MONITORS[0], { ...MONITORS[1], name: "fix-1" }]]) {
                await within(folder, "finished", {}, async w => {
                    w.facts.skydiveDisplays = "all";
                    show([plain()], monitors);
                    const value = await logged(w, "display", undefined, undefined, { beforeCard: true });
                    assert.equal(value.line, "display");
                    assert.deepEqual(told("client"), []);
                });
            }
            show([plain()]);
            const auth = path.join(process.env.HOME, ".codex/auth.json");
            for (const end of ["missing", "version", "signed-out"]) for (const beforeCard of [true, false]) {
                const installed = programs("finished");
                const file = path.join(installed.folder, "freefall-rtc");
                const change = () => {
                    if (end === "missing") fs.unlinkSync(file);
                    if (end === "version") fs.appendFileSync(file, "# changed\n");
                    if (end === "signed-out") fs.renameSync(auth, auth + ".away");
                };
                try {
                    if (beforeCard) change();
                    await within(folder, "finished", { installed }, async w => {
                        const value = await logged(w, end, undefined, undefined, { beforeCard, change });
                        assert.deepEqual([value.outcome, value.line, value.labels], ["failed", end, ["desktop"]]);
                        assert.deepEqual([w.judged, w.observed, told("client")], [[], [], []], end);
                        if (!beforeCard) await clean(w, end);
                    });
                } finally { if (fs.existsSync(auth + ".away")) fs.renameSync(auth + ".away", auth); }
            }
        }],
        ["readiness-rejudge", async folder => {
            show([plain()]);
            for (const [change, reason] of [
                [w => w.lock(true), "session-locked"],
                [w => { w.facts.skydive = false; }, "executor-unavailable"],
                [w => w.runner.dispatch({ type: "close" }), "stale-turn"]
            ]) await within(folder, "finished", {}, async w => {
                const pending = w.propose();
                change(w);
                const { routed, answered } = await pending;
                assert.deepEqual([routed.kind, routed.reason], ["refuse", reason]);
                assert.equal((await answered).outcome, "cancelled");
                assert.deepEqual([w.runner.state.approval.kind, w.published, told("client")], ["none", [], []]);
            });
        }],
        ["not-started", async folder => {
            const invalid = { folder: root, pins: { ["provider-secret-text".repeat(20)]: "" } };
            for (const [end, options, clients, words] of [["crashed", { installed: invalid }, [plain()], /before it did anything/],
                ["never", { cloudVision: "never" }, [plain()], /Screen sharing with AI/],
                ["private", {}, [plain(), secret({ hidden: true })], /could not be hidden/],
                ["private", { hides: false }, [plain(), secret()], /could not be hidden/]]) {
                show(clients);
                await within(folder, "finished", options, async w => {
                    const beforeCard = end === "crashed";
                    const value = await logged(w, end, beforeCard ? "internal" : undefined, undefined, { beforeCard });
                    assert.equal(value.outcome, "failed", end);
                    assert.match(value.text, words, end);
                    assert.equal(TELLS.test(value.text), end !== "private", end + ": the user hears why first");
                    assert.equal(told("client").length, 0, end + ": no client ran");
                    if (!beforeCard) await clean(w, end);
                });
            }
        }],
        // Every private window is black in captures while a task runs, and
        // as it was before once the task ended. The user's own stays hidden.
        ["private-hidden", async folder => {
            show([secret(), secret({ address: "0xa2", workspace: { id: 7, name: "7" } }), secret({ address: "0xa3" }), plain()]);
            fs.writeFileSync(PROPS, '["0xa3"]');
            await within(folder, "captures", {}, async w => {
                const { answered } = await w.propose(); w.yes();
                await until(() => told("frame").some(value => value.captured), "frames leave");
                assert.deepEqual(hidden().sort(), ["0xa1", "0xa2", "0xa3"]);
                assert.deepEqual(JSON.parse(told("client")[0].window[1]), {}, "a private window in focus is not named");
                show([secret({ address: "0xa4" }), plain()]);
                await until(() => hidden().includes("0xa4"), "a new private window is hidden");
                // It closes, and a new one takes its address with no property.
                show([plain()]);
                await pause(600);
                show([secret({ address: "0xa4" }), plain()]);
                await until(() => hidden().includes("0xa4"), "a new private window at a closed one's address is hidden");
                w.runner.dispatch({ type: "stop" });
                assert.equal((await answered).outcome, "unknown");
                await clean(w, "private-hidden");
                // The three windows of the first screen are closed by now.
                assert.deepEqual(hidden().includes("0xa4"), false, "the new window is shown again");
                assert.equal(hidden().includes("0xa3"), true, "the user's own stays hidden");
            });
            fs.writeFileSync(PROPS, "[]");
        }],
        // Hyprland 0.57.2's own answers for two windows, one window and a
        // closed one, recorded on a nested session on 2026-12-28.
        ["property-answers", async folder => {
            const box = fs.mkdtempSync(path.join(root, "getprop-"));
            const { create } = require(path.join(folder, "DesktopSession.js"));
            for (const [addresses, argv, text, want] of [
                [["0xa1", "0xb2"], ["--batch", "getprop address:0xa1 no_screen_share;getprop address:0xb2 no_screen_share"], "true\n\n\nfalse\n", [true, false]],
                [["0xa1"], ["getprop", "address:0xa1", "no_screen_share"], "true\n", [true]],
                [["0xa1", "0xb2"], ["--batch", "getprop address:0xa1 no_screen_share;getprop address:0xb2 no_screen_share"], "true\n\n\nwindow not found\n", [true, null]],
                [["0xa1", "0xb2"], null, "true\n", [null, null]]]) {
                fs.writeFileSync(path.join(box, "hyprctl"), "#!/usr/bin/env python3\nimport json, sys\nopen(" + JSON.stringify(path.join(box, "argv"))
                    + ", 'w').write(json.dumps(sys.argv[1:]))\nsys.stdout.write(" + JSON.stringify(text) + ")\n", { mode: 0o755 });
                const desktop = create({ Dispatch, Launch, request() {}, environment: { PATH: box + ":" + process.env.PATH }, clock: CLOCK });
                assert.deepEqual(await desktop.captureHidden(addresses), want, JSON.stringify(text));
                if (argv !== null) assert.deepEqual(JSON.parse(fs.readFileSync(path.join(box, "argv"), "utf8")), argv);
                desktop.close();
            }
        }],
        // A window that closes between the two readings is dropped: the task
        // goes on, and the frames open again at the next reading.
        ["private-closes", async folder => {
            show([secret(), plain()]);
            fs.writeFileSync(PROPS, "[]");
            await within(folder, "captures", {}, async w => {
                await w.propose(); w.yes();
                await until(() => told("frame").at(-1)?.captured, "frames leave");
                fs.writeFileSync(path.join(runtime, "getprop.gone"), "");
                await until(() => !fs.existsSync(path.join(runtime, "getprop.gone")), "a reading found the window closed");
                const before = told("frame").length;
                await until(() => told("frame").slice(before).some(value => value.captured), "frames leave again");
                assert.equal(w.published.at(-1).phase, "working");
            });
            await until(() => suite.live === 0, "private-closes");
            fs.writeFileSync(PROPS, "[]");
        }],
        // A locked session takes the property back and never sets it.
        ["private-locked", async folder => {
            for (const [action, locked, answer] of [["set", true, "refused: locked"], ["set", null, "refused: locked"], ["unset", true, ""], ["unset", null, ""], ["set", false, ""], ["unset", false, ""]])
                assert.equal(Protocol.lockedRefusal("compositor.hideFromCapture", locked, ["0xa1", action]), answer, action + " with lock " + locked);
            show([secret(), plain()]);
            fs.writeFileSync(PROPS, "[]");
            await within(folder, "works", {}, async w => {
                await w.propose(); w.yes();
                await working(w);
                assert.deepEqual(hidden(), ["0xa1"]);
                w.lock(true);
                w.runner.dispatch({ type: "snapshot", locked: true, engine: "chained", configured: true, settings: { holdToTalk: true } });
                await clean(w, "private-locked");
                assert.deepEqual(hidden(), []);
            });
        }],
        // The next daemon shows what a killed one left hidden.
        ["private-left-over", async folder => {
            show([secret(), secret({ address: "0xa3" }), plain()]);
            fs.writeFileSync(PROPS, '["0xa1","0xa3"]');
            fs.mkdirSync(path.dirname(directory), { recursive: true });
            fs.writeFileSync(directory + "-hidden.json", '["0xa1","0xdead"]');
            await within(folder, "finished", {}, async () => {
                assert.deepEqual(hidden(), ["0xa3"]);
                assert.equal(fs.existsSync(directory + "-hidden.json"), false);
            });
            fs.writeFileSync(PROPS, "[]");
        }],
        // Frames start closed, open after a good reading and end with a
        // private window or with a reading that fails.
        ["frames", async folder => {
            // The written gate with a capture of its own, during which a
            // private window comes.
            const gate = text => {
                const box = fs.mkdtempSync(path.join(root, "gate-"));
                fs.writeFileSync(path.join(box, "generation"), "first\n");
                const run = body => {
                    fs.rmSync(path.join(box, "private"), { force: true });
                    for (const file of ["events", "grant", "commit"]) fs.rmSync(path.join(box, file), { force: true });
                    fs.writeFileSync(path.join(box, "generation"), "first\n");
                    fs.writeFileSync(path.join(box, "capture"), "#!/bin/sh\n" + body + "echo \"frame $*\"\n", { mode: 0o755 });
                    // This direct wrapper check supplies replies, not the rule
                    // judge exercised by the task-commit cases.
                    const wrapper = text.replace("sleep 0.005", `read -r event <"${box}/events"
        case "$event" in capture) echo 1 >"${box}/grant";; captured) echo 1 >"${box}/commit";; esac`)
                        .replaceAll("/run/jarvis/control", box).replaceAll("/usr/bin/grim", box + "/capture");
                    const ran = cp.spawnSync("/bin/sh", ["-c", wrapper, "grim", "-o", "FIX-1", "-"], { encoding: "utf8", timeout: 2000 });
                    return [ran.status, ran.stdout];
                };
                assert.deepEqual(run(""), [0, "frame -o FIX-1 -\n"]);
                assert.deepEqual(run(": >" + box + "/private\n"), [1, ""], "a frame taken as the gate shut does not leave");
                assert.deepEqual(run("echo second >" + box + "/generation\n"), [1, ""], "a reopened gate discards the older frame");
            };
            const last = () => told("frame").at(-1)?.captured;
            for (const [name, change, words] of [
                ["private", () => { active = false; show([plain(), secret()]); }, /opened and could not be hidden/],
                ["hidden", () => show([plain(), secret({ hidden: true })]), /opened and could not be hidden/],
                ["unread", () => fs.writeFileSync(path.join(runtime, "hyprctl.fail"), ""), null]]) {
                show([plain()]);
                await within(folder, "captures", {}, async w => {
                    const { answered } = await w.propose(); w.yes();
                    await until(() => told("frame").length > 0, name + ": the client asks for a frame");
                    if (name === "private") gate(fs.readFileSync(path.join(directory, fs.readdirSync(directory)[0], "bin/grim"), "utf8"));
                    await until(() => last() === true, name + ": frames leave");
                    change(w);
                    if (words !== null) assert.match((await answered).results[0].item.content, words);
                    else {
                        await until(() => last() === false, name + ": no frame leaves");
                        fs.rmSync(path.join(runtime, "hyprctl.fail"));
                        await until(() => last() === true, name + ": frames leave again");
                    }
                });
                await until(() => suite.live === 0, name);
            }
        }],
        ["focus", async folder => {
            const at = (kind, id) => ({ target: { kind, id, window: "0xc3" }, cursor: { x: 0, y: 0 } });
            const protectedWords = /^Skydive stopped because the lock screen or a password prompt had the keyboard\./;
            for (const [profile, focus, words] of [["standard", at("terminal", "foot"), /terminal window/],
                ["trusted", at("vgs", "keyboard"), /^Skydive stopped because you opened a VGS window or menu\./],
                ["trusted", at("lock", "lock"), protectedWords], ["trusted", at("polkit", "polkit"), protectedWords],
                ["trusted", "refused: input=unknown-application", /cannot tell which application/],
                // The active window states no class.
                ["trusted", "refused: input=target", /cannot tell which application/]]) {
                show([plain()]);
                await within(folder, "works", { profile }, async w => {
                    const { answered } = await w.propose(); w.yes();
                    await working(w);
                    w.facts.focus = focus;
                    assert.match((await answered).results[0].item.content, words, JSON.stringify(focus));
                    await clean(w, "focus");
                });
            }
            // A terminal at Trusted, an empty workspace and a busy reader end nothing.
            for (const focus of [at("terminal", "foot"), "refused: input=target", "refused: input=busy"]) {
                show(focus === "refused: input=target" ? [] : [plain()]);
                await within(folder, "works", { profile: "trusted", focus }, async w => {
                    await w.propose(); w.yes();
                    await working(w);
                    await pause(600);
                    assert.equal(w.published.at(-1)?.phase, "working", JSON.stringify(focus));
                });
                await until(() => suite.live === 0, "focus");
            }
        }],
        // setup-local's screen verbs on a copy that pins a made archive, with
        // a curl that hands over a file.
        ["setup", async () => {
            const box = fs.mkdtempSync(path.join(root, "setup-"));
            const bin = path.join(box, "bin"), release = path.join(box, "release/freefall-fixture");
            fs.mkdirSync(bin);
            fs.mkdirSync(release, { recursive: true });
            for (const name of ["setup-local", "measure-local"]) fs.copyFileSync(path.join(plugin, name), path.join(box, name));
            fs.writeFileSync(path.join(bin, "curl"), `#!/bin/sh\nwhile [ $# -gt 0 ]; do [ "$1" = --output ] && out=$2; shift; done\ncp "$SERVED" "$out"\n`
                .replace("$SERVED", path.join(box, "served")), { mode: 0o755 });
            const pins = {};
            const sha = file => crypto.createHash("sha256").update(fs.readFileSync(file)).digest("hex");
            for (const name of ["freefall", "freefall-rtc", "freefall-wayland", "README.md"]) {
                fs.writeFileSync(path.join(release, name), "program " + name + "\n");
                if (name !== "README.md") pins[name] = sha(path.join(release, name));
            }
            const archive = path.join(box, "release.tar.gz");
            assert.equal(cp.spawnSync("python3", ["-I", "-c", "import sys,tarfile\nwith tarfile.open(sys.argv[1],'w:gz') as out: out.add(sys.argv[2],arcname='freefall-fixture')", archive, release]).status, 0);
            const manifest = JSON.parse(fs.readFileSync(path.join(plugin, "artifacts.json"), "utf8"));
            manifest.screenTask = { ...manifest.screenTask, version: "2.0.0", sha256: sha(archive), programs: pins };
            fs.writeFileSync(path.join(box, "artifacts.json"), JSON.stringify(manifest));
            const installed = path.join(box, "data/vgshell/jarvis/screen");
            const run = verb => cp.spawnSync("python3", ["-I", path.join(box, "setup-local"), "screen", verb], { encoding: "utf8",
                env: { PATH: bin + ":" + process.env.PATH, HOME: box, XDG_DATA_HOME: path.join(box, "data"), XDG_STATE_HOME: path.join(box, "state") } });
            const status = () => { const { tone, action } = JSON.parse(run("status").stdout); return [tone, action]; };
            assert.deepEqual(status(), ["info", true]);
            assert.notEqual(run("plan").stdout.split("\n")[1], "", "a download asks first");
            fs.mkdirSync(path.join(installed, "1.0.0"), { recursive: true });
            fs.writeFileSync(path.join(installed, "1.0.0/freefall"), "old\n");
            assert.deepEqual(status(), ["warning", true]);
            fs.writeFileSync(path.join(box, "served"), "other bytes\n");
            assert.equal(run("install").status, 1, "other bytes are refused");
            assert.deepEqual(fs.readdirSync(installed), ["1.0.0"], "a refused download leaves what stood");
            fs.copyFileSync(archive, path.join(box, "served"));
            const done = run("install");
            assert.equal(done.status, 0, done.stderr);
            assert.deepEqual(fs.readdirSync(installed), ["2.0.0"]);
            assert.deepEqual(fs.readdirSync(path.join(installed, "2.0.0")).sort(), Object.keys(pins).sort(), "the pinned programs and nothing else");
            for (const name of Object.keys(pins)) assert.equal(fs.statSync(path.join(installed, "2.0.0", name)).mode & 0o777, 0o755);
            assert.deepEqual(status(), ["ok", false]);
            assert.equal(run("plan").stdout.split("\n")[1], "", "an installed client asks nothing");
        }],
        ["status", async () => {
            const message = value => JSON.stringify({ v: 1, type: "screen-task", gen: 0, revision: "a".repeat(64), screenTask: value });
            const good = { name: "Answer mail", phase: "working", sharedWith: "OpenAI" };
            for (const value of [null, good, { ...good, phase: "starting" }, { ...good, phase: "ending" }]) Protocol.accept(message(value), "daemon");
            for (const value of [undefined, "working", { ...good, phase: "done" }, { ...good, name: "" }, { ...good, name: "a\nb" }, { ...good, name: "x".repeat(61) },
                { ...good, sharedWith: "" }, { ...good, task: TASK }, { name: "Answer mail", phase: "working" }])
                assert.throws(() => Protocol.accept(message(value), "daemon"), /jarvis: protocol=/, JSON.stringify(value));
            assert.throws(() => Protocol.accept(message(null), "shell"), /direction-screen-task/);
        }]
    ]);

    // [name, text, replacement, the case that must notice]
    const CONTROLS = [
        ["show-stale-owner", "                publish(null);", "", "show-consecutive"],
        ["show-early-crash", "const started = seen.commands || (task.show && seen.created && task.shared);",
            "const started = seen.commands;", "show-crash"],
        ["show-unbounded-report", 'if (text.length > REPORT_CHARS) return { text: "", marks: [] };',
            "", "show-long-report"],
        ["show-drops-due", '["due", "waiting"].includes(now.speech.reply.kind)', 'now.speech.reply.kind === "waiting"', "show-duplex"],
        ["show-release-bypass", "if (released(Policy.item(content, labels)))", "if (released(Policy.item(content, labels)) || value.marks)", "show-release"],
        ["report-after-stop", 'if (task.abort.signal.aborted && value.refusal === undefined) value = { end: task.changed ? "changed" : "stopped", text: "" };', "", "late-done"],
        ["correction-first-only", '["accepted", "held"].includes(entry.state)', 'entry.state === "held"', "correction-repeat"],
        ["correction-lost-report", "text: found.text };\n                task.lose();", "text: found.text };", "correction-lost"],
        ["restart-after-action", 'end === "blocked" && !seen.mayHaveActed && seen.created', 'end === "blocked" && seen.created', "possible-input"],
        ["missed-input", "seen.mayHaveActed ||= found.mayHaveActed;", "seen.mayHaveActed = found.mayHaveActed;", "possible-input"],
        ["wait-for-audio", "The user's request always comes as typed text.", "Wait for a spoken request.", "context"],
        ["retry-after-input", '"Skydive ended with an error." + PART]', '"Skydive ended with an error." + PART + OWN_TOOLS]', "ends"],
        ["repeat-field", "Fill each field once.", "Fill each field again if it looks empty.", "context"],
        ["no-readiness-check", "preflight, start: begin", "start: begin", "readiness"],
        ["no-recheck", "const ready = await readiness();", "const ready = { end: 'crashed', text: '' };", "readiness"],
        ["exit-0-succeeds", "if (result.code === 0) return unreported;", 'if (result.code === 0) return { end: "done", text: "" };', "ends"],
        ["quotes-withheld", "if (released(Policy.item(content, labels)))", "if (released(Policy.item(content, labels)) || true)", "release"],
        ["dies-with-the-daemon", '"--as-pid-1", "--new-session"', '"--as-pid-1", "--die-with-parent", "--new-session"', "daemon-killed"],
        ["kills-the-helper", 'kill -KILL \\"$client\\"; }', "kill -KILL -1; }", "ignores-stop"],
        ["gate-left-open", 'for (const folder of left) fs.writeFileSync(path.join(directory, folder, MARKER), "");', "", "daemon-killed"],
        ["reload-open", "        running.shut?.();", "", "task-outputs"],
        ["gate-open", 'if (view.kind !== "shared") shut();', "", "frames"],
        ["no-frame-grant-read", "open(frame.identity) && await matches(frame.identity)",
            "open(frame.identity)", "task-late-reload"],
        ...["late", "missing", "unreadable", "reinstalled"].map(fault => ["no-frame-commit-read-" + fault,
            "view.frameKey === frame.key && await matches(frame.identity)", "view.frameKey === frame.key", "task-commit-" + fault]),
        ...["private", "window", "display"].map(fault => ["no-frame-commit-view-" + fault,
            'view.kind === "shared" && view.frameKey === frame.key && await matches(frame.identity)',
            "await matches(frame.identity)", "task-commit-" + fault])
    ];
    const only = process.argv.slice(3);
    try {
        for (const [name, check] of cases) {
            if (only.length !== 0 && !only.includes(name)) continue;
            await check(backend);
            console.log("ok " + name);
        }
        for (const [name, text, replacement, by] of CONTROLS) {
            if (only.length !== 0 && !only.includes(name)) continue;
            await mutant(path.join(backend, "ScreenTask.js"), name, text, replacement, (_, folder) => {
                fs.copyFileSync(path.join(plugin, "artifacts.json"), path.join(folder, "../artifacts.json"));
                return cases.get(by)(folder);
            });
            await until(() => suite.live === 0, name + ": the control's processes ended");
            console.log("control=" + name + " detected");
        }
    } finally { server.close(); wayland.close(); }
    console.log("test-jarvis-screen-task: ok cases=" + cases.size + " controls=" + CONTROLS.length);
}

// hyprctl's property read, before the state reads of the shared stand-in:
// "true", "false", or Hyprland's refusal for a window that is not open.
world(main, folder => {
    Desk.standins(folder);
    const file = path.join(folder, "hyprctl");
    const text = fs.readFileSync(file, "utf8");
    const at = 'if sys.argv[1:] == ["--batch", "j/clients';
    const beforeState = 'if os.path.exists(os.path.join(run, "hyprctl.delay")):';
    assert.equal(text.split(at).length, 2, "the shared stand-in's first read");
    assert.equal(text.split(beforeState).length, 2, "the shared stand-in's state fault");
    const repl = `if sys.argv[1:] == ["repl", "return vgs_capture_rules"]:
    fault = os.path.join(run, "repl.fault")
    if os.path.exists(fault):
        with open(fault) as f:
            mode = f.read()
        if mode == "late": time.sleep(0.65)
        if mode == "missing": end(0)
        if mode == "unreadable": end(0, "error: no Lua value")
    with open(os.path.join(run, "rules.identity")) as f:
        end(0, f.read())
`;
    fs.writeFileSync(file, text.replace(beforeState, () => repl + beforeState).replace(at, () => `reads = sys.argv[2].split(";") if sys.argv[1] == "--batch" else [" ".join(sys.argv[1:])]
if all(read.startswith("getprop address:") and read.endswith(" no_screen_share") for read in reads):
    with open(os.path.join(run, "hidden.json")) as f:
        on = json.load(f)
    with open(os.path.join(run, "rules.json")) as f:
        on += json.load(f)
    open_now = [c["address"] for c in state["clients"]]
    gone = os.path.join(run, "getprop.gone")
    if os.path.exists(gone):
        os.unlink(gone)
        open_now = []
    addresses = [read.split(" ")[1].removeprefix("address:") for read in reads]
    end(0, "\\n\\n\\n".join("window not found" if a not in open_now else "true" if a in on else "false" for a in addresses) + "\\n")
` + at), { mode: 0o700 });
});
