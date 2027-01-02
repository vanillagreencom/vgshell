# Sourced by scripts/sandbox-shots.sh.

scene_package-review-failed_ships() { [[ -f $tree/bin/lib/pkg-review.sh ]]; }

# The tree's own package step and review, in the review fixture's world of
# stand-ins (scripts/fixtures/pkg-review/world.js), with the real gum. No
# view reaches a package manager, an agent or a sign-in. It draws:
#   messages    a review that passed beside a sign-in warning
#   accounts    a review that failed, with other signed-in Claude accounts
#   signed-out  Codex signed out, with no other account signed in
scene_package-review-failed() { # MODE
  local mode="$1" world="$sandbox/package-review-failed-$1" gum_bin view offer='Should an AI check them first?'
  ! tree_has bin/lib/pkg-review.sh 'Review before installation?' || offer='Review before installation?'
  gum_bin="$(command -v gum)" || { fail "package-review-failed: gum is missing"; return 1; }
  terminal_world_style "$world" || { fail "the package review terminal colours could not be rendered"; return 1; }
  # Answers the review offer. The next question is the one the shot waits for.
  printf '#!/usr/bin/env bash\noffer=%q\n' "$offer" >"$world/gum" || return 1
  cat >>"$world/gum" <<'REVIEWGUM' || return 1
if [[ ${1:-} == choose ]]; then
  if [[ $* == *"$offer"* ]]; then echo Review; exit 0; fi
  : >"$TERMINAL_SHOT_READY"
fi
exec "$REVIEW_GUM" "$@"
REVIEWGUM
  cat >"$world/claude" <<'REVIEWCLAUDE' || return 1
#!/usr/bin/env node
"use strict";
const fs = require("node:fs"), path = require("node:path");
if (require(process.env.REVIEW_FIXTURE + "/status-command.js").handleStatus("claude", process.argv.slice(2))) return;
console.error("Warning: this sign-in can end at any time from now until 2026-12-29. Renewing it does not move that date. Run claude auth login now, or use claude setup-token for unattended jobs.");
if (process.env.REVIEW_VIEW === "accounts") {
    console.log("Claude Code can't use your Claude subscription, usually because your plan has ended or a payment is past due.");
    process.exit(1);
}
const folder = /The review directory is `([^`]+)`/.exec(process.argv.at(-1))[1];
fs.writeFileSync(path.join(folder, "verdict"), "verdict clean\n", { mode: 0o600 });
REVIEWCLAUDE
  # The build starts once the review passed: the last thing that view draws.
  cat >"$world/makepkg" <<'REVIEWMAKEPKG' || return 1
#!/usr/bin/env bash
if [[ $* == *--verifysource* ]]; then : >"$TERMINAL_SHOT_READY"; sleep 600; fi
exec "$REVIEW_MAKEPKG" "$@"
REVIEWMAKEPKG
  # world.js removes its world's folders as its process ends, so the process
  # that makes the world runs the step.
  cat >"$world/step.js" <<'REVIEWSTEP' || return 1
"use strict";
const fs = require("node:fs"), path = require("node:path"), cp = require("node:child_process");
const [fixture, scene, gum, view] = process.argv.slice(2);
const status = {
    messages: { "claude/default": true },
    accounts: { "claude/default": true, "claude/.claude-work": true, "claude/.claude-home": true, "codex/default": false },
    "signed-out": { "claude/default": false, "codex/default": false }
}[view];
const world = require(fixture + "/world.js").create(path.join(scene, view), { settings: { agent: view === "signed-out" ? "codex" : "claude", command: "" } });
for (const account of Object.keys(status).filter(key => key.startsWith("claude/")))
    fs.mkdirSync(path.join(world.env.HOME, account === "claude/default" ? ".claude" : path.basename(account)));
const tools = path.join(world.root, "tools"), makepkg = path.join(world.root, "fixture-tools/makepkg");
fs.mkdirSync(path.dirname(makepkg));
fs.renameSync(path.join(tools, "makepkg"), makepkg);
for (const tool of ["gum", "claude", "makepkg"]) {
    // The world's tool is a link to the fixture: replace the link itself.
    fs.rmSync(path.join(tools, tool), { force: true });
    fs.copyFileSync(path.join(scene, tool), path.join(tools, tool));
    fs.chmodSync(path.join(tools, tool), 0o755);
}
// The views read the terminal's own width and cursor through stty, which an
// older tree's world lacks.
if (!fs.existsSync(path.join(tools, "stty"))) fs.symlinkSync("/usr/bin/stty", path.join(tools, "stty"));
// The presenter's own colours and block mark, over the world's environment.
const shown = Object.fromEntries(Object.entries(process.env).filter(([key]) => /^(?:VGS_TUI_|GUM_|COLORTERM$|TERMINAL_SHOT_READY$)/.test(key)));
const step = cp.spawnSync(world.owner, ["run", "install", "--manager", "aur", "widget"], { stdio: "inherit",
    env: { ...world.env, ...shown, LC_ALL: "C.UTF-8", REVIEW_STATUS: JSON.stringify(status), REVIEW_VIEW: view, REVIEW_FIXTURE: fixture, REVIEW_GUM: gum, REVIEW_MAKEPKG: makepkg } });
process.exit(step.status ?? 1);
REVIEWSTEP
  for view in messages accounts signed-out; do
    terminal_shot "$world" "package-review-failed-$mode-$view" org.vgs.tui.tall 'Package review' \
      "$repo/bin/vgshell-tui" present --presentation plain -- "$node_bin" "$world/step.js" "$repo/scripts/fixtures/pkg-review" "$world" "$gum_bin" "$view" || return
    printf '%s\t%s\t%s\t%s\n' "$mode" "$view" "$capture_source" 'real package step and gum in kitty; stand-in agents and package commands' >>"$SHOT_DIR/package-review-failed-states.tsv"
  done
}
