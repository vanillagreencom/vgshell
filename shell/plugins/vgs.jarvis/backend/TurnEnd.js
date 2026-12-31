// When a pause sends the user's words. turn-end.json holds the waits and the
// words that leave a sentence open, for the cloud voices here and for the
// local voice's sidecar (local-speech.py). The list keeps only words that
// rarely end a finished sentence: "on", as in "turn the lights on", would
// hold a command back.
"use strict";
const rule = Object.freeze(require("./turn-end.json"));
const OPEN = new Set(rule.openWords);

/** Whether the last word of TEXT leaves its sentence open. */
function unfinished(text) {
    const words = text.toLowerCase().match(/[\p{L}']+/gu);
    return words !== null && OPEN.has(words.at(-1));
}

/** The quiet, in ms after the last sound, that sends TEXT. */
function wait(text) { return unfinished(text) ? rule.unfinishedMs : rule.finishedMs; }

// UNBROKEN_MS: how long words may wait for a pause before Send is offered,
// from the utterance's first sound.
module.exports = { wait, SOON_MS: rule.soonMs, UNBROKEN_MS: rule.unbrokenMs };
