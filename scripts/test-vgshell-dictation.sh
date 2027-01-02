#!/usr/bin/env bash
# Runs the shipped setup against stand-ins. No sudo, auth or unit starts.
set -euo pipefail
source "$(dirname -- "$(readlink -f -- "${BASH_SOURCE[0]}")")/vgshell-rows.sh"
suite=test-vgshell-dictation
tree="$tmp/tree"; commands="$tmp/commands"
mkdir -p "$tree/bin/lib" "$tree/config" "$tree/shell/Core" "$commands" "$tmp/home"
cp -- "$repo/shell/Core/DictationModel.js" "$tree/shell/Core/"
cp -- "$repo/bin/vgshell" "$repo/bin/vgshell-dictation" "$tree/bin/"
cp -R -- "$repo/bin/lib/." "$tree/bin/lib/"
cp -R -- "$repo/config/voxtype" "$tree/config/"
cp -- "$repo/config/runtime-libraries.json" "$tree/config/"
# Real libasound loads this native stand-in without opening a PCM. Its
# linked dependency also exercises the Nix module-handle loading path.
command -v cc >/dev/null || { echo "$suite: status=not-measured missing=cc"; exit 77; }
audio_modules="$tmp/audio-modules"
mkdir -p "$audio_modules"
cat >"$tmp/audio-module.c" <<'C'
#include <stddef.h>
extern void *snd_dlopen(const char *, int, char *, size_t);
void *(*fixture_loader)(const char *, int, char *, size_t) = snd_dlopen;
C
cc -shared -fPIC "$tmp/audio-module.c" -Wl,--no-as-needed -l:libasound.so.2 -o "$tmp/audio-module.so"
cp -- "$tmp/audio-module.so" "$audio_modules/libasound_module_pcm_pipewire.so"
printf '#!/bin/sh\nexit 64\n' >"$commands/pw-play"
cat >"$tree/bin/vgshell-pkg" <<EOF2
#!/bin/sh
printf '%s\n' "\$*" >>"$tmp/pkg.calls"
case "\$*" in
  'detect --json')
    if [ -e "$tmp/detect-failed" ]; then
      printf 'fixture-pkg: operation=detect-failed\n' >&2
      exit 7
    fi
    printf '{"primary":{"id":"%s","binary":"unused"},"overlays":[],"sources":[]}\n' "\$(cat "$tmp/package-manager")"
    ;;
  "run install --manager \$(cat "$tmp/package-manager") \$(cat "$tmp/package-name")")
    case "\$(cat "$tmp/package-manager")" in pacman|aur) "$node_bin" "$repo/scripts/fixtures/pkg-review/route-owner.js" --proof "$tmp/route-proof.jsonl" --route dictation "\$@" ;; esac
    if [ -e "$tmp/install-failed" ]; then
      printf 'fixture-pkg: operation=install-failed\n' >&2
      exit 5
    fi
    printf '{"progress":"fixture-install"}\n'
    [ -e "$tmp/install-unavailable" ] || cp "$tmp/audio-module.so" "$audio_modules/libasound_module_pcm_pipewire.so"
    ;;
  *) exit 64 ;;
esac
EOF2
chmod +x "$tree/bin/vgshell-pkg"
model=parakeet-tdt-0.6b-v3-Q8_0.gguf
cat >"$commands/voxtype" <<EOF2
#!/bin/sh
printf '%s\n' "\$*" >>"$tmp/voxtype.calls"
staged=
if [ "\${1:-}" = --config ]; then
  [ -f "\$2" ] || exit 65
  staged="\$2"
  shift 2
fi
case "\$*" in
  '--version') cat "$tmp/version" ;;
  'config get engine --json') echo '{"value":"parakeet"}' ;;
  'config get parakeet.model --json') printf '{"value":"%s"}\n' "\$(cat "$tmp/model")" ;;
  'config set output.post_process.'*)
    [ -n "\$staged" ] || exit 64
    if [ -e "$tmp/hook-refused" ]; then
      printf 'fixture-voxtype: operation=set-refused\n' >&2
      exit 1
    fi
    python3 - "\$staged" "\$3" "\$4" <<'PY'
import json
from pathlib import Path
import sys

path = Path(sys.argv[1])
key = sys.argv[2].split(".")[-1]
value = json.dumps(sys.argv[3]) if key == "command" else sys.argv[3]
text = path.read_text()
if key == "command":
    text += "\n[output.post_process]\n"
path.write_text(text + f"{key} = {value}\n")
PY
    ;;
  'setup migrate --json') cat "$tmp/report" ;;
  'info variants --json') cat "$tmp/variants" ;;
  'setup migrate --accept format-gguf'|'setup migrate --accept format-gguf --yes')
    [ ! -e "$tmp/migration-failed" ] || exit 5
    if [ -e "$tmp/migration-edit" ]; then
      sed -i 's/"parakeet-tdt-0.6b-v3"/"$model"/' "\$XDG_CONFIG_HOME/voxtype/config.toml"
    fi
    ;;
  'info engines --json') cat "$tmp/engines.json" ;;
  'info models --json') cat "$tmp/models.json" ;;
  'setup --download --model $model --no-post-install') [ ! -e "$tmp/download-failed" ] || exit 5 ;;
  *) exit 64 ;;
esac
EOF2
cat >"$commands/gum" <<EOF2
#!/bin/sh
case "\$1" in
  style) exit 0 ;;
  confirm) exit "\$(cat "$tmp/answer")" ;;
  *) exit 64 ;;
esac
EOF2
cat >"$tree/bin/vgshell-system" <<EOF2
#!/bin/sh
printf '%s\n' "\$*" >>"$tmp/system.calls"
exit 0
EOF2
printf '#!/bin/sh\nprintf "%%s\\n" forbidden >>%q\nexit 64\n' "$tmp/forbidden" >"$commands/sudo"
cat >"$commands/systemctl" <<EOF2
#!/bin/sh
if [ "\$*" = '--user --property=ActiveState show -- voxtype.service' ]; then
  cat "$tmp/unit"
else
  echo forbidden >>"$tmp/forbidden"
  exit 64
fi
EOF2
chmod +x "$commands"/* "$tree/bin/vgshell-system"
setup_run() { # EXPECTED_EXIT [ANSWER_STATUS [ACTION]]
  local expected="${1:-0}" answer="${2:-0}" code=0
  printf '%s\n' "$answer" >"$tmp/answer"
  "${base_env[@]}" PATH="$commands:$base_path" ALSA_PLUGIN_DIR="$audio_modules" XDG_CONFIG_HOME="$tmp/home/config & # \"quoted\"" SHELL="$BASH" \
    script -qec "$(printf '%q ' "$BASH" "$tree/bin/vgshell" dictation "${3:-setup}")" /dev/null \
    </dev/null >"$tmp/setup.out" 2>&1 || code=$?
  test "$code" == "$expected"
}
config_dir="$tmp/home/config & # \"quoted\"/voxtype"
setup_log="$tmp/home/.local/state/vgshell/dictation/setup.log"
screen_has() {
  sed -E 's/\x1b\[[0-9;]*m//g' "$tmp/setup.out" | tr -s '\r\n ' ' ' | grep -Fq "$1"
}
# What the press says about the history: nothing with `none`, else one line
# with its cause in the log alone. A refusal still ends the press with 0.
history_line() { # ACTION none|REASON
  local said
  rm -f -- "${setup_log:?}"
  setup_run 0 0 "$1" || return 1
  said="$(tr -s '\r\n ' ' ' <"$tmp/setup.out" | grep -o 'Dictations do not go into Clipboard History because [^.]*\.' || true)"
  if [[ $2 == none ]]; then
    [[ -z $said ]] && ! grep -qs 'history=' "$setup_log"
    return
  fi
  [[ -n $said && $said != *$'\n'* ]] || return 1
  printf '%s\n' "$said" >>"$tmp/history-lines"
  [[ $(grep -c '^vgs-dictation: history=' "$setup_log") == 1 ]] && grep -q "^vgs-dictation: history=$2 " "$setup_log" &&
    ! grep -E 'Traceback|history=|fixture-voxtype' "$tmp/setup.out"
}
no_changes() {
  [[ ! -e $config_dir && ! -e $tmp/system.calls ]] || return 1
  [[ -f $tmp/voxtype.calls ]] || return 1
  ! grep -E '^(daemon|setup --download|setup migrate --accept)( |$)' "$tmp/voxtype.calls"
}
# The direct CLI's redirected diagnostic distinguishes an unreadable probe
# from a result that rules out this model. None may start setup or migrate.
probe_refusal() { # ACTION REASON
  : >"$tmp/voxtype.calls"
  local code=0
  "${base_env[@]}" PATH="$commands:$base_path" XDG_CONFIG_HOME="$tmp/home/config & # \"quoted\"" \
    "$BASH" "$tree/bin/vgshell" dictation "$1" </dev/null >"$tmp/setup.out" 2>&1 || code=$?
  [[ $code == 1 ]] && grep -Fxq "vgs-dictation: refused: setup=$2" "$tmp/setup.out" &&
    ! grep -E '^(daemon|setup --download|setup migrate --accept)( |$)' "$tmp/voxtype.calls"
}
declined_clean() { # ANSWER_STATUS
  local result=0
  rm -rf -- "${tmp:?}/home/config & # \"quoted\"/voxtype"
  rm -f -- "$tmp/system.calls" "$tmp/voxtype.calls"
  setup_run 130 "$1" || result=$?
  no_changes || return 1
  test "$result" == 0
}
printf 'voxtype 2.0.0\n' >"$tmp/version"
printf '%s\n' "$model" >"$tmp/model"
printf '{"schema":1,"current":{"engine":"parakeet","model":"%s","format":"gguf"},"offers":[],"removal_notice":null}\n' "$model" >"$tmp/report"
printf '[{"name":"parakeet","compiled":true}]\n' >"$tmp/engines.json"
printf '{"engines":{"parakeet":{"models":[{"name":"%s","installed":false}]}}}\n' "$model" >"$tmp/models.json"
for inventory in engines models; do
  mv -- "$tmp/$inventory.json" "$tmp/$inventory.saved"
  check "failed $inventory probe names the unreadable inventory" probe_refusal setup "$inventory-unread"
  check "the unreadable $inventory probe offers a retry" screen_has "Try Set up again."
  printf 'broken\n' >"$tmp/$inventory.json"
  check "malformed $inventory probe names the unreadable inventory" probe_refusal setup "$inventory-unread"
  mv -- "$tmp/$inventory.saved" "$tmp/$inventory.json"
done
printf 'voxtype 1.4.5\n' >"$tmp/version"
: >"$tmp/voxtype.calls"
check "old voxtype refuses setup" setup_run 1
check "version is the only probe before refusing an old release" test "$(cat "$tmp/voxtype.calls")" == '--version'
printf 'voxtype 2.0.0\n' >"$tmp/version"
check "No writes no config and starts no daemon, model download or system step" declined_clean 1
check "cancelling writes no config and starts no daemon, model download or system step" declined_clean 130
touch "$tmp/download-failed"
check "failed download returns voxtype's status" setup_run 5
check "failed download offers a retry" screen_has "Try Set up again."
check "failed download leaves no config" test ! -e "$config_dir/config.toml"
rm -f -- "$tmp/download-failed" "$tmp/voxtype.calls"
check "setup succeeds against the compiled stand-in" setup_run
check "setup copies the core defaults and expands the sound path" python3 -c 'import pathlib,sys,tomllib; p=pathlib.Path(sys.argv[1]); d=tomllib.loads((p/"config.toml").read_text()); assert d["audio"]["feedback"]["theme"]==str(p/"sounds/bloop"); assert all((p/"sounds/bloop"/n).is_file() for n in ["start.wav","stop.wav","error.wav","LICENSE"])' "$config_dir"
check "setup downloads the configured model without a user unit" grep -qxF -- "setup --download --model $model --no-post-install" "$tmp/voxtype.calls"
check "a compiled engine calls no system step" test ! -e "$tmp/system.calls"
printf 'custom config\n' >"$config_dir/config.toml"
check "existing config permits setup and says why it takes no history setting" history_line setup unreadable
check "setup preserves existing config bytes" test "$(cat -- "$config_dir/config.toml")" == 'custom config'
printf '[{"name":"parakeet","compiled":false}]\n' >"$tmp/engines.json"
check "an uncompiled engine refuses setup" probe_refusal setup engine-unsupported
check "an uncompiled engine points to the picker" screen_has "Choose model"
check "an uncompiled engine grants no system step" test ! -e "$tmp/system.calls"
printf '[{"name":"parakeet","compiled":true}]\n' >"$tmp/engines.json"
printf '{"engines":{}}\n' >"$tmp/models.json"
check "an absent model inventory entry refuses setup" probe_refusal setup model-absent
printf '{"engines":{"parakeet":{"models":[{"name":"%s","installed":true}]}}}\n' "$model" >"$tmp/models.json"
rm -f -- "$tmp/voxtype.calls"
check "setup with an installed model succeeds" setup_run
# The terminal's final result covers setup alone. Only the core can
# report readiness after the daemon tries to load the installed model.
check "installed model setup reports completion alone" grep -Fq 'Dictation is ready.' "$tmp/setup.out"
no_download() { ! grep -E '^setup --download ' "$tmp/voxtype.calls"; }
check "an installed model is not downloaded" no_download
check "no setup run starts sudo or systemctl" test ! -e "$tmp/forbidden"
# Module absence is separate from the installed engine and model. Every
# supported package owner is reached through the existing setup verb.
printf '[{"name":"parakeet","compiled":true}]\n' >"$tmp/engines.json"
rm -f -- "${tmp:?}/system.calls"
for pair in 'apt pipewire-alsa' 'dnf pipewire-alsa' 'pacman pipewire-audio'; do
  read -r manager package <<<"$pair"
  printf '%s\n' "$manager" >"$tmp/package-manager"
  printf '%s\n' "$package" >"$tmp/package-name"
  rm -f -- "${audio_modules:?}/libasound_module_pcm_pipewire.so" "${tmp:?}/pkg.calls"
  check "$manager: declining module repair runs no package action" setup_run 130 1
  check "$manager: declined repair makes no package call" test ! -e "$tmp/pkg.calls"
  check "$manager: setup installs the canonical missing audio module" setup_run
  check "$manager: existing package owner receives install argv" grep -qxF -- "run install --manager $manager $package" "$tmp/pkg.calls"
  check "$manager: package progress remains on the screen" grep -qF -- '{"progress":"fixture-install"}' "$tmp/setup.out"
done
check "an absent module never claims an engine compilation defect" test ! -e "$tmp/system.calls"
# Diagnostic keys are a technical log contract; screen copy is judged by
# the terminal captures. The package manager's own stderr, where it asks
# and reports, stays on the terminal. Failed repair must not copy config or
# fetch models.
printf '{"engines":{"parakeet":{"models":[{"name":"%s","installed":false}]}}}\n' "$model" >"$tmp/models.json"
repair_failure_reading() { # CASE EXPECTED_STATUS DIAGNOSTIC_KEY log|screen
  local case_name="$1" expected="$2" key="$3" place="$4" result=0
  rm -rf -- "${config_dir:?}"
  rm -f -- "${audio_modules:?}/libasound_module_pcm_pipewire.so" "${tmp:?}/voxtype.calls" \
    "${tmp:?}/system.calls" "${tmp:?}/pkg.calls" "${setup_log:?}"
  printf '%s\n' pacman >"$tmp/package-manager"
  case "$case_name" in
    package) printf '%s\n' unsupported >"$tmp/package-manager" ;;
    *) touch "$tmp/$case_name" ;;
  esac
  setup_run "$expected" || result=$?
  [[ $case_name == package ]] || rm -f -- "${tmp:?}/$case_name"
  no_changes || return 1
  [[ $result == 0 ]] || return 1
  case "$place" in
    log)
      grep -qxF -- "$key" "$setup_log" || return 1
      ! grep -E 'vgs-dictation: route=|fixture-pkg: operation=' "$tmp/setup.out"
      ;;
    screen) grep -qF -- "$key" "$tmp/setup.out" ;;
    *) echo "$suite: refused: place=$place" >&2; return 2 ;;
  esac
}
for row in \
  'package|69|vgs-dictation: route=package-unavailable|log' \
  'detect-failed|7|fixture-pkg: operation=detect-failed|log' \
  'install-failed|5|fixture-pkg: operation=install-failed|screen' \
  'install-unavailable|69|vgs-dictation: route=pipewire-module-unavailable|log'; do
  IFS='|' read -r failure expected key place <<<"$row"
  check "$failure: repair preserves status, keeps diagnostics on the $place and skips later setup work" repair_failure_reading "$failure" "$expected" "$key" "$place"
done
# Removing only the route-package logging wrapper preserves its operation
# and status but must fail the same screen/log separation assertion.
cp -- "$tree/bin/vgshell-dictation" "$tmp/logged-setup-source"
python3 - "$tree/bin/vgshell-dictation" <<'PY'
import pathlib,sys
p=pathlib.Path(sys.argv[1]); s=p.read_text()
a='vgs_tui_logged "$log" python3 "$root/bin/lib/voxtype.py" route-package'
assert s.count(a)==1
p.write_text(s.replace(a,'python3 "$root/bin/lib/voxtype.py" route-package'))
PY
check "control: unlogged route-package fails screen/log separation" test "$(repair_failure_reading package 69 'vgs-dictation: route=package-unavailable' log; echo $?)" != 0
cp -- "$tmp/logged-setup-source" "$tree/bin/vgshell-dictation"
# Logging the install step hides the package manager's stderr, so the
# install-failed screen reading must fail while its status stays 5.
python3 - "$tree/bin/vgshell-dictation" <<'PY'
import pathlib,sys
p=pathlib.Path(sys.argv[1]); s=p.read_text()
a='  "$root/bin/vgshell-pkg" run install'
assert s.count(a)==1
p.write_text(s.replace(a,'  vgs_tui_logged "$log" "$root/bin/vgshell-pkg" run install'))
PY
check "control: logged install fails the package manager's screen reading" test "$(repair_failure_reading install-failed 5 'fixture-pkg: operation=install-failed' screen; echo $?)" != 0
cp -- "$tmp/logged-setup-source" "$tree/bin/vgshell-dictation"
cp -- "$tmp/audio-module.so" "$audio_modules/libasound_module_pcm_pipewire.so"
printf '[{"name":"parakeet","compiled":true}]\n' >"$tmp/engines.json"
printf '{"engines":{"parakeet":{"models":[{"name":"%s","installed":true}]}}}\n' "$model" >"$tmp/models.json"
# Each control changes the shipped operation in the private tree and must
# fail the corresponding behavioral reading. Restore it after each rule.
cp -- "$tree/bin/vgshell-dictation" "$tmp/setup-source"
python3 - "$tree/bin/vgshell-dictation" <<'PY'
import pathlib,sys
p=pathlib.Path(sys.argv[1]); s=p.read_text()
start=s.index('if [[ ${#config_read[@]} != 0 ]]; then')
end=s.index('\nfi',start)+len('\nfi')
block=s[start:end]
s=s[:start]+s[end:]
assert s.count('\nstatus=0\n')==1
p.write_text(s.replace('\nstatus=0\n','\n'+block+'\nstatus=0\n'))
PY
check "control: copying before consent fails the no-write reading" test "$(declined_clean 1; echo $?)" != 0
cp -- "$tmp/setup-source" "$tree/bin/vgshell-dictation"
python3 - "$tree/bin/vgshell-dictation" <<'PY'
import pathlib,sys
p=pathlib.Path(sys.argv[1]); s=p.read_text(); a='case "$status" in 0) ;; 1) exit 130 ;; *) exit "$status" ;; esac'; assert s.count(a)==1; p.write_text(s.replace(a,':'))
PY
check "control: bypassing No fails the no-write and no-start reading" test "$(declined_clean 1; echo $?)" != 0
cp -- "$tmp/setup-source" "$tree/bin/vgshell-dictation"
python3 - "$tree/bin/vgshell-dictation" <<'PY'
import pathlib,sys
p=pathlib.Path(sys.argv[1]); s=p.read_text(); a='if [[ $model_installed != yes ]]; then\n  vgs_tui_step "Downloading the speech model"'; assert s.count(a)==1; p.write_text(s.replace(a,'if true; then\n  vgs_tui_step "Downloading the speech model"'))
PY
rm -f -- "$tmp/voxtype.calls"
setup_run
check "control: removing the installed-model gate fails the no-download reading" test "$(no_download; echo $?)" != 0
cp -- "$tmp/setup-source" "$tree/bin/vgshell-dictation"
printf '{"engines":{"parakeet":{"models":[{"name":"%s","installed":false}]}}}\n' "$model" >"$tmp/models.json"
# A changed model argument must fail the stand-in's download contract.
python3 - "$tree/bin/vgshell-dictation" <<'PY'
import pathlib,sys
p=pathlib.Path(sys.argv[1]); s=p.read_text(); a='--model "$model"'; assert s.count(a)==1; p.write_text(s.replace(a,'--model wrong-model'))
PY
check "control: the download contract rejects a wrong model" test "$(setup_run; echo $?)" == 1
cp -- "$tmp/setup-source" "$tree/bin/vgshell-dictation"
# Voxtype v2.0.0 src/model_upgrade/mod.rs:86-147,1243-1270. The same
# format offer is reported with a zero download when the file is cached.
mkdir -p "$config_dir"
printf 'custom config\n' >"$config_dir/config.toml"
printf 'parakeet-tdt-0.6b-v3\n' >"$tmp/model"
printf '{"daemon_pid":null}\n' >"$tmp/variants"
printf 'ActiveState=inactive\n' >"$tmp/unit"
offer() { # BYTES [TARGET]
  printf '{"schema":1,"current":{"engine":"parakeet","model":"parakeet-tdt-0.6b-v3","format":"onnx"},"offers":[{"kind":"format","id":"format-gguf","engine":"parakeet","model":"%s","download_bytes":%s}],"removal_notice":{"version":"2.0","message":"removed","pin_command":"pin"}}\n' "${2:-$model}" "$1" >"$tmp/report"
}
accepts() { # ACTION EXPECTED_EXIT [ARGS]
  : >"$tmp/voxtype.calls"
  setup_run "$2" 0 "$1" || return 1
  local calls
  calls="$(grep -E '^(setup migrate --accept|setup --download|daemon)' "$tmp/voxtype.calls" || true)"
  [[ $calls == "${3:-}" ]] && [[ $(cat "$config_dir/config.toml") == 'custom config' ]] &&
    [[ ! -e $tmp/system.calls && ! -e $tmp/forbidden ]]
}
for bytes in 739508576 0; do
  offer "$bytes"
  check "the disclosed switch accepts the exact offer for $bytes bytes" accepts migrate 0 'setup migrate --accept format-gguf --yes'
  check "direct setup keeps the voxtype prompt for $bytes bytes" accepts setup 0 'setup migrate --accept format-gguf'
done
touch "$tmp/migration-failed"
check "failed migration propagates voxtype's status and preserves the config" accepts migrate 5 'setup migrate --accept format-gguf --yes'
rm -f -- "$tmp/migration-failed"
offer 739508577
check "a larger download refuses the switch" probe_refusal migrate offer-changed
offer 0 different.gguf
check "a changed target refuses the switch" accepts migrate 1
offer 0
sed -i 's/"removal_notice":.*/"removal_notice":null}/' "$tmp/report"
check "the offer alone cannot authorize a switch after the notice clears" accepts migrate 1
printf 'broken\n' >"$tmp/report"
check "an unreadable report refuses setup" accepts setup 1
check "an unreadable report refuses the switch" probe_refusal migrate migration-unread
mv -- "$tmp/report" "$tmp/report.saved"
check "a failed report command refuses the switch" probe_refusal migrate migration-unread
offer 0
printf '{"daemon_pid":123}\n' >"$tmp/variants"
check "a running daemon blocks the switch" accepts migrate 1
printf '{"daemon_pid":null}\n' >"$tmp/variants"
printf 'unknown\n' >"$tmp/unit"
check "an unreadable unit blocks the switch" accepts migrate 1
printf 'ActiveState=active\n' >"$tmp/unit"
check "an active unit blocks the switch" accepts migrate 1
check "an active unit blocks direct setup" accepts setup 1
copy_with unsafe-unit "$tree/bin/vgshell-dictation" 'ActiveState=inactive|ActiveState=failed)' 'ActiveState=inactive|ActiveState=failed|ActiveState=active)'
cp -- "$copy" "$tree/bin/vgshell-dictation"
check "control: the active unit reading detects an unsafe switch" test "$(accepts migrate 1; echo $?)" != 0
cp -- "$tmp/setup-source" "$tree/bin/vgshell-dictation"

cat >"$tmp/migration-custom.toml" <<'TOML'
engine = "parakeet"
[output]
mode = "paste"
restore_clipboard = false
[parakeet]
model = "parakeet-tdt-0.6b-v3"
[text.replacements]
"vox type" = "Voxtype"
TOML
printf 'ActiveState=inactive\n' >"$tmp/unit"
touch "$tmp/migration-edit"
# The migration itself edits the model, so the file it leaves is the copy
# that a refused history edit must keep.
sed 's/"parakeet-tdt-0.6b-v3"/"parakeet-tdt-0.6b-v3-Q8_0.gguf"/' "$tmp/migration-custom.toml" >"$tmp/migration-kept.toml"
touch "$tmp/hook-refused"
cp -- "$tmp/migration-custom.toml" "$config_dir/config.toml"
check "a migration succeeds and says why when voxtype refuses the history setting" history_line migrate unwritten
check "a migration keeps its file when voxtype refuses the history setting" cmp "$tmp/migration-kept.toml" "$config_dir/config.toml"
rm -f -- "${tmp:?}/hook-refused" "${setup_log:?}"
mkdir -- "$setup_log"
cp -- "$tmp/migration-custom.toml" "$config_dir/config.toml"
check "a migration succeeds when the setup log cannot be written" setup_run 0 0 migrate
rmdir -- "$setup_log"
cp -- "$tmp/migration-custom.toml" "$config_dir/config.toml"
check "one migration press updates a custom file and adds history" history_line migrate none
cp -- "$config_dir/config.toml" "$tmp/migration-hooked.toml"
check "a later press says nothing about its own hook" history_line migrate none
check "a later press keeps the file with its own hook" cmp "$tmp/migration-hooked.toml" "$config_dir/config.toml"
check "migration keeps the custom file choices and adds the shipped hook" \
  python3 - "$tmp/migration-custom.toml" "$config_dir/config.toml" "$repo/config/voxtype/config.toml" <<'PY'
import pathlib
import sys
import tomllib
before, after, defaults = [tomllib.loads(pathlib.Path(p).read_text()) for p in sys.argv[1:]]
before["parakeet"]["model"] = defaults["parakeet"]["model"]
before["output"]["post_process"] = defaults["output"]["post_process"]
assert after == before
PY
cat >>"$tmp/migration-custom.toml" <<'TOML'
[output.post_process]
command = "tr a-z A-Z"
trim = true
TOML
cp -- "$tmp/migration-custom.toml" "$config_dir/config.toml"
check "one migration press leaves the user's processor alone and says so" history_line migrate own-step
sed -i 's/"parakeet-tdt-0.6b-v3"/"parakeet-tdt-0.6b-v3-Q8_0.gguf"/' "$tmp/migration-custom.toml"
check "migration changes no custom processor bytes" cmp "$tmp/migration-custom.toml" "$config_dir/config.toml"
sed 's/^command = .*/command = '\''text="$(tr a-z A-Z)" \&\& printf "%s" "$text" | "$VGS_DICTATION_TRANSPORT" history'\''/' "$tmp/migration-custom.toml" >"$tmp/migration-guided.toml"
cp -- "$tmp/migration-guided.toml" "$config_dir/config.toml"
check "a press says nothing about the user's processor that reaches the history" history_line migrate none
check "a press keeps the user's processor that reaches the history" cmp "$tmp/migration-guided.toml" "$config_dir/config.toml"
sed -i 's/^\[output\.post_process\]$/[profiles.custom]/;s/^command = /post_process_command = /;/^trim = /d;s/-Q8_0\.gguf"/"/' "$tmp/migration-custom.toml"
cp -- "$tmp/migration-custom.toml" "$config_dir/config.toml"
check "one migration press leaves the profile processor alone and says so" history_line migrate own-step
sed -i 's/"parakeet-tdt-0.6b-v3"/"parakeet-tdt-0.6b-v3-Q8_0.gguf"/' "$tmp/migration-custom.toml"
check "migration adds no global edit-list setting over a profile command" cmp "$tmp/migration-custom.toml" "$config_dir/config.toml"
check "each reason has its own line" test "$(sort -u "$tmp/history-lines" | wc -l)" == 3

# All three transports own both raw pipes. A finite hostile child makes
# the same failure reproducible without relying on a timeout or a device.
cat >"$commands/voxtype" <<'STUB'
#!/usr/bin/env python3
import os, pathlib, sys
case = os.environ.get("DICTATION_STREAM_CASE", "valid")
if case == "argv":
    with open(os.environ["DICTATION_ARGV_FILE"], "w") as log:
        log.write(" ".join(sys.argv[1:]) + "\n" + pathlib.Path(os.environ["ALSA_CONFIG_PATH"]).read_text())
    with open(os.environ["DICTATION_ARGV_FILE"] + ".module", "w") as log:
        log.write(os.environ.get("ALSA_PLUGIN_DIR", ""))
elif case in ("stdout", "stderr"):
    fd = 1 if case == "stdout" else 2
    for _ in range(2048):
        os.write(fd, b"x" * 4096)
elif case == "lines":
    for _ in range(256):
        os.write(1, b'{"alt":"idle"}\n')
elif case == "valid":
    if "status" in sys.argv:
        print('{"alt":"idle"}')
    elif "daemon" not in sys.argv:
        print('{"status":"ok","text":"bounded transcript"}')
    print("diagnostic", file=sys.stderr)
    sys.exit(3)
STUB
chmod +x "$commands/voxtype"
transport_readings() {
  "${base_env[@]}" PATH="$commands:$base_path" ALSA_PLUGIN_DIR="$audio_modules" python3 - "$BASH" "$tree/bin/vgshell-dictation" "$tmp" <<'TEST'
import os, pathlib, shutil, subprocess, sys
bash, helper, scratch = sys.argv[1:]
def run(role, case, target=helper):
    args = [role] if role != "run" else ["run", "--", "voxtype", "probe"]
    return subprocess.run([bash, target, *args], env={**os.environ, "ALSA_CONFIG_PATH": "/vgs-deliberately-absent", "DICTATION_STREAM_CASE": case, "DICTATION_ARGV_FILE": scratch + "/transport.argv"}, capture_output=True, timeout=15)
for role in ("daemon", "follow", "run"):
    result = run(role, "valid")
    assert result.returncode == 3, (role, result)
    assert result.stderr.strip() == b"diagnostic", (role, result)
    assert (result.stdout == b"") == (role == "daemon"), (role, result)
    for stream in ("stdout", "stderr"):
        result = run(role, stream)
        assert result.returncode == 74, (role, stream, result.returncode)
        assert len(result.stdout) <= 1048576 and len(result.stderr) <= 200, (role, stream)
        assert b"stream=overflow" in result.stderr, (role, stream)
result = run("follow", "lines")
assert result.returncode == 74 and len(result.stdout.splitlines()) <= 32, result
result = run("daemon", "argv")
assert result.returncode == 0 and result.stdout == b"", result
args, route = pathlib.Path(scratch, "transport.argv").read_text().split("\n", 1)
assert args == "--audio-device default daemon"
assert "pcm.!default" in route and "ctl.!default" in route
assert 'playback_node "-1"' in route and 'capture_node "-1"' in route
assert "type hw" not in route and "<" not in route
# A fixed system root is redirected only in a disposable source copy;
# the production package-root lookup and environment handoff run intact.
nix_root = pathlib.Path(scratch) / "nix/store"
package = nix_root / "fixture-pipewire"
(package / "bin").mkdir(parents=True)
(package / "lib/alsa-lib").mkdir(parents=True)
player = package / "bin/pw-cat"
player.write_text("#!/bin/sh\nexit 0\n")
player.chmod(0o755)
commands = pathlib.Path(os.environ["PATH"].split(os.pathsep)[0])
(commands / "pw-play").unlink()
(commands / "pw-play").symlink_to(player)
nix_tree = pathlib.Path(scratch) / "transport-nix"
(nix_tree / "bin/lib").mkdir(parents=True)
shutil.copyfile(helper, nix_tree / "bin/vgshell-dictation")
source = pathlib.Path(helper).parent / "lib/voxtype.py"
text = source.read_text()
needle = 'NIX_STORE_ROOT = "/nix/store"'
assert text.count(needle) == 1
shutil.copyfile(pathlib.Path(helper).parent / "lib/voxtype.sh", nix_tree / "bin/lib/voxtype.sh")
(nix_tree / "bin/lib/voxtype.py").write_text(text.replace(needle, "NIX_STORE_ROOT = " + repr(str(nix_root))))
shutil.copyfile(pathlib.Path(scratch) / "audio-module.so", package / "lib/alsa-lib/libasound_module_pcm_pipewire.so")
result = run("daemon", "argv", str(nix_tree / "bin/vgshell-dictation"))
assert result.returncode == 0, result
assert pathlib.Path(scratch, "transport.argv.module").read_text() == str(package / "lib/alsa-lib")
# Both native lookups refuse a missing module before starting the child.
(package / "lib/alsa-lib/libasound_module_pcm_pipewire.so").unlink()
pathlib.Path(scratch, "transport.argv").unlink()
result = run("daemon", "argv", str(nix_tree / "bin/vgshell-dictation"))
assert result.returncode == 69 and result.stdout == b"", result
assert result.stderr == b"vgs-dictation: route=pipewire-module-unavailable\n", result
assert not pathlib.Path(scratch, "transport.argv").exists()
module = pathlib.Path(os.environ["ALSA_PLUGIN_DIR"], "libasound_module_pcm_pipewire.so")
module.unlink()
result = run("daemon", "argv")
assert result.returncode == 69 and result.stdout == b"", result
assert result.stderr == b"vgs-dictation: route=pipewire-module-unavailable\n", result
assert not pathlib.Path(scratch, "transport.argv").exists()
admission_control = pathlib.Path(scratch) / "admission-control"
(admission_control / "bin/lib").mkdir(parents=True)
shutil.copyfile(helper, admission_control / "bin/vgshell-dictation")
shutil.copyfile(pathlib.Path(helper).parent / "lib/voxtype.sh", admission_control / "bin/lib/voxtype.sh")
source = pathlib.Path(helper).parent / "lib/voxtype.py"
text = source.read_text()
needle = '    if role == "daemon":\n        check_route(environment)\n'
assert text.count(needle) == 1
(admission_control / "bin/lib/voxtype.py").write_text(text.replace(needle, '    if role == "daemon":\n        pass\n'))
mutant = run("daemon", "argv", str(admission_control / "bin/vgshell-dictation"))
assert mutant.returncode == 0 and pathlib.Path(scratch, "transport.argv").exists(), mutant
shutil.copyfile(pathlib.Path(scratch) / "audio-module.so", module)
# The same behavioral assertion must reject a disposable transport whose
# raw-byte governor is removed; its child is finite and needs no cleanup.
control = pathlib.Path(scratch) / "transport-control"
(control / "bin/lib").mkdir(parents=True)
shutil.copyfile(helper, control / "bin/vgshell-dictation")
source = pathlib.Path(helper).parent / "lib/voxtype.py"
text = source.read_text()
needle = "                if credit < 0:\n"
assert text.count(needle) == 1
shutil.copyfile(pathlib.Path(helper).parent / "lib/voxtype.sh", control / "bin/lib/voxtype.sh")
(control / "bin/lib/voxtype.py").write_text(text.replace(needle, "                if False:\n"))
mutant = run("daemon", "stderr", str(control / "bin/vgshell-dictation"))
assert mutant.returncode != 74, mutant
print("transport readings: bounded daemon/follow/run stdout and stderr; control rejected")
TEST
}
check "private dictation transports bound all child streams and retain finite results" transport_readings

history_readings() {
  "${base_env[@]}" python3 - "$tree/bin/lib/voxtype.py" "$tmp" <<'TEST'
import hashlib
import os
from pathlib import Path
import socket
import struct
import subprocess
import sys

module, scratch = sys.argv[1:]
runtime = Path(scratch) / "history-runtime"
(runtime / "voxtype").mkdir(parents=True)
(runtime / "vgshell").mkdir()
env = {**os.environ, "XDG_RUNTIME_DIR": str(runtime)}
address = "\0vgs-clipboard-" + hashlib.sha256(os.fsencode(runtime)).hexdigest()
driver = """
import os
from pathlib import Path
import runpy
import subprocess
import sys

module, case = sys.argv[1:]
transport = runpy.run_path(module)
runtime = Path(os.environ["XDG_RUNTIME_DIR"])
native = runtime / "voxtype"
(native / "voxtype.lock").write_text(str(os.getpid()))
ordinary = ["voxtype", "record", "start", "--no-auto-submit", "--no-smart-auto-submit", "--type"]
transport["mark_turn"](ordinary, runtime)
(native / "output_mode_override").write_text("type")
(native / "recording.json").write_text("{}")

hook = '''
import os
from pathlib import Path
import runpy
import socket
import sys
transport = runpy.run_path(sys.argv[1])
class Store:
    def __init__(self, *args): pass
    def __enter__(self): return self
    def __exit__(self, *args): pass
    def settimeout(self, seconds): pass
    def connect(self, address):
        if sys.argv[2] == "failure":
            raise ConnectionRefusedError()
        # The fake store remains stalled unless a separate process opens
        # this FIFO for writing. Nobody opens it until the hook exits.
        with open(Path(os.environ["XDG_RUNTIME_DIR"]) / "stalled") as fifo:
            fifo.read()
socket.socket = Store
transport["history_forward"]()
'''
if case in ("stall", "failure"):
    if case == "stall":
        os.mkfifo(runtime / "stalled")
    command = [sys.executable, "-c", hook, module, case]
else:
    if case == "private":
        # The flags of DictationModel's private start. An override that
        # still reads as the dictation's leaves the mark alone to refuse.
        transport["mark_turn"](["voxtype", "record", "start", "--file=private", "--no-auto-submit", "--no-smart-auto-submit", "--no-osd", "--no-feedback"], runtime)
    elif case == "cancelled":
        transport["mark_turn"](["voxtype", "record", "cancel"], runtime)
    command = [sys.executable, module, "history", "--identity-edits"]
text = f"  An immediate {case} dictation.  \\n".encode()
result = subprocess.run(command, input=text, capture_output=True, timeout=4)
expected = text if case in ("stall", "failure") else b"[]"
assert (result.returncode, result.stdout, result.stderr) == (0, expected, b""), result
if case == "stall":
    with open(runtime / "stalled", "w"):
        pass
"""
def exercise(case):
    subprocess.run([sys.executable, "-c", driver, module, case], env=env, timeout=8, check=True)

with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as listener:
    listener.bind(address)
    listener.listen()
    listener.settimeout(3)
    # The hook sends after it ends, so nothing at the listener right after a
    # skipped turn proves little. The dictation that follows must be first.
    for skipped in ("private", "cancelled"):
        exercise(skipped)
        exercise("ordinary")
        with listener.accept()[0] as channel:
            payload = channel.makefile("rb").read()
        turn, delay = struct.unpack("!QI", payload[:12])
        assert turn > 0 and delay == 0 and payload[12:] == b"  An immediate ordinary dictation.  \n", (skipped, payload)
    # The sender has closed its socket, so what it leaves is on disk.
    kept = [path for path in runtime.rglob("*") if path.is_file()]
    assert runtime / "vgshell/dictation-history-turn" in kept, kept
    for path in kept:
        assert b"dictation" not in path.read_bytes(), path

exercise("failure")
exercise("stall")
print("dictation history: short turn kept alone and in no file, private and cancelled turns skipped, and store failure or stall preserved output")
TEST
}
check "history never delays output or retains a private turn" history_readings
[[ ! -f $tmp/route-proof.jsonl ]] || sed 's/^/package-route-proof: /' "$tmp/route-proof.jsonl"
rows_done "$suite"
