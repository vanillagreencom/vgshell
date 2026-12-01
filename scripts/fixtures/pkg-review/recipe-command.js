#!/usr/bin/env node
// Recipe fixture stand-in for pacman, paru, claude and codex in the
// pkg-review world (world.js): it answers the calls that carry one recipe
// fixture, RECIPE_FIXTURE (scripts/fixtures/pkg-review/recipes/<name>), and
// hands every other call to the world's command.js unchanged.
//   pacman -Q -- NAME        not installed (exit 1) for a fixture with no old
//                            version, else NAME OLD
//   claude|codex PROMPT      refuses a launch without its review's write
//                            limit (agent-argv.js), else copies the review
//                            directory the prompt names to RECIPE_OUT/evidence,
//                            then supplies the replay verdict
"use strict";
const fs = require("node:fs"), path = require("node:path");
const name = path.basename(process.argv[1]), args = process.argv.slice(2);
const fixture = process.env.RECIPE_FIXTURE, out = process.env.RECIPE_OUT;
const meta = JSON.parse(fs.readFileSync(path.join(fixture, "fixture.json"), "utf8"));

if (name === "claude" || name === "codex") {
    const { accountFolder, handleStatus } = require("./status-command.js");
    if (handleStatus(name, args)) return;
    const review = /The review directory is `([^`]+)`/.exec(args.at(-1))?.[1];
    if (!review) throw new Error("recipe fixture: the prompt names no review directory");
    const savedCommand = JSON.parse(process.env.RECIPE_CUSTOM || "[]");
    const refusal = savedCommand.length ? (JSON.stringify(args.slice(0, -1)) === JSON.stringify(savedCommand) ? null : "saved command changed")
        : require("./agent-argv.js").agentArgvRefusal(name, args, process.cwd());
    if (refusal !== null) { process.stderr.write(refusal + "\n"); process.exit(5); }
    fs.cpSync(review, path.join(out, "evidence"), { recursive: true, verbatimSymlinks: true });
    const added = process.env.RECIPE_EXPECT_ADDED;
    let verdict = "verdict clean\n";
    if (added) {
        const delta = fs.readFileSync(path.join(review, "recipe", meta.pkgbase + ".diff"), "utf8");
        if (delta.split("\n").includes("+" + added)) verdict = `verdict flagged\nflag ${meta.package} PKGBUILD adds a download-and-run command.\n`;
    }
    fs.writeFileSync(path.join(out, "review-agent"), JSON.stringify({ name, folder: accountFolder(name) }));
    fs.writeFileSync(path.join(review, "verdict"), verdict, { mode: 0o600 });
    process.exit(0);
}
if (name === "pacman" && args.includes("-Q") && args.includes("--")) {
    const installed = process.env.RECIPE_INSTALLED || meta.old;
    const targets = args.slice(args.indexOf("--") + 1);
    if (installed !== null && targets.includes(meta.package)) process.stdout.write(`${meta.package} ${installed}\n`);
    process.exit(installed !== null && targets.length === 1 && targets[0] === meta.package ? 0 : 1);
}
require("./command.js");
