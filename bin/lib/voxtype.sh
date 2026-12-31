#!/usr/bin/env bash
# Private transport and setup readings for dictation and the Voice screens.
vgs_voxtype_supervise() { # ROLE ARGV...
  # QProcess itself drains even a stream without a parser. Keep both raw
  # pipes here, outside Quickshell. A failed transport ends the child once;
  # The existing process-group owner also covers this child's life.
  exec python3 "$(dirname -- "${BASH_SOURCE[0]}")/voxtype.py" supervise "$@"
}

# Use the core's version, ownership and offer decisions at the point of use.
vgs_voxtype_judge() { # ROOT READING [ENGINE MODEL], voxtype stdout on stdin
  node -e '
    const fs = require("fs");
    const [root, reading, engine, model] = process.argv.slice(1);
    const core = require(root + "/bin/lib/qml-library.js").load(root + "/shell/Core/DictationModel.js");
    const text = fs.readFileSync(0, "utf8").trim();
    switch (reading) {
        case "version": console.log(core.versionOf(text)); break;
        case "ownership": console.log(core.ownershipOf(text)); break;
        case "migration": console.log(core.migrationOf(text, engine, model)); break;
        default: process.exit(2);
    }
  ' "$@"
}

# A Voice screen can outlive the package scan that admitted it.
vgs_voxtype_require() {
  local version
  if ! command -v voxtype >/dev/null; then
    printf 'vgs-voice: refused: voxtype=missing\n' >&2
    vgs_tui_error "Voice needs voxtype. Install it on the Voice page."
    exit 1
  fi
  if ! version="$(voxtype --version 2>/dev/null | vgs_voxtype_judge "${VGS_TUI_LIB%/bin/lib/tui.sh}" version 2>/dev/null)" ||
     [[ $version == unread ]]; then
    vgs_tui_error "VGS could not check the voxtype version."
    exit 1
  fi
  if [[ $version != current ]]; then
    vgs_tui_error "Update voxtype to version 2.0.0 or newer in Voice settings."
    exit 1
  fi
}

vgs_voxtype_value() { # KEY [CONFIG]
  local json
  local -a config=()
  [[ $# == 1 ]] || config=(--config "$2")
  json="$(voxtype "${config[@]}" config get "$1" --json)" || return
  python3 -c 'import json,sys
v=json.load(sys.stdin)
if isinstance(v,dict): v=v["value"]
if not isinstance(v,str) or not v: raise ValueError("config value is not a string")
print(v)' <<<"$json"
}


# The inventory is voxtype's installed flag, or absent for an unlisted model.
vgs_voxtype_installed() { # ENGINE MODEL
  local json
  json="$(voxtype info models --json)" || return
  python3 -c 'import json,sys
data=json.load(sys.stdin)
engines=data["engines"]
if not isinstance(engines,dict): raise ValueError("engines is not an object")
rows=engines[sys.argv[1]]["models"] if sys.argv[1] in engines else []
if not isinstance(rows,list): raise ValueError("models is not a list")
if any(not isinstance(row["name"],str) or type(row["installed"]) is not bool for row in rows):
    raise ValueError("invalid model")
matches = [row for row in rows if row["name"] == sys.argv[2]]
if not matches:
    print("absent")
    sys.exit(0)
if len(matches) != 1: raise ValueError("duplicate model")
print("yes" if matches[0]["installed"] else "no")' "$1" "$2" <<<"$json"
}

vgs_voxtype_compiled() { # ENGINE
  local json
  json="$(voxtype info engines --json)" || return
  python3 -c 'import json,sys
rows=json.load(sys.stdin)
if not isinstance(rows,list): raise ValueError("engines is not a list")
if any(not isinstance(row["name"],str) or type(row["compiled"]) is not bool for row in rows):
    raise ValueError("invalid engine")
matches = [row for row in rows if row["name"] == sys.argv[1]]
if len(matches) > 1: raise ValueError("duplicate engine")
print("yes" if matches and matches[0]["compiled"] else "no")' "$1" <<<"$json"
}
