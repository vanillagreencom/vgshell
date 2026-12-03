# Sourced by scripts/sandbox-shots.sh.

scene_ai-usage_ships() { ships_plugin vgs.ai-usage; }

scene_ai-usage_order() { echo 8; }

scene_ai-usage_prelaunch() {
  shell_hidden_commands+=(claude codex)
}

scene_ai-usage_setup() {
  local usage_dir="$sandbox/shots-ai-usage" fixtures="$checkout/scripts/fixtures/ai-usage"
  local plugin="$repo/shell/plugins/vgs.ai-usage" states=false unread=false
  mkdir -- "$usage_dir" || return
  printf 'shots\n' >"$usage_dir/mode" || return
  spawn "$usage_dir/endpoint.log" "$node_bin" "$fixtures/endpoint.js" "$usage_dir/port" "$usage_dir/mode" "$usage_dir/requests" || return
  usage_port() { if [[ -s $usage_dir/port ]]; then echo ready; else echo waiting; fi; }
  expect_poll "the stand-in usage endpoint listens" ready usage_port
  [[ -s $usage_dir/port ]] || return 1

  # Qt resolves the helper relative to the plugin's loaded files. The
  # scanner publishes their copies beneath Registry.qml's private runtime
  # directory. Prove which snapshot owns a usage helper before routing it.
  # Jarvis ships the same relative filename and keeps its own Node command.
  # loads: scripts/fixtures/ai-usage/*.js scripts/fixtures/ai-usage/codex scripts/fixtures/ai-usage/secret-tool shell/plugins/vgs.ai-usage/backend/usage.js shell/plugins/vgs.ai-usage/manifest.json shell/plugins/vgs.jarvis/manifest.json -- the private Node command identifies the copied usage helper before redirecting to the local fixture
  {
    printf '#!/usr/bin/env bash\nnode=%q\nreader=%q\nport=%q\ntree=%q\nfixture_home=%q\nruntime=%q\nplugin=%q\n' \
      "$node_bin" "$fixtures/read-local.js" "$usage_dir/port" "$repo" "$home" "$rt_dir" "$plugin"
    cat <<'SH'
set -euo pipefail
helper="${1:-}"
stock="$plugin/backend/usage.js"
case "$helper" in
  "$stock") ;;
  "$runtime/"*/backend/usage.js)
    relative="${helper#"$runtime"/}"
    manifest="${helper%/backend/usage.js}/manifest.json"
    if [[ ! $relative =~ ^vgshell-sources-[0-9]+/[0-9a-f]{64}/backend/usage\.js$ ||
          ! -f $manifest || -L $manifest || ! -f $helper || -L $helper ]]; then
      printf 'ai-usage: fixture=snapshot-path\n' >&2
      exit 1
    fi
    if cmp -s -- "$tree/shell/plugins/vgs.jarvis/manifest.json" "$manifest"; then
      exec "$node" "$@"
    fi
    if ! cmp -s -- "$plugin/manifest.json" "$manifest" || ! cmp -s -- "$stock" "$helper"; then
      printf 'ai-usage: fixture=snapshot-unproved\n' >&2
      exit 1
    fi ;;
  *) exec "$node" "$@" ;;
esac
exec "$node" "$reader" "$port" "$tree" "$fixture_home" "$@"
SH
  } >"$usage_dir/node" || return
  chmod 755 "$usage_dir/node" || return
  ln -sT -- "$usage_dir/node" "$shim/node" || return
  ln -sfn -- "$fixtures/codex" "$shim/codex" || return

  [[ " ${scenes[*]} " != *" ai-usage-states "* ]] || states=true
  [[ " ${scenes[*]} " != *" ai-usage-hide "* ]] || unread=true
  python3 - "$home" "$states" "$unread" <<'PYSEED' || { fail "planting the AI Usage accounts and settings failed"; return 1; }
import json
import os
from pathlib import Path
import sys
import time

home = Path(sys.argv[1])
show_states, show_unread = (choice == "true" for choice in sys.argv[2:])
os.umask(0o077)

def put(file, value):
    path = home / file
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(value))

def claude(folder, plan, email=None):
    if email:
        put(f"{folder}/.claude.json", {"oauthAccount": {"emailAddress": email}})
    # The endpoint's shots mode distinguishes its two special Claude replies
    # by these synthetic tokens. No account can sign in with them.
    put(f"{folder}/.credentials.json", {"claudeAiOauth": {
        "accessToken": "stand-in-" + folder[1:], "expiresAt": int(time.time() * 1000) + 3600000,
        "scopes": ["user:inference"], "subscriptionType": plan,
    }})

claude(".claude", "max")
claude(".claude-work", "pro")
if show_states:
    claude(".claude-full", "max", "full@example.invalid")
    claude(".claude-limited", "pro", "limited@example.invalid")
if show_unread:
    put(".claude-unread/.credentials.json", {"claudeAiOauth": "unreadable"})
    put(".claude-unread/.claude.json", {"oauthAccount": {"emailAddress": "unread@example.invalid"}})

put(".codex/auth.json", {"OPENAI_API_KEY": None, "tokens": {"access_token": "stand-in-codex"}})
(home / ".codex/stand-in-mode").write_text("relative\n")
put(".codex-api/auth.json", {"OPENAI_API_KEY": "stand-in-codex-api"})
(home / ".codex-api/stand-in-mode").write_text("api-key\n")
put(".copilot/config.json", {"lastLoggedInUser": {"host": "https://github.com", "login": "octo-user"},
                            "copilotTokens": "stand-in-copilot"})
put("secret-tool-map.json", {"vgs-ai-usage:ai-gateway": "stand-in-gateway"})

profile = home / ".config/vgshell/shell.json"
config = json.loads(profile.read_text())
plugins = config.setdefault("plugins", [])
settings = next((row for row in plugins if row["id"] == "vgs.ai-usage"), None)
if settings is None:
    settings = {"id": "vgs.ai-usage"}
    plugins.append(settings)
settings["aiGateway"] = True
pending = profile.with_suffix(".next")
pending.write_text(json.dumps(config))
pending.replace(profile)
PYSEED
  expect "AI Usage's gateway setting reloads" ok ipc shell reloadConfig
  tree_rescan "the AI Usage stand-ins are scanned"
  expect "enabling AI Usage for its dropdown is allowed" ok ipc shell setPluginEnabled vgs.ai-usage true
  expect "AI Usage's widget is placed" ok ipc shell setPluginPlaced vgs.ai-usage true
  expect_poll "AI Usage's service is built" True record_exists vgs.ai-usage
  usage_shot_states() {
    ipc smoke readInstance service vgs.ai-usage usage | py_reply 'import json,sys
u=json.load(sys.stdin)
print("none" if u is None else json.dumps(sorted([a["provider"], a["state"]] for a in u["accounts"])))'
  }
  local want
  want="$(python3 -c 'import json,sys
rows=[["claude","ok"]]*2+[["codex","no-plan"],["codex","ok"],["copilot","ok"],["gateway","ok"]]
if sys.argv[1]=="true": rows += [["claude","ok"],["claude","limited"]]
if sys.argv[2]=="true": rows += [["claude","failed"]]
print(json.dumps(sorted(rows)))' "$states" "$unread")" || return
  expect_poll "every planted account reads" "$want" usage_shot_states
  expect_poll "AI Usage's widget shows" true ipc smoke readInstance "$(bar_key)" vgs.ai-usage visible
}

scene_ai-usage() { # MODE
  local at y
  expect "enabling AI Usage for its dropdown is allowed" ok ipc shell setPluginEnabled vgs.ai-usage true
  expect "AI Usage's widget is placed" ok ipc shell setPluginPlaced vgs.ai-usage true
  expect_poll "AI Usage's widget shows" true ipc smoke readInstance "$(bar_key)" vgs.ai-usage visible
  click_centre "$(bar_key)" vgs.ai-usage || fail "opening AI Usage from its widget failed"
  expect_poll "the widget opens its panel over its accounts" True usage_shot_rows
  park_pointer
  take "ai-usage-$1-panel"
  # The reset calendar, opened and closed again by a click on its button.
  usage_shot_calendar_click || fail "the click that opens the reset calendar failed"
  expect_poll "the reset calendar opens" true ipc smoke readInstance panel vgs.ai-usage calendarOpen
  expect_poll "the reset calendar lists its days" True usage_shot_calendar
  park_pointer
  take "ai-usage-$1-calendar"
  usage_shot_calendar_click || fail "the click that closes the reset calendar failed"
  expect_poll "the reset calendar closes" false ipc smoke readInstance panel vgs.ai-usage calendarOpen
  park_pointer
  at="$(ipc smoke scrollTo panel vgs.ai-usage 0)" || at=""
  if y="$(python3 -c 'import json,sys; _, content, view = json.loads(sys.argv[1]); print(int(content - view)) if content - view > 2 else sys.exit(1)' "$at" 2>/dev/null)"; then
    ipc smoke scrollTo panel vgs.ai-usage "$y" >/dev/null || fail "the AI Usage panel did not scroll"
    take "ai-usage-$1-panel-scrolled"
    ipc smoke descendantGeometry panel vgs.ai-usage >"$out/ai-usage-$1-items.json"
  else
    fail "the AI Usage panel does not scroll: $at"
  fi
  expect "AI Usage's panel hides" ok ipc shell hide panel vgs.ai-usage
  expect_poll "AI Usage's panel is gone" absent ipc smoke readInstance panel vgs.ai-usage rows
}
