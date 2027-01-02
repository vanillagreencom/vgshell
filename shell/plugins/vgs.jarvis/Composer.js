.pragma library
.import "Session.js" as Session

// Shared by the console and its service's text offer. These are the existing
// typed-turn admission causes, not a second readiness judge.
function refusalText(key) {
    if (key === null) return "";
    if (key === "muted") return "Turn off mute first.";
    if (key === "speaking") return "Jarvis is speaking. Wait, or choose Stop.";
    if (key === "task") return "Jarvis is doing a task. Say what to change, or choose Stop.";
    if (key === "busy") return "Jarvis is working. Wait, or choose Stop.";
    if (key === "held") return "Jarvis waits for your yes or no first.";
    if (key === "duplex") return "This voice only hears. Choose another one under Voice service to write.";
    return "Jarvis is not ready. Check its Settings.";
}

function draft(current, text, state) {
    // Whitespace is the user's text too; trim only tests the incoming message.
    if (current !== "") return { ok: false, reason: "The Jarvis window already holds your draft. Send it or clear it before retrying Find out why." };
    const refusal = Session.sayRefusal(state);
    if (refusal !== null) return { ok: false, reason: refusalText(refusal) };
    if (typeof text !== "string" || text.trim() === "" || text.length > Session.TRANSCRIPT_CHARS
            || /[\x00-\x08\x0b-\x1f\x7f]/.test(text))
        return { ok: false, reason: "This message does not fit the Jarvis window. Shorten it before retrying." };
    return { ok: true, reason: "" };
}
