# The launcher's Change the home folder of Jarvis entry against the real daemon and
# launcher. The daemon's world seeds two ready homes (jarvis_world_home).
# With the first as the Home folder, the one home it can offer draws no
# entry. After a change to the second, the entry lists both, newest first.
# No latency ceiling. Reads poll once per nested IPC round trip.
# loads: shell/plugins/vgs.jarvis/backend/skills/*.md -- a run-time load by a computed name
# loads: .agents/skills/jarvis/* bin/lib/account-folders.js bin/lib/anchored.js bin/lib/qml-library.js -- a load past a process the row runs, or a copy
# loads: scripts/fixtures/jarvis/home.js -- a fixture a harness function the row calls starts or reads
set -euo pipefail
# shellcheck disable=SC2168 # smoke_row sources this file inside its function.
local jarvis_fixture_tree="" jarvis_fixture_shim="" jarvis_fixture_name="" jarvis_fixture_revision=""
jarvis_fixture_begin
expected_errors+=("${dictation_absent_errors[@]}")
jarvis_world_home "$jarvis_fixture_tree" HomeOne HomeTwo || fail "the daemon's fixture Jarvis homes cannot be seeded"
homes_config="$home/.config/vgshell/shell.json"
cp -- "$homes_config" "$sandbox/jarvis-homes-config.json"

homes_setting() { # FOLDER
  user_config_write python3 - "$homes_config" "$1" <<'PY'
import json, sys
from pathlib import Path
value = json.loads(Path(sys.argv[1]).read_text())
row = next((r for r in value.setdefault("plugins", []) if r["id"] == "vgs.jarvis"), None)
if row is None:
    row = {"id": "vgs.jarvis"}; value["plugins"].append(row)
row["home"] = sys.argv[2]
print(json.dumps(value))
PY
}
# Whether the daemon's homes reached the Home folder choices: FOLDER is
# offered there, which every homes message the daemon sends after it
# remembers the folder carries.
homes_offered() { # FOLDER
  ipc smoke jarvisProcess | py_reply '
import json,sys
choices=json.load(sys.stdin)["status"].get("homes") or []
print(any(choice["value"] == sys.argv[1] for choice in choices))
' "$1"
}
homes_rows() {
  ipc smoke jarvisProcess | py_reply 'import json,sys; print(json.dumps([row["label"] for row in json.load(sys.stdin)["status"].get("homeRows") or []]))'
}
homes_launcher_rows() { ipc smoke launcherRows overlay vgs.launcher | py_reply 'import json,sys; t=sys.stdin.read(); print(json.dumps(json.loads(t)) if t.startswith("[") else t.strip())'; }
# The launcher's menu rows whose label holds "home folder of Jarvis".
homes_entries() { homes_launcher_rows | py_reply 'import json,sys; print(json.dumps([l for k, l, d in json.load(sys.stdin) if k == "menu" and "home folder of Jarvis" in l]))'; }
homes_row_labels() { homes_launcher_rows | py_reply 'import json,sys; print(json.dumps([[k, l] for k, l, d in json.load(sys.stdin)]))'; }
# `settled` once the launcher has read its menus and rows and holds the
# query, so the rows it draws are the search's.
homes_launcher_settled() {
  local ready loaded query
  ready="$(ipc smoke readInstance overlay vgs.launcher menusReady)" || return 1
  loaded="$(ipc smoke readInstance overlay vgs.launcher rowsLoaded)" || return 1
  query="$(ipc smoke readInstance overlay vgs.launcher filterText)" || return 1
  if [[ $ready == true && $loaded == true && $query == '"jarvis home"' ]]; then echo settled; else echo "pending ready=$ready loaded=$loaded query=$query"; fi
}
# Down to the row KIND LABEL, then Return on it.
homes_pick() { # KIND LABEL
  local index n keys=()
  index="$(homes_launcher_rows | py_reply 'import json,sys; r=[i for i, x in enumerate(json.load(sys.stdin)) if x[0] == sys.argv[1] and x[1] == sys.argv[2]]; print(r[0] if r else "none")' "$1" "$2")" || return 1
  [[ $index =~ ^[0-9]+$ ]] || { fail "no launcher row $1 $2 to pick: $index"; return 1; }
  for ((n = 0; n < index; n++)); do keys+=(-k Down); done
  if ((index > 0)); then type_keys "${keys[@]}" || return 1; fi
  type_keys -k Return
}
homes_launcher_open() { # LABEL
  expect "the launcher searches for the Jarvis home entry $1" ok ipc shell summon overlay vgs.launcher '{"query":"jarvis home"}'
  expect_poll "the launcher holds the keyboard $1" true ipc smoke activeFocusIn overlay vgs.launcher
  expect_poll "the launcher's search has read its rows $1" settled homes_launcher_settled
}
homes_launcher_close() { # LABEL
  expect "the launcher closes $1" ok ipc shell hide overlay vgs.launcher
  expect_poll "the launcher is gone $1" 0 layer_count vgs:overlay
}

expect "enabling the launcher for the Jarvis home entry is allowed" ok ipc shell setPluginEnabled vgs.launcher true
expect_poll "the launcher service is built for the Jarvis home entry" True record_exists vgs.launcher
jarvis_setup_requirements "$jarvis_fixture_shim"
rescan "the shell finds Jarvis's required commands"
homes_setting "~/HomeOne"
expect "the first home reaches the shell" ok ipc shell reloadConfig
jarvis_enable

expect_poll "the daemon offers the first home" True homes_offered "~/HomeOne"
expect "one home publishes no launcher rows" '[]' homes_rows
homes_launcher_open "at one home"
expect "one home draws no Jarvis home entry" '[]' homes_entries
homes_launcher_close "at one home"

homes_setting "~/HomeTwo"
expect "the second home reaches the shell" ok ipc shell reloadConfig
expect_poll "the daemon offers the second home" True homes_offered "~/HomeTwo"
expect_poll "two homes publish both launcher rows, newest first" '["~/HomeTwo", "~/HomeOne"]' homes_rows
homes_launcher_open "at two homes"
expect_poll "two homes draw the entry, Change the home folder of Jarvis" '["Change the home folder of Jarvis"]' homes_entries
homes_pick menu "Change the home folder of Jarvis" || fail "opening the Jarvis home entry failed"
expect_poll "the entry lists both homes" '[["plugin", "~/HomeTwo"], ["plugin", "~/HomeOne"]]' homes_row_labels
homes_launcher_close "at two homes"

jarvis_disable
expect "disabling the launcher after the Jarvis home entry is allowed" ok ipc shell setPluginEnabled vgs.launcher false
expect_poll "the launcher service is gone after the Jarvis home entry" False record_exists vgs.launcher
user_config_restore "$sandbox/jarvis-homes-config.json"
expect "the configuration from before the row reaches the shell" ok ipc shell reloadConfig
jarvis_restore_requirements "$jarvis_fixture_shim"
row_log_read "$smoke_row_name: fixture shell log" "$instance_log"
stop_shell
start_shell "$repo" "$smoke_log_dir/jarvis-homes-stock.log"
