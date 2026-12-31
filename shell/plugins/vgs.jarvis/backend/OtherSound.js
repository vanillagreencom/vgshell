// The sound of other programs during a call. From the open microphone to the
// end of the call each stream they play is faded down, and back after it.
//
// WirePlumber's own ducking serves only streams that role sinks in its
// configuration carry (linking.role-based, 0.5.21), so a stream's own volume
// is used. A stream has two: channelVolumes is the user's, which every mixer
// moves and WirePlumber saves, and softVolumes, which the stream follows once
// it is set and until channelVolumes or mute is written again. Only the second
// one is written here. So the user's value is never changed or saved low, and
// a value he sets during the call is heard at once and stays.
// https://github.com/PipeWire/pipewire/blob/1.6.12/spa/plugins/audioconvert/audioconvert.c (apply_props)
//
// The daemon only lowers. A helper, this file run as a program, does every way
// back when its input ends, because turning Jarvis off and stopping the shell
// both end the daemon with SIGKILL and no time to clean up (Quickshell's
// Process::~Process, and the parent-death signal of
// packaging/arch/vgshell-quickshell/vgs-1993-managed-process-lifetime.patch).
"use strict";
const cp = require("node:child_process");
const { once } = require("node:events");
const fs = require("node:fs");
const path = require("node:path");
const Private = require("./Private.js");

// Part of a stream's own volume, on the cubic scale that mixers show as
// percent. 12 is what Omarchy takes while its dictation listens.
const LEVEL = 0.12;
const FADE_STEPS = 6;
const FADE_STEP_MS = 30;
// Bounds, not measured budgets. A stream that follows no write for CONFIRM_STEPS
// is a fault. The helper ends within BACK_MS, inside the five seconds that the
// shell's end gives its process group, and waits LOCK_S for the one before it.
const CONFIRM_STEPS = 40;
const BACK_MS = 4000;
const LOCK_S = 10;

// None before WirePlumber lets discovery's client see the others: PipeWire
// itself always has one. Then no stream may be taken for ended.
const nodesOf = audio => [...audio.graph.values()].filter(node => node.kind === "node");
const is = (node, entry) => node.serial === entry.serial && node.name === entry.name;
const find = (audio, entry) => nodesOf(audio).find(node => is(node, entry));
// What only the user moves. PipeWire fits channelVolumes to the stream's
// channels at the first write (audioconvert.c, remap_volumes), so a mono file in
// mpv goes from two equal values to one. Equal values count as one volume.
const own = ({ sound: { mute, channelVolumes } }) => JSON.stringify([mute,
    channelVolumes.every(volume => volume === channelVolumes[0]) ? channelVolumes.slice(0, 1) : channelVolumes]);

function read(file) {
    try { return JSON.parse(fs.readFileSync(file, "utf8")); }
    catch (error) { if (error.code === "ENOENT") return []; throw error; }
}

/**
 * Fade the streams of ENTRIES to TO of the user's volume while GO allows it,
 * and return once PipeWire itself reports each one there: pw-cli exits 0 after
 * a write it lost. Each step starts from what PipeWire reports, so a stream
 * whose volume or mute the user moved gets his value at once. Its entry's own
 * is then null and it is not lowered again.
 */
async function fade(audio, entries, to, go = () => true) {
    if (nodesOf(audio).length === 0) throw new Error("streams-unread");
    if (!entries.some(entry => find(audio, entry))) return;
    const owner = await audio.spawn("volume", "pw-cli"), starts = new Map();
    owner.child.stdout.resume();
    try {
        for (let step = 1; go(); ++step) {
            if (owner.exit !== null || step > CONFIRM_STEPS || audio.discovery.kind !== "monitoring")
                throw new Error("volume-unconfirmed: " + owner.diagnostic.trim());
            let done = true;
            for (const entry of entries) {
                const node = find(audio, entry);
                if (!node) continue; // It ended and took its volume with it.
                if (own(node) !== entry.own) entry.own = null;
                const { mute, channelVolumes, softMute, softVolumes } = node.sound;
                // A killed daemon can leave a stream anywhere in its fade.
                if (!starts.has(entry)) starts.set(entry, to === 1 ? Math.min(1, Math.cbrt(softVolumes[0] / channelVolumes[0])) || 1 : 1);
                const from = starts.get(entry), goal = entry.own === null ? 1 : to;
                const part = entry.own === null || step >= FADE_STEPS ? goal : from + (to - from) * step / FADE_STEPS;
                const volumes = channelVolumes.map(volume => volume * part ** 3);
                // pw-dump prints six decimals.
                const there = softMute === mute && softVolumes.length === volumes.length
                    && volumes.every((volume, i) => Math.abs(volume - softVolumes[i]) < 2e-6);
                if (!there) owner.child.stdin.write("set-param " + node.id + " Props "
                    + JSON.stringify({ softMute: mute, softVolumes: volumes }) + "\n");
                done &&= there && part === goal;
            }
            if (done) return;
            await new Promise(resolve => audio.clock.set(resolve, FADE_STEP_MS));
        }
    } finally {
        owner.child.stdin.end();
        await owner.closed;
    }
}

/**
 * audio  Audio: its graph, its leased children and its clock
 * file   names the lowered streams before each is lowered. The helper reads
 *        them there, and so does the next daemon's when both were killed.
 */
function create({ audio, file, fault }) {
    let ours = [], call = false, ended = true, helper = null, moving = false, again = false;

    // A filter's output carries every program's sound, Jarvis's own included.
    // A new stream runs only after WirePlumber gave it its saved volume, which
    // would undo an earlier write.
    const other = node => node.media === "Stream/Output/Audio" && node.state === "running" && node.sound !== null
        && !node.voice && !node.private && node.linkGroup === null && node.role?.toLowerCase() !== "communication";

    const store = () => {
        if (ours.length === 0) return fs.rmSync(file, { force: true });
        fs.writeFileSync(file + ".next", JSON.stringify(ours), { mode: 0o600 });
        fs.renameSync(file + ".next", file);
    };

    // The lock lets a new call lower nothing while an earlier helper, also one
    // of a daemon that is gone, still brings programs back. The helper has no
    // parent-death signal and holds no handle that keeps this daemon alive.
    function start() {
        Private.directory(path.dirname(file));
        const child = cp.spawn("flock", ["--no-fork", "--wait", String(LOCK_S), file + ".lock", process.execPath, __filename, file],
            { env: audio.environment });
        let diagnostic = "";
        for (const handle of [child, child.stdin, child.stdout, child.stderr]) handle.unref();
        child.stdin.on("error", () => {}); // Its exit owns this failure.
        child.stderr.on("data", data => { diagnostic = (diagnostic + data).slice(-400); });
        child.once("error", error => { diagnostic = error.code; });
        const ready = new Promise((resolve, reject) => {
            child.stdout.once("data", resolve);
            child.once("close", code => {
                if (helper?.child === child) helper = null;
                if (code !== 0) fault("other-sound: helper-exit=" + code + " " + diagnostic.trim());
                reject(new Error("helper-ended"));
            });
        });
        ready.catch(() => {});
        return helper = { child, ready };
    }

    async function move() {
        if (ended) {
            ended = false;
            if (helper === null && fs.existsSync(file)) start();
            helper?.child.stdin.end();
            helper = null;
            ours = [];
        }
        const nodes = nodesOf(audio);
        if (!call || nodes.length === 0) return;
        const kept = ours.filter(entry => find(audio, entry));
        if (kept.length !== ours.length) { ours = kept; store(); }
        const fresh = nodes.filter(node => other(node) && !ours.some(entry => is(node, entry)));
        const moved = ours.filter(entry => entry.own !== null && own(find(audio, entry)) !== entry.own);
        if (fresh.length === 0 && moved.length === 0) return;
        if (helper === null) {
            await start().ready;
            ours = read(file); // What an earlier helper could not bring back.
            again = true;
            return;
        }
        const entries = fresh.map(node => ({ serial: node.serial, name: node.name, own: own(node) }));
        ours.push(...entries);
        store();
        try { await fade(audio, [...entries, ...moved], LEVEL, () => !ended); }
        finally { store(); }
    }

    // One loop makes every move, so an end never overtakes its start.
    async function settle() {
        again = true;
        if (moving) return;
        moving = true;
        while (again) {
            again = false;
            try { await move(); }
            catch (error) { if (!ended) fault("other-sound: " + error.message); }
        }
        moving = false;
    }
    void settle();

    return {
        /** STATE is Session's, or null at the daemon's end. */
        observe(state) {
            const open = state !== null && state.conversation.kind !== "ended"
                && state.conversation.purpose === "conversation" && (call || state.capture.kind === "open");
            if (open === call) return;
            call = open;
            if (!open) ended = true;
            void settle();
        },
        /** The graph changed: a stream began, ended or got another volume. */
        settle() { if (call) void settle(); }
    };
}

// The helper: wait for the end of the input and bring back what FILE names.
// END ends it with an error when that takes too long.
async function giveBack(file, end) {
    const { Audio } = require("./Audio.js");
    // The shell's end sends its process group a SIGTERM first.
    for (const signal of ["SIGTERM", "SIGINT", "SIGHUP"]) process.on(signal, () => {});
    process.stdout.on("error", () => {}); // The daemon can end first.
    process.stdout.write("R");
    process.stdin.resume();
    await once(process.stdin, "close");
    const entries = read(file);
    if (entries.length === 0) return;
    const clock = { now: () => performance.now(), set: (fn, ms) => setTimeout(fn, ms), clear: clearTimeout };
    const audio = new Audio({ environment: process.env, clock, offers() {}, fault() {} });
    clock.set(() => end(new Error("late")), BACK_MS);
    for (;;) {
        try {
            await audio.discover();
            await fade(audio, entries, 1);
            break;
        } catch (error) {
            // The same SIGTERM ends PipeWire's tools, so try again. Discovery
            // gives up by itself when PipeWire is gone.
            if (audio.discovery.kind === "failed") throw error;
            await new Promise(resolve => clock.set(resolve, FADE_STEP_MS));
        }
    }
    fs.rmSync(file, { force: true });
}

module.exports = { create };
if (require.main === module) {
    const end = error => {
        if (error) console.error(error.message); // The daemon reports it as a fault.
        process.exit(error ? 1 : 0);
    };
    giveBack(process.argv[2], end).then(() => end(), end);
}
