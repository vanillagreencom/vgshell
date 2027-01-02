// Synthetic input owns no Hyprland reader: core capabilities supply fresh
// targets and layout identities through ShellRequests. No device is opened.
"use strict";
const cp = require("node:child_process");
const fs = require("node:fs");
const path = require("node:path");
const Private = require("./Private.js");
const TEXT_KEYBOARD = "vgs-jarvis-typing";
const Tools = require("./Tools.js");

class InputRefusal extends Error {}

/** create({request,environment,commands}) owns command children and observations.
 * wtype's single-key map emits raw XKB code 9 (atx/wtype main.c upload_keymap).
 * Core also resolves that code in the global translation map: Hyprland resolves symbols against its
 * native map when resolve_binds_by_sym is false. Text uses a separate executable
 * name so Hyprland can bypass shortcut matching for its keyboard alone.
 * ydotool debug connects its existing daemon socket and emits no input event
 * (ReimuNotMoe/ydotool Client/ydotool.c). It never starts a daemon.
 */
function create({ request, environment, commands, runtime, find, timeoutMs = 2000 }) {
    let directory;
    let writer;
    let typing;
    function removeWriter() {
        if (directory === undefined) return;
        if (writer !== undefined) fs.unlinkSync(writer);
        fs.rmdirSync(directory);
        directory = writer = undefined;
    }
    let closed = false;
    const children = new Set();
    const observations = new WeakMap();
    function execute(name, args, stopOnClose, call) {
        return new Promise((resolve, reject) => {
            // wtype waits for two compositor round trips and sleeps 4 ms per key.
            const timeout = call ? timeoutMs + 10 * Buffer.byteLength(call.args.text) : timeoutMs;
            const child = cp.execFile(name, args, { env: environment, encoding: "utf8", timeout,
                maxBuffer: 16384, killSignal: "SIGKILL" }, (error, stdout) => {
                children.delete(child);
                if (call) {
                    typing = undefined;
                    if (closed) removeWriter();
                }
                if (error) {
                    const failure = new Error("input-command:" + (call ? "wtype" : name));
                    failure.deliveryPossible = child.pid !== undefined;
                    failure.killed = child.killed && child.signalCode === "SIGKILL";
                    reject(failure);
                } else resolve(stdout);
            });
            if (stopOnClose) children.add(child);
            if (call) typing = { call, child };
        });
    }
    async function command(name, args) {
        if (closed) throw new Error("input-closed");
        // ydotool 1.0.4 Client/tool_click.c sends down and up separately on
        // a persistent device. Let the pair finish even across close().
        const click = name === "ydotool" && args[0] === "click";
        try { return await execute(name, args, !click); }
        catch (failure) {
            if (click && failure.killed) {
                // The deadline killed the client. Clear only the down bit.
                // Keep the router's serial slot until this bounded attempt ends.
                const up = "0x" + (Number(args[1]) & ~0x40).toString(16);
                try { await execute(name, ["click", up], false); }
                catch { /* The original delivery remains uncertain. */ }
            }
            throw failure;
        }
    }
    function ask(kind, args, checkpoint) {
        return new Promise(resolve => request(kind, args, timeoutMs, resolve)).then(reply => {
            if (closed) throw new Error("input-closed");
            if (checkpoint !== undefined) checkpoint();
            if (reply.kind !== "answer" || reply.answer !== "ok")
                throw new InputRefusal(reply.kind === "answer" ? reply.answer : "input-request:" + reply.kind);
            return reply.data;
        });
    }
    let pointer = commands.includes("wlrctl") ? "wlrctl" : null;
    async function ready() {
        const offered = [];
        if (commands.includes("wtype")) {
            try { await command("wtype", ["--", ""]); offered.push("wtype"); }
            catch { /* No keys are emitted by the empty-text readiness probe. */ }
        }
        if (offered.includes("wtype") && !closed) {
            try {
                Private.directory(runtime);
                directory = fs.mkdtempSync(path.join(runtime, "typing-"));
                const file = path.join(directory, TEXT_KEYBOARD);
                fs.copyFileSync(find("wtype"), file, fs.constants.COPYFILE_EXCL);
                writer = file;
                fs.chmodSync(writer, 0o700);
                await command(writer, ["--", ""]);
                textRecord.commands = ["wtype"];
            } catch {
                removeWriter();
            }
        }
        if (pointer === "wlrctl") {
            try { await command("wlrctl", ["pointer", "scroll", "0", "0"]); }
            catch { pointer = null; }
        }
        if (pointer === null && commands.includes("ydotool")) {
            try { await command("ydotool", ["debug"]); pointer = "ydotool"; }
            catch { pointer = null; }
        }
        return offered.concat(pointer === null ? [] : [pointer]);
    }
    function point(call) {
        if (call.id !== "input.click" && call.id !== "input.scroll") return [];
        return call.args.x === undefined ? ["cursor"] : [call.args.x, call.args.y];
    }
    async function observe(call, checkpoint) {
        const a = call.args;
        if (call.id === "input.text" && Buffer.byteLength(a.text) > 4096) return { refusal: "input-size" };
        const isPointer = call.id === "input.click" || call.id === "input.scroll";
        if (isPointer && pointer === "ydotool") {
            try { await command("ydotool", ["debug"]); }
            catch { return { refusal: "input-daemon-unavailable" }; }
            if (checkpoint !== undefined) checkpoint();
        }
        try {
            const input = {};
            if (call.id === "input.key") {
                const resolved = await ask("input.keys", [a.chord, "code:9"], checkpoint);
                const chord = resolved.keys[0], raw = resolved.translation[1];
                input.key = { request: a.chord, chord, effective: resolved.keys.slice(2),
                    emitted: { ...raw, modifiers: chord.modifiers },
                    emittedEffective: resolved.translation.slice(2) };
                input.keysym = chord.keysym;
            }
            // Read the target last, after XKB resolution. A slow keymap read
            // must not retain the earlier window or keyboard focus.
            const text = call.id === "input.text";
            if (text && (writer === undefined || typing !== undefined)) return { refusal: "text-context" };
            const fact = await ask("input.observe", text ? ["text", TEXT_KEYBOARD] : point(call), checkpoint);
            if (text) input.text = true;
            input.target = fact.target; input.cursor = fact.cursor;
            observations.set(call, input);
            return input;
        } catch (error) { return { refusal: error instanceof InputRefusal ? error.message : "input-observation" }; }
    }
    function argv(call, input) {
        const a = call.args;
        if (call.id === "input.text") return [writer, ["--", a.text]];
        if (call.id === "input.key") {
            const names = { SUPER: "logo", CTRL: "ctrl", ALT: "alt", SHIFT: "shift" };
            const modifiers = input.key.chord.modifiers.map(mod => names[mod]);
            return ["wtype", modifiers.flatMap(mod => ["-M", mod]).concat(["-k", input.keysym],
                modifiers.slice().reverse().flatMap(mod => ["-m", mod]))];
        }
        if (pointer === "wlrctl") return [pointer, call.id === "input.click" ? ["pointer", "click", a.button]
            : ["pointer", "scroll", String(a.direction === "down" ? a.steps : a.direction === "up" ? -a.steps : 0),
                String(a.direction === "right" ? a.steps : a.direction === "left" ? -a.steps : 0)]];
        if (pointer === "ydotool") return [pointer, call.id === "input.click" ? ["click", { left: "0xC0", right: "0xC1", middle: "0xC2" }[a.button]]
            : ["mousemove", "--wheel", "-x", String(a.direction === "right" ? a.steps : a.direction === "left" ? -a.steps : 0),
                "-y", String(a.direction === "up" ? a.steps : a.direction === "down" ? -a.steps : 0)]];
        throw new Error("input-pointer-unavailable");
    }
    async function send(call, authorize) {
        let input = observations.get(call);
        if (input === undefined || input.refusal !== undefined) throw new InputRefusal("input-observation");
        if (typeof authorize !== "function") throw new Error("input-authority");
        const checkpoint = () => {
            const answer = authorize(input);
            if (answer.kind !== "allow") throw new InputRefusal(answer.reason);
        };
        const text = call.id === "input.text";
        if (text || Tools.refine(call).input === "pointer") {
            if (call.args.x !== undefined)
                await ask("compositor.moveCursor", [call.args.x, call.args.y], checkpoint);
            const prior = input;
            input = await observe(call, checkpoint);
            if (input.refusal !== undefined) throw new InputRefusal(input.refusal);
            if (JSON.stringify(input.target) !== JSON.stringify(prior.target)) throw new InputRefusal("input-target-changed");
            if (call.args.x !== undefined && (input.cursor.x !== call.args.x || input.cursor.y !== call.args.y))
                throw new InputRefusal("input-cursor-unverified");
        }
        const [name, args] = argv(call, input);
        checkpoint();
        try {
            if (text) await execute(name, args, true, call);
            else await command(name, args);
        }
        catch (error) {
            if (!error.deliveryPossible) throw error;
            return { outcome: "unknown", content: text
                ? "Typing stopped. Part of the text may be in the window."
                : "Input transport did not finish. Delivery may be partial: " + error.message };
        }
        // Delivery already happened. A failed readback cannot turn it into
        // a failed action that a caller could safely retry.
        let detail;
        try {
            const after = await ask("input.observe", point(call));
            detail = "Read back target: " + after.target.id + ".";
        } catch (error) { detail = "Readback unavailable: " + error.message + "."; }
        // The transport finished. Its success says nothing about what the
        // application did with the event. Partial delivery has no line.
        return { outcome: "unknown", line: "input-sent", content: "Input was sent. The application effect is not observable. " + detail };
    }
    const record = { commands: [], timeoutMs: 20000, cancellable: false, observe,
        start(call, done, authorize) {
            send(call, authorize).then(done, error => done(error instanceof InputRefusal
                ? { outcome: "refused", reason: error.message }
                : { outcome: "failed", content: error.message }));
        } };
    const textRecord = { ...record, timeoutMs: 60000, cancellable: true,
        withheld: "Jarvis could not start its typing keyboard. Check Typing and clicking in the Jarvis settings.",
        cancel(call) {
            if (typing?.call === call) typing.child.kill("SIGKILL");
        } };
    return { record, textRecord, ready: async () => { record.commands = await ready(); return record; },
        close() {
            closed = true;
            for (const child of children) child.kill("SIGKILL");
            if (typing === undefined) removeWriter();
        } };
}

module.exports = { create };
