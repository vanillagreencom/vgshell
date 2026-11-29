# Sourced by scripts/sandbox-shots.sh, after the harness. The two-monitor
# workspaces world it draws: its readers, its workspace rules and its
# settings write.
#
# ws_pills OUTPUT [ID]: the drawn pills of the bar on OUTPUT, [[number,
# lit]] in number order, of widget ID: vgs.workspaces, or the Bar's
# vgs.bar/left-workspaces built-in in a tree from before it; "absent" when
# the bar draws none. ws_placed: each workspace Hyprland holds, by name, and
# the monitor it is on, special workspaces left out. ws_focused: the focused
# workspace's id. ws_rules LUA FIRST SECOND: gives the sandbox configuration
# workspace 1 on FIRST, and 2 (the default) and 3 on SECOND. ws_set JSON:
# merges JSON object JSON into vgs.workspaces's plugins row in the user file.
set -euo pipefail
ws_pills() { # OUTPUT [ID]
  ipc smoke itemValues "bar:$1" "${2:-vgs.workspaces}" BarItem text,active | py_reply 'import json,sys; v=json.load(sys.stdin); print(json.dumps(sorted([int(r["text"]), r["active"]] for r in v), separators=(",", ":")) if isinstance(v, list) else "absent")'
}
ws_placed() { hypr -j workspaces | py_reply 'import json,sys; print(json.dumps({w["name"]: w["monitor"] for w in json.load(sys.stdin) if not w["name"].startswith("special:")}, sort_keys=True, separators=(",", ":")))'; }
ws_focused() { hypr -j activeworkspace | py_reply 'import json,sys; print(json.load(sys.stdin)["id"])'; }
ws_rules() { # LUA FIRST SECOND
  local lua="$home/.config/hypr/hyprland.lua"
  if [[ $# != 3 || $1 != "$lua" ]]; then
    printf 'ws_rules: expected %s and two output names\n' "$lua" >&2
    return 2
  fi
  python3 - "$@" <<'PY'
import json
from pathlib import Path
import stat
import sys
import tempfile

path = Path(sys.argv[1])
first, second = sys.argv[2:]
if not first.isprintable() or not second.isprintable() or first == second:
    sys.exit(f"ws_rules: expected distinct printable output names, got {first!r} and {second!r}")
# Printable names use the same double-quote and backslash escapes in Lua and JSON.
first, second = (json.dumps(name, ensure_ascii=False) for name in (first, second))
rules = """local vgs_smoke_workspace_rules = {
    { workspace = "1", monitor = %s },
    { workspace = "2", monitor = %s, default = true },
    { workspace = "3", monitor = %s },
}
""" % (first, second, second)

try:
    if path.resolve(strict=True) != path or not path.is_file():
        sys.exit(f"ws_rules: expected an unlinked sandbox configuration at {path}")
    source = path.read_bytes()
    with tempfile.TemporaryDirectory(dir=path.parent, prefix=".workspace-rules.") as scratch:
        pending = Path(scratch) / path.name
        pending.write_bytes(rules.encode("utf-8") + source + b"\napply_smoke_workspace_rules(vgs_smoke_workspace_rules)\n")
        pending.chmod(stat.S_IMODE(path.stat().st_mode))
        pending.replace(path)
except OSError as error:
    sys.exit(f"ws_rules: could not prepare workspace rules for {path}: {error}")
PY
}
ws_set() { # JSON
  user_config_write python3 - "$home/.config/vgshell/shell.json" "$1" <<'PY'
import json, sys
config = json.load(open(sys.argv[1]))
rows = config.setdefault("plugins", [])
row = next((r for r in rows if r.get("id") == "vgs.workspaces"), None)
if row is None:
    row = {"id": "vgs.workspaces"}
    rows.append(row)
row.update(json.loads(sys.argv[2]))
print(json.dumps(config, indent=2))
PY
}
