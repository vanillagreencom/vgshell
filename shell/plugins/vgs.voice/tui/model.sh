#!/usr/bin/env bash
set -euo pipefail
# shellcheck source=/dev/null
source "$VGS_TUI_LIB"

config_file="${XDG_CONFIG_HOME:-$HOME/.config}/voxtype/config.toml"
vgs_tui_header "Speech model" "The model you choose is downloaded and then runs on this computer."
# shellcheck source=/dev/null
source "${VGS_TUI_LIB%/*}/voxtype.sh"
vgs_voxtype_require
if [[ -L $config_file ]]; then
  vgs_tui_warn "Your voxtype settings file is a link. Changes can affect the file it points to."
  status=0
  vgs_tui_confirm "Continue?" || status=$?
  case "$status" in
    0) ;;
    1) exit 0 ;;
    *) exit "$status" ;;
  esac
fi
# Voxtype 2.0.0 src/app/info.rs reports the installed flag, the config
# name and the separate --model argument. Only local compiled engines
# with a downloadable model can be selected.
if ! models="$(voxtype info models --json)" || ! engines="$(voxtype info engines --json)" ||
   ! choices="$(python3 - "$models" "$engines" <<'PY'
import json, re, sys

models, engines = map(json.loads, sys.argv[1:])
catalog = models["engines"]
keys = set()
for engine in engines:
    if (engine.get("location") != "local" or engine.get("compiled") is not True
            or engine.get("retired_onnx") is not False):
        continue
    name = engine["name"]
    for row in catalog.get(name, {}).get("models", []):
        if row.get("downloadable") is not True or row.get("legacy", False):
            continue
        model, arg = row["name"], row["download_arg"]
        if not all(isinstance(value, str) and re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9._-]*", value)
                   for value in (name, model, arg)):
            continue
        if arg in keys or type(row["installed"]) is not bool:
            sys.exit(1)
        keys.add(arg)
        state = "Downloaded" if row["installed"] else "Not downloaded"
        display = f"{name.title()} · {model} · {state}"
        print(f"{display}\t{arg}")
PY
)"; then
  vgs_tui_error "VGS could not read the speech models. Open Choose model again to retry."
  exit 1
fi
if [[ -z $choices ]]; then
  vgs_tui_error "No models match the speech engines in this version of voxtype. Check for a voxtype update in Voice settings."
  exit 1
fi
status=0
chosen="$(vgs_tui_choose --label-delimiter=$'\t' <<<"$choices")" || status=$?
case "$status" in 0) ;; 1|130) exit 130 ;; *) exit "$status" ;; esac
# Gum returns the value after the tab. Accept only one offered key.
while IFS=$'\t' read -r display arg; do
  if [[ $chosen == "$arg" ]]; then
    vgs_tui_step "Using $display"
    voxtype setup --download --model "$arg" --no-post-install --activate || {
      status=$?
      vgs_tui_error "voxtype could not finish setting up the speech model. Open Choose model again to retry."
      exit "$status"
    }
    vgs_tui_success "The speech model is ready."
    exit 0
  fi
done <<<"$choices"
vgs_tui_error "Choose a model from the list."
exit 1
