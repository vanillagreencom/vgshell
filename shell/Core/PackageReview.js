.pragma library
.import "PackageManagers.js" as PackageManagers
// The package owner's shared agent, verdict, install-script and build
// failure decisions, and the one judge of its typed package outcome.
function hasOwn(object, key) { return Object.prototype.hasOwnProperty.call(object, key); }
function isPlainObject(value) { return value !== null && typeof value === "object" && !Array.isArray(value); }
function sameJson(a, b) { return JSON.stringify(a) === JSON.stringify(b); }

// The word that has Codex write its final message as the verdict, and what
// the prompt then adds: the shared prompt asks for a written file.
var VERDICT_REPLY = "--output-last-message=verdict";
var VERDICT_REPLY_PROMPT = "\n## Your final message\n\nYou cannot write a file in this review. Do not write `verdict`. In place of step 4's message, make your final message exactly the text step 3 describes for `verdict`, with no other text and no code fence.\n";

// Every review agent, shipped or saved, starts in its own review's evidence
// folder, unless its row sets startsInHome (reviewCommand): then it starts
// in the stable agent home. The package owner keeps verdict state and
// every other review outside that home, so neither
// start folder holds a file a later update step trusts.
var REVIEW_AGENTS = [
    // Claude asks nothing: --tools leaves no shell, --strict-mcp-config loads no
    // MCP server, dontAsk denies any call no rule allows, and access adds this
    // review's evidence folder as a working directory, so its reads ask
    // nothing, and allows the write of its verdict alone (reviewCommand).
    // Edits in an added directory still follow dontAsk. The verdict rule
    // takes Claude's `//path` form for an absolute path. --tools takes every
    // following word, so other flags follow it; each access word is one
    // `--flag=value` word, so the prompt after it stays positional.
    // -p runs Claude's print mode, which shows no workspace trust question
    // on any account (security docs, Trust verification: "A `-p` session
    // shows neither prompt"); the interactive mode asks it in every folder
    // the account has not trusted (VGS-2448). Claude and a saved command
    // whose first word is claude start in the stable agent home, not in a
    // new evidence folder per review, so a saved command without -p asks
    // that question once per account. Read, Glob and Grep prompt for a path
    // outside the working directories (tools-reference), which dontAsk
    // denies, hence the added evidence folder. Claude reads an added
    // folder's own .claude configuration; VGS alone writes the evidence
    // folder's top level, and recipes sit beneath its build/ folder.
    // Under dontAsk, real sessions on Claude Code 2.1.321 read the added
    // folder and wrote the verdict through the //path rule, and were denied
    // writes outside it (VGS-2497).
    // --no-chrome turns Claude in Chrome off for this session alone, so a
    // review asks no Chrome startup question; either answer to it rewrites
    // the owner's account-wide browser setting. A real session on Claude
    // Code 2.1.321 showed the question without the flag and not with it
    // (VGS-2513).
    // https://code.claude.com/docs/en/permissions, https://code.claude.com/docs/en/cli-reference,
    // https://code.claude.com/docs/en/tools-reference, https://code.claude.com/docs/en/chrome,
    // https://code.claude.com/docs/en/security
    { id: "claude", label: "Claude Code", command: ["claude", "-p", "--model", "opus", "--effort", "medium", "--tools", "Read,Glob,Grep,Write",
        "--strict-mcp-config", "--permission-mode", "dontAsk", "--no-chrome"], access: ["--add-dir={evidence}", "--allowedTools=Edit(/{evidence}/verdict)"],
        signIn: ["claude", "auth", "login"], startsInHome: true },
    // codex exec is Codex's documented run without its screen: it reads
    // saved sign-ins, asks nothing and ends with a failed status when it
    // cannot run. The evidence folder is no Git repository, which it
    // otherwise refuses.
    // https://learn.chatgpt.com/docs/non-interactive-mode
    // The read-only sandbox lets Codex's shell write nothing, the verdict
    // included: Codex itself writes its final message to `verdict` in its
    // working directory, this review's evidence folder, once the turn ends.
    // It leaves an existing file as it was when it cannot start (codex-cli
    // 0.180.0, signed out), so each attempt needs a folder with no verdict.
    // approval_policy=never denies a hostile recipe's escalated command
    // whatever the user's configuration says. --ask-for-approval before exec
    // is accepted and then ignored (codex-rs/cli/src/main.rs, rust-v0.180.0).
    // --ignore-rules: a command an allow rule of the account matches runs
    // outside the sandbox and asks nothing
    // (https://learn.chatgpt.com/docs/agent-configuration/rules).
    // The hooks, plugins and notify words keep the account's hook commands,
    // plugin MCP servers and notifier from starting, also outside the
    // sandbox. An MCP server its config.toml names still starts there: only
    // --ignore-user-config stops it, and that drops a custom model provider
    // too. Each seen on codex-cli 0.180.0 over a stand-in model server.
    // The apps word keeps a ChatGPT account's connected apps, on by default,
    // out of the review
    // (https://learn.chatgpt.com/docs/config-file/config-reference).
    // --json, which a saved command does not gain, types each event, so
    // agentMessages tells Codex's own errors from the recipe text it reads.
    { id: "codex", label: "Codex", command: ["codex", "exec", "-m", "gpt-6.1-sol", "--effort", "medium", "-c", "approval_policy=never", "--sandbox", "read-only",
        "--ignore-rules", "--disable", "hooks", "--disable", "plugins", "--disable", "apps", "-c", "notify=[]", "--skip-git-repo-check", "--ephemeral", VERDICT_REPLY], access: ["--json"], signIn: ["codex", "login"] }
];

// The `key = value` lines of a .SRCINFO, each { key, value } in file order;
// any other line is none.
function srcinfoFields(text) {
    var out = [];
    var lines = String(text).split("\n");
    for (var i = 0; i < lines.length; i++) {
        var m = /^\s*(\w+)\s*=\s*(.*?)\s*$/.exec(lines[i]);
        if (m !== null) out.push({ key: m[1], value: m[2] });
    }
    return out;
}

// .SRCINFO's base applies to each package unless its pkgname section
// overrides it. Read data only, never execute a recipe.
// https://wiki.archlinux.org/title/.SRCINFO#Syntax
function srcinfoArchitectures(text, name, base) {
    var section = "", declaredBase = "", inherited = [], own = [], found = false;
    var fields = srcinfoFields(text);
    for (var i = 0; i < fields.length; i++) {
        var field = fields[i];
        if (field.key === "pkgbase") {
            if (declaredBase !== "") return null;
            declaredBase = field.value;
            section = "base";
        } else if (field.key === "pkgname") {
            section = field.value === name ? "own" : "other";
            if (section === "own") {
                if (found) return null;
                found = true;
            }
        } else if (field.key === "arch" && (section === "base" || section === "own")) {
            if (!/^[A-Za-z0-9_]+$/.test(field.value)) return null;
            var arches = section === "base" ? inherited : own;
            if (arches.indexOf(field.value) === -1) arches.push(field.value);
        }
    }
    var selected = own.length > 0 ? own : inherited;
    return declaredBase === base && found && selected.length > 0 ? selected : null;
}

// Who publishes the target NAME, given VIA_AUR, whether the owner resolved
// it through the AUR helper itself (never a repository's name, since any
// pacman repository may be named `aur`), and PUBLISHED, the pkgname lines of
// VGS's own Arch recipes, or null when they could not be read: "vgs",
// "third-party", or "unread" when the answer needs the recipes. VGS
// publishes its pacman-family packages through the AUR alone, so the same
// name from any pacman repository is not VGS's.
function publisher(name, viaAur, published) {
    if (viaAur !== true) return "third-party";
    if (published === null) return "unread";
    return published.indexOf(name) >= 0 ? "vgs" : "third-party";
}

function reviewAgentRow(id) {
    for (var i = 0; i < REVIEW_AGENTS.length; i++)
        if (REVIEW_AGENTS[i].id === id) return REVIEW_AGENTS[i];
    return null;
}

// The words of a command setting, split as bash's `read -a` splits them
// with the default IFS, so the service and the pipeline read one list.
function commandWords(text) {
    return String(text).split(/[ \t\n]+/).filter(function (word) { return word !== ""; });
}

// The `reviewAgent` Select's offers: one { label, value } per agent FOUND,
// the ids of REVIEW_AGENTS on PATH, names, in the table's order.
function reviewChoices(found) {
    var out = [];
    for (var i = 0; i < REVIEW_AGENTS.length; i++)
        if (found.indexOf(REVIEW_AGENTS[i].id) >= 0) out.push({ label: REVIEW_AGENTS[i].label, value: REVIEW_AGENTS[i].id });
    return out;
}

// Agent configuration and availability are independent of the optional saved
// preference. A missing configured agent never selects another command.
function reviewPlan(settings, found) {
    var s = isPlainObject(settings) ? settings : {};
    var words = commandWords(typeof s.command === "string" ? s.command : "");
    if (words.length > 0) {
        var named = reviewAgentRow(words[0]);
        return { state: found.indexOf(words[0]) < 0 ? "missing" : "command", agent: named === null ? null : named.id,
            label: named === null ? words[0] : named.label, command: words };
    }
    var chosen = typeof s.agent === "string" ? s.agent : "";
    if (chosen === "") {
        var offers = reviewChoices(found);
        if (offers.length === 0) return { state: "none", agent: null, label: "", command: null };
        chosen = offers[0].value;
    }
    var row = reviewAgentRow(chosen);
    return { state: row === null || found.indexOf(chosen) < 0 ? "missing" : "agent", agent: chosen,
        label: row === null ? chosen : row.label, command: row === null ? null : row.command.slice() };
}

// How PLAN runs on one review: { argv, before its prompt, cwd, and
// promptEnd, what its prompt adds }. REVIEW
// holds the stable agent home and that review's absolute evidence folder.
// A shipped agent with access words gains them for that folder; a saved
// command runs as written. Either starts in the home when the row its first
// word names sets startsInHome, else in the evidence folder. No
// verdict state or other review lies beneath either folder, so a
// command that may write its working directory cannot reach one.
function reviewCommand(plan, review) {
    var row = reviewAgentRow(plan.agent);
    var argv = plan.state === "agent" && row !== null && hasOwn(row, "access")
        ? plan.command.concat(row.access.map(function (word) { return word.split("{evidence}").join(review.evidence); })) : plan.command.slice();
    return { argv: argv, cwd: row !== null && row.startsInHome === true ? review.home : review.evidence,
        promptEnd: argv.indexOf(VERDICT_REPLY) >= 0 ? VERDICT_REPLY_PROMPT : "" };
}

// The account folder AGENT's review runs on, from SAVED, the review
// settings' account folder, "" for automatic, and FOLDERS, the account
// folders bin/lib/account-folders.js lists, in its order:
//   { state: "account", directory, source, chosen }
//                                    the folder it starts on, with the source
//                                    discovery listed it under: "default"
//                                    is the harness's own folder, which it
//                                    finds with its variable unset; chosen
//                                    is true for SAVED, false for automatic
//   { state: "none" }                AGENT is no REVIEW_AGENTS row, so no
//                                    account rule names its folder
//   { state: "missing", directory }  SAVED is not listed, or automatic finds
//                                    no folder; directory is SAVED or null
// Automatic takes the harness's own choice: the folder its variable names
// in this environment, else its default. A saved folder listed for another
// agent belongs to that agent, so it leaves this one automatic. A saved
// folder that is gone has no initial account; the review runtime owns
// any fallback after it checks sign-in.
function reviewAccount(agent, saved, folders) {
    if (reviewAgentRow(agent) === null) return { state: "none" };
    var own = folders.filter(function (folder) { return folder.provider === agent; });
    var listed = function (folder) { return folder.directory === saved; };
    if (saved !== "" && !own.some(listed) && !folders.some(listed)) return { state: "missing", directory: saved };
    var chosen = own.filter(saved !== "" && own.some(listed) ? listed : function (folder) { return folder.source !== "folder"; });
    return chosen.length > 0 ? { state: "account", directory: chosen[0].directory, source: chosen[0].source, chosen: saved !== "" && own.some(listed) }
        : { state: "missing", directory: null };
}

// The review settings SETTINGS with KEY set to VALUE, as one editor choice
// writes them; an `enabled` of null removes the optional preference. An
// account folder belongs to one agent (reviewAccount), so choosing another
// agent drops the saved account.
function reviewChange(settings, key, value) {
    var out = {};
    var keys = isPlainObject(settings) ? Object.keys(settings) : [];
    for (var i = 0; i < keys.length; i++) out[keys[i]] = settings[keys[i]];
    if (key === "agent" && value !== (hasOwn(out, "agent") ? out.agent : "")) delete out.account;
    if (key === "enabled" && value === null) delete out.enabled;
    else out[key] = value;
    return out;
}

// A saved enabled choice answers the offer in either direction. Without
// one, agent configuration and availability select its initial row but
// grant no consent; an unavailable agent cannot change the saved choice.
function initialChoice(settings, found) {
    var s = isPlainObject(settings) ? settings : {};
    var configured = (typeof s.agent === "string" && s.agent !== "") || commandWords(s.command || "").length > 0;
    var plan = reviewPlan(s, found);
    return { action: hasOwn(s, "enabled") ? (s.enabled ? "review" : "decline") : (configured || plan.state === "agent" ? "review" : "decline"),
        preference: hasOwn(s, "enabled") ? (s.enabled ? "on" : "off") : "absent", configured: configured,
        availability: plan.state === "missing" || plan.state === "none" ? "unavailable" : "available",
        ask: !hasOwn(s, "enabled") };
}

// The verdict file an agent wrote, judged against REVIEWED, the names the
// review listed: { ok: true, verdict: "clean" | "flagged", flags } with one
// { name, concern } per flagged package, or { ok: false, error }. Line 1 is
// `verdict clean` or `verdict flagged`; each later line is `flag <package>
// <concern>`, a listed package flagged once. A clean verdict holds no flag
// and a flagged one at least one. Any other text is no verdict.
function parseVerdict(text, reviewed) {
    var lines = String(text).split("\n");
    if (lines.length > 1 && lines[lines.length - 1] === "") lines.pop();
    if (/[\u0000-\u0009\u000b-\u001f\u007f]/.test(String(text))) return { ok: false, error: "control-character" };
    var head = /^verdict (clean|flagged)$/.exec(lines[0]);
    if (head === null) return { ok: false, error: "line=1" };
    var flags = [];
    var seen = {};
    for (var i = 1; i < lines.length; i++) {
        var m = /^flag (\S+) (\S.*)$/.exec(lines[i]);
        if (m === null || reviewed.indexOf(m[1]) < 0 || hasOwn(seen, m[1])) return { ok: false, error: "line=" + (i + 1) };
        seen[m[1]] = true;
        flags.push({ name: m[1], concern: m[2] });
    }
    if ((head[1] === "clean") !== (flags.length === 0)) return { ok: false, error: "verdict=" + head[1] + " flags=" + flags.length };
    return { ok: true, verdict: head[1], flags: flags };
}

// The install script lines the review flags when an update adds or alters
// them, each a pattern over one line with its whitespace runs one space,
// beside what the line does in words that finish "an install script that".
var INSTALL_SCRIPT_RISK_ROWS = [
    // chmod u+s, g=rxs, 2755, 4755, 06755
    [/\bchmod (?:[^;|&]* )?(?:[ugoa]*[+=][rwxXt]*s|0?[234567][01234567]{3}\b)/, "lets a program run with more rights than yours"],
    [/\bsetcap\b/, "gives a program more rights"],
    [/\b(?:groupadd|useradd|usermod|gpasswd)\b/, "adds or changes a user or group"],
    [/\b(?:curl|wget)\b/, "downloads files"],
    [/\bbase64\b/, "decodes hidden text"],
    [/\| ?(?:sudo )?(?:ba|da|z)?sh\b/, "runs text as commands"],
    // no package owns the root or a home directory
    [/\brm (?:-\S+ )*(?:\/\*?|~\S*|"?\$HOME\S*|\/home\S*|\/root\S*)(?: |$)/, "deletes the whole system or files in a home folder"],
    // a redirected or tee write to /etc, /root, /home or an authorized_keys file
    [/(?:>|(?:^|[ ;|&])(?:\/usr\/bin\/)?tee(?: -\S+)* ) ?["']?(?:\/(?:etc|root|home)(?:\/|["' ]|$)|[^ ;|&]*\bauthorized_keys\b)/, "changes system settings, files in a home folder or a key for sign-in"],
    // a reverse shell through a shell device redirection
    [/[<>] ?["']?\/dev\/(?:tcp|udp)\//, "connects to another computer"],
    // persistence by a planted systemd unit
    [/\bsystemctl (?:--\S+ )*enable\b/, "makes a system service start with the computer"]
];
var INSTALL_SCRIPT_RISKS = INSTALL_SCRIPT_RISK_ROWS.map(function (row) { return row[0]; });
// echo or printf over quoted words alone, with no command substitution: it
// can print, whatever its words name, but run nothing.
var PRINT_ONLY_LINE = /^(?:echo(?: -[neE]+)*|printf)(?: (?:'[^']*'|"(?:[^"\\$`]|\\.|[$](?=[a-zA-Z_{]))*"))+;?$/;

// One line as installScriptChange compares it: trimmed, its whitespace
// and control characters each run one space.
function scriptLine(line) {
    return line.replace(/[\s\u0000-\u001f\u007f]+/g, " ").replace(/^ | $/g, "");
}

// A script's lines, each without trailing whitespace, a CRLF line end's CR
// included, and no blank line at the end.
function scriptLines(text) {
    var lines = String(text).split("\n").map(function (line) { return line.replace(/\s+$/, ""); });
    while (lines.length > 0 && lines[lines.length - 1] === "") lines.pop();
    return lines;
}

function riskyScriptLine(line) {
    // A plain variable read can change the message, but cannot run its
    // contents. Keep substitutions, printf assignments and writes in scope.
    if (/^(?:echo|printf (?:'%s(?:\\n)?'|"%s(?:\\n)?"))(?: (?:'[^']*'|"(?:[^"\\$`]|\\.|[$](?=[a-zA-Z_]))*"))+;?$/.test(line)) return false;
    for (var i = 0; i < INSTALL_SCRIPT_RISKS.length; i++)
        if (INSTALL_SCRIPT_RISKS[i].test(line)) return true;
    return false;
}

// What an update changes in a package's install script, from the text of
// the INSTALLED package's script and the NEW one's, each null when absent:
// { state, risks }.
//   none       the update has no install script
//   new        the installed package has none
//   unchanged  both hold the same lines once line ends and trailing
//              whitespace are set aside
//   changed    otherwise
// `risks` are the new script's lines, as scriptLine gives them, that the
// installed one does not hold and an INSTALL_SCRIPT_RISKS pattern matches,
// each once; a comment line is none. So a risk the installed package
// already carried is not flagged again.
function installScriptChange(installedText, newText) {
    if (newText === null) return { state: "none", risks: [] };
    var next = scriptLines(newText);
    var old = installedText === null ? null : scriptLines(installedText);
    var state = old === null ? "new" : sameJson(old, next) ? "unchanged" : "changed";
    var held = {};
    var i;
    for (i = 0; old !== null && i < old.length; i++) held[scriptLine(old[i])] = true;
    var risks = [];
    for (i = 0; i < next.length; i++) {
        var line = scriptLine(next[i]);
        if (line === "" || line.charAt(0) === "#" || hasOwn(held, line)) continue;
        held[line] = true;
        if (riskyScriptLine(line)) risks.push(line);
    }
    return { state: state, risks: risks };
}

// One plain sentence on why the review flags NAME's install script, from
// installScriptChange's STATE and RISKS: what the flagged lines do, never
// their text. A line that only prints reads as a note, unless another
// line does more.
function installRiskSentence(name, state, risks) {
    var reasons = [];
    risks.forEach(function (line) {
        var reason = PRINT_ONLY_LINE.test(line) ? "only shows a note" : INSTALL_SCRIPT_RISK_ROWS.filter(function (row) { return row[0].test(line); })[0][1];
        if (reasons.indexOf(reason) < 0) reasons.push(reason);
    });
    if (reasons.length > 1) reasons = reasons.filter(function (reason) { return reason !== "only shows a note"; });
    var does = reasons.length > 1 ? reasons.slice(0, -1).join(", ") + " and " + reasons[reasons.length - 1] : reasons[0];
    return name + (state === "new" ? " adds a script that runs during the install and " : " changes the script that runs during its install. The script now ") + does + ".";
}

// The build tools whose output classifyInstallFailure reads, each with the
// versions whose messages it was checked against: makepkg 7.1.0 and paru
// 2.1.0 and 2.2.0 in the owned reproduction under scripts/fixtures/pkg/check-failure/.
// yay stays unsupported, its failures ordinary, because no real yay check()
// interval has been retained. Revisit when a user reports a yay install
// that fails only in check() and it reproduces on a machine with yay.
var SUPPORTED_BUILDERS = { makepkg: /^7\.1\.[0-9]+$/, paru: /^2\.(1|2)\.[0-9]+$/ };
// The most bytes of one attempt's output the classifier reads; a longer
// interval is incomplete evidence, never a cut one. A ceiling, not a
// measurement: the reproduction's longest interval is under 4 KiB.
var FAILURE_INTERVAL_MAX = 16 * 1024 * 1024;

// TEXT, a terminal transcript's bytes as UTF-8, as lines a reader saw:
// escape sequences and shift characters dropped, each line's text after its
// last carriage return, as a redrawn progress line leaves it, and any other
// control character dropped.
function transcriptLines(text) {
    var plain = String(text)
        .replace(/\u001b\][^\u0007\u001b]*(?:\u0007|\u001b\\)/g, "")
        .replace(/(?:\u001b\[|\u009b)[0-?]*[ -\/]*[@-~]/g, "")
        .replace(/\u001b[ -\/]*[0-~]/g, "");
    return plain.split("\n").map(function (line) {
        line = line.replace(/\r+$/, "");
        var cut = line.lastIndexOf("\r");
        return (cut === -1 ? line : line.slice(cut + 1)).replace(/[\u0000-\u0008\u000b-\u001f\u007f-\u009f]/g, "");
    });
}

// Whether makepkg's gettext messages are English under ENV's locale
// variables. LANGUAGE takes precedence once the message locale is not C.
function englishMessages(env) {
    var e = isPlainObject(env) ? env : {};
    var word = function (name) { return typeof e[name] === "string" ? e[name] : ""; };
    var messages = word("LC_ALL") || word("LC_MESSAGES") || word("LANG");
    if (messages === "" || /^(C|POSIX)(\..*)?$/.test(messages)) return true;
    if (!/^en_[A-Z]{2}(\.[^@]*)?(@.*)?$/.test(messages)) return false;
    return word("LANGUAGE").split(":").every(function (tag) { return tag === "" || /^en(_[A-Z]{2})?$/.test(tag); });
}

// Whether one failed package build is a failure of its own tests alone,
// from EVIDENCE: { builder, versions: { makepkg, paru }, env, status,
// signal, interval, targets, skipped }. builder is "paru", "yay" or "makepkg", the
// program the step ran; versions the version each tool reports, or null;
// env the locale variables the step ran with; status and signal the step's
// end; interval null when no output was captured, else { complete, text },
// complete when the capture's end mark arrived; targets the names the step
// asked for, or an upgrade's pending names; skipped the bases the review
// skipped, or absent. Answers { kind: "check-only",
// base, version, target }; { kind: "unread", reason } when the evidence
// cannot be judged: no capture, an incomplete interval, or a builder,
// version or locale whose messages were never checked; or { kind: "ordinary", reason } for a
// failure it judged. An unread failure is ordinary to every caller, and
// its reason is the one the owner reports.
//
// makepkg(8) exits 4 for a failure in any PKGBUILD function, so the
// status says nothing about which one. The answer is inferred from the
// messages makepkg and paru print, which package output can imitate, so
// only one complete, supported interval qualifies: one makepkg error line,
// "A failure occurred in check().", right after check() started and
// followed by makepkg's "Aborting...", in the base the last "Making
// package" before it names, which is one target; every other base made in
// the interval finished, before the failure or after it. Under paru,
// its per-base line follows "Aborting..." and its final summary names
// that base alone. Each base's own makepkg block, from its "Making
// package" to its "Finished making" or "Aborting...", holds the package's
// build and test output, which may print anything. The builder's lines
// outside every block hold no "error:" line but those two, and no
// elevator or manager diagnostic, `sudo:` to `yay:` (the line-start
// prefixes pipeline.sh _updates_cause_of reads as a transaction fault),
// such as a refused password at paru's batch install. Without
// --failfast, paru v2.2.0 prints a failed base's error and builds the
// next (src/install.rs:866-883), installs the built bases once every base
// was tried, then names every failed base once at the end (:444-451), so
// a multi-base run leaves this shape when one base failed. The bases
// EVIDENCE.skipped names, which the review skipped, are set aside first:
// paru's line for the build guard's refusal of one, "failed to download
// sources for '<base>-<version>':", its "can't build <base>-<version>,
// deps not satisfied:" for one whose dependency was refused, and its name
// in the final summary. pkgver and pkgrel hold no hyphen, so the base is
// the name before the last two. Anything else, a signal included, is
// ordinary.
function classifyInstallFailure(evidence) {
    var ordinary = function (reason) { return { kind: "ordinary", reason: reason }; };
    var unread = function (reason) { return { kind: "unread", reason: reason }; };
    var e = isPlainObject(evidence) ? evidence : {};
    if (e.signal !== null || !Number.isInteger(e.status) || e.status >= 128) return ordinary("signal");
    if (e.interval === null || !isPlainObject(e.interval)) return unread("capture=failed");
    if (e.interval.complete !== true || typeof e.interval.text !== "string" || e.interval.text.length > FAILURE_INTERVAL_MAX) return unread("interval=incomplete");
    if (e.status === 0) return ordinary("status=success");
    if (!hasOwn(SUPPORTED_BUILDERS, e.builder)) return unread("builder=unsupported");
    var versions = isPlainObject(e.versions) ? e.versions : {};
    if (!SUPPORTED_BUILDERS.makepkg.test(String(versions.makepkg)) || (e.builder !== "makepkg" && !SUPPORTED_BUILDERS[e.builder].test(String(versions[e.builder]))))
        return unread("version=unsupported");
    if (!englishMessages(e.env)) return unread("locale=unsupported");
    var skipped = Array.isArray(e.skipped) ? e.skipped : [];
    var skippedBase = function (shown) {
        var parts = shown.split("-");
        return parts.length >= 3 && skipped.indexOf(parts.slice(0, -2).join("-")) !== -1;
    };
    var SUMMARY = "error: packages failed to build: ";
    var lines = [];
    transcriptLines(e.interval.text).forEach(function (line) {
        var trimmed = line.replace(/ +$/, "");
        var refused = /^error: failed to download sources for '([^']+)':$/.exec(trimmed) || /^error: can't build (\S+), deps not satisfied: /.exec(trimmed);
        if (refused !== null && skippedBase(refused[1])) return;
        if (trimmed.indexOf(SUMMARY) === 0 && skipped.length > 0)
            line = SUMMARY + trimmed.slice(SUMMARY.length).split("  ").filter(function (shown) { return !skippedBase(shown); }).join("  ");
        lines.push(line);
    });
    var errors = [];
    for (var i = 0; i < lines.length; i++)
        if (lines[i].indexOf("==> ERROR:") === 0) errors.push(i);
    if (errors.length !== 1) return ordinary("makepkg-errors=" + errors.length);
    var at = errors[0];
    if (lines[at] !== "==> ERROR: A failure occurred in check().") return ordinary("phase=other");
    var next = at + 1;
    while (next < lines.length && lines[next] === "") next++;
    if (next === lines.length || lines[next] !== "    Aborting...") return ordinary("marker=incomplete");
    var started = null, base = null, version = null, made = {}, finished = {};
    for (i = 0; i < lines.length; i++) {
        var phase = /^==> Starting ([a-z]+)\(\)\.\.\.$/.exec(lines[i]);
        if (phase !== null && i < at) started = phase[1];
        var making = /^==> Making package: (\S+) (\S+) \(/.exec(lines[i]);
        if (making !== null) {
            made[making[1]] = true;
            if (i < at) { base = making[1]; version = making[2]; }
        }
        var done = /^==> Finished making: (\S+) /.exec(lines[i]);
        if (done !== null) finished[done[1]] = true;
    }
    if (started !== "check") return ordinary("phase=out-of-order");
    if (base === null) return ordinary("base=missing");
    if (hasOwn(finished, base) || Object.keys(made).some(function (name) { return name !== base && !hasOwn(finished, name); }))
        return ordinary("bases=ambiguous");
    var after = lines.slice(next + 1).filter(function (line) { return line !== ""; }).map(function (line) { return line.replace(/ +$/, ""); });
    var built = base + "-" + version;
    var summary = ["error: failed to build '" + built + "':", "error: packages failed to build: " + built];
    if (e.builder === "paru" ? after.length < 2 || after[0] !== summary[0] || after[after.length - 1] !== summary[1] : after.length !== 0)
        return ordinary("summary=mismatch");
    var own = [], block = null;
    for (i = 0; i < lines.length; i++) {
        var opened = /^==> Making package: (\S+) /.exec(lines[i]);
        if (opened !== null) { block = opened[1]; continue; }
        if (block !== null) {
            var closed = /^==> Finished making: (\S+) /.exec(lines[i]);
            if ((closed !== null && closed[1] === block) || lines[i] === "    Aborting...") block = null;
            continue;
        }
        own.push(lines[i].replace(/ +$/, ""));
    }
    if (!sameJson(own.filter(function (line) { return /^error:/.test(line); }), e.builder === "paru" ? summary : [])) return ordinary("builder-errors");
    if (own.some(function (line) { return /^\s*(?:sudo|doas|run0|pacman|paru|yay):\s/.test(line); })) return ordinary("builder-diagnostic");
    var targets = Array.isArray(e.targets) ? e.targets : [];
    var matched = targets.filter(function (name) { return String(name).split("/").pop() === base; });
    if (matched.length !== 1) return ordinary("target=unmatched");
    return { kind: "check-only", base: base, version: version, target: matched[0] };
}

// The most lines, and the most characters of one line, a failed step's
// tail keeps (failureLines): what a tool's row draws under the failure.
// 5 lines of 160 characters, at most 4 UTF-8 bytes each, keep a failed
// outcome inside PACKAGE_OUTCOME_MAX with its other fields.
var FAILURE_LINES_MAX = 5;
var FAILURE_LINE_MAX = 160;
// The shapes of a secret a package manager's output can carry: the user
// and password of a mirror or proxy address, and the common token
// prefixes. A pattern cannot recognize an arbitrary password, so the cut a
// line comes from holds only the step's own output, never what was typed
// at its prompts, which no terminal echoes (docs/architecture/secrets.md).
var FAILURE_SECRETS = [
    { pattern: /([a-z][a-z0-9+.-]*:\/\/)[^\s\/@]+@/gi, mask: "$1\u2026@" },
    { pattern: /\b(?:sk-(?:ant-)?[A-Za-z0-9_-]{16,}|github_pat_[A-Za-z0-9_]{20,}|gh[pousr]_[A-Za-z0-9_]{20,}|xox[baprs]-[A-Za-z0-9-]{10,}|AKIA[0-9A-Z]{16}|AIza[0-9A-Za-z_-]{20,}|eyJ[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+)\b/g, mask: "\u2026" }
];

// TEXT, a failed step's output cut from its terminal (bin/lib/tui.sh
// vgs_tui_interval_cut), as the lines a failure shows: transcriptLines'
// lines with their trailing blanks trimmed, each secret shape masked, the
// last FAILURE_LINES_MAX that are not blank, each cut to
// FAILURE_LINE_MAX characters with an ellipsis. Masking and cutting a
// line it answered changes nothing, which failureLinesValid reads.
function failureLines(text) {
    return maskedLines(text, FAILURE_LINE_MAX).slice(-FAILURE_LINES_MAX);
}
function maskedLines(text, max) {
    return transcriptLines(text).map(function (line) {
        var masked = FAILURE_SECRETS.reduce(function (shown, secret) { return shown.replace(secret.pattern, secret.mask); }, line.replace(/\s+$/, ""));
        var chars = Array.from(masked);
        return chars.length > max ? chars.slice(0, max - 1).join("") + "\u2026" : masked;
    }).filter(function (line) { return line.trim() !== ""; });
}

// The most characters of one line agentMessages keeps: a whole sign-in
// warning, which FAILURE_LINE_MAX would cut before what to do about it.
var MESSAGE_LINE_MAX = 400;

// The errors and warnings in STDOUT, `codex exec --json`'s events, one per
// line. Command output, which can quote a recipe, is another item type.
// https://learn.chatgpt.com/docs/non-interactive-mode
function eventErrors(stdout) {
    var out = [];
    String(stdout).split("\n").forEach(function (line) {
        var event;
        try { event = JSON.parse(line); } catch (_) { return; }
        if (!isPlainObject(event)) return;
        var error = event.type === "error" ? event : event.type === "turn.failed" ? event.error
            : event.type === "item.completed" && isPlainObject(event.item) && event.item.type === "error" ? event.item : null;
        if (isPlainObject(error) && typeof error.message === "string") out.push((error.severity === "warning" ? "Warning: " : "Error: ") + error.message);
    });
    return out.join("\n");
}

// What AGENT's shipped command says to the owner, from its held STDOUT and
// STDERR: the last distinct lines when the review FAILED, which hold why,
// else its warning and error lines alone. A log line reads as its message.
function agentMessages(agent, stdout, stderr, failed) {
    var said = maskedLines(stderr + "\n" + (agent === "codex" ? eventErrors(stdout) : stdout), MESSAGE_LINE_MAX).map(function (line) {
        return line.replace(/^\d{4}-\d\d-\d\dT\S+ +(ERROR|WARN) +[\w:]+: /, function (_, level) { return level === "WARN" ? "Warning: " : "Error: "; });
    });
    return said.filter(function (line, at) {
        return said.lastIndexOf(line) === at && (failed || /^(?:warning|error)\b/i.test(line));
    }).slice(-FAILURE_LINES_MAX);
}

// Whether LINES is a tail failureLines answered: 1 to FAILURE_LINES_MAX
// strings, each a line it keeps as it is.
function failureLinesValid(lines) {
    return Array.isArray(lines) && lines.length > 0 && lines.length <= FAILURE_LINES_MAX && lines.every(function (line) {
        return typeof line === "string" && line.indexOf("\n") === -1 && sameJson(failureLines(line), [line]);
    });
}

// The package owner's typed outcome kinds, each with the fields it carries
// beside kind and manager. package-check-failed carries retry, null when no
// retry remains for the run or { originRun, state }: available while the
// owner holds the one retry for originRun, consumed once it ran.
// package-failed carries `lines`, failureLines' tail of the failed step's
// output, only when its cut was read.
var PACKAGE_OUTCOMES = {
    "package-installed": ["helper", "package", "testsSkipped"],
    "package-skipped": [],
    "package-failed": ["helper", "status", "lines"],
    "package-cancelled": ["status"],
    "package-check-failed": ["helper", "package", "status", "retry"]
};
// The most bytes the presenter reads from the outcome channel.
var PACKAGE_OUTCOME_MAX = 4096;
var OUTCOME_WORD = /^[a-z0-9][a-z0-9-]{0,63}$/;

// VALUE, a package owner's outcome, judged against the run RUN that carried
// it and that run's exit CODE: { ok: true, outcome } with the fields in
// order, or { ok: false, error }. An installed or skipped outcome needs
// exit 0; a failed or check-failed one the status it names, not 0; a
// cancelled one its signal's status, 128 or more. An available retry
// belongs to RUN alone. testsSkipped, true, marks an install the one retry
// without tests made, and names its package.
function packageOutcome(value, run, code) {
    var fail = function (error) { return { ok: false, error: error }; };
    if (!isPlainObject(value) || !hasOwn(PACKAGE_OUTCOMES, value.kind)) return fail("kind");
    var fields = PACKAGE_OUTCOMES[value.kind];
    var keys = Object.keys(value);
    for (var i = 0; i < keys.length; i++)
        if (keys[i] !== "kind" && keys[i] !== "manager" && fields.indexOf(keys[i]) === -1) return fail("field=" + keys[i]);
    if (typeof value.manager !== "string" || PackageManagers.managerRow(value.manager) === null) return fail("manager");
    var out = { kind: value.kind, manager: value.manager };
    if (fields.indexOf("helper") !== -1) {
        if (value.helper !== null && (typeof value.helper !== "string" || !OUTCOME_WORD.test(value.helper))) return fail("helper");
        out.helper = value.helper;
    }
    if (value.kind === "package-installed") {
        if (hasOwn(value, "testsSkipped") !== hasOwn(value, "package")) return fail("tests-skipped");
        if (hasOwn(value, "testsSkipped")) {
            if (value.testsSkipped !== true || !PackageManagers.validName(value.package)) return fail("tests-skipped");
            out.package = value.package;
            out.testsSkipped = true;
        }
    } else if (value.kind === "package-check-failed") {
        if (!PackageManagers.validName(value.package)) return fail("package");
        out.package = value.package;
    }
    if (fields.indexOf("status") !== -1) {
        if (!Number.isInteger(value.status) || value.status !== code) return fail("status");
        if (value.kind === "package-cancelled" ? code < 128 : code === 0) return fail("status");
        out.status = value.status;
    } else if (code !== 0) return fail("status");
    if (value.kind === "package-check-failed") {
        var retry = value.retry;
        if (retry !== null) {
            if (!isPlainObject(retry) || Object.keys(retry).length !== 2 || typeof retry.originRun !== "string" || !OUTCOME_WORD.test(retry.originRun)
                || (retry.state !== "available" && retry.state !== "consumed")) return fail("retry");
            if (retry.state === "available" && retry.originRun !== run) return fail("retry-run");
            retry = { originRun: retry.originRun, state: retry.state };
        }
        out.retry = retry;
    }
    if (hasOwn(value, "lines")) {
        if (!failureLinesValid(value.lines)) return fail("lines");
        out.lines = value.lines.slice();
    }
    return { ok: true, outcome: out };
}
