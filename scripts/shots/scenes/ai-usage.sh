# Sourced by scripts/sandbox-shots.sh.

scene_ai-usage_ships() { ships_plugin vgs.ai-usage; }

scene_ai-usage_order() { echo 8; }

scene_ai-usage_prelaunch() {
  shell_hidden_commands+=(claude codex)
}

scene_ai-usage_setup() {
      # The usage helper of the sandbox's copy asks the endpoint stand-in,
      # its origin edited as rows/ai-usage.sh edits it, and Codex's sign-in
      # is read through the Codex stand-in; spawn's process group ends with
      # the sandbox. Each account's figures and reset times are the
      # stand-ins' answers relative to the request.
      usage_dir="$sandbox/shots-ai-usage"
      mkdir -p -- "$usage_dir"
      printf 'relative\n' >"$usage_dir/mode"
      spawn "$usage_dir/endpoint.log" "$node_bin" "$checkout/scripts/fixtures/ai-usage/endpoint.js" "$usage_dir/port" "$usage_dir/mode" "$usage_dir/requests"
      usage_port() { if [[ -s $usage_dir/port ]]; then echo ready; else echo waiting; fi; }
      expect_poll "the stand-in usage endpoint listens" ready usage_port
      python3 "$checkout/scripts/smoke/fixtures/ai-usage/edit.py" "$repo/shell/plugins/vgs.ai-usage/backend/usage.js" 'const ORIGIN = "https://api.anthropic.com";' "const ORIGIN = \"http://127.0.0.1:$(cat -- "$usage_dir/port")\";" || fail "pointing the usage helper at the stand-in failed"
      ln -sfn -- "$checkout/scripts/fixtures/ai-usage/codex" "$shim/codex"
      # Published gateway-shaped and Copilot-shaped readings plant API
      # billing and a Copilot card with its details without a keyring or a
      # live Vercel or GitHub request, in this sandbox copy alone.
      python3 "$checkout/scripts/smoke/fixtures/ai-usage/edit.py" "$repo/shell/plugins/vgs.ai-usage/backend/usage.js" '    return { accounts, partial, gatewayKey };' '    accounts.push({ id: "gateway-shots", provider: "gateway", label: "AI Gateway", email: "", state: "ok", windows: [{ name: "credits", usedPercent: 64, resetsAt: null }], credits: null, details: { gateway: { balance: 36, totalUsed: 64 } } });
    accounts.unshift({ id: "copilot-shots", provider: "copilot", email: "octo-user", state: "ok", windows: [{ name: "credits", usedPercent: 82.8, resetsAt: Date.now() + 1101600000 }], credits: { unit: "credits", used: 828000, granted: 1000000, monthUsed: 828000 }, details: { copilotRenewsAt: Date.now() + 1101600000, copilotMonthUsed: 828000 } });
    return { accounts, partial, gatewayKey };' || fail "planting the API gateway and Copilot readings failed"
      usage_shot_want='["no-plan", "ok", "ok", "ok", "ok", "ok"]'
      if [[ " ${scenes[*]} " == *" ai-usage-states "* ]]; then
        # For ai-usage-states, two Claude Code readings ahead of the others:
        # one at its full weekly limit, and one whose first read Claude
        # turned away, so it holds no figures. The ai-usage scene, named
        # beside it, draws them too.
        python3 "$checkout/scripts/smoke/fixtures/ai-usage/edit.py" "$repo/shell/plugins/vgs.ai-usage/backend/usage.js" '    return { accounts, partial, gatewayKey };' '    accounts.unshift({ id: "claude-full", provider: "claude", label: "Claude Code", email: "full@example.invalid", state: "ok", windows: [{ name: "five_hour", usedPercent: 42, resetsAt: Date.now() + 19800000 }, { name: "seven_day", usedPercent: 100, resetsAt: Date.now() + 280800000 }, { name: "seven_day_fable", usedPercent: 12, resetsAt: Date.now() + 280800000 }], credits: null, details: {} },
          { id: "claude-limited", provider: "claude", label: "Claude Code", email: "limited@example.invalid", state: "limited", windows: [], credits: null, details: {} });
    return { accounts, partial, gatewayKey };' || fail "planting the AI Usage states failed"
        usage_shot_want='["limited", "no-plan", "ok", "ok", "ok", "ok", "ok", "ok"]'
      fi
      if [[ " ${scenes[*]} " == *" ai-usage-hide "* ]]; then
        # For ai-usage-hide, a Claude Code folder whose sign-in file holds
        # no sign-in the helper can read, beside a profile naming its
        # email. The ai-usage scene, named beside it, draws it too.
        python3 - "$home" <<'PY' || fail "planting the unreadable Claude Code sign-in failed"
import json, os, sys
folder = os.path.join(sys.argv[1], ".claude-unread")
os.makedirs(folder, exist_ok=True)
json.dump({"claudeAiOauth": "unreadable"}, open(os.path.join(folder, ".credentials.json"), "w"))
json.dump({"oauthAccount": {"emailAddress": "unread@example.invalid"}}, open(os.path.join(folder, ".claude.json"), "w"))
PY
        usage_shot_want="$(python3 -c 'import json,sys; print(json.dumps(sorted(json.loads(sys.argv[1]) + ["failed"])))' "$usage_shot_want")"
      fi
      python3 - "$home" <<'PY' || fail "planting the AI Usage sign-ins failed"
import json, os, sys, time
home = sys.argv[1]
for folder, plan in ((".claude", "max"), (".claude-work", "pro")):
    os.makedirs(os.path.join(home, folder), exist_ok=True)
    token = "sk-ant-oat01-shots-" + folder.strip(".") + "-" + "0" * 16
    json.dump({"claudeAiOauth": {"accessToken": token, "refreshToken": "shots-refresh", "expiresAt": int(time.time() * 1000) + 3600000,
               "scopes": ["user:inference"], "subscriptionType": plan}}, open(os.path.join(home, folder, ".credentials.json"), "w"))
os.makedirs(os.path.join(home, ".codex"), exist_ok=True)
json.dump({"OPENAI_API_KEY": None, "tokens": {"access_token": "shots-access"}}, open(os.path.join(home, ".codex", "auth.json"), "w"))
open(os.path.join(home, ".codex", "stand-in-mode"), "w").write("relative\n")
os.makedirs(os.path.join(home, ".codex-api"), exist_ok=True)
json.dump({"OPENAI_API_KEY": "shots-api-key"}, open(os.path.join(home, ".codex-api", "auth.json"), "w"))
open(os.path.join(home, ".codex-api", "stand-in-mode"), "w").write("api-key\n")
PY
      # The planted AI Gateway reading draws a card only with AI Gateway
      # credits on (UsageView.js shownProvider), which the manifest leaves
      # off, so this copy's default turns them on.
      python3 - "$repo/shell/plugins/vgs.ai-usage/manifest.json" <<'PY' || fail "turning on AI Gateway credits failed"
import json, sys
path = sys.argv[1]
manifest = json.load(open(path))
assert manifest["settings"]["aiGateway"] is False, "the shipped default changed"
manifest["settings"]["aiGateway"] = True
json.dump(manifest, open(path, "w"))
PY
      tree_rescan "the AI Usage stand-ins are scanned"
      expect "enabling AI Usage for its dropdown is allowed" ok ipc shell setPluginEnabled vgs.ai-usage true
      expect "AI Usage's widget is placed" ok ipc shell setPluginPlaced vgs.ai-usage true
      expect_poll "AI Usage's service is built" True record_exists vgs.ai-usage
      usage_shot_states() { ipc smoke readInstance service vgs.ai-usage usage | py_reply 'import json,sys; u=json.load(sys.stdin); print("none" if u is None else json.dumps(sorted(a["state"] for a in u["accounts"])))'; }
      expect_poll "every planted account reads" "$usage_shot_want" usage_shot_states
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
