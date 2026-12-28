// The write limit each shipped review agent's launch carries
// (PackageReview.reviewCommand), judged for the claude and codex stand-ins:
// Claude adds this review's evidence folder as its one working directory
// beside its start folder, and its one rule names that review's verdict in
// the absolute //path form; Codex runs without its screen in this review's
// evidence folder, its shell read-only, no escalation approved, the
// account's allow rules, hooks, plugins, connected apps and notifier off,
// its verdict its final message, which the prompt's end asks for, and its
// events typed, and no -C/--cd moves its root and no --add-dir adds a
// writable one. ARGS end with the prompt, which names the review directory.
// Returns null when the launch carries the limit, else the refusal line.
"use strict";
const fs = require("node:fs"), path = require("node:path");
const { VERDICT_REPLY_PROMPT } = require("../../../bin/lib/qml-library.js").load(path.resolve(__dirname, "../../../shell/Core/PackageReview.js"));
const sameFolder = (a, b) => { try { return fs.realpathSync(a) === fs.realpathSync(b); } catch (_) { return false; } };
function agentArgvRefusal(name, args, cwd) {
    const reviewDir = /The review directory is `([^`]+)`/.exec(args.at(-1) || "")?.[1], words = args.slice(0, -1);
    if (name === "claude") {
        const rules = words.filter(arg => arg.startsWith("--allowedTools")), rule = /^--allowedTools=Edit\(\/(\/.+)\)$/.exec(rules[0] || "");
        const added = words.filter(arg => arg.startsWith("--add-dir")), folder = /^--add-dir=(\/.+)$/.exec(added[0] || "");
        if (rules.length === 1 && rule && added.length === 1 && folder && reviewDir && sameFolder(folder[1], reviewDir)
            && path.basename(rule[1]) === "verdict" && sameFolder(path.dirname(rule[1]), reviewDir)) return null;
        return "fixture: claude review access rules=" + JSON.stringify(rules) + " added=" + JSON.stringify(added) + " cwd=" + cwd + " review=" + reviewDir;
    }
    const roots = words.filter(arg => /^(-C|--cd|--add-dir)/.test(arg));
    const limits = words[0] === "exec"
        && [["--sandbox", "read-only"], ["-c", "approval_policy=never"], ["-c", "notify=[]"], ["--disable", "hooks"], ["--disable", "plugins"], ["--disable", "apps"]]
            .every(([flag, value]) => words.some((word, at) => word === flag && words[at + 1] === value))
        && ["--ignore-rules", "--skip-git-repo-check", "--output-last-message=verdict", "--json"].every(word => words.includes(word));
    const asked = (args.at(-1) || "").endsWith(VERDICT_REPLY_PROMPT);
    if (limits && asked && !roots.length && reviewDir && sameFolder(cwd, reviewDir)) return null;
    return "fixture: codex limits=" + limits + " verdict-asked=" + asked + " cwd=" + cwd + " roots=" + JSON.stringify(roots) + " review=" + reviewDir;
}
module.exports = { agentArgvRefusal };
