# Sourced by scripts/sandbox-shots.sh.

scene_jarvis-model_ships() { [[ $manager_scene == settings && $has_tab_pages == true ]] && ships_plugin vgs.jarvis; }
scene_jarvis-model_plan() { need_setup bar settings jarvis-model; }
scene_jarvis-model_prelaunch() {
  scene_settings_prelaunch
  shell_hidden_commands+=(nvidia-smi ollama)
}

# Sample only the nested shell with Settings closed and open. The interval is a
# measurement window, never a readiness wait. Record both endpoints and
# reject a reused PID, not a noisy reading.
jarvis_model_idle() {
  timeout 40s python3 - "$shell_qs_pid" "$capture_source" "$1" "$2" <<'PY'
import os, sys, time
from pathlib import Path
pid, source, mode, view = sys.argv[1:]
def sample():
    fields = Path("/proc", pid, "stat").read_text().rsplit(")", 1)[1].split()
    return int(fields[19]), int(fields[11]) + int(fields[12]), int(fields[21])
start = time.monotonic()
first, ticks, rss = sample()
time.sleep(30)
last, end, memory = sample()
if first != last:
    raise RuntimeError("the nested shell changed during the idle sample")
elapsed = time.monotonic() - start
hz = os.sysconf("SC_CLK_TCK")
cpu = 100 * (end - ticks) / (hz * elapsed)
print(f"jarvis-model idle source={source} mode={mode} view={view} seconds={elapsed:.3f} "
      f"ticks={end-ticks} hz={hz} cpu_percent={cpu:.3f} rss_pages={rss},{memory} page_bytes={os.sysconf('SC_PAGE_SIZE')}")
PY
}

# The sandbox copy answers only model status from this fixture. The setup
# window uses the product's plan over a stand-in card and server. Its own
# private script refuses every verb except choices and plan, even on a stray confirmation.
jarvis_model_fixture() { # WORLD PLUGIN
  python3 -I - "$1" "$2" <<'PY'
import importlib.machinery, importlib.util, json, sys
from pathlib import Path
world, plugin = map(Path, sys.argv[1:])
script = plugin / "setup-local"
loader = importlib.machinery.SourceFileLoader("setup_local", str(script))
spec = importlib.util.spec_from_loader(loader.name, loader)
engine = importlib.util.module_from_spec(spec)
loader.exec_module(engine)
value = json.loads((plugin / "artifacts.json").read_text())
row = value["localModels"]["models"][0]
engine.model_row = lambda *args: row
engine.model_room_available = lambda *args: 24000
engine.card_memory = lambda *args: (24000 * 2**20, 0)
engine.model_settings = lambda *args: {"active": None, "backups": []}
engine.listener = lambda: 1000
engine.ollama_action = lambda *args: "ready"
engine.models = lambda path: []
engine.require_version = engine.require_card = engine.model_room = lambda *args: None
engine.model_folder = lambda owner: world
status = engine.model_status(None, value, world, world)
assert status["action"] == "setup" and status["tone"] == "info" and row["name"] in status["text"], status
choices = engine.model_choices(None, value, world, world)
plan = engine.model_plan(None, value, world, world, "unused", row["id"])
assert any(row["license"] in line for line in plan[2:])
(world / "plan").write_text("\n".join(plan) + "\n")
(world / "setup-local").write_text(
    "import sys\n"
    f"if sys.argv[1:] == ['model', 'choices']: print({chr(10).join(choices)!r})\n"
    f"elif sys.argv[1:3] == ['model', 'plan'] and sys.argv[-1] == {row['id']!r}: print({(world / 'plan').read_text()!r}, end='')\n"
    "else: raise SystemExit(71)\n")
(world / "original").write_bytes(script.read_bytes())
source = script.read_text()
marker = "    if args.verb == \"model\":"
assert source.count(marker) == 1
script.write_text(source.replace(marker, marker + "\n"
    f"        if args.tier == 'status': print({json.dumps(status)!r}); return\n"
    "        raise SystemExit(71)"))
PY
}

jarvis_model_offer() {
  ipc smoke setupRows "$settings_kind" vgs.settings | py_reply 'import json,sys
rows = [row for row in json.load(sys.stdin) if row["key"] == "localModel"]
print(len(rows) == 1 and any(b["tui"] == "setup-model" and b["enabled"] for b in rows[0]["buttons"])
      and any("GB" in line for line in rows[0]["lines"] + [rows[0]["text"]]))'
}

scene_jarvis-model() { # MODE
  local world="$sandbox/jarvis-model-$1" plugin="$repo/shell/plugins/vgs.jarvis" page="jarvis-model-$1"
  # harness.sh rebinds repo to the private tree. Refuse the caller checkout
  # and any link out of the sandbox before touching the model script.
  [[ $repo == "$sandbox/repo" && $(realpath -e -- "$plugin/setup-local") == "$plugin/setup-local" ]] || return 1
  mkdir -p -- "$world" || return 1
  jarvis_setup_requirements || return 1
  if tree_has shell/plugins/vgs.jarvis/manifest.json '"localModel":'; then
    jarvis_model_fixture "$world" "$plugin" || return 1
  fi
  tree_rescan "the local model stand-ins are scanned"
  expect "Jarvis enables for its model page" ok ipc shell setPluginEnabled vgs.jarvis true
  expect_poll "Jarvis answers before the idle sample" ready jarvis_started
  close_notices
  jarvis_model_idle "$1" closed || return 1
  expect "Settings opens for the model page" ok ipc shell summon "$settings_kind" vgs.settings '{}'
  expect_poll "Settings maps for the model page" 1 settings_count
  expect "Settings opens Jarvis" ok ipc smoke invokeInstance "$settings_kind" vgs.settings openPlugin vgs.jarvis
  expect_poll "the Jarvis page is shown" '"vgs.jarvis"' settings_page
  page_setup
  if [[ -f $world/original ]]; then
    local before="$failures"
    shots_baseline_safety expect_poll "the model offer shows its size and setup button" True jarvis_model_offer || return 1
    [[ $failures == "$before" ]] || return 1
  fi
  jarvis_anchor_shot "$page" SectionHeader "AI model"
  jarvis_model_idle "$1" open || return 1
  page_state_record "$page" "$1" vgs.jarvis
  settings_close
  expect "Jarvis disables after the model page" ok ipc shell setPluginEnabled vgs.jarvis false
  expect_poll "the model page's daemon is gone" absent ipc smoke jarvisProcess
  if [[ -f $world/original ]]; then
    cp -- "$world/original" "$plugin/setup-local" || return 1
    terminal_world_style "$world" || return 1
    terminal_world_gum "$world" choose || return 1
    cp -R -- "$plugin/tui" "$world/tui" || return 1
    terminal_shot "$world" "$page-question" org.vgs.tui 'AI model on this computer' \
      env VGS_PLUGIN_DIR="$world" VGS_TUI_LIB="$repo/bin/lib/tui.sh" VGS_PLUGIN_ID=vgs.jarvis \
      "$BASH" "$world/tui/setup-model.sh" || return 1
  fi
  jarvis_restore_requirements
}
