.pragma library
.import qs.Commons 1.0 as Commons

// The word of a required step still to do, which the bar widget tells from
// the step (WidgetView.unconfiguredText).
var TO_DO = "To do";

// Which setup step Jarvis offers while a command its setup needs is missing,
// pure so scripts/test-jarvis-setup-gate.js runs it under node. MISSING is
// the requirements capability's list: the plugin's declared commands the
// core's last scan did not find. A missing command is offered as Install on
// its own status row. A required step offers the core's tools action.

// The value a setup reader publishes: its probe's VALUE while every command
// of REQUIRES is found, else a warning naming the missing commands.
// Set up dictation stays
// offered: voxtype is the program the core's dictation setup gets ready.
function setupValue(value, requires, missing, required) {
    var lacking = requires.filter(function (command) { return missing.indexOf(command) !== -1; });
    if (lacking.length === 0) {
        // The optional setup probe offers its own action once its tools
        // are present. A check failure carries a separate explanation.
        if (!required && requires.length > 0 && value.action === true && value.hint === undefined) return optionalStep(value);
        return value;
    }
    var withheld = { tone: "warning", text: "Needs " + lacking.join(" and "),
        hint: "[Install the missing tools](page:vgs.jarvis/Settings/tool:" + lacking[0] + ") first" };
    if (value.action === "dictation") { withheld.action = "dictation"; delete withheld.hint; }
    else if (required === true) withheld.action = "tools";
    else if (typeof value.action !== "string") withheld.action = false;
    return withheld;
}

// Only required plugin tools divert a named step to the core's tools action.
// An optional tool keeps the declared TUI action: its launcher opens the
// requirement notice for that script. Dictation gets voxtype ready itself.
var ACTION_REQUIRES = { dictation: ["voxtype"] };
function actionRequires(value, manifest) {
    if (typeof value.action !== "string") return [];
    if (Object.prototype.hasOwnProperty.call(ACTION_REQUIRES, value.action)) return ACTION_REQUIRES[value.action];
    var action = manifest.status.setupVoice.actions[value.action];
    return action === undefined || action.tui === undefined ? [] : manifest.tui[action.tui].requires.filter(function (command) {
        return manifest.requirements.some(function (requirement) { return requirement.name === command && !requirement.optional; });
    });
}

// Whether the voice PROVIDER (voiceProvider) hears the user on this
// computer: the local voice, and ElevenLabs, which only speaks the reply.
function hearsLocally(provider) {
    return provider === "local" || provider === "elevenlabs";
}

// The local voice takes its final words from the core's dictation
// recording (D064), over the capability's lent STATE, null before the
// first read. PROVIDER is the voice the daemon runs (voiceProvider). The
// cause the daemon holds the local voice with while that recording cannot
// start, which the hello carries (ChainedEngine select), "" while it can
// or for a voice that hears the user elsewhere. voxtype records the device
// its config names, and the local voice's captions hear the default source
// (Audio.js selected).
function dictationCause(provider, state) {
    if (!hearsLocally(provider) || state === null) return "";
    var repair = dictationRepair(state);
    if (repair !== "") return "speech=dictation-" + repair;
    if (["absent", "starting", "failed", "elsewhere"].indexOf(state.daemon) !== -1) return "speech=dictation-" + state.daemon;
    return otherDevice(state) ? "speech=dictation-device" : "";
}
// The core's setup reading distinguishes a retired model or an old tool
// from a missing installation. Another daemon must release its place first.
function dictationRepair(state) {
    if (!state.setup || state.daemon === "elsewhere") return "";
    if (state.setup.update) return "update";
    if (state.setup.migration) return "migration";
    if (state.setup.retired) return "retired";
    if (state.setup.loadFailed) return "load-failed";
    return "";
}
function otherDevice(state) {
    return state.daemon === "ready" && state.device !== "default";
}

// Recheck the setup and device at the start, in case they changed after
// the hello. The daemon carries the refusal to the same link as the page.
function dictationRefusal(state) {
    var repair = dictationRepair(state);
    if (repair !== "") return "refused: dictation=" + repair;
    return otherDevice(state) ? "refused: dictation=device" : "";
}

// The core owns setup readings and the daemon's start gate. A holder's
// existing setup step names the missing parts from that shared result.
function dictationSetup(value, state) {
    if (value.action !== "dictation" || state === null || state.setup === null) return value;
    var repair = dictationRepair(state);
    if (repair !== "") return DICTATION_REPAIRS["speech=dictation-" + repair];
    var setup = state.setup, lines = [];
    if (!setup.compiled) lines.push("The active build cannot use the " + setup.engine + " speech engine.");
    if (!setup.installed) lines.push("The " + setup.model + " dictation speech model is not installed.");
    return lines.length === 0 ? value : Object.assign({}, value, { hint: lines.join(" ") });
}

// The value of the status row of COMMAND, one the manifest gives a floor:
// missing, below its floor or installed. OUTDATED is the requirements
// capability's list of the plugin's commands the core's last scan read
// below their floor. The reading offers no action. The tool's row on
// Settings installs or updates it.
function flooredValue(command, missing, outdated) {
    if (missing.indexOf(command) !== -1) return { tone: "warning", text: "Not installed" };
    if (outdated.indexOf(command) !== -1) return { tone: "warning", text: "Needs an update" };
    return { tone: "ok", text: "Installed" };
}

// The hidden setup summary and the required steps in Needs attention
// follow the causes the daemon publishes through ChainedEngine. Each
// cause names a step. The optional steps on Settings have their own readers.
var REQUIRED = { home: "setupHome", guidance: "setupHome", speech: "setupVoice", brain: "setupModel" };
var STEP_NAMES = { setupHome: "Home folder", setupVoice: "Voice", setupModel: "AI model" };
// What the Voice step and the ElevenLabs voices row say after a failed read
// of the key's voices (ChainedEngine voicesHeld).
var ELEVENLABS_UNREAD = "Jarvis could not read the voices of your ElevenLabs key: check under ElevenLabs API keys that it may read voices, then press Talk";
// The hint a required step still to do shows in place of its declared one,
// by its cause: what the step's own action does not already say. A cause
// named nowhere here takes its step's hint below; a step with none there,
// such as local voice not set up, keeps the declared hint, which says what
// the step gives, since its action already says to set it up.
var TODO = {
    "brain=unselected": "Set [Provider and key](page:vgs.jarvis/Settings/brain) under AI model",
    "brain=account-unavailable": "The chosen app or key is unavailable: [add a key or sign in](page:vgs.jarvis/Settings/providerKeys)",
    "brain=model-required": "Set a [Model](page:vgs.jarvis/Settings/model)",
    "brain=models-reading": "Jarvis is reading the local server model list",
    "brain=models-unavailable": "Check the local server, then [choose a model](page:vgs.jarvis/Settings) under AI model and press Talk to try again",
    "brain=model-unavailable": "The local server does not offer this model: [choose another model](page:vgs.jarvis/Settings) under AI model",
    "brain=key-models-reading": "Jarvis is reading the provider's model list",
    "brain=key-models-unavailable": "Jarvis could not choose a model. Check your key or choose another provider under [AI model](page:vgs.jarvis/Settings/brain).",
    "brain=signed-out": "Sign in to the chosen AI app, then [choose it under AI model](page:vgs.jarvis/Settings)",
    "brain=pi-update": "Jarvis needs Pi 1.1.0 or later: [update Pi](page:vgs.jarvis/Settings/tool:pi), or choose another app under AI model",
    "brain=accounts-unreadable": "Jarvis could not read your apps and keys. Add a key with Add API key to use an AI model.",
    "speech=live-account-unselected": "[Add an API key under Providers and keys](page:vgs.jarvis/Settings/providerKeys): OpenAI for Realtime, Gemini for Gemini Live or ElevenLabs for ElevenLabs",
    "speech=live-account-unreadable": "Jarvis could not read your voice key: [check it under Providers and keys](page:vgs.jarvis/Settings/providerKeys)",
    "speech=live-key-required": "Set an [API key](page:vgs.jarvis/Settings/voiceAccount) for your voice provider. OpenAI Realtime uses an OpenAI key, Gemini Live uses a Google key, and ElevenLabs uses an ElevenLabs key. Use Add API key to store a new key.",
    "speech=elevenlabs-voice": ELEVENLABS_UNREAD,
    "speech=local-not-ready": "Set up the local voice again",
    "speech=local-ready-timeout": "Local voice did not get ready. See [Voice](page:vgs.jarvis/Settings/setupVoice).",
};
// Local voice that did not get ready in time is set up: its step states
// that result in place of To do, and the bar shows the step's hint for it
// (WidgetView.unconfiguredText).
var TIMED_OUT = "Timed out";
// The shell's own causes (LocalRuntime.qml setupCause), by their hint. The
// daemon never reads one, and Session's gate follows the daemon alone
// (jarvisd.js configured), so Jarvis still takes a request: the summary
// stays ready with the cause as a caution, and no step turns to do. The
// hint says what the cause means beside Ready and asks for nothing: the
// check runs again after each setup run and requirement scan.
var CAUTION = {
    "setup=probe-timeout": "Jarvis answers, but its check of the local voice did not finish"
};
// Voice owns the model change and its download disclosure. The optional
// voxtype tool has its own Update button beside Jarvis's Local voice model.
var DICTATION_REPAIRS = {
    "speech=dictation-update": { tone: "warning", text: "voxtype needs an update", hint: "[Update voxtype](page:vgs.jarvis/Settings/tool:voxtype) to version 2.0.0 or later" },
    "speech=dictation-migration": { tone: "warning", text: "Old speech model", hint: "voxtype 2 cannot use your old speech model. [Update it in Voice](page:vgs.voice/Settings/setup)." },
    "speech=dictation-retired": { tone: "warning", text: "Old speech model", hint: "voxtype 2 cannot use your old speech model. [Choose another model in Voice](page:vgs.voice/Settings/setup)." },
    "speech=dictation-load-failed": { tone: "warning", text: "Speech model failed to load", hint: "[Choose another model in Voice](page:vgs.voice/Settings/setup)" }
};
// The dictation causes (dictationCause), by the Voice step's value. The
// core's dictation setup copies voxtype's defaults and downloads its model;
// the user stops another voxtype, or chooses voxtype's microphone, in Voice.
var DICTATION = Object.assign({
    "speech=dictation-absent": { tone: "warning", text: TO_DO, hint: "Set up dictation so the local voice can hear you", action: "dictation" },
    "speech=dictation-failed": { tone: "warning", text: TO_DO, hint: "Set up dictation again", action: "dictation" },
    "speech=dictation-elsewhere": { tone: "warning", text: "Another voxtype runs", hint: "Stop it beside [Other dictation service](page:vgs.voice/Settings/otherService)" },
    "speech=dictation-device": { tone: "warning", text: "Dictation uses another microphone", hint: "The local voice hears the system default microphone: choose it with [Configure in Settings > Voice](page:vgs.voice/Settings)" }
}, DICTATION_REPAIRS);
// Causes whose step the voice setup action cannot complete: the user
// changes a setting, adds a key or fixes the ElevenLabs key instead.
function setupActs(cause) {
    return cause.indexOf("speech=live-") !== 0 && cause.indexOf("speech=elevenlabs-") !== 0;
}
var STEP_TODO = { brain: "Add a key or sign in, then [choose an AI model](page:vgs.jarvis/Settings) under AI model" };
// The path reader resolves the selected folder even when its contents are
// refused. Never use a previously selected folder while that read runs.
function homeReference(name, home, suffix) {
    return home && home.kind === "ready" ? Commons.PageReference.fileReference(name, home.path + suffix)
        : "[Home folder](page:vgs.jarvis/Settings/home)";
}
// The daemon's home refusal names the change and, for editable user files,
// the core file action. The service supplies the selected folder's path.
var HOME_TODO = {
    "home=missing": { setup: true },
    "home=not-set-up": { setup: true },
    "home=link": { hint: "A file in your Home folder is a shortcut to another place. Jarvis does not follow shortcuts. Replace it with the real file, or choose another [Home folder](page:vgs.jarvis/Settings/home)." },
    "home=path": { hint: "Jarvis cannot use this folder: choose a [Home folder](page:vgs.jarvis/Settings/home) inside your own home directory" },
    "home=text": { hint: "Your instructions are not plain text: save them as plain text", action: "agents" },
    "home=package": {},
    "guidance=home-skills-too-large": { text: "Too many skills", hint: "A skill set exceeds 256 entries: remove the skills you do not use", action: "skills",
        info: "Jarvis lists up to 256 entries in a skill folder so a large folder does not stop it responding.\nRemove unused skills, then try again." }
};
var HOME_STEP_TODO = "Check that you can open and change the folder, or choose another [Home folder](page:vgs.jarvis/Settings/home)";
// What a satellite's row says in place of a change: its home is a copy of
// Jarvis main's, which only Jarvis main changes, since a satellite commits
// nothing (.agents/skills/jarvis/references/agent-reach.md § Satellite).
// So the row offers no Update, Repair or file to edit. HOST is Jarvis
// main's name (copyOf).
function copyText(host) {
    return "This home is a copy of the home on " + host + ". Change it there.";
}
// A satellite's broken copy: a refreshing Repair would write the copy, so
// the way back is a new copy from Jarvis main through the Home folder
// step's clone route, in a new folder.
function copyRepairText(host) {
    return "This home is a copy of the home on " + host + " and changes only from there. To restore it, choose a new [Home folder](page:vgs.jarvis/Settings/home) and copy the home again.";
}
// The fact a satellite's file step keeps, by its cause, with copyText in
// place of the edit its action offers on Jarvis main.
var COPY_FACTS = { "home=text": "Your instructions are not plain text.", "guidance=home-skills-too-large": "A skill set exceeds 256 entries." };
var HOME_FILES = { agents: "/AGENTS.md", skills: "/skills/", memory: "/memory/MEMORY.md", persona: "/.agents/skills/jarvis/persona.md", folder: "/", state: "/state/" };
// A folder that is not a Jarvis home yet, by its cause: Set up makes it one
// (backend/fleet-setup.js setup), whose screen asks first whether this
// computer is the main one. While this computer's Jarvis package names a
// main computer, MAIN (role), the home is a copy of that computer's home
// instead, so the step offers the clone.
var HOME_SETUP = {
    "home=missing": "This folder does not exist yet: Set up makes it a new Jarvis home",
    "home=not-set-up": "This folder is not a complete Jarvis home: Set up adds the Jarvis package and your starting files"
};
var HOME_SETUP_INFO = "Adds the Jarvis package and starting files to your Home folder.\nIf Jarvis runs on another computer, you can copy that computer's home here.";
var HOME_CLONE = "Jarvis runs on another computer, so this computer uses a copy of its home.";
// The one route that makes the Home folder a Jarvis home, the action every
// step that offers it names: the clone while MAIN, else Set up.
function homeSetupRoute(main) {
    return main ? "clone" : "setup";
}
function homeSetupStep(cause, main) {
    return homeSetupRoute(main) === "clone" ? { tone: "warning", text: TO_DO, action: "clone", hint: HOME_CLONE }
        : { tone: "warning", text: TO_DO, action: "setup", hint: HOME_SETUP[cause], info: HOME_SETUP_INFO };
}
// The Home folder step for CAUSE. COPY is Jarvis main's name on a
// satellite, else null or absent (copyOf).
function homeStep(cause, home, repair, copy) {
    if (copy === undefined) copy = null;
    var main = copy !== null;
    if (cause === "home=package") return homePackageStep(repair, main, copy);
    if (Object.prototype.hasOwnProperty.call(HOME_TODO, cause) && HOME_TODO[cause].setup === true) return homeSetupStep(cause, main);
    var value = Object.assign({ tone: "warning", text: TO_DO },
        Object.prototype.hasOwnProperty.call(HOME_TODO, cause) ? HOME_TODO[cause] : { hint: HOME_STEP_TODO });
    if (value.action !== undefined && copy !== null) {
        if (!Object.prototype.hasOwnProperty.call(COPY_FACTS, cause)) throw new Error("jarvis-setup: home-copy=" + cause + " unexpected");
        var fact = { tone: "warning", text: value.text, hint: COPY_FACTS[cause] + " " + copyText(copy) };
        if (value.info !== undefined) fact.info = value.info;
        return fact;
    }
    if (value.action !== undefined) {
        if (home.kind !== "ready") return { tone: "warning", text: TO_DO, hint: home.kind === "reading"
            ? "Jarvis is finding the file in your [Home folder](page:vgs.jarvis/Settings/home)"
            : "Jarvis could not find the file. Check your [Home folder](page:vgs.jarvis/Settings/home)." };
        value.file = home.path + HOME_FILES[value.action];
    }
    if (home.kind === "ready") {
        if (cause === "home=text") value.hint = homeReference("AGENTS.md", home, "/AGENTS.md") + " is not plain text: save it as plain text";
        if (cause === "guidance=home-skills-too-large") value.info += "\nCheck " + homeReference("base skills", home, "/.agents/skills/")
            + " and " + homeReference("own skills", home, "/skills/") + ".";
        if (cause === "home=link") value.hint = "Replace the shortcut in your " + homeReference("Home folder", home, "/") + " with the real file";
        if (cause !== "home=text" && cause !== "home=link" && cause !== "guidance=home-skills-too-large")
            value.hint = "Check that you can open and change your " + homeReference("Home folder", home, "/");
    }
    return value;
}
// A partial Jarvis package (fleet-setup.js repair-status): kendex restores
// the package it installed (`home`), and a package kendex never installed
// (`setup`) has no Repair, so the home's setup route (homeSetupRoute, by
// MAIN) is its way on. Neither route transfers ownership.
var PACKAGE_SETUP = {
    setup: "kendex did not install the Jarvis package in this folder. Set up installs it. Or choose another [Home folder](page:vgs.jarvis/Settings/home).",
    clone: "kendex did not install the Jarvis package in this folder. Use a copy of your main computer's home, or choose another [Home folder](page:vgs.jarvis/Settings/home)."
};
function homePackageStep(home, main, copy) {
    if (home === undefined || home.kind !== "ready") return { tone: "warning", text: TO_DO, hint: home !== undefined && home.kind === "reading"
        ? "Jarvis is checking how to repair your Home folder"
        : "Jarvis could not check the repair route. Choose another [Home folder](page:vgs.jarvis/Settings/home)." };
    if (home.repair.kind === "setup") {
        var route = homeSetupRoute(main === true);
        return { tone: "warning", text: TO_DO, action: route, hint: PACKAGE_SETUP[route] };
    }
    if (copy !== null) return { tone: "warning", text: TO_DO, hint: copyRepairText(copy) };
    return { tone: "warning", text: TO_DO, action: "repair", hint: "Repair restores missing Home files with kendex. Or choose another [Home folder](page:vgs.jarvis/Settings/home)." };
}
// The normal checks own each row's reading. A failed Repair or Update adds
// its cause to VALUE, the Home folder step that is not done, whose Repair
// failed, or the Jarvis package row (packageStep), whose Update failed,
// without replacing that reading or removing the route to another folder.
// Only a row that reads ok, the package row once its reading is
// `current`, is past that run; a hidden row stays hidden. Each row that
// takes the cause sends the user to the repair window. A folder kendex
// never set up offers its setup route, not Repair, so a Repair that failed
// there adds nothing.
function homeRepairResult(value, home) {
    if (value.hidden === true || value.tone === "ok" || home.kind !== "ready" || home.repair === undefined || home.repair.kind !== "home"
        || home.repair.lastRepair === null || home.repair.lastRepair.kind !== "failed") return value;
    var failed = home.repair.lastRepair;
    var reason = failed.cause === "refresh-failed" ? "kendex refresh failed."
        : failed.cause === "not-set-up" ? "kendex did not install the Jarvis package in this folder, so Repair cannot restore it."
        : failed.cause === "timeout" ? "Repair timed out."
        : failed.cause === "cancelled" ? "Repair was cancelled."
        : "The repair did not finish.";
    return Object.assign({}, value, { hint: joinedHint((value.hint === undefined ? [] : [value.hint]).concat([reason + " Check the repair window."])) });
}
var HOME_READY = { tone: "ok", text: "Done" };

// The Jarvis package row (the manifest's setupPackage), an optional step,
// from KIND, the drift reading of the ready home (backend/Drift.js,
// driftKind). kendex judges every package of the home, and the one it
// finds behind need not be Jarvis. Only `behind` has an action: Update runs
// kendex's refresh in the Repair window. A reading that is no answer, such
// as `unknown`, reads Could not check and names kendex's own fix for a
// source copy behind the home's record, `kendex source refresh`, which
// changes no file in the folder (KEN-5547). A pending update or failed
// check on this optional row never blocks Jarvis Voice. Its caution appears
// on this row alone (Steps.stepView). A missing kendex links to Needs attention.
var TOOLS_HINT = "[Install the missing tools](page:vgs.jarvis/Settings/Attention) first";
var SOURCE_REFRESH = "kendex source refresh gets the package source again without changing a file in this folder";
var COULD_NOT_CHECK = "Could not check";
var PACKAGE_READINGS = {
    none: { tone: "info", text: "Checking" },
    checking: { tone: "info", text: "Checking" },
    pending: { tone: "info", text: "Checking", lines: ["kendex is still comparing this home folder's packages"] },
    current: { tone: "ok", text: "Up to date" },
    behind: { tone: "warning", text: "Update available", hint: "A package in this home folder has an update", action: true },
    drift: { tone: "warning", text: "Changed in this folder",
        hint: "kendex found a change in this home folder's packages that it does not update by itself. Keep or undo the change in the Home folder." },
    unknown: { tone: "warning", text: COULD_NOT_CHECK, hint: SOURCE_REFRESH, lines: ["kendex could not compare every package in this home folder"] },
    malformed: { tone: "warning", text: COULD_NOT_CHECK, hint: SOURCE_REFRESH, lines: ["VGS could not read kendex's package check"] },
    failed: { tone: "warning", text: COULD_NOT_CHECK, hint: SOURCE_REFRESH, lines: ["VGS could not read kendex's package check"] },
    timeout: { tone: "warning", text: COULD_NOT_CHECK, hint: SOURCE_REFRESH, lines: ["kendex's package check took too long"] },
    "kendex-missing": { tone: "warning", text: COULD_NOT_CHECK, hint: TOOLS_HINT, lines: ["kendex is not installed"] }
};
// The drift kind of MESSAGE, the daemon's last `home-drift` message or
// null, for CURRENT, the `current` of its last `homes` message: the ready
// home it judged, in the `~/path` form both messages take from
// Home.relativeHome, "" for none. "none" unless the reading ran for that
// home: a reading of a folder the daemon no longer judges is dropped.
function driftKind(message, current) {
    return message !== null && current !== "" && message.home === current ? message.drift.kind : "none";
}
// The row for KIND beside HOME_READY, true while the Home folder step
// reads Done: hidden until then, since that step owns a home that is not
// set up. COPY is Jarvis main's name on a satellite, else null (copyOf):
// there the row offers no Update and says where the copy changes, keeping
// kendex's fix, which writes nothing, as a line.
function packageStep(kind, homeReady, copy) {
    if (!homeReady) return { hidden: true };
    if (!Object.prototype.hasOwnProperty.call(PACKAGE_READINGS, kind)) throw new Error("jarvis-setup: home-drift=" + kind + " unexpected");
    var value = Object.assign({ action: false }, PACKAGE_READINGS[kind]);
    if (value.lines !== undefined) value.lines = value.lines.slice();
    if (copy === null) return value;
    value.action = false;
    if (value.hint === SOURCE_REFRESH) value.lines = (value.lines || []).concat([SOURCE_REFRESH]);
    value.hint = copyText(copy);
    return value;
}
// The home texts over their size budget (JarvisProtocol SETUP_CAUTIONS),
// by the name the Conversation start text row (startTextStep) gives each
// and the start-text layer it counts. Jarvis loads each whole and answers,
// so the summary stays Ready and the Home folder step Done; the optional
// start text row names the texts, not the summary, whose hint a session
// fault and a shell caution already share.
// backend/Guidance.js owns the byte budgets; the suite checks these copies.
var OVER_BUDGET = {
    "guidance=persona-over-budget": { name: "persona.md", bytes: 3072, action: "persona", layer: "home/persona" },
    "guidance=agents-over-budget": { name: "AGENTS.md", bytes: 8192, action: "agents", layer: "home/AGENTS.md" },
    "guidance=voice-rules-over-budget": { name: "voice rules file", bytes: 4096, action: "skills", layer: "home/voice-rules" },
    "guidance=skills-over-budget": { name: "skill list", bytes: 8192, action: "skills", layer: "home/skills" },
    "guidance=memory-over-budget": { name: "memory/MEMORY.md", bytes: 4096, action: "memory", layer: "home/MEMORY.md" },
    "guidance=start-over-budget": { name: "start text", bytes: 32768, action: "folder", layer: "start" }
};
function numberText(value) {
    return String(value).replace(/\B(?=(\d{3})+(?!\d))/g, ",");
}
function messageLimit(maximum) {
    return { maximum: maximum,
        info: "Each message can contain up to " + numberText(maximum) + " characters, within the size Jarvis can send to the AI model.\nSplit longer requests into separate messages.\nLine breaks, tabs and other control characters are not supported." };
}
var START_REASON = "Every AI model receives this text at the start of a conversation.\nLonger text costs more and leaves less room for the conversation.\nJarvis still reads each file in full.";
function budgetInfo(causes, home) {
    var facts = causes.map(function (cause) {
        var budget = OVER_BUDGET[cause];
        return homeReference(budget.name, home, HOME_FILES[budget.action]) + " " + numberText(budget.bytes);
    });
    return "Byte budgets:\n" + facts.join("\n") + ".\n" + START_REASON;
}
var START_FILES = {
    "home/persona": { name: "Persona", action: "persona" },
    "home/AGENTS.md": { name: "Instructions", action: "agents" },
    "home/voice-rules": { name: "Voice rules", action: "skills" },
    "home/skills": { name: "Skills", action: "skills" },
    "home/MEMORY.md": { name: "Memory index", action: "memory" },
    "home/state": { name: "Working folder", action: "state" }
};
function startTextInfo(layers, causes, home) {
    var over = causes.filter(function (cause) { return Object.prototype.hasOwnProperty.call(OVER_BUDGET, cause); });
    var reason = over.length > 0 ? budgetInfo(over, home)
        : "Tokens are small pieces of words. These counts are estimates.\n" + START_REASON;
    return reason + "\nOpen:\n" + layers.map(function (layer) {
        var file = START_FILES[layer.layer];
        return homeReference(file.name, home, HOME_FILES[file.action]);
    }).join("\n") + ".";
}
// The Conversation start text row (the manifest's startText), an optional
// step, from SIZE, the daemon's last start-text message's size or
// null before one, and CAUSES, its last answer's: Within its target, or
// Longer than its target while a text exceeds its budget (OVER_BUDGET),
// with the owner's sentence (Jarvis settings design, decision 5) and an
// action that opens the text, or the folder when several are over. Each
// line is a layer's estimate. The row shows only beside a ready home, and
// not while its text cannot be read, which the Home folder step words.
// COPY is Jarvis main's name on a satellite, else null (copyOf): there the
// row opens nothing and says where the copy changes.
var START_LONGER = "The text Jarvis Voice reads at the start of every conversation is longer than its target. Jarvis Voice still reads all of it. Longer text makes each answer slower and costs more.";
function startTextStep(size, causes, home, copy) {
    if (size === null || size.kind !== "read" || !home || home.kind !== "ready") return { hidden: true };
    var over = causes.filter(function (cause) { return Object.prototype.hasOwnProperty.call(OVER_BUDGET, cause); });
    var overLayers = over.map(function (cause) { return OVER_BUDGET[cause].layer; });
    var count = function (tokens, layer) {
        return "about " + numberText(tokens) + " tokens" + (overLayers.indexOf(layer) === -1 ? "" : ", over its budget");
    };
    var value = { tone: over.length === 0 ? "ok" : "warning", text: over.length === 0 ? "Within its target" : "Longer than its target",
        lines: ["All: " + count(size.tokens, "start")].concat(size.layers.map(function (layer) {
            return START_FILES[layer.layer].name + ": " + count(layer.tokens, layer.layer);
        })),
        info: startTextInfo(size.layers, causes, home) };
    if (copy !== null) {
        value.hint = copyText(copy);
        return value;
    }
    if (over.length === 0) return value;
    value.hint = START_LONGER;
    value.action = over.length === 1 ? OVER_BUDGET[over[0]].action : "folder";
    value.file = home.path + HOME_FILES[value.action];
    return value;
}
// Only Jarvis main can edit the Home folder, so satellites withhold Edit.
function instructionsRow(shown, home, copy) {
    var value = instructionsReading(shown, home);
    if (copy === undefined || copy === null || value.action !== true) return value;
    return Object.assign({}, value, { action: false, hint: copyText(copy) });
}
function instructionsReading(shown, home) {
    var file = homeReference("AGENTS.md", home, "/AGENTS.md");
    var value = shown.kind === "set" ? { tone: "ok", text: "Set", hint: "From " + file + " in your Home folder", action: true }
        : shown.kind === "empty" ? { tone: "info", text: "Your instructions are empty", hint: "Write them in " + file + " with Edit", action: true }
        : shown.kind === "none" ? { tone: "info", text: "No home folder", available: false,
            hint: "Set a [Home folder](page:vgs.jarvis/Settings/home) for your instructions" }
        : shown.kind === "unreadable" || shown.kind === "missing" ? { tone: "info",
            text: shown.kind === "missing" ? "File is missing" : "Cannot be read", available: false,
            hint: "Complete the [Home folder](page:vgs.jarvis/Settings/setupHome) step first" }
        : null;
    if (value === null) throw new Error("jarvis-setup: instructions=" + shown.kind + " unexpected");
    if (shown.overBudget)
        return Object.assign({}, value, { lines: ["Over the " + numberText(OVER_BUDGET["guidance=agents-over-budget"].bytes) + "-byte budget"],
            info: budgetInfo(["guidance=agents-over-budget"], home) });
    return value;
}

// The voice rules file a home names but Jarvis does not load (Guidance
// homeLayers), by the line the Done Home folder step adds. Jarvis answers
// without the rules, so the step stays Done.
var VOICE_RULES = {
    "guidance=voice-rules-twice": "Jarvis did not load your voice rules: more than one skill names a rules file",
    "guidance=voice-rules-name": "Jarvis did not load your voice rules: the name is not a file in the skill's references folder",
    "guidance=voice-rules-missing": "Jarvis did not load your voice rules: the file the skill names does not exist",
    "guidance=voice-rules-link": "Jarvis did not load your voice rules: the file is a link"
};
// Whether CAUSE is a caution that holds no step: a text over its budget,
// the Conversation start text row's (startTextStep), or a voice rules file
// Jarvis did not load, the Done Home folder step's line (homeDone).
function homeCaution(cause) {
    return Object.prototype.hasOwnProperty.call(OVER_BUDGET, cause) || Object.prototype.hasOwnProperty.call(VOICE_RULES, cause);
}
// The Home folder step over CAUSES, the home cautions of an answer whose
// home step is done: Done, linking the folder. A text over its budget is
// the Conversation start text row's (startTextStep), never this step's. A
// voice rules file Jarvis did not load adds its line and opens the skills
// folder, except on a satellite, COPY non-null, where nothing opens for
// editing.
function homeDone(causes, home, copy) {
    if (home && home.kind === "empty") return { tone: "info", text: "No folder chosen", available: false,
        hint: "Voice works without a [folder](page:vgs.jarvis/Settings/home), but Jarvis sessions need one" };
    var rules = causes.filter(function (cause) { return Object.prototype.hasOwnProperty.call(VOICE_RULES, cause); });
    var ready = home && home.kind === "ready";
    var value = ready ? Object.assign({}, HOME_READY, { hint: homeReference("Home folder", home, "/") }) : HOME_READY;
    if (rules.length === 0) return value;
    value = Object.assign({}, value, { lines: rules.map(function (cause) { return VOICE_RULES[cause]; }) });
    if (ready && copy === null) {
        value.action = "skills";
        value.file = home.path + HOME_FILES.skills;
    }
    return value;
}
var HOME_UNCHECKED = { tone: "warning", text: "Not checked" };
var DONE = { tone: "ok", text: "Done", action: false };
// Voice setup uses Session's check result, which only the local wake detector
// supplies; a cloud voice keeps a check that ended (`kept`), so a provider
// change on the same microphone keeps its result. A step that names its own
// action, such as Set up dictation, keeps it. TALK is the sentence that says
// how to talk now (talkHint).
function voiceCheck(value, check, talk) {
    if (value.tone !== "ok" || check === null || check.kind === "unavailable" || check.kind === "kept") return value.action === true
        ? Object.assign({}, value, { action: "setup" }) : typeof value.action === "string" ? value : noAction(value);
    if (check.kind === "waiting" || check.kind === "recording")
        return { tone: "info", text: "Say Hey Jarvis", hint: "The microphone is open for three seconds",
            info: "Say Hey Jarvis. The microphone closes after three seconds.\nPress Check microphone to try again." };
    if (check.kind === "finishing") return { tone: "info", text: "Checking" };
    if (check.kind === "failed") return { tone: "danger", text: "Check failed",
        hint: "Jarvis could not check the microphone: press Check microphone to try again", action: "check" };
    if (check.kind === "done") {
        if (check.result === "ready") return { tone: "ok", text: "Microphone check passed", hint: talk, action: "check" };
        // Only the local voice checks, and it hears the system default.
        if (check.result === "silent") return { tone: "warning", text: "Muted or silent", hint: "The default microphone is muted or sends silence: [check it in System > Sound](page:vgs.sound)", action: "check" };
        return { tone: "warning", text: "Not heard", hint: "Jarvis did not hear Hey Jarvis: try again closer or in a quieter room", action: "check" };
    }
    // A changed device asks for the check again, and says why.
    if (check.kind === "again") return { tone: "info", text: "Check again",
        hint: "Jarvis now hears another microphone: press Check microphone, then say Hey Jarvis", action: "check" };
    return { tone: "info", text: "Not checked", hint: "Press Check microphone, then say Hey Jarvis", action: "check" };
}

// The console follows the engine's required steps. A microphone check
// overlays a completed voice step, even when the check itself fails.
function consoleStep(values, problems) {
    for (var key of ["setupHome", "setupVoice", "setupModel"]) {
        var row = problems.find(function (item) { return item.key === key; });
        if (row === undefined || row.checking) continue;
        var value = values[key];
        if (key === "setupHome" && value && value.available === false) continue;
        // A running microphone check publishes info without an action.
        // The daemon also publishes info while loading a required voice.
        if (key === "setupVoice" && value && (value.action === "check" || value.tone === "info"
                && value.text !== LOADING.text && value.text !== SETTING_UP.text)) continue;
        if (value && value.action === "tools")
            return problems.find(function (item) { return item.key.startsWith("tool:"); }) || row;
        return row;
    }
    return null;
}

// The sentence that says how to talk to Jarvis now, for HOLD_TO_TALK and
// TALK, its key as people read it, or null while no key is set:
// the one sentence the Voice step, the bar and the console say it with.
function talkHint(holdToTalk, talk) {
    if (talk === null) return "Set the [Talk key](page:vgs.jarvis/Settings/Keys) in the Keys section";
    if (Commons.PageReference.parse(talk).page !== "") return talk;
    return holdToTalk ? "Hold " + talk + " while you speak" : "Press " + talk + " to talk, then press again to close the call";
}

// Each cause a failed local voice setup records (setup-local
// local-setup-failed.json), by what the user does next: the Voice step's
// hint, which links the log that holds the cause.
var LOCAL_FAILURES = {
    busy: "The local voice was in use, so the new model did not install",
    download: "The download stopped: check your network, then try again",
    disk: "The disk is full: free some space, then try again",
    probe: "The voice did not pass its test on this computer: choose a model that runs on any computer",
    unavailable: "This model needs an NVIDIA graphics card: choose a model that runs on any computer",
    refused: "This model is no longer offered: choose another model",
    cancelled: "The setup was cancelled: set it up again when you are ready",
    other: "The setup stopped before it finished: try again"
};
// The causes a failed in-place update words apart from a setup's
// (setup-local local-update-failed.json): an update the user did not
// start, which can also stop at its time limit.
var UPDATE_FAILURES = {
    cancelled: "The update was interrupted",
    timeout: "The update took too long, so Jarvis stopped it",
    other: "The update stopped before it finished"
};
var LOCAL_SETUP_INFO = "Setup downloads voice models that run on this computer, so your speech stays here.";
var UPDATE_FAILED = "Local voice update failed";

// The Voice step as the page shows it, from VALUE, the step readiness,
// voiceCheck and setupValue made, and FACTS: `provider` (voiceProvider),
// `voice`, that provider as AccountProviders.cloudVoice gives it, null for
// Local, `causes`, the daemon's last setup causes, `talk` (talkHint), `keys`, how
// many keys of the provider are stored, `size`, the download size of the
// local voice setup-local picks or "", `updating`, whether the Service
// updates the local voice now, and `failure`, the last failed local setup of
// the tier the user wants (localFailure), else the failed update
// (localUpdateFailure), else null. A done step names
// the voice and how to talk; a cloud voice without its key names the key and
// offers Add API key; a voice that hears on this computer whose wanted tier's
// setup failed names that tier and why, and offers Set up local voice, also
// while the tier before it still serves; local voice not set up names the
// download and offers the same, with a cloud voice as the other path.
function voiceStep(value, facts) {
    var voice = facts.voice;
    var failed = facts.failure !== null && hearsLocally(facts.provider);
    if (facts.updating === true && hearsLocally(facts.provider)) return UPDATING_VOICE;
    if (value.tone === "ok" && value.text === "Done" && !failed) return { tone: "ok", text: voice === null ? "Local voice" : voice.product, hint: facts.talk };
    var has = function (cause) { return facts.causes.indexOf(cause) !== -1; };
    // Only a cloud voice takes a key, so only its key causes name one.
    if (voice !== null && has("speech=live-key-refused"))
        return { tone: "warning", text: KEY_REFUSED, hint: voice.product + " refused your " + voice.company + " key: add a new one", action: "key" };
    if (voice !== null && (has("speech=live-key-required") || has("speech=live-account-unselected")))
        return facts.keys > 0 ? { tone: "warning", text: "No key chosen", hint: "Choose your " + voice.company + " key in [API key](page:vgs.jarvis/Settings/voiceAccount), or add one", action: "key" }
            : { tone: "warning", text: "No " + voice.company + " key", hint: voice.product + " needs your " + voice.company + " key", action: "key" };
    // A step another action mends, such as a missing tool, keeps it.
    if (failed && (value.action === "setup" || value.tone === "ok" || facts.failure.update === true && value.tone === "info")) {
        if (facts.failure.update === true) {
            var cause = facts.failure.cause;
            var detail = Object.prototype.hasOwnProperty.call(UPDATE_FAILURES, cause) ? UPDATE_FAILURES[cause]
                : Object.prototype.hasOwnProperty.call(LOCAL_FAILURES, cause) ? LOCAL_FAILURES[cause] : LOCAL_FAILURES.other;
            var hint = facts.failure.log === undefined ? detail : detail + ". " + Commons.PageReference.fileReference("Open the setup log", facts.failure.log) + ".";
            return { tone: "warning", text: UPDATE_FAILED, action: "setup", info: LOCAL_SETUP_INFO, hint: hint };
        }
        var reason = Object.prototype.hasOwnProperty.call(LOCAL_FAILURES, facts.failure.cause) ? LOCAL_FAILURES[facts.failure.cause] : LOCAL_FAILURES.other;
        return { tone: "warning", text: facts.failure.text, action: "setup", info: LOCAL_SETUP_INFO,
            hint: reason + ". " + Commons.PageReference.fileReference("Open the setup log", facts.failure.log) + "." };
    }
    if (value.action !== "setup" || value.tone === "ok") return value;
    if (has("speech=local-not-set-up"))
        return { tone: "warning", text: "Not set up", action: "setup", info: LOCAL_SETUP_INFO,
            hint: "Downloads the local voice" + (facts.size === "" ? "" : ", about " + facts.size) + ". Or [use a cloud voice](page:vgs.jarvis/Settings/voiceProvider)." };
    return value;
}

// The last failed local voice setup in READING, setup-local's status
// answer, as { cause, log, text }, while it set up WANTED, the tier the
// Local voice model setting asks for, and READY, the tier ready (null for
// none), is another; else null. A setup of a tier the user has since left,
// or one a later run set up, is no step.
function localFailure(reading, wanted, ready) {
    if (reading === null || typeof reading !== "object" || typeof reading.failure !== "object" || reading.failure === null) return null;
    var failure = reading.failure;
    if (typeof failure.cause !== "string" || typeof failure.log !== "string" || typeof failure.text !== "string") return null;
    if (failure.tier !== wanted || ready === wanted) return null;
    return { cause: failure.cause, log: failure.log, text: failure.text };
}

// The Service's in-place update of the ready local voice (Service.localUpdate)
// as one tagged value: `idle`; `waiting` for the sidecar's release;
// `running`; `checking`, until the status read after its run; `done`; or
// `timed-out`, when no release came. Each but `idle` carries `key`, the
// package lists' key (setup-local status `update`) it was asked for, and an
// ended run the `cause` and `log` its keyed line named (localUpdateLine).
var UPDATE_IDLE = { kind: "idle" };

// The update state after STATE once READING, setup-local's status answer,
// has settled, while SETUP tells whether a setup window run is running: a
// checked run is done; a done or timed-out attempt ends once the reading asks
// for other package lists or none, so each change of them gets one attempt;
// an idle state asks for the release when the reading asks for an update and
// no setup window runs. STATE itself when nothing changes.
function localUpdateAfterRead(state, reading, setup) {
    var key = reading !== null && typeof reading === "object" && typeof reading.update === "string" ? reading.update : null;
    var next = state.kind === "checking" ? Object.assign({}, state, { kind: "done" }) : state;
    if ((next.kind === "done" || next.kind === "timed-out") && next.key !== key) next = UPDATE_IDLE;
    if (next.kind === "idle" && key !== null && !setup) return { kind: "waiting", key: key };
    return next;
}

// The cause and log LINE, a line of setup-local update's stderr, names as
// `jarvis-setup: update-failed=<cause>[ log=<path>]`, else null. A cause
// the Voice step does not word reads as `other`.
function localUpdateLine(line) {
    var match = /^jarvis-setup: update-failed=([a-z]+)(?: log=(.+))?$/.exec(line);
    if (match === null) return null;
    var cause = Object.prototype.hasOwnProperty.call(UPDATE_FAILURES, match[1])
        || Object.prototype.hasOwnProperty.call(LOCAL_FAILURES, match[1]) ? match[1] : "other";
    return match[2] === undefined ? { cause: cause } : { cause: cause, log: match[2] };
}

// The failed update of the local voice the Voice step words, as { cause,
// log, text, update }, from READING, setup-local's status answer, and
// STATE, the Service's update: the record the reading carries, else an
// attempt that ended while the package lists it was for still ask for an
// update, else null. A ready reading has none.
function localUpdateFailure(reading, state) {
    if (reading === null || typeof reading !== "object" || reading.tone === "ok") return null;
    var record = reading.updateFailure;
    if (record !== null && typeof record === "object" && typeof record.cause === "string" && typeof record.log === "string")
        return { cause: record.cause, log: record.log, text: UPDATE_FAILED, update: true };
    if (typeof reading.update !== "string" || reading.update !== state.key) return null;
    if (state.kind === "timed-out") return { cause: "busy", text: UPDATE_FAILED, update: true };
    if (state.kind !== "done") return null;
    var failure = { cause: state.cause === undefined ? "other" : state.cause, text: UPDATE_FAILED, update: true };
    if (state.log !== undefined) failure.log = state.log;
    return failure;
}

// Whether the user's choice on the Jarvis page of AFTER as the Voice
// provider, in place of BEFORE, starts the local voice's download: a voice
// that hears on this computer in place of one that does not, while
// READING, LocalTier's last read, has no tier ready.
function localVoiceChosen(before, after, reading) {
    return reading !== null && reading.ready === null && hearsLocally(after) && !hearsLocally(before);
}

// The one step the user's choice on the Jarvis page of AFTER as the Voice
// provider, in place of BEFORE, starts: "key-editor", the Providers and
// keys editor for that provider, for a cloud voice with none of its keys
// among KEYS (the account reader's voice keys, undefined before its first
// read, which starts nothing), VOICE being AFTER as
// AccountProviders.cloudVoice gives it, null for Local, else "setup-local"
// when localVoiceChosen holds over READING, else null. One choice starts
// one step: ElevenLabs with no tier ready and no key opens the editor, and
// the local download then stands as the Voice step's action.
function providerWindow(before, after, reading, keys, voice) {
    if (voice !== null && keys !== undefined && voiceKeys(keys, voice).length === 0) return "key-editor";
    return localVoiceChosen(before, after, reading) ? "setup-local" : null;
}
var CHECKING = { tone: "info", text: "Checking", action: false };
var LOADING = { tone: "info", text: "Loading", action: false };
// The local voice while a setup replaces its model: the daemon closed the
// sidecar for it (ChainedEngine.localSetup) and starts it once the setup
// window closes.
var SETTING_UP = { tone: "info", text: "Setting up", action: false };
// The Voice step while the Service updates the local voice in place. The
// step declares named actions alone, so the value carries none: the
// manifest judge refuses a boolean on it.
var UPDATING_VOICE = { tone: "info", text: "Updating local voice" };
// The Voice step's word while the cloud voice's provider refused its key,
// which the bar widget tells from the step (WidgetView.unconfiguredText).
var KEY_REFUSED = "Key refused";
// The summary declares no action, so its value carries none: the manifest
// judge refuses an action key on an entry without one.
var CHECKING_SUMMARY = { tone: "info", text: "Checking" };
var LOADING_SUMMARY = { tone: "info", text: "Loading" };
// A hint of one sentence ends with no full stop, and each sentence of a
// longer one ends with one (docs/architecture/design-system.md § Copy). TEXT, such a hint,
// as one sentence of a longer text or of a notice: ending with a full stop.
function sentence(text) {
    return /\.$/.test(text) ? text : text + ".";
}
// HINTS, each a hint of its own, as one hint: one as it is, several with a
// full stop after each sentence.
function joinedHint(hints) {
    return hints.length === 1 ? hints[0] : hints.map(sentence).join(" ");
}
var START_STOPPED = "Jarvis could not start. See [Jarvis settings](page:vgs.jarvis/Settings).";
var START_CAUSES = [
    [/^jarvis: hello=timeout$/, { kind: "hello-timeout", title: "Jarvis did not answer in time", detail: "Jarvis could not finish starting.", action: START_STOPPED }],
    [/^jarvis: node=[^ ]+ need=22$/, { kind: "node-too-old", title: "Jarvis needs Node 22 or later", detail: "The installed Node version cannot run Jarvis.", action: "Update Node to version 22 or later" }],
    [/^jarvis: daemon=exit code=78 status=/, { kind: "node-too-old", title: "Jarvis needs Node 22 or later", detail: "The installed Node version cannot run Jarvis.", action: "Update Node to version 22 or later" }],
    // jarvisd exits 78 when it cannot read or save mute.json or
    // voice-mute.json, so the press that changed it did not take.
    [/^jarvis: voice-mute=/, { kind: "mute-not-saved", title: "Jarvis voice mute not saved", detail: "Jarvis could not read or save its voice mute setting.", action: "The voice mute setting was not kept. " + sentence(START_STOPPED) }],
    [/^jarvis: daemon=(exit|ended)/, { kind: "daemon-exit", title: "Jarvis daemon stopped", detail: "Jarvis stopped after a problem.", action: START_STOPPED }],
    [/^jarvis: protocol=/, { kind: "wire-defect", title: "Jarvis message error", detail: "Jarvis could not read a message from its service.", action: START_STOPPED }]
];
var DAEMON_EXIT = { kind: "daemon-exit", title: "Jarvis daemon stopped", detail: "Jarvis stopped after a problem.", action: START_STOPPED };
var RETRYING_START = "Jarvis is trying again by itself";

// The service's start refused by its own hello check, which a retry
// repeats: the cause and the refused value. KEY is the setting
// JarvisProtocol.refusedSetting names, "" for a refusal that names none,
// and LABEL its Settings field's label, "" for a setting with no field. A
// refusal with no key holds every setting's value, since none is named.
var SETTING_CAUSE = /^jarvis: setting=([A-Za-z][A-Za-z0-9]*) label=([^\[\]\x00-\x1f\x7f]{1,60})$/;
var SETTINGS_REFUSED = "jarvis: settings=refused";
function startRefusal(key, label, settings) {
    var named = key !== "" && SETTING_CAUSE.test("jarvis: setting=" + key + " label=" + label);
    return { cause: named ? "jarvis: setting=" + key + " label=" + label : SETTINGS_REFUSED,
        key: key, value: JSON.stringify(key === "" ? settings : settings[key]) };
}
// Whether REFUSAL, startRefusal's record, still holds for SETTINGS: its
// setting, or with no key every setting, keeps the refused value.
function refusalHolds(refusal, settings) {
    return JSON.stringify(refusal.key === "" ? settings : settings[refusal.key]) === refusal.value;
}
var SETTINGS_WORDS = { kind: "settings-refused", title: "Jarvis settings not usable", detail: "Jarvis cannot start with its saved settings.",
    action: "Check [Jarvis settings](page:vgs.jarvis/Settings). Jarvis starts again when you change them." };

function startCause(cause) {
    var setting = SETTING_CAUSE.exec(cause);
    if (setting !== null)
        return { kind: "setting-refused", title: "Jarvis setting not usable", lines: ["Jarvis cannot start with its " + setting[2] + " setting."],
            action: "Change [" + setting[2] + "](page:vgs.jarvis/Settings/" + setting[1] + "). Jarvis starts again when you change it." };
    if (cause === SETTINGS_REFUSED)
        return { kind: SETTINGS_WORDS.kind, title: SETTINGS_WORDS.title, action: SETTINGS_WORDS.action, lines: [SETTINGS_WORDS.detail] };
    for (var i = 0; i < START_CAUSES.length; i++) {
        if (START_CAUSES[i][0].test(cause)) {
            var words = START_CAUSES[i][1];
            return { kind: words.kind, title: words.title, action: words.action, lines: [words.detail] };
        }
    }
    return { kind: DAEMON_EXIT.kind, title: DAEMON_EXIT.title, action: DAEMON_EXIT.action, lines: [DAEMON_EXIT.detail] };
}

// The `daemon` value after a failed start, RETRYING or stopped for good:
// the bar words it from its title and hint. Its detail line uses plain
// words; the service keeps the keyed cause in the log.
function startStatus(cause, retrying) {
    var problem = startCause(cause);
    return { tone: retrying ? "warning" : "danger", text: problem.title,
        hint: retrying ? RETRYING_START : problem.action, lines: problem.lines };
}

// The desktop notices after CAUSE stopped Jarvis for good, and after it
// refused a mute or a voice mute press: the cause's title and action,
// never its key.
function stoppedNotice(cause) {
    var problem = startCause(cause);
    return { title: problem.title, message: sentence(problem.action), tone: "danger", icon: "vgs-letter-j" };
}
function voiceMuteRefusedNotice(cause) {
    return { title: "Jarvis voice mute not saved", message: "Voice mute request could not be saved: " + startCause(cause).title + ".",
        tone: "danger", icon: "vgs-letter-j" };
}
// The installed voice stays verified. Reinstalling it cannot free memory.
var MEMORY = {
    "speech=local-memory-insufficient": { tone: "warning", text: "Not enough memory",
        hint: "Close other apps to free memory", action: false },
    "speech=local-memory-unavailable": { tone: "warning", text: "Memory check failed",
        hint: "Jarvis could not read the available memory", action: false }
};
// A required step once the daemon stopped: no check runs, none is offered.
var UNCHECKED = { tone: "warning", text: "Not checked", action: false,
    hint: "Jarvis stopped, so it could not check this. See [Jarvis settings](page:vgs.jarvis/Settings)." };
// The AI model step declares named actions, Add API key ("key") and Sign in
// ("signIn"), so its value names the one that applies or carries no
// action: the manifest judge refuses a boolean on it. A Pi below its floor
// offers neither: its own row on Settings updates it.
function noAction(value) {
    var out = Object.assign({}, value);
    delete out.action;
    return out;
}
var SIGNED_OUT_HINT = "Sign in to your Claude Code or Codex account, then [choose it under AI model](page:vgs.jarvis/Settings)";

// Account discovery supplies typed states even before it offers a model:
// present while an app is signed in, signed-out while an app Sign in serves
// is found signed out (the account list's signIn), else absent. A found CLI
// folder alone does not establish that its app is signed in.
function accountAccess(accounts) {
    if (accounts.some(function (account) {
        return account.source === "cli" && ["signed-in", "verified", "verifying"].indexOf(account.state) !== -1;
    })) return { kind: "present" };
    return { kind: accounts.some(function (account) { return account.signIn === true; }) ? "signed-out" : "absent" };
}

// The model row keeps Sign in for a signed-out cause. Otherwise it offers
// a step only after both readers find no key or signed-in app: Sign in
// while an app is found signed out, else Add API key. Missing reader output
// stays checking, without an action.
function modelStep(value, keys, access) {
    if (value.action !== "key") return value;
    var absent = keys !== undefined && keys.every(function (key) { return key.value === "absent"; });
    if (absent && access.kind === "absent") return value;
    if (absent && access.kind === "signed-out") return Object.assign({}, value, { hint: SIGNED_OUT_HINT, action: "signIn" });
    return noAction(value);
}

// The AI model step once done, VALUE, names the account Jarvis asks, its
// label among CHOICES, the `brains` offers, for BRAIN, the setting; a step
// not done, or an account no offer names, is VALUE as it is.
function modelDone(value, choices, brain) {
    if (value.tone !== "ok" || !Array.isArray(choices)) return value;
    var chosen = choices.find(function (choice) { return choice.value === brain; });
    return chosen === undefined ? value : Object.assign({}, value, { text: chosen.label });
}

// The summary and required step values for ANSWER: { kind: "checking" }
// while the daemon has not answered, { kind: "stopped" } once it stopped
// for good, { kind: "problem", cause } after a failed start, or
// { kind: "answered", causes } from its status, as { setup, setupHome,
// setupVoice, setupModel }. COPY is Jarvis main's name while role reads
// "satellite", else null or absent (copyOf). No value holds a keyed cause:
// the service log keeps it.
function readiness(answer, home, repair, copy) {
    if (copy === undefined) copy = null;
    switch (answer.kind) {
    case "checking":
        return { setup: CHECKING_SUMMARY, setupHome: HOME_UNCHECKED, setupVoice: CHECKING, setupModel: noAction(CHECKING) };
    case "stopped":
        return { setup: { tone: "danger", text: "Not ready", hint: START_STOPPED },
            setupHome: HOME_UNCHECKED, setupVoice: UNCHECKED, setupModel: noAction(UNCHECKED) };
    case "problem":
        var problem = startCause(answer.cause);
        return { setup: { tone: "danger", text: problem.title, hint: answer.action || problem.action },
            setupHome: HOME_UNCHECKED, setupVoice: UNCHECKED, setupModel: noAction(UNCHECKED) };
    case "answered":
        // The summary says only its state and hint: each step words its own
        // causes, and a caution's hint is its words.
        // A home text over its budget, or a voice rules file Jarvis did not
        // load, holds no step (homeCaution).
        var causes = answer.causes.filter(function (cause) { return !homeCaution(cause); });
        var blocking = causes.filter(function (cause) { return !Object.prototype.hasOwnProperty.call(CAUTION, cause); });
        var out = { setup: causes.length === 0 ? { tone: "ok", text: "Ready" }
                : blocking.length === 0 ? { tone: "ok", text: "Ready", hint: joinedHint(causes.map(function (cause) { return CAUTION[cause]; })) }
                    : { tone: "warning", text: "Not ready" },
            setupHome: homeDone(answer.causes, home, copy), setupVoice: DONE, setupModel: noAction(DONE) };
        var open = [];
        blocking.forEach(function (cause) {
            var step = cause.slice(0, cause.indexOf("="));
            if (!Object.prototype.hasOwnProperty.call(REQUIRED, step)) throw new Error("jarvis-setup: cause=" + cause + " names no step");
            var name = STEP_NAMES[REQUIRED[step]];
            if (open.indexOf(name) === -1) open.push(name);
            if (REQUIRED[step] === "setupHome") {
                out.setupHome = homeStep(cause, home, repair, copy);
                return;
            }
            // ElevenLabs's voices are being read: the voice is chosen once
            // they answer.
            if (cause === "speech=local-loading" || cause === "speech=dictation-starting" || cause === "speech=elevenlabs-voices-reading"
                    || cause === "speech=local-setting-up") {
                out.setupVoice = cause === "speech=local-setting-up" ? SETTING_UP : LOADING;
                if (blocking.length === 1) out.setup = LOADING_SUMMARY;
                return;
            }
            if (Object.prototype.hasOwnProperty.call(MEMORY, cause)) {
                out.setupVoice = MEMORY[cause];
                return;
            }
            if (Object.prototype.hasOwnProperty.call(DICTATION, cause)) {
                out.setupVoice = DICTATION[cause];
                return;
            }
            var hint = Object.prototype.hasOwnProperty.call(TODO, cause) ? TODO[cause] : STEP_TODO[step];
            var action = step === "brain" ? (cause === "brain=signed-out" ? "signIn" : "key") : setupActs(cause);
            var text = cause === "speech=local-ready-timeout" ? TIMED_OUT : TO_DO;
            out[REQUIRED[step]] = hint === undefined ? { tone: "warning", text: text, action: action }
                : { tone: "warning", text: text, hint: hint, action: action };
            if (cause === "brain=pi-update") out[REQUIRED[step]] = noAction(out[REQUIRED[step]]);
        });
        if (out.setup.tone === "warning") out.setup.hint = "Complete " + open.join(" and ");
        return out;
    }
    throw new Error("jarvis-setup: answer=" + JSON.stringify(answer.kind) + " unexpected");
}

// The Copilot Memory row for ACCOUNTS, the account list's items: shown
// while a GitHub Copilot account is found signed in or unchecked. GitHub
// keeps Copilot Memory in the account, where only the user can turn it off
// and Jarvis cannot read it, so the row states where it is kept; its
// entry's hint and link say where to turn it off (D075).
function copilotMemory(accounts) {
    return accounts.some(function (account) { return account.provider === "copilot" && account.value === "present"; })
        ? { tone: "info", text: "Kept by GitHub" } : { hidden: true };
}

// The provider a Voice provider stored as "auto" before VGS-1953 becomes,
// the migration the service runs on its first read of SETTINGS (D107):
// The Voice key choices from KEYS, the account reader's stored cloud voice
// keys, for VOICE, the selected voice as AccountProviders.cloudVoice gives
// it: the keys of its provider, none for Local, which takes no key.
function voiceKeys(keys, voice) {
    return keys.filter(function (key) { return voice !== null && key.provider === voice.provider; })
        .map(function (key) { return { value: key.value, label: key.label }; });
}

// The key Jarvis writes for the user from KEYS, or null to write none, for
// VOICE (voiceKeys) and NAMED, the key the Voice key setting names:
// while a cloud voice is chosen, its sole stored key, while the Voice key
// setting names none or a stored key of another cloud voice, as after a
// change of Voice provider; and "" for such a key of another voice while
// the chosen voice has no sole key, so the field reads Choose a key, never
// an unavailable key. Under Local, which shows no Voice key, nothing is
// written, so a Gemini key chosen before survives a visit to Local; a
// named key that is not stored, such as a locked one, stays too.
function voiceChoice(keys, voice, named) {
    if (voice === null) return null;
    var offered = voiceKeys(keys, voice);
    var other = named !== "" && keys.some(function (key) { return key.value === named && key.provider !== voice.provider; });
    if (offered.length === 1 && (named === "" || other)) return offered[0].value;
    return other ? "" : null;
}

// The Cloned voice setup row (the manifest's clonedVoiceSetup) for VALUE,
// `setup-local clone status`'s answer, or the reader's own failure value
// with `action: true`. PROVIDER is the voice the daemon runs
// (voiceProvider), SELECTED the Local voice model the user chose with Auto
// resolved (LocalTier.wantedTier, "" before its first reading) and READY
// the model setup-local left ready (LocalTier.readyTier, null for none).
// The cloned voice speaks only through the local voice on the Large model,
// which needs an NVIDIA graphics card (VGS-1384), never through a cloud
// voice, ElevenLabs included: while either is missing, Set up is withheld
// with the reason. The row reads the choice, not the clone probe's own
// `tierReady` alone: a chosen Large that is not ready yet (by either
// reader) says so and offers Set up local voice, the step that readies it,
// beside the row; only another chosen model reads Needs the Large model
// (owner, VGS-2735). Remove recording stays offered whatever the voice.
// `recording` and `tierReady` are setup-local's, for this row only; a
// failed read has neither. The row words its state: a failed read's keyed
// line stays off it. It is an optional step, as Browser and Input
// are: any state but ready reads info.
var CLONE_WITHHELD = {
    provider: { text: "Needs the Local voice", hint: "The cloned voice speaks only through Local in [Provider](page:vgs.jarvis/Settings/voiceProvider)" },
    tier: { text: "Needs the Large model", hint: "The cloned voice needs the Large model in [Local voice model](page:vgs.jarvis/Settings/localTier), and the Large model runs only on an NVIDIA graphics card" },
    notReady: { text: "Large model not ready", hint: "The Large model is chosen in [Local voice model](page:vgs.jarvis/Settings/localTier) but is not set up yet. Set up local voice gets it ready.", aside: true },
    // Before the Local voice model's first reading no model is named.
    unread: { text: "Checking the local voice model" }
};
// The hint of a ready row: what the recording gives now. The declared hint
// says how to set the step up, which a done step no longer asks.
var CLONE_READY_HINT = "Jarvis speaks in this voice while Cloned voice is on";
function cloneReason(value, provider, selected, ready) {
    if (provider !== "local") return CLONE_WITHHELD.provider;
    if (selected === "") return value.tierReady === false ? CLONE_WITHHELD.unread : null;
    if (selected !== "large") return CLONE_WITHHELD.tier;
    return value.tierReady === false || ready !== "large" ? CLONE_WITHHELD.notReady : null;
}
function clonedVoiceStep(value, provider, selected, ready) {
    var action = value.action === true ? "setup" : value.action;
    var reason = cloneReason(value, provider, selected, ready);
    // A recording stays ready under another voice, and the row keeps its
    // reading; a model reason words the row whatever the recording.
    var reading = reason === null || reason === CLONE_WITHHELD.provider && action === "remove";
    var row = reading ? { tone: value.tone === "ok" ? "ok" : "info", text: value.text } : { tone: "info", text: reason.text };
    // A row of named actions offers none by leaving `action` out.
    if ((reason === null || action === "remove") && typeof action === "string") row.action = action;
    if (reason !== null) {
        if (reason.hint !== undefined) row.hint = reason.hint;
        if (reason.aside === true) row.aside = true;
        if (row.hint !== undefined && row.action === undefined && row.aside !== true) row.available = false;
    } else if (value.hint !== undefined) row.hint = value.hint;
    else if (row.tone === "ok") row.hint = CLONE_READY_HINT;
    return row;
}

// The ElevenLabs voices row (the manifest's elevenLabs) from FACTS:
// `provider`, the voice the daemon runs (voiceProvider); `keys`, the
// account reader's stored cloud voice keys, undefined before its answer;
// `account`, the Voice key setting; `answer`, the daemon's setup answer
// (readiness's ANSWER); `voices`, how many voices the daemon offers. No row
// under another voice. With no ElevenLabs key chosen, or a chosen key no
// longer stored, the row states that, and its declared hint says where to
// get, store and choose a key (D075). With one, it follows the
// key's voice list: offered, failed (the Voice step's cause), being read,
// or waiting while another cause holds the Voice step. Only the hints
// that send the user to ElevenLabs API keys name it, the declared one and
// the failed read's, so the row's link draws in those two states alone.
var ELEVENLABS_READY = "Set a voice in [Voice settings](page:vgs.jarvis/Settings/voice)";
var ELEVENLABS_READING = "Jarvis is reading the voices of your ElevenLabs key";
var ELEVENLABS_WAITING = "Jarvis reads the voices of your ElevenLabs key once voice setup is done";
function elevenLabsStep(facts) {
    if (facts.provider !== "elevenlabs") return { hidden: true };
    var named = facts.account;
    var chosen = named !== "" && (facts.keys === undefined
        || facts.keys.some(function (key) { return key.provider === "elevenlabs" && key.value === named; }));
    if (!chosen) return { tone: "info", text: named === "" ? "No key chosen" : "Key not stored" };
    if (facts.voices > 0) return { tone: "ok", text: facts.voices === 1 ? "1 voice" : facts.voices + " voices", hint: ELEVENLABS_READY };
    var causes = facts.answer.kind === "answered" ? facts.answer.causes : [];
    if (causes.indexOf("speech=elevenlabs-voice") !== -1) return { tone: "warning", text: "Could not read voices", hint: ELEVENLABS_UNREAD };
    if (facts.answer.kind === "checking" || causes.indexOf("speech=elevenlabs-voices-reading") !== -1)
        return { tone: "info", text: "Reading voices", hint: ELEVENLABS_READING };
    return { tone: "info", text: "Waiting for setup", hint: ELEVENLABS_WAITING };
}

// The voiceRoute reading on Details for SETTING, the Voice provider the
// user chose, and VOICE, that provider as AccountProviders.cloudVoice gives
// it, null for Local: the voice's name, then what leaves the computer, to
// whom, and with which key.
var VOICE_ROUTES = {
    local: "Local keeps your voice and the replies on this computer, and answers fastest",
    realtime: "OpenAI Realtime sends your voice and the replies Jarvis lets out to OpenAI, with your OpenAI key",
    gemini: "Gemini Live sends your voice and the replies Jarvis lets out to Google, with your Gemini key",
    elevenlabs: "ElevenLabs keeps your voice on this computer and sends the replies Jarvis lets out to ElevenLabs, with your ElevenLabs key"
};
function voiceRoute(setting, voice) {
    if (!Object.prototype.hasOwnProperty.call(VOICE_ROUTES, setting)) throw new Error("jarvis-setup: voice-provider=" + setting);
    return { tone: "info", text: voice === null ? "Local" : voice.product, hint: VOICE_ROUTES[setting] };
}

// The Skydive setup row for VALUE, `setup-local screen status`'s answer, and
// ON, the Skydive setting: while it is off nothing is left to set up.
function skydiveStep(value, on) {
    return on ? value : { tone: "info", text: "Off", action: false };
}

// Both Details readings come from Audio's judgment of the current call.
// In particular, a check in progress never promises simultaneous capture.
function echoCancellation(provider, reading, holdToTalk) {
    var closed = { tone: "info", text: "Microphone closes during replies",
        hint: "Use Stop, or hold Talk with Hold to talk on" };
    if (hearsLocally(provider)) return { route: closed, cancellation: { tone: "info", text: "Off",
        hint: "Only OpenAI Realtime and Gemini Live use echo cancellation" } };
    if (holdToTalk) return {
        route: { tone: "info", text: closed.text, hint: "Hold Talk to interrupt a reply" },
        cancellation: { tone: "info", text: "Off", hint: "Turn off [Hold to talk](page:vgs.jarvis/Settings/holdToTalk) to use echo cancellation" }
    };
    if (reading === null || reading.state === "idle") return {
        route: { tone: "info", text: "No call" },
        cancellation: { tone: "info", text: "Starts when you talk" }
    };
    switch (reading.state) {
    case "pending":
        return { route: { tone: "info", text: "Checking devices" },
            cancellation: { tone: "info", text: "Starting" } };
    case "active":
        return { route: { tone: "ok", text: "Microphone stays open during replies",
            hint: "Speak to interrupt a reply" },
            cancellation: { tone: "ok", text: "Active" } };
    case "unavailable":
        return { route: closed, cancellation: { tone: "warning", text: "Unavailable",
            hint: reading.reason === "targets-missing"
                ? "Choose a physical microphone and speaker"
                : reading.reason === "targets-changed" ? "The microphone or speaker changed during the reply"
                : "Check your microphone and speaker, then start a new call" } };
    default:
        throw new Error("jarvis-setup: echo-cancel=" + reading.state);
    }
}

function interruptionNotice(provider, reading, holdToTalk) {
    var local = hearsLocally(provider);
    if (!local && (holdToTalk || reading === null || reading.state !== "unavailable")) return null;
    var step = local ? "[Use Realtime or Gemini](page:vgs.jarvis/Settings/voiceProvider)"
        : "[Check echo cancellation](page:vgs.jarvis/Details/echoCancel)";
    return { title: "Jarvis Voice", message: "Microphone closes during replies. " + step + ".",
        icon: "vgs-letter-j", tone: local ? "info" : "warning", transient: true, wait: false };
}

var FLEET_WATCH = {
    running: { tone: "ok", text: "Watch running" },
    stopped: { tone: "warning", text: "Watch stopped", action: "repairWatch" },
    absent: { tone: "warning", text: "Watch not installed", action: "repairWatch" },
    unavailable: { tone: "warning", text: "Cannot check watch", action: "repairWatch" }
};
// The package's read-back determines whether the watch applies. Homes
// without a satellite role keep the mail tool's setup route.
function fleetStep(home, tool, watch) {
    if (home === null) return { hidden: true };
    if (watch === "role-unread") return { tone: "warning", text: "Cannot confirm this computer's role" };
    if (watch !== null && watch !== undefined) {
        if (!Object.prototype.hasOwnProperty.call(FLEET_WATCH, watch))
            throw new Error("jarvis-setup: fleet-watch=" + watch);
        return FLEET_WATCH[watch];
    }
    if (tool !== null) return DONE;
    return { tone: "info", text: "Optional", action: true };
}
// The Agent fleet row (the manifest's setupFleet) from VALUE, the reading
// fleetStep or a failed check (checkFailure) gave, beside the Home folder
// step: HOME_READY true while that step reads Done, before its drift
// reading. Until then the row links that step, which owns the setup route;
// a Done home without the mail tool offers the same route as that step
// (homeSetupRoute, by MAIN), under the same label. The core withholds it
// behind the requirement notice while one of its tools is missing.
var FLEET_HOME_FIRST = "Set up this home folder first in [Home folder](page:vgs.jarvis/Settings/setupHome)";
function fleetRoute(value, homeReady, main) {
    if (value.action === "repairWatch") return value;
    if (value.hidden === true || value.action !== true) return noAction(value);
    if (!homeReady) return { tone: "info", text: "Needs a Jarvis home", available: false, hint: FLEET_HOME_FIRST };
    return Object.assign({}, value, { action: homeSetupRoute(main) });
}

// The Jarvis session row (the manifest's sessionStart): what the Jarvis
// package's session command answers, in the page's words. Each sentence is
// the owner's (VGS-1439, 2026-10-12; the no-home one, which links the Home
// folder field as the Instructions row does and leaves that row's badge the
// one place the Home group says no folder is chosen, VGS-1785).
var SESSION_BOOT = "When VGS starts after you sign in, a terminal starts Jarvis in your selected home folder";
// Each block of session-control.js, by its row: { text, hint, action },
// `action` the row's action, absent where the hint's link is the way on.
// A home kendex installed lacks its session program until Repair restores
// it. A folder kendex never set up as a Jarvis home has none, so the row
// links the Home folder step, whose Set up makes it one; until then the
// session is a choice not made. A command that ran outside its contract
// reads again on Retry. A way to the program Jarvis cannot follow is the
// Home folder's to fix.
var SESSION_BLOCKS = {
    "no-account": { text: "Optional", hint: "Start asks which signed-in app Jarvis runs in, once, the first time", action: "start" },
    "not-app": { text: "Optional", hint: "No session can start with an API key or a local model: Start asks for a signed-in app", action: "start" },
    "no-home": { text: "Optional", hint: "No session can start until [Home folder](page:vgs.jarvis/Settings/home) sets a folder" },
    "package": { text: "Cannot start", hint: "This home folder's Jarvis package has no session program. Repair restores it with kendex.", action: "repair" },
    "not-set-up": { text: "Optional", hint: "Set up this home folder first in [Home folder](page:vgs.jarvis/Settings/setupHome)" },
    "unread": { text: "Cannot start", hint: "The Jarvis session program did not answer as expected. Try again.", action: "retry" },
    "home-link": { text: "Cannot start", hint: HOME_TODO["home=link"].hint },
    "home-kind": { text: "Cannot start", hint: HOME_STEP_TODO },
    "home-unreadable": { text: "Cannot start", hint: HOME_STEP_TODO }
};
// The blocks that wait only on a choice the user has not made yet, or that
// the home cannot offer: the session is optional (Start Jarvis at boot is
// off at first), so these read in the info tone while boot start is off;
// boot start on makes every block a warning to fix (sessionSummary).
var SESSION_CHOICES = ["no-account", "not-app", "no-home", "not-set-up"];
var SESSION_FAILED = "Jarvis did not start";
// PluginLogic STATUS_HINT_MAX, the longest hint a status row takes.
var SESSION_HINT_MAX = 200;
// The states of a session that lives, which a status read may find.
var SESSION_LIVE = ["running", "starting", "handing-over"];
function sessionLive(state) {
    return SESSION_LIVE.indexOf(state) !== -1;
}
// The package's state and reason, as "state reason", to the row. `detail`
// takes the package's own line, `names` the recorded session's home and
// account, `wanted` the row of the boot setting, and `action` names the
// manifest action the row offers.
var SESSION_ROWS = {
    // A record an earlier build's Off left: Start turns Jarvis on again.
    "off app-off": { tone: "info", text: "Off", hint: "Jarvis is off", action: "start" },
    "blocked app-off": { tone: "info", text: "Off", hint: "Jarvis is off", action: "start" },
    "stopped never-started": { wanted: true },
    "stopped stopped": { wanted: true },
    "stopped ended": { wanted: true },
    "starting launching": { tone: "info", text: "Starting", hint: "Jarvis is starting in your selected home folder" },
    "starting resuming": { tone: "info", text: "Resuming", hint: "Jarvis is resuming its work from before the restart" },
    "running new-no-record": { tone: "ok", text: "Running", hint: "Jarvis started a new session because none was saved", action: "stop" },
    "running new-history-gone": { tone: "ok", text: "Running", hint: "A new session continued your saved work because the saved conversation is unavailable", action: "stop" },
    "running new-selection-changed": { tone: "ok", text: "Running", hint: "A new session continued your saved work on the selected account", action: "stop" },
    "running resumed": { tone: "ok", text: "Running", names: true, action: "stop" },
    "running new-requested": { tone: "ok", text: "Running", names: true, action: "stop" },
    "running existing": { tone: "ok", text: "Running", names: true, action: "stop" },
    "handing-over succession": { tone: "info", text: "Handing over", hint: "Jarvis is moving its saved work to a new session" },
    "stopping stop-requested": { tone: "info", text: "Stopping", hint: "Jarvis is saving its state and stopping" },
    "blocked name-conflict": { tone: "warning", text: "Cannot start", hint: "Close the other session in the Jarvis terminal or choose its home folder" },
    "blocked record-unreadable": { tone: "warning", text: "Cannot start", hint: "Jarvis cannot read its saved session record" },
    "blocked sign-in-required": { tone: "warning", text: "Cannot start", detail: true },
    "blocked selection-conflict": { tone: "warning", text: "Cannot start", hint: "Jarvis found no account its app can start with" },
    "blocked tmux-missing": { tone: "warning", text: "Cannot start", hint: "No session can start without tmux: [install tmux](page:vgs.jarvis/Settings/tool:tmux)" },
    "blocked app-missing": { tone: "warning", text: "Cannot start", hint: "No session can start, because the app of the selected account is not installed" },
    "blocked trust-required": { tone: "warning", text: "Cannot start", detail: true, action: "retry" },
    "failed launch-failed": { tone: "danger", text: "Not started", detail: true, action: "retry" },
    "failed handover-failed": { tone: "danger", text: "Not started", detail: true, action: "retry" }
};
// The setting's two session choices; the first is what the unset value means.
var SESSION_MODES = [{ label: "Resume the last session", value: "resume" }, { label: "Start a new session", value: "new" }];
// The clock of ISO, an ISO 8601 time session-control.js accepted.
function sessionClock(iso) {
    return Commons.Timestamp.clock(Date.parse(iso));
}

// The model and start time the running session's row shows:
// { model, since } of RESULT, each null where the package gives none or no
// session lives, `since` as sessionClock writes it.
function sessionRunning(result) {
    var live = result !== null && result.kind === "answer" && sessionLive(result.state);
    return { model: live && result.model !== undefined ? result.model : null,
        since: live && result.since !== undefined ? sessionClock(result.since) : null };
}

// The row for RESULT, backend/session-control.js's answer, null before the
// first one and { kind: "failed" } where the helper gave none. WANTED is
// the Start Jarvis at boot setting, which words only a session that does
// not run: a live session reads as it is, whatever the setting. ROLE
// (role) shows the row only on Jarvis main: a satellite starts no session
// by itself and shows the Jarvis main row (jarvisMain) in its place, and
// while the role is unknown no Start is offered.
function sessionStart(wanted, result, role) {
    if (result === null || role !== "main") return { hidden: true };
    if (result.kind === "blocked") {
        if (!Object.prototype.hasOwnProperty.call(SESSION_BLOCKS, result.block)) throw new Error("jarvis-setup: session=" + result.block);
        var block = SESSION_BLOCKS[result.block];
        var blocked = { tone: !wanted && SESSION_CHOICES.indexOf(result.block) !== -1 ? "info" : "warning",
            text: wanted ? "Cannot start" : block.text, hint: block.hint };
        if (block.action !== undefined) blocked.action = block.action;
        else blocked.available = false;
        return blocked;
    }
    var failure = { tone: "danger", text: "Not started", hint: SESSION_FAILED, action: "retry" };
    if (result.kind !== "answer") return failure;
    var row = SESSION_ROWS[result.state + " " + result.reason];
    if (row === undefined) return failure;
    var value;
    if (row.wanted) value = wanted ? { tone: "info", text: "Starts at the next boot", hint: SESSION_BOOT, action: "start" }
        : { tone: "info", text: "Not started", hint: "Start Jarvis to continue your work", action: "start" };
    else {
        var hint = row.detail ? (result.detail !== "" ? result.detail : SESSION_FAILED)
            : row.names ? (result.names === null ? "" : "Jarvis runs in " + result.names.home + " with " + result.names.account) : row.hint;
        // The status judge takes a hint of 1 to SESSION_HINT_MAX
        // characters: a recorded session with no names, or with names too
        // long for one, reads by its row text alone.
        value = hint === "" || hint.length > SESSION_HINT_MAX ? { tone: row.tone, text: row.text } : { tone: row.tone, text: row.text, hint: hint };
        if (row.action !== undefined) value.action = row.action;
    }
    var running = sessionRunning(result);
    var lines = [];
    if (running.model !== null) lines.push("Model: " + running.model);
    if (running.since !== null) lines.push("Running since " + running.since);
    // The selection that failed its check, beside the session that stays.
    if (result.unapplied !== undefined) lines.push(SESSION_BLOCKS[result.unapplied].hint);
    if (lines.length > 0) value.lines = lines;
    return value;
}

// The Setup summary SETUP beside SESSION, the Jarvis session row
// (sessionStart). The session is optional, so it never makes Jarvis not
// ready, but a Ready summary names a session the user must fix, as one
// link to the row that holds the fix: the page gives one
// judgement.
var SESSION_FAULT = "[Jarvis session cannot start](page:vgs.jarvis/Settings/sessionStart)";
var SESSION_FAULTS = { warning: SESSION_FAULT, danger: SESSION_FAULT };
function sessionSummary(setup, session) {
    if (setup.tone !== "ok" || !Object.prototype.hasOwnProperty.call(SESSION_FAULTS, session.tone)) return setup;
    var fault = SESSION_FAULTS[session.tone];
    return Object.assign({}, setup, { hint: setup.hint === undefined ? fault : joinedHint([setup.hint, fault]) });
}

// The session choices the page offers: none while the setting is off or
// the computer is not Jarvis main (role), so the page draws no session
// field.
function sessionModes(wanted, role) {
    return wanted && role === "main" ? SESSION_MODES : [];
}

// This computer's role from REACH, the daemon's last `main-reach` reading
// (Satellite.js, JarvisProtocol.mainReach), null before one: "main",
// "satellite" while the Jarvis package names a main computer, or
// "unknown" while a satellite is possible but unconfirmed: before the
// first reading and while the package does not answer. A home that cannot
// hold a role is Jarvis main (ROLE_HELD_NOWHERE): no home, or a folder whose
// session program SessionCommand.place does not find or cannot reach, as
// session-control places it, so session-control can start nothing there
// either; or a package older than the satellite contract, which refuses
// status --main as well as main-host (Satellite.js read). The package's setting is the one
// owner of the role, and this the one judge of its reading: every row and
// gate of the service, the Jarvis main row among them, and every automatic
// session call SessionStart makes, takes it here.
var ROLE_HELD_NOWHERE = ["no-home", "not-set-up", "package", "home-link", "home-kind", "home-unreadable", "package-old"];
function role(reach) {
    if (reach === null || reach === undefined) return "unknown";
    if (reach.kind === "main" || reach.kind === "satellite") return reach.kind;
    if (reach.kind === "unavailable") {
        if (reach.cause === "package-unread") return "unknown";
        if (ROLE_HELD_NOWHERE.indexOf(reach.cause) !== -1) return "main";
    }
    throw new Error("jarvis-setup: main-reach=" + reach.kind + (reach.cause === undefined ? "" : " cause=" + reach.cause) + " unexpected");
}

// The name of the computer whose home this one copies, for REACH (role):
// Jarvis main's host on a satellite, else null, on Jarvis main and while
// the role is unread. A satellite whose setting names no host reads
// "Jarvis main".
function copyOf(reach) {
    if (role(reach) !== "satellite") return null;
    return reach.host === "" ? "Jarvis main" : reach.host;
}

// The Jarvis main row (the manifest's jarvisMain), the role step, for
// REACH. Jarvis main reads "This computer"; a satellite reads the main's
// name, whether the package last reached it and when it checked
// (sessionClock), beside the state. The role is set on both, so the step
// is done whatever the reach; the package's watch loop checks and sends
// again by itself. Change opens the main-host screen. A home that cannot
// hold a role reads as Jarvis main, as role judges it, with the Home
// folder step's way on; a package that did not answer says so, with
// Change to read it again. Before the first reading the row reads
// Checking.
var JARVIS_MAIN_HELD_NOWHERE = {
    "no-home": "Until a Jarvis home is set up here, this computer counts as Jarvis main",
    "not-set-up": "Until a Jarvis home is set up here, this computer counts as Jarvis main",
    "package-old": "The Jarvis package in your home folder is too old to keep another computer's name. Update it on the Jarvis package step.",
    "package": "The Jarvis package in your home folder has no session program. Repair it on the Home folder step.",
    "home-link": HOME_TODO["home=link"].hint,
    "home-kind": HOME_STEP_TODO,
    "home-unreadable": HOME_STEP_TODO
};
function jarvisMain(reach) {
    var judged = role(reach);
    if (reach === null || reach === undefined) return CHECKING;
    // A package that did not answer may answer the next read, which
    // Change's screen makes.
    if (judged === "unknown")
        return { tone: "warning", text: "Cannot read", action: true,
            hint: "The Jarvis package in your home folder did not say which computer runs Jarvis. Change reads it again." };
    if (judged === "main") {
        if (reach.kind === "main") return { tone: "ok", text: "This computer", action: true };
        // A folder with no home yet takes Change, whose screen names the
        // Home folder step's Set up; a home that cannot answer waits on
        // the Home folder step.
        var unset = reach.cause === "no-home" || reach.cause === "not-set-up";
        return unset ? { tone: "ok", text: "This computer", action: true, hint: JARVIS_MAIN_HELD_NOWHERE[reach.cause] }
            : { tone: "ok", text: "This computer", hint: JARVIS_MAIN_HELD_NOWHERE[reach.cause] };
    }
    if (reach.cause === "setting-invalid")
        return { tone: "warning", text: "Cannot read the main computer's name", action: true,
            hint: "The Jarvis package in your home folder holds a name it cannot read" };
    var checked = reach.checkedAt === null ? "" : " · checked " + sessionClock(reach.checkedAt);
    if (reach.reachable === true) return { tone: "ok", text: reach.host + ": reachable" + checked, action: true };
    if (reach.reachable === false) return { tone: "ok", text: reach.host + ": not reachable" + checked, action: true,
        hint: "Requests wait on this computer until " + reach.host + " answers" };
    return { tone: "ok", text: reach.host + ": not checked yet", action: true };
}

// The Local voice reading VALUE under a voice that hears the user
// elsewhere (localVoiceStep): that state, in the info tone while it is not
// ok, since that voice needs no local voice. Optional steps
// take their chip from the page (Steps.stepView), so they need no tone.
function optionalStep(value) {
    return value.tone === "ok" ? value : Object.assign({}, value, { tone: "info" });
}

// The Local voice row from VALUE, setup-local's reading, under PROVIDER,
// the voice the daemon runs (voiceProvider), beside VOICE, the Voice step's
// published value (voiceCheck). The row is a Details reading and offers no
// action: setting up the local voice is the Voice step's Set up local voice
// alone, or a change of the Local voice model setting (LocalTier.qml), so
// the reading's own offer, `action`, never reaches the row. While the Voice
// step offers that setup, whatever the voice, the row is a state of that
// step and never open; a reading that would offer setup, with no hint of
// its own, states why the step asks for it. Else, under a voice that hears
// the user on this computer, the row keeps its reading's tone, and under a
// voice that hears the user elsewhere it is optional, and its hint says the
// voice is not used: the declared hint links Local voice model, a field the
// page withholds under such a voice.
var LOCAL_VOICE_NEEDED = "The selected voice provider needs the local voice";
var LOCAL_VOICE_UNUSED = "Not used with the voice you chose in [Provider](page:vgs.jarvis/Settings/voiceProvider)";
function localVoiceStep(value, provider, voice) {
    var reading = noAction(value);
    delete reading.failure;
    delete reading.update;
    delete reading.updateFailure;
    if (voice.text === UPDATING_VOICE.text) reading = noAction(UPDATING_VOICE);
    if (voice.action === "setup") {
        if (value.tone === "ok") return reading;
        var row = { tone: "info", text: value.text };
        // A failed update the Service saw leaves the reading asking for one.
        if (voice.text === UPDATE_FAILED) row.text = UPDATE_FAILED;
        var lines = (value.lines || []).concat(value.action === true && value.hint === undefined ? [LOCAL_VOICE_NEEDED] : []);
        if (lines.length > 0) row.lines = lines;
        if (value.hint !== undefined) row.hint = value.hint;
        return row;
    }
    return hearsLocally(provider) ? reading : Object.assign(optionalStep(reading), { hint: LOCAL_VOICE_UNUSED });
}

// A receipt alone cannot offer a retry. A failed save must still affect
// the current Ollama selection or one of its backups.
function needsRemovalRetry(settings, ollama, failed) {
    if (!failed || !ollama) return false;
    function matches(row) { return row.brain === ollama && failed.includes(row.model); }
    return matches(settings) || (settings.fallbacks || []).some(matches);
}

// StatusLine elides the value and wraps the hint and further lines. With
// an info action, Steps.stepView hides the value only without a hint, so
// the offer uses a line. A step with no available action reads its hint
// alone. The copy name and removed names belong to Accounts alone.
function localModelStep(value, settings, ollama, failed) {
    if (needsRemovalRetry(settings, ollama, failed))
        return { tone: "warning", text: "Save failed", hint: "Jarvis removed the model but could not save your settings", action: "retry" };
    if (value.hint && typeof value.action === "boolean") {
        var reason = value.action ? "Jarvis could not read the local model status" : "The check took more than ten seconds";
        return { tone: "warning", text: COULD_NOT_CHECK, hint: reason + ". Try again.", action: "check" };
    }
    var row = { tone: value.tone, text: value.text };
    if (typeof value.action === "string") row.action = value.action;
    if (value.aside === true) row.aside = true;
    if (value.model && (settings.brain !== ollama || settings.model !== value.model)) {
        row.action = "setup";
        row.aside = true;
    }
    if (row.tone === "ok" || row.tone === "warning") {
        row.hint = row.text;
        row.text = row.tone === "ok" ? "Ready" : "Check needed";
    } else if (row.action) {
        row.lines = [row.text];
    } else if (value.action === false) {
        row.available = false;
        row.hint = row.text;
    }
    return row;
}

// The TUI record keeps the last end even while another run is open. Only
// a success since this reader started can change the user's choice.
function localModelCompletion(run, started, seen) {
    return !!run && !run.running && run.code === 0 && run.endedAt !== seen
        && Date.parse(run.endedAt) >= started;
}

// The value a setup reader publishes when its check gives no answer, by
// KIND: "failed" for a check that ended in error, "unreadable" for an
// answer that is no status, "timeout" for a check past its deadline.
// ENTRY is the reader's manifest status entry. An entry with a setup
// action, its one action or its named setup action, offers it, and the
// hint names it; an entry without one, a reading such as Local voice,
// states the failure alone. A timeout is no step
// to do: the daemon judges setup without the check, so the row is not
// open under a Ready summary and offers no setup. It says what holds under
// any summary, while the Ready summary's caution (CAUTION) says Jarvis
// answers. It draws no keyed cause, which the reader logs (LocalRuntime.qml).
var CHECK_FAILURES = {
    failed: { text: "Setup check failed", reason: "Jarvis could not check this setup" },
    unreadable: { text: "Setup check returned invalid status", reason: "Jarvis could not read the answer of the setup check" }
};
function checkFailure(kind, entry) {
    var setup = entry.action !== undefined ? entry.action : entry.actions !== undefined ? entry.actions.setup : undefined;
    if (kind === "timeout") {
        var unfinished = { tone: "info", text: "Check did not finish", hint: "Jarvis does not need this check to answer and runs it again after the next setup" };
        return setup === undefined ? unfinished : Object.assign(unfinished, { action: false });
    }
    if (!Object.prototype.hasOwnProperty.call(CHECK_FAILURES, kind)) throw new Error("jarvis-setup: check-failure=" + kind + " unexpected");
    var failure = CHECK_FAILURES[kind];
    if (setup === undefined) return { tone: "warning", text: failure.text, hint: failure.reason };
    return { tone: "warning", text: failure.text,
        hint: sentence(failure.reason) + " Press " + setup.label + " to set it up and check it again.", action: true };
}

var REPLY_LABELS = { technical: "Technical", style: "Style" };
var REPLY_WORDS = { technical: { off: "Off", on: "On" }, style: { concise: "Concise", friendly: "Friendly", fun: "Fun" } };
var REPLY_LAYERS = { "private-file": "Private settings", "nested-settings": "Settings in the agent folder",
    "root-settings": "Home settings", "template-default": "Package defaults" };
var REPLY_REFUSALS = {
    "not-declared": "The Jarvis package does not declare this choice.",
    "not-allowed": "The Jarvis package does not allow this choice.",
    credential: "The package treats this setting as a credential.",
    contested: "More than one package declares this choice.",
    unread: "Kendex could not read the settings.",
    write: "Kendex could not write the settings.",
    unavailable: "The settings command could not start.",
    unsupported: "Reply settings need Kendex 1.26.0 or later.",
    locked: "Your session was locked.",
    "main-only": "Change this choice on Jarvis main."
};

var REPLY_UNCONFIRMED = {
    unknown: "Could not confirm the save.",
    timeout: "Could not confirm the save. Kendex took too long.",
    "output-limit": "Could not confirm the save. Kendex returned too much output.",
    interrupted: "Could not confirm the save. Kendex stopped before it answered."
};

// Keep the package's effective choice visible through a save or refusal.
function replyRows(reading, copy, writable, write) {
    if (reading === null || reading.kind === "none") return [];
    return Object.keys(REPLY_LABELS).map(function (key) {
        var words = REPLY_WORDS[key], value = reading[key];
        var row = { id: key, label: REPLY_LABELS[key], state: reading.kind === "read" ? { tone: "info", text: words[value] }
            : reading.kind === "reading" ? CHECKING_SUMMARY : { tone: "warning", text: "Cannot be read" }, actions: [] };
        if (reading.kind !== "read") return row;
        if (copy !== null) row.secondary = "Set on Jarvis main";
        if (writable && (write === null || write.kind !== "saving")) row.actions = Object.keys(words).filter(function (choice) { return choice !== value; });
        if (write === null || write.key !== key) return row;
        if (write.kind === "saving") row.secondary = "Saving";
        if (write.kind === "saved" && write.written !== write.value)
            row.secondary = "Saved " + words[write.written] + ". " + REPLY_LAYERS[write.layer] + " keep " + words[write.value] + ".";
        if (write.kind === "refused")
            row.secondary = write.cause === "unread-after-write" ? "Saved the choice. Could not read it back."
                : REPLY_UNCONFIRMED[write.cause] || "Could not save. " + REPLY_REFUSALS[write.cause];
        return row;
    });
}

// The Local voice setting (`localTier`) and its downloads. WANTED is the
// setting: a tier, or "auto" for PICK, the tier setup-local reads as best
// for this computer. READY is the tier setup left ready, null for none.
function wantedTier(wanted, pick) {
    return wanted === "auto" ? pick : wanted;
}

// The arguments of the setup-local run that a change of the setting to
// WANTED starts, null for none: none while the wanted tier is ready, else
// the wanted tier, or none for the pick, which setup-local installs then.
function tierRun(wanted, pick, ready) {
    if (wantedTier(wanted, pick) === ready) return null;
    return wanted === "auto" ? [] : [wanted];
}

// The setting after a setup run ended with CODE, null to keep it: once a
// cancelled run (130) or one that finished left another tier than the
// wanted one ready, the setting names that tier, "auto" for the pick, so
// the page shows what is installed. A run that failed keeps the model the
// user chose, which the step's retry installs; a run that left none
// keeps it too. CODE null is a run whose end gave no code.
function tierAfterRun(wanted, pick, ready, code) {
    if (wantedTier(wanted, pick) === ready) return null;
    if (code !== undefined && code !== null && code !== 0 && code !== 130) return null;
    return ready === pick ? "auto" : ready;
}
