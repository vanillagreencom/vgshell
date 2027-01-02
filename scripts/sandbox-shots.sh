#!/usr/bin/env bash
# Capture the shell's surfaces in the nested Hyprland sandbox with grim.
#
# Usage: scripts/sandbox-shots.sh [--out DIR] [--rev REV] [--modes LIST]
#                                 [--size WxH] [--scale N]
#                                 [--theme-card NAME]
#                                 [--preview-themes LIST] [--preview-wallpaper NAME=PATH]...
#                                 [--ground light|dark|busy] [--glass-style auto|light|dark|clear]
#                                 [--hyprglass PATH]
#                                 [--dotfiles DIR] [--pages LIST] [--enable LIST] [--disable LIST]
#                                 [--info LIST] [--click PANE]
#                                 [--timeout SECONDS] [--keep] [SCENE...]
#                                 [--baseline-side before|after --baseline-ledger FILE]
#                                 [--title-inventory] [--warden-shots LIST]
#       scripts/sandbox-shots.sh --check-desktop-pair BEFORE_DIR AFTER_DIR
#
# The sandbox is the smoke's own (scripts/smoke/harness.sh): its own HOME,
# runtime dir, buses and nested compositor, with the shell started inside
# it, which draws to the harness's own sink (scripts/smoke/sink/sink.c).
# grim is pointed at the nested compositor's socket alone
# (scripts/smoke/shot.sh refuses the caller's runtime dir), so nothing is
# captured or started on the live desktop. It needs the smoke's
# prerequisites, XDG_RUNTIME_DIR included, plus grim.
#
# Use --help to list the named scenes. Without scene arguments the runner
# captures the default scenes that the selected tree ships. --rev uses this
# checkout's runner and scenes with the revision's product and plugin fixtures.
#
# --pages LIST selects plugin IDs and optional :settings or
# :details tabs in the plugin-pages scene, plus :setup on a before tree.
# --info LIST selects ID:KEY
# explainer dialogs. --click PANE follows the explainer's page link in its
# light pass. Include light in --modes for this check with --rev.
#
# --modes is a comma list of dark,
# light and rounded, dark by default with --rev and dark and light
# otherwise: dark is the defaults (theme `vgs`), light is the tree's
# catalog package themes/catalog/flexoki-light, and rounded is the
# defaults with `radius.sm`, `radius.md` and `radius.lg` at 6, 12 and 16,
# so every theme-rounded component shows whether its content clears its
# corners. catalog-NAME is the tree's catalog package
# themes/catalog/NAME, so a shot shows a component under any catalog theme;
# a NAME the catalog lacks is refused as `sandbox-shots: refused: mode=`.
# --enable LIST is a comma list of plugin ids. In each mode, before its
# first scene, the run turns each one on and waits for published enablement.
# Services, bars and backgrounds also wait for their live build. Windows
# and panes build when their scene opens them. An id
# of another shape is refused as `sandbox-shots: refused: enable=<value>`,
# and one the tree does not ship as
# `sandbox-shots: refused: enable=<id> tree=<rev or checkout>`.
# --disable LIST requests off states after scene fixtures are ready, before
# each mode's scenes. The active bar stays on so the capture retains its
# active surface; plugin-states.tsv records requested and actual states
# and that reason. Other requested plugins turn off, Themes included.
# The two lists must not share an id. plugin-states.tsv also records every
# shipped plugin's actual enablement and tool readings before each scene.
# page-states.tsv records each plugin-page image's actual theme, enablement,
# settings, choices, status and tools. It records live state; it does not
# freeze a service's poller. Pair readers compare these records before
# claiming equal states across themes or revisions.
#
# --ground sets the desktop under each scene: dark is the shipped black
# image, light a pale gradient, and busy the smoke's photograph. Light and
# busy use the same 2560x1600 inputs on both sides of a baseline pair.
# --glass-style writes appearance.glassStyle on trees with the Glass page.
# An older --rev tree draws its own theme's glass for each requested style.
# glass/ records the requested style and the shell's readings beside each
# ordinary capture. With --hyprglass, give an absolute module path built
# for the sandbox's Hyprland and select Clear. The runner loads the module
# into its nested compositor and waits for the shell's layerGlassReady.
# hyprglass/ records the raw plugin list, status, layers, configerrors
# and the shell's style and readiness for each native capture.
#
# --scale is 1, the default, or 2: at 2 the harness holds the nested
# output at double its mode and scale 2 before the shell starts
# (shell_output_scale in scripts/smoke/harness.sh), so the layout keeps its
# logical size and the shell draws each PNG in device pixels. Another
# value is refused as `sandbox-shots: refused: scale=<value>`.
# --size WxH holds the nested output at W by H logical pixels, at the run's
# scale, for every scene, in place of the sink's 1920x1080; another shape
# is refused as `sandbox-shots: refused: size=<value>`.
# --theme-card NAME is the catalog theme the theme-browser scene selects,
# frankenstein by default. A name other than lowercase letters, digits and
# hyphens is refused as `sandbox-shots: refused: theme-card=<value>`, and
# with the theme-browser scene a name the tree's catalog lacks as
# `sandbox-shots: refused: theme-card=<value> tree=<rev or checkout>`.
# PNGs go to DIR, which must lie under this checkout's tmp/; the default is
# tmp/sandbox-shots/<UTC time>[-REV][-x2]. shots.tsv beside them lists each shot
# with the sha256 of its file, how it was proved current, and whether the
# shot had chrome such as a tooltip or focus ring (shot.sh). desktop.tsv records
# each scene's sampled desktop
# before its surfaces open: scene, mode, source commit, x, y and RGB hex.
# --check-desktop-pair compares those records and exits 1 if a sample
# differs or a record is missing or unreadable. It starts no sandbox.
# items.tsv lists the box of the surface's items a scene read over IPC for a shot,
# as name, x, y, width and height in device pixels, which
# scripts/readme-shots.sh's item crop cuts: the theme browser's tabs,
# selected card and name in its installed shot. Each shot is of the
# nested compositor's first output alone, which the harness sized (grim
# -o), so an output a scene adds never enters a capture.
#
# A scene with a missing tool names itself not measured and leaves the
# other scenes running. Exit 0 when every shot was taken. Exit 77 when a
# prerequisite is missing. Exit 1 when any step or shot failed.
# The baseline pair binds this script and the scene files used on both sides.
# See docs/architecture/validation.md#screenshot-baselines.
set -euo pipefail

desktop_pair_check() { # BEFORE_DIR AFTER_DIR
  python3 - "$@" <<'PYDESKTOP'
import csv, pathlib, re, sys
def read(directory):
    rows = {}
    with (pathlib.Path(directory) / "desktop.tsv").open() as source:
        for scene, mode, commit, x, y, rgb in csv.reader(source, delimiter="\t"):
            key = (scene, mode)
            if key in rows or not re.fullmatch(r"[0-9a-f]{6}", rgb):
                raise ValueError("invalid desktop record")
            if not scene or not mode or not commit or int(x) < 0 or int(y) < 0:
                raise ValueError("invalid desktop record")
            rows[key] = (x, y, rgb)
    if not rows:
        raise ValueError("empty desktop record")
    return rows
try:
    before, after = map(read, sys.argv[1:])
    if before.keys() != after.keys():
        raise ValueError("desktop scene sets differ")
    for scene, mode in before:
        a, b = before[(scene, mode)], after[(scene, mode)]
        if a != b:
            print("sandbox-shots: desktop-pair=differ scene=%s mode=%s before=%s after=%s" %
                  (scene, mode, ",".join(a), ",".join(b)))
            sys.exit(1)
        print("sandbox-shots: desktop-pair=same scene=%s mode=%s rgb=%s" % (scene, mode, a[2]))
except (OSError, ValueError) as error:
    print("sandbox-shots: desktop-pair=unreadable cause=%s" % error, file=sys.stderr)
    sys.exit(1)
PYDESKTOP
}

# Ledger records are JSON tuples, not lines split on a check's punctuation.
# The seal covers their exact bytes, including the valid empty record set.
shots_baseline_io() { # key|inputs|load|seal LEDGER SCRIPT WORLD [FIELDS...]
  python3 - "${sandbox:-}" "${rt_dir:-}" "$@" <<'PYBASELINE'
import hashlib, json, os, stat, sys
sandbox, runtime, action, path, script, world, *fields = sys.argv[1:]
def source_hash(file):
    with open(file, "rb") as source:
        return hashlib.sha256(source.read()).hexdigest()

def sources():
    script_hash, *scenes = fields
    if script_hash != source_hash(script):
        raise ValueError("source-changed: harness")
    bound = {}
    for i in range(0, len(scenes), 3):
        name, file, digest = scenes[i:i + 3]
        if digest != source_hash(file):
            raise ValueError("source-changed: " + name)
        bound[name] = digest
    return {"script": script_hash, "scenes": bound}

def encode(row):
    return json.dumps(row, ensure_ascii=True, separators=(",", ":"))
try:
    if action == "key":
        # harness.sh acquires sandbox and rt_dir independently inside the
        # world. Replace those roots before their enclosing world; retain
        # paths with unproved ownership, even mktemp-looking ones.
        roots = [(sandbox, "<sandbox>"), (runtime, "<runtime>"), (world, "<world>")]
        if world and runtime:
            roots.append((world + "/runtime/" + os.path.basename(runtime), "<runtime-backing>"))
        row = fields.copy()
        for root, marker in sorted(roots, key=lambda pair: len(pair[0]), reverse=True):
            if root:
                row[2:] = [marker if s == root else s.replace(root + "/", marker + "/") for s in row[2:]]
        print(encode(row))
    elif action == "inputs":
        sources()
    else:
        fd = os.open(path, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK)
        with os.fdopen(fd, "rb") as source:
            if not stat.S_ISREG(os.fstat(source.fileno()).st_mode):
                raise ValueError("not-regular")
            data = source.read()
            if action == "seal":
                held, named = os.fstat(3), os.fstat(source.fileno())
                if (held.st_dev, held.st_ino) != (named.st_dev, named.st_ino):
                    raise ValueError("owner-changed")
        binding = sources()
        if action == "seal":
            seal = encode({**binding, "sha256": hashlib.sha256(data).hexdigest()}) + "\n"
            with os.fdopen(os.dup(3), "wb") as output:
                output.write(seal.encode())
        elif action == "load":
            lines = data.splitlines(keepends=True)
            if not lines:
                raise ValueError("unsealed")
            seal = json.loads(lines[-1])
            body = b"".join(lines[:-1])
            if isinstance(seal, list):
                raise ValueError("unsealed")
            if seal != {**binding, "sha256": hashlib.sha256(body).hexdigest()}:
                raise ValueError("seal-mismatch")
            records = []
            for line in lines[:-1]:
                row = json.loads(line)
                if not isinstance(row, list) or len(row) != 5 or not all(isinstance(s, str) for s in row):
                    raise ValueError("invalid-record")
                if row[2].startswith("control:"):
                    raise ValueError("control-record")
                records.append(encode(row))
            # Publish nothing until every record has been read and verified.
            for record in records:
                print(record)
        else:
            raise ValueError("unknown-action")
except (OSError, ValueError, TypeError) as error:
    print("sandbox-shots: baseline=refused cause=%s" % error, file=sys.stderr)
    sys.exit(1)
PYBASELINE
}

shots_baseline_source_args() {
  local name
  shots_source_args=("$script_hash")
  for name in "${scene_names[@]}"; do
    if [[ -n ${scene_inputs[$name]+used} ]]; then
      shots_source_args+=("$name" "$scene_dir/$name.sh" "${scene_hashes[$name]}")
    fi
  done
}

# Teardown invokes this after ordinary and signal exits. The startup EXIT
# trap reports failures that happen before the harness installs teardown.
smoke_cleanup_notice() { # STATUS
  [[ $baseline_side == before && $1 -ne 0 && ${shots_baseline_sealed:-false} != true ]] || return 0
  if [[ -n ${shots_baseline_fd:-} ]]; then
    printf 'sandbox-shots: baseline=unsealed ledger=%s (cannot serve as a baseline)\n' "$baseline_ledger" >&2
  else
    printf 'sandbox-shots: baseline=not-acquired (cannot serve as a baseline)\n' >&2
  fi
}

shots_baseline_start() {
  [[ -n $baseline_side ]] || return 0
  local definition records key name
  declare -gA shots_baseline_keys=()
  # Keep verdict.sh as the tally owner, including failures from readers and
  # operations. The private delegate is its actual function, not a twin.
  : >"$sandbox/shots-verdict.sh"
  for name in fail expect expect_poll; do
    definition="$(declare -f "$name")" || return
    [[ $definition == "$name ()"* ]] || return 1
    printf '%s\n' "${definition/#$name /shots_normal_$name }" >>"$sandbox/shots-verdict.sh"
  done
  source "$sandbox/shots-verdict.sh"
  if [[ $baseline_side == before ]]; then
    shots_baseline_io inputs "$baseline_ledger" "$self" "" "${shots_source_args[@]}" || return
    # noclobber acquires the file before we retain its descriptor. It also
    # refuses a pre-existing symlink, without deleting another run's file.
    set -C
    exec {shots_baseline_fd}>"$baseline_ledger" || { set +C; return 1; }
    set +C

  else
    records="$(shots_baseline_io load "$baseline_ledger" "$self" "" "${shots_source_args[@]}")" || return
    while IFS= read -r key; do
      [[ -z $key ]] || shots_baseline_keys["$key"]=1
    done <<<"$records"
  fi
  fail() { shots_baseline_failure "$@"; }
  expect() { shots_baseline_expect shots_normal_expect "$@"; }
  expect_poll() { shots_baseline_expect shots_normal_expect_poll "$@"; }
}

shots_baseline_expect() { # SHARED_EXPECT LABEL WANT CMD...
  local checker="$1" shots_baseline_assertions="${shots_baseline_assertions:-false}"
  shift
  # These commands produce operation acknowledgements, not observations.
  # Classify the producer, never its returned product value.
  case "$3" in
    ipc)
      case "${4:-}:${5:-}" in
        shell:hide|shell:summon|shell:movePluginWidget|shell:openTui|shell:reloadConfig|shell:rescanPlugins|shell:setPluginEnabled|shell:setPluginPlaced|\
        smoke:invokeInstance|smoke:invokeInstanceArgs|smoke:heldStatusSet|smoke:holdStatus|smoke:scrollMenu|smoke:sessionUnlock|smoke:polkitStandInDrop|smoke:polkitStandInFail|smoke:polkitStandInOpen|\
        *:invoke)
          shots_baseline_assertions=false ;;
      esac ;;
    jarvis_asks_request|jarvis_asks_refresh|power_display_wake_set|power_display_wake_end)
      shots_baseline_assertions=false ;;
    held_status_set)
      shots_baseline_assertions=false ;;
    hypr|notes|settings_scroll_set|cups_world|cups_signal|cups_uninstalled_copy|power_add_battery|bluez|shot_reset_ask|network_shot_other_reveal|network_shot_cancel_reveal|network_shot_reveal|tailscale_shot_end|tailscale_shot_top|tailscale_flyout_scroll_end|tailscale_section_reveal|vpn_shot_top|vpn_shot_end)
      shots_baseline_assertions=false ;;
  esac
  "$checker" "$@"
}

shots_baseline_failure() {
  local key
  # expect's and expect_poll's dynamically scoped fields are the shared
  # assertion boundary. All other fail callers retain verdict.sh's result.
  # A control's subshell is deeper than the harness's declared row scope.
  if [[ ${shots_baseline_assertions:-false} == true &&
        ( ${FUNCNAME[2]:-} == shots_normal_expect || ${FUNCNAME[2]:-} == shots_normal_expect_poll ) &&
        ${status:-1} == 0 && ${got:-} != "${want:-}" &&
        ${label:-} != control:* &&
        $row_class != operation && $row_class != hold ]] &&
      (( BASH_SUBSHELL <= ${smoke_poll_scope:-0} )) &&
      [[ ! -s $ipc_timeout_log && ${got:-} != unreadable && ${got:-} != unreadable:* ]]; then
    key="$(shots_baseline_io key "" "" "${VGSHELL_WORLD_ROOT:-}" "$scene" "$mode" "$label" "$got" "$want")" || return
    if [[ $baseline_side == before ]]; then
      printf '%s\n' "$key" >&"$shots_baseline_fd" || return
    elif [[ -z ${shots_baseline_keys["$key"]+known} ]]; then
      shots_normal_fail "$@"
      return
    fi
    printf '  SKIP  baseline-%s: %s\n' "$baseline_side" "$label"
    smoke_check_secs skip "$label"
    return 0
  fi
  shots_normal_fail "$@"
}

shots_baseline_safety() {
  local shots_baseline_assertions=false
  "$@"
}

shots_scene_run() {
  local shots_baseline_assertions=true
  "$@"
}

if [[ ${1:-} == --check-desktop-pair ]]; then
  [[ $# -eq 3 ]] || { printf 'sandbox-shots: refused: desktop-pair-arguments\n' >&2; exit 2; }
  desktop_pair_check "$2" "$3"
  exit
fi

# Scene files contain definitions. Their file names are the public scene
# names. Optional hooks check the selected product tree and plan fixtures.
scene_load() {
  local file name hash
  for file in "$scene_dir"/*.sh; do
    [[ -f $file ]] || continue
    name="${file##*/}"; name="${name%.sh}"
    [[ $name =~ ^[a-z0-9][a-z0-9-]*$ ]] || continue
    if [[ -n $baseline_side ]]; then
      hash="$(sha256sum -- "$file")" || return
      scene_hashes[$name]="${hash%% *}"
    fi
    source "$file"
    if ! declare -F "scene_$name" >/dev/null; then
      printf 'sandbox-shots: refused: missing scene handler for %s\n' "$file" >&2
      return 2
    fi
    known_scenes[$name]=1
    scene_names+=("$name")
  done
}

scene_hook() { # SCENE HOOK
  local hook="scene_${1}_$2"
  if declare -F "$hook" >/dev/null; then "$hook"; fi
}

scene_ships() {
  [[ -n ${known_scenes[$1]+known} ]] || return 1
  if [[ ${scene_collect_inputs:-false} == true ]]; then scene_use "$1"; fi
  scene_hook "$1" ships
}

scene_selected() {
  local scene_collect_inputs=true
  scene_ships "$1"
}

scene_use() { # SCENE...
  local name
  for name; do
    [[ -n ${known_scenes[$name]+known} ]] || {
      printf 'sandbox-shots: refused: unknown scene dependency=%s\n' "$name" >&2
      return 2
    }
    scene_inputs[$name]=1
  done
}

need_setup() { # SCENE...
  local name
  scene_use "$@" || return
  for name; do
    [[ -n ${setup_seen[$name]+queued} ]] && continue
    setups+=("$name")
    setup_seen[$name]=1
  done
}

scene_plan() {
  local name hook scene_collect_inputs=true
  for name in "${scenes[@]}"; do
    scene_use "$name"
    hook="scene_${name}_plan"
    if declare -F "$hook" >/dev/null; then "$hook"; else need_setup "$name"; fi
  done
}

scene_default_ranks() {
  local name rank
  for name in "${scene_names[@]}"; do
    if [[ -n $rev ]]; then
      rank="$(scene_hook "$name" revision_order)" || return
    else
      rank="$(scene_hook "$name" order)" || return
      [[ -n $rank ]] && scene_ships "$name" || continue
    fi
    if [[ -n $rank ]]; then printf '%s %s\n' "$rank" "$name" || return; fi
  done
}

scene_defaults() {
  local ranked rank name
  ranked="$(scene_default_ranks | sort -n)" || {
    printf 'sandbox-shots: refused: default-scene-selection\n' >&2
    return 1
  }
  if [[ -n $ranked ]]; then
    while read -r rank name; do scenes+=("$name"); done <<<"$ranked"
  fi
}

argv=("$@")
timeout_s=60
keep=false
warden_shots=""
out=""
rev=""
modes=""
scale=1
shot_size=""
theme_card="frankenstein"
preview_themes=()
declare -A preview_wallpaper=()
ground=""
glass_style=""
hyprglass=""
preview_dotfiles=""
page_ids=()
info_entries=()
click_pane=""
enable_ids=()
disable_ids=()
scenes=()
title_inventory=false
baseline_side=""
baseline_ledger=""
self="$(readlink -f -- "${BASH_SOURCE[0]}")"
repo="$(cd -- "$(dirname -- "$self")/.." && pwd)"
checkout="$repo"
tree="$checkout"
scene_dir="$checkout/scripts/shots/scenes"
declare -A known_scenes=() scene_hashes=() scene_inputs=() setup_seen=()
scene_names=()
setups=()
while [[ $# -gt 0 ]]; do
  case "$1" in
    --out) out="$2"; shift 2 ;;
    --rev) rev="$2"; shift 2 ;;
    --modes) modes="$2"; shift 2 ;;
    --size) shot_size="$2"; shift 2 ;;
    --scale) scale="$2"; shift 2 ;;
    --theme-card) theme_card="$2"; shift 2 ;;
    --preview-themes) IFS=, read -r -a preview_themes <<<"$2"; shift 2 ;;
    --preview-wallpaper) preview_wallpaper["${2%%=*}"]="${2#*=}"; shift 2 ;;
    --ground|--glass-style|--hyprglass)
      [[ -n ${2:-} && $2 != --* ]] || { printf 'sandbox-shots: refused: %s=\n' "${1#--}" >&2; exit 2; }
      case $1 in
        --ground) ground="$2" ;;
        --glass-style) glass_style="$2" ;;
        --hyprglass) hyprglass="$2" ;;
      esac
      shift 2 ;;
    --dotfiles) preview_dotfiles="$2"; shift 2 ;;
    --pages) IFS=, read -r -a page_ids <<<"$2"; shift 2 ;;
    --info) IFS=, read -r -a info_entries <<<"$2"; shift 2 ;;
    --click) click_pane="$2"; shift 2 ;;
    --enable) enable_arg="$2"; shift 2 ;;
    --disable) disable_arg="$2"; shift 2 ;;
    --timeout) timeout_s="$2"; shift 2 ;;
    --keep) keep=true; shift ;;
    --warden-shots) warden_shots="$2"; shift 2 ;;
    --title-inventory) title_inventory=true; shift ;;
    --baseline-side) baseline_side="${2:-}"; shift 2 ;;
    --baseline-ledger) baseline_ledger="${2:-}"; shift 2 ;;
    -h|--help) awk 'NR > 1 && /^#/ { sub(/^# ?/, ""); print; next } NR > 1 { exit }' "$0"
      scene_load
      printf 'Scenes: %s\n' "${scene_names[*]}"
      exit 0 ;;
    -*) printf 'sandbox-shots: refused: argument=%s\n' "$1" >&2; exit 2 ;;
    *) scenes+=("$1"); shift ;;
  esac
done
if [[ -n $baseline_side || -n $baseline_ledger ]]; then
  [[ ( $baseline_side == before || $baseline_side == after ) && -n $baseline_ledger ]] ||
    { printf 'sandbox-shots: refused: baseline-arguments\n' >&2; exit 2; }
fi
if [[ $baseline_side == before ]]; then trap 'smoke_cleanup_notice "$?"' EXIT; fi
[[ -n $modes ]] || { if [[ -n $rev ]]; then modes=dark; else modes=dark,light; fi; }
IFS=, read -r -a mode_list <<<"$modes"
for mode in "${mode_list[@]}"; do
  [[ $mode == dark || $mode == light || $mode == rounded ]] && continue
  [[ $mode =~ ^catalog-[a-z0-9][a-z0-9-]*$ ]] || { printf 'sandbox-shots: refused: mode=%s\n' "$mode" >&2; exit 2; }
done
[[ $scale == 1 || $scale == 2 ]] || { printf 'sandbox-shots: refused: scale=%s\n' "$scale" >&2; exit 2; }
[[ -z $ground || $ground =~ ^(light|dark|busy)$ ]] || { printf 'sandbox-shots: refused: ground=%s\n' "$ground" >&2; exit 2; }
[[ -z $glass_style || $glass_style =~ ^(auto|light|dark|clear)$ ]] || { printf 'sandbox-shots: refused: glass-style=%s\n' "$glass_style" >&2; exit 2; }
if [[ -n $hyprglass ]]; then
  [[ $hyprglass == /* && -f $hyprglass && -r $hyprglass ]] ||
    { printf 'sandbox-shots: refused: hyprglass=%s\n' "$hyprglass" >&2; exit 2; }
  [[ $glass_style == clear ]] || { printf 'sandbox-shots: refused: hyprglass=requires-clear\n' >&2; exit 2; }
  hyprglass="$(realpath -e -- "$hyprglass")" || exit 2
fi
[[ -z $shot_size || $shot_size =~ ^[1-9][0-9]*x[1-9][0-9]*$ ]] || { printf 'sandbox-shots: refused: size=%s\n' "$shot_size" >&2; exit 2; }
[[ $theme_card =~ ^[a-z0-9][a-z0-9-]*$ ]] || { printf 'sandbox-shots: refused: theme-card=%s\n' "$theme_card" >&2; exit 2; }
# A plugin id has the shape of PLUGIN_ID_PATTERN in shell/Core/ConfigLogic.js.
plugin_id='[a-z0-9]+(\.[a-z0-9-]+)+'
if [[ -n ${enable_arg+set} ]]; then
  [[ $enable_arg =~ ^$plugin_id(,$plugin_id)*$ ]] || { printf 'sandbox-shots: refused: enable=%s\n' "$enable_arg" >&2; exit 2; }
  IFS=, read -r -a enable_ids <<<"$enable_arg"
fi
if [[ -n ${disable_arg+set} ]]; then
  [[ $disable_arg =~ ^$plugin_id(,$plugin_id)*$ ]] || { printf 'sandbox-shots: refused: disable=%s\n' "$disable_arg" >&2; exit 2; }
  IFS=, read -r -a disable_ids <<<"$disable_arg"
fi
for id in "${enable_ids[@]}"; do
  for disabled in "${disable_ids[@]}"; do
    [[ $id != "$disabled" ]] || { printf 'sandbox-shots: refused: state=%s reason=enabled-and-disabled\n' "$id" >&2; exit 2; }
  done
done

ships_plugin() { local id; for id; do [[ -f $tree/shell/plugins/$id/manifest.json ]] || return 1; done; }
if [[ -n $baseline_side ]]; then
  script_hash="$(sha256sum -- "$self")"
  script_hash="${script_hash%% *}"
fi
scene_load
for scene in "${scenes[@]}"; do
  if [[ ! $scene =~ ^[a-z0-9][a-z0-9-]*$ || -z ${known_scenes[$scene]+known} ]]; then
    printf 'sandbox-shots: refused: scene=%s reason=unknown\nKnown scenes: %s\n' "$scene" "${scene_names[*]}" >&2
    exit 2
  fi
done
capture_source="${VGSHELL_SHOTS_SOURCE:-${rev:-$(git -C "$checkout" rev-parse HEAD)}}"
if [[ $title_inventory == true && -z $rev && -z ${VGSHELL_SHOTS_SOURCE:-} ]]; then
  capture_source="tree:$(git -C "$checkout" write-tree)"
fi
export VGSHELL_SHOTS_SOURCE="$capture_source"
source "$checkout/scripts/smoke/shot.sh"
source "$checkout/scripts/smoke/tree.sh"
[[ -n $out ]] || out="$checkout/tmp/sandbox-shots/$(date -u +%Y%m%dT%H%M%SZ)${rev:+-$rev}$([[ $scale == 1 ]] || echo "-x$scale")"
SHOT_DIR="$(shot_dir_under "$checkout" "$out")" || exit 2
world_check=(--vpn-state)
for scene in "${scene_names[@]}"; do scene_hook "$scene" fence; done
world_args=("${world_check[@]}" --out "$SHOT_DIR" --out "$checkout/tmp/display-record" --out "$checkout/tmp/qml-smoke")
if [[ -n $baseline_side ]]; then
  baseline_parent="$(shot_dir_under "$checkout" "$(dirname -- "$baseline_ledger")")" || exit 2
  baseline_ledger="$baseline_parent/$(basename -- "$baseline_ledger")"
  world_args+=(--out "$baseline_parent")
fi
if ! command -v grim >/dev/null 2>&1; then
  printf 'sandbox-shots: status=not-measured missing=grim\n'
  exit 77
fi
[[ $keep != true ]] || world_args+=(--keep)
"$checkout/scripts/smoke/gpu-fence.sh" "${world_check[@]}" --check || exec "$checkout/scripts/smoke/gpu-fence.sh" "${world_args[@]}" "$self" --out "$SHOT_DIR" "${argv[@]}"
if [[ -e $SHOT_DIR/shots.tsv ]]; then printf 'sandbox-shots: refused: out-dir-used=%s\n' "$SHOT_DIR" >&2; exit 2; fi

source_tree=""
if [[ -n $rev ]]; then
  git -C "$checkout" rev-parse --verify --quiet "$rev^{commit}" >/dev/null || { printf 'sandbox-shots: refused: rev=%s\n' "$rev" >&2; exit 2; }
  source_tree="$(mktemp -d "$TMPDIR/vgshell-shots-tree.XXXXXX")"
  if ! tree_export "$checkout" "$rev" "$source_tree"; then
    printf 'sandbox-shots: refused: rev-export=%s\n' "$rev" >&2
    exit 2
  fi
fi

# Which plugin manager the tree ships picks the manager's scene.
tree="${source_tree:-$checkout}"
glass_tree=false
if ships_plugin vgs.glass; then glass_tree=true; fi
if [[ -n $hyprglass ]] && { [[ $glass_tree != true ]] || ! ships_plugin vgs.launcher; }; then
  printf 'sandbox-shots: refused: hyprglass=requires-glass-and-launcher tree=%s\n' "${rev:-checkout}" >&2
  exit 2
fi
if [[ -n $glass_style && $glass_tree != true && -z $rev ]]; then
  printf 'sandbox-shots: refused: glass-style=%s reason=glass-page-missing\n' "$glass_style" >&2
  exit 2
fi
# The selected product's material hosts remap only in Clear. Older
# revision captures retain that revision's ordinary namespaces.
material_ns() {
  if [[ $glass_tree == true && $glass_style == clear ]]; then printf '%s-glass\n' "$1"
  else printf '%s\n' "$1"; fi
}
# What the tree draws decides how a scene reaches it, so a --rev tree from
# before a control existed is still captured. The gear may be a BarItem
# or its older control.
tree_has() { grep -qF -- "$2" "$tree/$1" 2>/dev/null; }
gear_type=IconButton
[[ -f $tree/shell/Ui/controls/BarItem.qml ]] && gear_type=BarItem
# The Plugins list's rows are NavigationRows, or ListItems in an older tree.
list_row=ListItem
tree_has shell/plugins/vgs.settings/ListPage.qml "NavigationRow {" && list_row=NavigationRow
# A Disclosure's row is a NavigationRow, or a ListItem in an older tree.
disclosure_row=ListItem
tree_has shell/Ui/layout/Disclosure.qml "NavigationRow {" && disclosure_row=NavigationRow
# Google Drive's notes line is a ContentRow, or a ListItem in an older tree.
notes_row=ListItem
tree_has shell/plugins/vgs.google-drive/Panel.qml "ContentRow {" && notes_row=ContentRow
# Labels of VPN and Tailscale that an older tree words otherwise: the last
# setting of each pane, VPN's list and its Remove, and the step that lets
# the user control Tailscale.
vpn_shot_poll="Delay"; vpn_shot_heading="Your VPNs"; vpn_shot_remove="Remove VPN"
! tree_has shell/plugins/vgs.vpn/VpnBody.qml 'label: "Check every"' || vpn_shot_poll="Check every"
! tree_has shell/plugins/vgs.vpn/VpnBody.qml 'title: "Profiles"' || vpn_shot_heading=Profiles
! tree_has shell/plugins/vgs.vpn/ProfileRow.qml 'text: "Remove profile"' || vpn_shot_remove="Remove profile"
tailscale_poll_label="Delay"; locked_unlock="Let me control Tailscale"
! tree_has shell/plugins/vgs.tailscale/TailscaleBody.qml 'label: "Check every"' || tailscale_poll_label="Check every"
! tree_has shell/plugins/vgs.tailscale/manifest.json '"Let my login control Tailscale"' || locked_unlock="Let my login control Tailscale"
# Labels of AI Usage and Voice that an older tree words otherwise.
usage_calendar_label="When limits start again"; voice_stop_label="Stop it"
! tree_has shell/plugins/vgs.ai-usage/Panel.qml 'label: "Reset calendar"' || usage_calendar_label="Reset calendar"
! tree_has shell/plugins/vgs.voice/manifest.json '{"label": "Stop the other voxtype"' || voice_stop_label="Stop the other voxtype"
# A tree whose plugin page has two pages draws Status and Requirements on
# Details; page_details moves the open page there, and an older tree's one
# page needs no move.
has_tab_pages=false
tree_has shell/plugins/vgs.settings/PluginPage.qml "TabPages {" && has_tab_pages=true
page_details() { ! "$has_tab_pages" || settings_details; }
# The line that owns secret entry also owns its action's label.
has_add_key=false
tree_has shell/plugins/vgs.settings/StatusLine.qml 'text: "Add key"' && has_add_key=true
keys_action=Connect
! "$has_add_key" || keys_action="Add key"
# Before pictures use the Setup tab when the captured tree has it.
has_setup_tab=false
tree_has shell/plugins/vgs.settings/Steps.js "function setupTab(" && has_setup_tab=true
settings_setup() {
  settings_tab_click Setup || return 1
  expect_poll "the plugin page shows Setup" Setup settings_tab_text
}
page_setup() {
  if "$has_setup_tab"; then settings_setup; return; fi
  settings_settings
}
# status_tab ID KEY prints the tab that draws it; page_status moves there.
status_tab() { # ID KEY
  status_row "$1" "$2" | py_reply 'import json,sys
r=json.load(sys.stdin)
if r.get("setting") or r.get("settings") and sys.argv[1]=="false":
    print("Settings")
elif r.get("setup") or r.get("step"):
    print("Setup" if sys.argv[1]=="true" else "Settings")
else:
    print("Details")' "$has_setup_tab"
}
page_status() { # ID KEY
  local tab
  tab="$(status_tab "$1" "$2")" || return 1
  case $tab in
    Settings) settings_tab_click Settings || return 1
      expect_poll "the status setting page shows Settings" Settings settings_tab_text ;;
    Setup) page_setup ;;
    Details) page_details ;;
    *) printf 'sandbox-shots: refused: status-page=%s/%s value=%s\n' "$1" "$2" "$tab" >&2; return 1 ;;
  esac
}
# A tree whose plugin page holds a save bar keeps a typed value until it is
# saved and asks before a page with one is left.
has_save_bar=false
tree_has shell/plugins/vgs.settings/PluginPage.qml "SaveBar {" && has_save_bar=true
card_hover_state=false
tree_has shell/Ui/layout/AngledCard.qml "property bool hovered" && card_hover_state=true
# Revision captures can run a product with the synchronous rescan reply.
tree_rescan() { shots_baseline_safety rescan "$1" --allow-plain-ok; }

tooltip_widgets=()
for widget in "$tree"/shell/plugins/vgs.*/Widget.qml; do
  [[ -f $widget ]] && tooltip_widgets+=("$(basename -- "$(dirname -- "$widget")")")
done
manager_scene=""
if [[ -f $tree/shell/plugins/vgs.settings/manifest.json ]]; then manager_scene=settings
elif [[ -f $tree/shell/plugins/vgs.bar/Manager.qml ]]; then manager_scene=manager
fi

if [[ ${#scenes[@]} -eq 0 ]]; then scene_defaults; fi
for scene in "${scenes[@]}"; do
  if ! scene_selected "$scene"; then
    printf 'sandbox-shots: refused: scene=%s tree=%s\n' "$scene" "${rev:-checkout}" >&2
    exit 2
  fi
  scene_hook "$scene" check
done
for pair in "${info_entries[@]}"; do
  [[ $pair =~ ^$plugin_id:[a-zA-Z][a-zA-Z0-9-]*$ ]] || { printf 'sandbox-shots: refused: info=%s\n' "$pair" >&2; exit 2; }
  ships_plugin "${pair%:*}" || { printf 'sandbox-shots: refused: info=%s reason=plugin-missing\n' "$pair" >&2; exit 2; }
done
[[ -z $click_pane || $click_pane =~ ^$plugin_id$ ]] || { printf 'sandbox-shots: refused: click=%s\n' "$click_pane" >&2; exit 2; }
for mode in "${mode_list[@]}"; do
  [[ $mode != catalog-* || -f $tree/themes/catalog/${mode#catalog-}/theme.json ]] || { printf 'sandbox-shots: refused: mode=%s\n' "$mode" >&2; exit 2; }
done
for id in "${enable_ids[@]}"; do
  ships_plugin "$id" || { printf 'sandbox-shots: refused: enable=%s tree=%s\n' "$id" "${rev:-checkout}" >&2; exit 2; }
done
for id in "${disable_ids[@]}"; do
  ships_plugin "$id" || { printf 'sandbox-shots: refused: disable=%s tree=%s\n' "$id" "${rev:-checkout}" >&2; exit 2; }
done


scene_plan
if [[ -n $baseline_side ]]; then shots_baseline_source_args; fi
# shellcheck disable=SC2034 # the harness sourced below reads it
shell_output_scale="$scale"
# A plugin that holds `dictation`, as Voice does, has the core start a
# voxtype daemon, so no shell of a run finds the host's voxtype or its
# bridge (harness.sh's shell_hidden_commands); a scene that dictates stands
# the smoke's stand-in in the shell's own directory.

shell_hidden_commands=(voxtype voxtype-audio-bridge cast-helper doubletake avahi-browse uxplay)
# The Settings setup buttons appear only when these commands are absent.
hide_setup_tools() { shell_hidden_commands+=(vsys mise vgshell-browser-policy); }
for scene in "${scenes[@]}"; do scene_hook "$scene" prelaunch; done
source "$checkout/scripts/smoke/harness.sh"
shots_baseline_start || exit 1
source "$checkout/scripts/smoke/jarvis-console.sh"
# shellcheck disable=SC2034 # jarvis-console.sh, sourced above, reads it
! tree_has shell/plugins/vgs.jarvis/Console.qml 'label: "Owner Tasks"' || jarvis_tasks_label="Owner Tasks"
for scene in "${scenes[@]}"; do scene_hook "$scene" start; done
source "$checkout/scripts/smoke/power-fakes.sh"
for scene in "${scenes[@]}"; do scene_hook "$scene" launch; done
# Keep the captured revision's fixture targets outside the active target
# directory: the harness empties it, and tree is rebound after export cleanup.
# The world owns this private source for the full scene lifetime.
fixture_targets="$sandbox/fixture-targets"
cp -R -- "$tree/themes/targets" "$fixture_targets"
# Every later product read uses the sandbox's copy.
tree="$repo"
# The plugin fixtures a scene installs: this checkout's, or with --rev that
# revision's, since its manifest judge is the one that reads them.
fixtures="$checkout/scripts/smoke/fixtures/plugins"
if [[ -n $rev ]]; then
  fixtures="$sandbox/rev-fixtures/scripts/smoke/fixtures/plugins"
  mkdir -p -- "$sandbox/rev-fixtures"
  git -C "$checkout" archive "$rev" scripts/smoke/fixtures/plugins | tar -x -C "$sandbox/rev-fixtures" || fail "the fixtures of $rev could not be exported"
fi

# The kind a first-party window has in the tree the sandbox runs: `window`
# since D044, or `panel` in a tree from before, which shipped it as a layer
# panel; and the surface it is drawn in, as surface_box names one.
summoned_kind() { # ID
  python3 -c 'import json,sys; print("window" if "window" in json.load(open(sys.argv[1]))["kinds"] else "panel")' "$tree/shell/plugins/$1/manifest.json"
}
summoned_name() { # ID
  python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["name"])' "$tree/shell/plugins/$1/manifest.json"
}
summoned_surface() { # KIND TITLE
  if [[ $1 == window ]]; then echo "window:$2"; else echo vgs:panel; fi
}
surface_count() { # SURFACE
  if [[ $1 == window:* ]]; then window_count "${1#window:}"; else layer_count "$1"; fi
}
gallery_kind="$(summoned_kind vgs.gallery)" || fail "the gallery's manifest is unreadable"
gallery_name="$(summoned_name vgs.gallery)" || fail "the gallery's name is unreadable"
gallery_surface="$(summoned_surface "$gallery_kind" "$gallery_name")"
# The manager's name is its window's title and its gear's label in every tree.
settings_kind=panel
settings_name=""
if [[ $manager_scene == settings ]]; then
  settings_kind="$(summoned_kind vgs.settings)" || fail "the Settings manifest is unreadable"
  settings_name="$(summoned_name vgs.settings)" || fail "the Settings name is unreadable"
fi
settings_surface="$(summoned_surface "$settings_kind" "$settings_name")"
settings_count() { surface_count "$settings_surface"; }

SHOT_RUNTIME_DIR="$rt_dir"
if ! SHOT_SOCKET="$(shot_socket "$rt_dir" "$nested_socket")"; then
  fail "the nested socket is not safe to capture"
  exit 1
fi
ok "grim captures only $SHOT_SOCKET"
source "$checkout/scripts/smoke/webapps-browsers.sh"
source "$checkout/scripts/smoke/workspaces-world.sh"
# Hyprland's own notice that it was not started through start-hyprland
# would sit over the top right of every shot.
expect "the nested compositor's notices are dismissed" ok hypr dismissnotify
main_name="$(first_name)" || { fail "the monitor is unreadable"; exit 1; }
# Every shot is of this output alone, so an output a scene adds, such as a
# headless one with no size, never enters a capture.
SHOT_OUTPUT="$main_name"
ok "grim captures only the output $SHOT_OUTPUT"
# --size: the output holds WxH logical pixels at the run's scale for every
# scene. At scale 2 the harness's own hold ends first and the run's mode
# becomes the doubled size, which a scene that leaves the hold returns to.
if [[ -n $shot_size ]]; then
  size_mode="$shot_size"
  [[ $scale == 1 ]] || size_mode="$((${shot_size%x*} * 2))x$((${shot_size#*x} * 2))"
  [[ $scale == 1 ]] || release_mode "the run's scale-2 hold ends for the requested shot size" "$main_name" "$shell_output_mode" "$scale"
  hold_mode "the nested output holds the requested shot size" "$main_name" "$size_mode" "$scale"
  [[ $scale == 1 ]] || shell_output_mode="$size_mode"
fi
# The monitor's logical size, the layout coordinates the pointer helper
# takes, and the space the bar reserves at its top.
read -r mon_w mon_h bar_reserved < <(hypr -j monitors | python3 -c 'import json,sys; m=json.load(sys.stdin)[0]; print(round(m["width"] / m["scale"]), round(m["height"] / m["scale"]), m["reserved"][1])')
run_w="$mon_w" run_h="$mon_h"

unmeasured=0

# Keep the evidence from the compositor and the shell that drew the frame.
# The shipped layerGlassReady gate judges the status; the replies here are
# preserved for inspection.
glass_readings() { # SHOT
  local directory="$SHOT_DIR/glass" kind=standard name style=null ready=null want
  local -a command
  if [[ -n $hyprglass ]]; then directory="$SHOT_DIR/hyprglass"; kind=native; fi
  mkdir -p -- "$directory" || { fail "shot $1: glass evidence directory could not be created"; return 1; }
  if [[ $kind == native ]]; then
    for name in plugins status layers configerrors; do
      case $name in
        plugins) command=(plugin list) ;;
        status) command=(hyprglass status) ;;
        *) command=("$name") ;;
      esac
      if ! hypr -j "${command[@]}" >"$directory/$1.$name.json" || [[ ! -s $directory/$1.$name.json ]]; then
        fail "shot $1: hyprctl ${command[*]} is unreadable"
        return 1
      fi
    done
  fi
  if [[ $glass_tree == true ]]; then
    case $glass_style in
      auto)
        if ! want="$(ipc smoke themeValue scheme.mode)" || [[ $want != '"light"' && $want != '"dark"' ]]; then
          fail "shot $1: the shell's theme mode is unreadable"
          return 1
        fi ;;
      *) want="\"$glass_style\"" ;;
    esac
    if ! style="$(ipc smoke themeValue glassStyle)" || [[ $style != "$want" ]]; then
      fail "shot $1: the shell's glassStyle is ${style:-unreadable}, expected $want"
      return 1
    fi
    if ! ready="$(ipc smoke themeValue layerGlassReady)" || [[ $ready != true && $ready != false ]]; then
      fail "shot $1: the shell's layerGlassReady is unreadable"
      return 1
    fi
    if [[ $kind == native && $ready != true || $kind == standard && $ready != false ]]; then
      fail "shot $1: $kind capture has layerGlassReady=$ready"
      return 1
    fi
  fi
  printf '{"capture": "%s", "requestedStyle": "%s", "glassStyle": %s, "layerGlassReady": %s}\n' \
    "$kind" "$glass_style" "$style" "$ready" >"$directory/$1.shell.json" ||
    { fail "shot $1: shell glass evidence could not be written"; return 1; }
}

glass_warm_clear() {
  local launcher failures_before="$failures"
  launcher="$(plugin_enabled vgs.launcher)" || return 1
  case $launcher in
    False) expect "the launcher enables for the first glass draw" ok ipc shell setPluginEnabled vgs.launcher true ;;
    True) ;;
    *) fail "Clear warm-up: launcher enablement is unreadable"; return 1 ;;
  esac
  expect_poll "the launcher is built for the first glass draw" True record_exists vgs.launcher
  # hyprglass compiles its shader on the first draw of a layer it glasses.
  expect "the launcher opens for hyprglass's first draw" ok ipc vgs.launcher invoke summon '{}'
  expect_poll "the launcher maps for hyprglass's first draw" 1 layer_count vgs:overlay-glass
  expect "the launcher closes after hyprglass's first draw" ok ipc shell hide overlay vgs.launcher
  expect_poll "the launcher's surface is gone before the first scene" 0 layer_count vgs:overlay-glass
  expect_poll "the shell reads the nested compositor's layer glass as ready" true ipc smoke themeValue layerGlassReady
  if [[ $launcher == False ]]; then
    expect "the launcher restores its prior enablement" ok ipc shell setPluginEnabled vgs.launcher false
  fi
  [[ $failures == "$failures_before" ]]
}

glass_setup() {
  [[ -n $glass_style && $glass_tree == true ]] || return 0
  local failures_before="$failures"
  if [[ -n $hyprglass ]]; then
    # A Hyprland capability holder keeps the compositor reader active.
    expect "Glass enables for the layer glass reading" ok ipc shell setPluginEnabled vgs.glass true
  fi
  user_config_write python3 - "$home/.config/vgshell/shell.json" "$glass_style" "${hyprglass:+on}" <<'PYGLASS' || return 1
import json, sys
with open(sys.argv[1]) as source:
    doc = json.load(source)
appearance = doc.setdefault("appearance", {})
appearance["glassStyle"] = sys.argv[2]
if sys.argv[3]:
    appearance["layerGlass"] = True
print(json.dumps(doc))
PYGLASS
  expect "the Glass style configuration reloads" ok ipc shell reloadConfig
  if [[ $glass_style != auto ]]; then
    expect_poll "the shell selects $glass_style glass" "\"$glass_style\"" ipc smoke themeValue glassStyle
  fi
  if [[ -n $hyprglass ]]; then
    expect "the nested compositor loads the hyprglass module" ok hypr plugin load "$hyprglass"
    expect "the nested compositor reloads without configuration errors" '[]' hypr_reload_errors
    [[ $failures == "$failures_before" ]] || return 1
    glass_warm_clear || return 1
  fi
  [[ $failures == "$failures_before" ]]
}

shot_chrome_read() { ipc smoke shotChrome false; }
shot_chrome_clear() { ipc smoke shotChrome true; }
# clean_shot_chrome: the shot chrome cleared and polled until it reads
# `clean`, else its last word. The 5 s bound outlasts a scroll bar's
# settling, Theme.scrollArea.fadeDelay (800 ms) after the last scroll plus
# its Theme.scrollArea.fade.
clean_shot_chrome() {
  local state=unreadable
  for _ in $(seq 1 50); do
    state="$(shot_chrome_clear)" || state=unreadable
    [[ $state == clean ]] && return 0
    sleep 0.1
  done
  printf '%s\n' "$state"
  return 1
}
# take_raw NAME: one shot.
take_raw() { # NAME
  if [[ -n $hyprglass ]]; then
    local failures_before="$failures"
    # A scene can change a layer input between shots, as the launcher does
    # when it stops motion. Wait for the shell to verify the new rules.
    shots_baseline_safety expect_poll "shot $1 can draw Clear" true ipc smoke themeValue layerGlassReady || return
    [[ $failures == "$failures_before" ]] || return 0
  fi
  if [[ -n $glass_style ]]; then glass_readings "$1" || return 0; fi
  if shot "$1"; then
    if [[ $title_inventory == true ]]; then
      local inventory
      if inventory="$(ipc smoke titleInventory)"; then
        printf 'sandbox-shots: title-inventory source=%s shot=%s phase=after-frame value=%s\n' "$capture_source" "$1" "$inventory"
        printf '%s\t%s\n' "$1" "$inventory" >>"$SHOT_DIR/title-inventory.tsv"
        expect "the $1 titled panes keep their last row reachable" True py_reply 'import json,sys; rows=json.load(sys.stdin); print(isinstance(rows,list) and all(row["end"]["lastRowVisible"] and row["end"]["footerFits"] for row in rows))' <<<"$inventory"
      else
        fail "the $1 titled pane inventory is unreadable"
      fi
    fi
  else
    fail "shot $1 failed"
  fi
}
take_posed() { # NAME
  SHOT_CHROME_READER=shot_chrome_read SHOT_CHROME_REQUIRE= take_raw "$1"
}
take() { # NAME
  local chrome
  park_pointer
  if ! chrome="$(clean_shot_chrome)"; then
    fail "shot $1 not taken: chrome $chrome"
    return
  fi
  SHOT_CHROME_READER=shot_chrome_read SHOT_CHROME_REQUIRE=clean take_raw "$1"
}
# record_item NAME BOX: BOX, `[x, y, w, h]` in logical pixels of the
# first output, as shot NAME's line in items.tsv, in device pixels with
# its edges rounded outward.
record_item() {
  local line
  if line="$(python3 -c 'import json,math,sys
x, y, w, h = json.loads(sys.argv[2]); s = int(sys.argv[3])
left, top = math.floor(x * s), math.floor(y * s)
assert left >= 0 and top >= 0 and w > 0 and h > 0
print("%s\t%d\t%d\t%d\t%d" % (sys.argv[1], left, top, math.ceil((x + w) * s) - left, math.ceil((y + h) * s) - top))' "$1" "$2" "$scale" 2>/dev/null)"; then
    printf '%s\n' "$line" >>"$SHOT_DIR/items.tsv"
  else
    fail "shot $1: its item box is unreadable: $2"
  fi
}
centre_of() { python3 -c 'import json,sys; t=sys.argv[1]; r=json.loads(t) if t.startswith("[") else None; print("%d %d" % (r[0] + r[2] / 2, r[1] + r[3] / 2) if r else "none")' "$1"; }
# hover_on LABEL HOST ID TYPE TEXT [SURFACE]: the pointer on the centre of
# that item, held until the item reports the pointer over it twice in a
# row, so a hover shot shows the hover state; an item that has no hover
# state of its own is hover_text's. Both go through point_item in
# scripts/smoke/harness.sh; a window's item needs SURFACE, the window's
# surface name, since its box is read in the window.
# window_point SURFACE HOST ID TYPE TEXT: that window item's centre on the
# output, as `X Y`.
# arriving by two motions: the launcher follows the pointer only once it
# has moved over the list (selectFromPointer in its Launcher.qml).
window_point() {
  local rect
  rect="$(ipc smoke windowGeometry "$2" "$3" "$4" "$5")" && [[ $rect == \[* ]] || return 1
  at_centre "$1" "$rect"
}
hover_on() {
  if [[ -z ${6:-} ]]; then
    if ! point_item "$2" "$3" "$4" "$5" >/dev/null; then fail "$1: $4 \"$5\" under $2 $3 never reported the pointer"; return 1; fi
  elif ! point_item "$6" "$2" "$3" "$4" "$5" >/dev/null; then
    fail "$1: $4 \"$5\" in $6 never reported the pointer"; return 1
  fi
  ok "$1"
}
# hover_text LABEL HOST ID TYPE TEXT: the pointer on the centre of a text
# that has no hover state; the caller proves the state the hover drives.
hover_text() {
  local label="$1" rect at="" x y
  for _ in $(seq 1 25); do
    rect="$(ipc smoke itemGeometry "$2" "$3" "$4" "$5")" && at="$(centre_of "$rect")" && [[ $at != none ]] && break
    at=""; sleep 0.2
  done
  if [[ -z $at ]]; then fail "$label: no $4 \"$5\" under $2 $3"; return 1; fi
  read -r x y <<<"$at"
  if ! hover "$((x - 6))" "$y" || ! hover "$x" "$y"; then fail "$label: the hover failed"; return 1; fi
  ok "$label"
}
park_pointer() {
  hover "$((mon_w - 2))" "$((mon_h - 2))" || fail "parking the pointer failed"
}
# link_hover_shot NAME TEXT [TYPE]: the Settings window with the pointer on
# the link or guide button, once the control reports the hover.
link_hover_shot() {
  local type="${3:-RowAction}" kind=link
  if [[ $type == Button ]]; then kind=button; fi
  hover_on "the pointer rests on the $2 $kind" "$settings_kind" vgs.settings "$type" "$2" "$settings_surface" && take_posed "$1"
  park_pointer
}
# link_focus_shot NAME TEXT [TYPE]: Tab to the same control, up to 40
# presses, each waiting up to 1 s for the focused item's reading to move.
link_focus_shot() {
  local type="${3:-RowAction}" kind=link at before
  if [[ $type == Button ]]; then kind=button; fi
  local want="[\"$type\",\"$2\"]"
  park_pointer
  at="$(ipc smoke activeFocusItem "$settings_kind" vgs.settings)" || at=unreadable
  for _ in $(seq 1 40); do
    [[ $at == "$want" ]] && break
    before="$at"
    type_keys -k Tab || { fail "Tab in the Settings window failed"; return 1; }
    for _ in $(seq 1 10); do
      at="$(ipc smoke activeFocusItem "$settings_kind" vgs.settings)" || at=unreadable
      [[ $at != "$before" ]] && break
      sleep 0.1
    done
  done
  if [[ $at != "$want" ]]; then fail "Tab never reached the $2 $kind: $at"; return 1; fi
  ok "Tab reaches the $2 $kind"
  take_posed "$1"
}
# word_hover_shot NAME TEXT: the theme browser with the pointer on its
# word TEXT, a Label in a MouseArea; on a tree that ships TextUnderline,
# once the word reads its underline shown.
word_hover_shot() {
  hover_text "the pointer rests on the $2 word" overlay vgs.themes Label "$2" || return
  if [[ -f $tree/shell/Ui/foundation/TextUnderline.qml ]]; then
    expect_poll "the $2 word draws its underline" True word_underlined
  fi
  take_posed "$1"
  park_pointer
}
word_underlined() { ipc smoke itemValues overlay vgs.themes TextUnderline visible | py_reply 'import json,sys; print(any(r.get("visible") is True for r in json.load(sys.stdin)))'; }
# narrow_begin: the nested output holds a mode 480 by 720 logical pixels at
# the run's scale, and the pointer helpers take that size, until
# narrow_end gives the run's mode back. At scale 2 the run's mode is the
# one the harness held before the shell started; at scale 1 it is the
# monitor's own mode.
narrow_main_mode=""
narrow_begin() {
  if [[ $scale == 2 ]]; then
    narrow_main_mode="$shell_output_mode"
  else
    narrow_main_mode="$(first_mode)" || fail "the monitor's mode is unreadable"
  fi
  [[ $scale == 1 ]] || release_mode "the run's scale-2 hold ends for the narrow monitor" "$main_name" "$narrow_main_mode" "$scale"
  hold_mode "the monitor is made narrower than the window" "$main_name" "$((480 * scale))x$((720 * scale))" "$scale"
  expect_poll "the monitor is 480 logical pixels wide" 480 first_width
  mon_w=480 mon_h=720
}
narrow_end() {
  release_mode "the run's mode is restored" "$main_name" "$narrow_main_mode" "$scale"
  [[ $scale == 1 ]] || hold_mode "the monitor holds its scale-2 mode again" "$main_name" "$narrow_main_mode" "$scale"
  expect_poll "the monitor has its width back" "$run_w" first_width
  mon_w="$run_w" mon_h="$run_h"
}

theme_file="$home/.config/vgshell/theme.json"
capture_mode_name() { # dark|light|rounded|catalog-NAME
  case $1 in
    catalog-*) printf '%s\n' "${1#catalog-}" ;;
    dark) echo vgs ;;
    rounded) echo rounded ;;
    light) echo flexoki-light ;;
    *) fail "the capture mode is unknown: $1"; return 1 ;;
  esac
}
set_mode() { # dark|light|rounded|catalog-NAME
  local name state
  name="$(capture_mode_name "$1")" || return 1
  # A preceding scene can change targets and queue follow of its applied
  # package. Let that owner finish before publishing this scene's mode.
  state="$(theme_idle)" && [[ $state == idle ]] || { fail "the $1 capture theme is busy: ${state:-unreadable}"; return 1; }
  case $1 in
    catalog-*|light) cp -- "$repo/themes/catalog/$name/theme.json" "$theme_file.tmp" || return 1 ;;
    dark) printf '{ "schemaVersion": 1, "name": "vgs", "tokens": {} }\n' >"$theme_file.tmp" ;;
    rounded) printf '{ "schemaVersion": 1, "name": "rounded", "tokens": { "radius": { "sm": 6, "md": 12, "lg": 16 } } }\n' >"$theme_file.tmp" ;;
  esac
  mv -T -- "$theme_file.tmp" "$theme_file" || return 1
  expect_poll "the $1 theme ($name) is published" "$name" ipc smoke themeName
}

capture_theme_check() { # MODE ACTUAL
  local want
  want="$(capture_mode_name "$1")" || return 1
  [[ $2 == "$want" ]] || { fail "capture-theme: mode=$1 actual=$2 expected=$want"; return 1; }
}

# Use the current runner's photograph for both products in a baseline
# pair. The theme's own black background remains the default.
# loads: scripts/smoke/fixtures/theme-image.jpg -- the busy capture ground
ground_image() {
  if [[ -z $ground || $ground == dark ]]; then printf '%s\n' "$repo/themes/vgs/backgrounds/black.png"; return; fi
  local image="$sandbox/ground-$ground.png"
  if [[ ! -f $image ]]; then
    case $ground in
      light) "$imagemagick" -size 2560x1600 gradient:'#fbfbfb-#d9dde4' "$image" || return 1 ;;
      busy) "$imagemagick" "$checkout/scripts/smoke/fixtures/theme-image.jpg" -resize '2560x1600!' "$image" || return 1 ;;
    esac
  fi
  printf '%s\n' "$image"
}

# Sample before opening the scene: a modal scrim changes the displayed
# pixel, so its colour cannot identify the desktop behind it.
scene_desktop() { # SCENE MODE
  local sample enabled ground="${ground:-}" image="$repo/themes/vgs/backgrounds/black.png"
  if [[ -n $ground ]]; then image="$(ground_image)" || return 1; fi
  bg_state_names "$image" || return 1
  enabled="$(plugin_enabled vgs.themes)" || return 1
  if [[ -n $ground && $enabled == False ]]; then
    expect "the $1 $2 ground's background owner enables" ok ipc shell setPluginEnabled vgs.themes true
    expect_poll "the $1 $2 ground's background owner is enabled" True plugin_enabled vgs.themes
    enabled="$(plugin_enabled vgs.themes)" || return 1
  fi
  [[ -z $ground || $enabled == True ]] || { fail "the $1 $2 ground has no enabled background owner"; return 1; }
  case $enabled in
    True)
      expect_poll "the $1 $2 desktop image is ready" "$image ready" background_image_on "$main_name"
      if [[ $ground != light && $ground != busy ]]; then
        expect_poll "the $1 $2 desktop draws black" 000000 pixel 100 100
      fi ;;
    False) expect_poll "the $1 $2 desktop has no Themes background" False record_exists vgs.themes ;;
    *) fail "the $1 $2 background owner's enablement is unreadable: $enabled"; return 1 ;;
  esac
  sample="$(pixel 100 100)" || return 1
  [[ $sample =~ ^[0-9a-f]{6}$ && ( $enabled == False || $sample == 000000 || $ground == light || $ground == busy ) ]] ||
    { fail "the $1 $2 desktop sample is $sample"; return 1; }
  printf '%s\t%s\t%s\t100\t100\t%s\n' "$1" "$2" "$capture_source" "$sample" >>"$SHOT_DIR/desktop.tsv"
  printf 'sandbox-shots: desktop scene=%s mode=%s source=%s sample=100,100 rgb=%s\n' "$1" "$2" "$capture_source" "$sample"
}

# The gallery's field in error, scrolled to a third of the way down the
# view and clicked, so the shot shows its focus ring in the error colour.
settings_page() { ipc smoke readInstance "$settings_kind" vgs.settings page; }

# The page's one scroll area as the probe reads it.
settings_scroll() { ipc smoke scrollAreas "$settings_kind" vgs.settings | python3 -c 'import json,sys; a=json.load(sys.stdin); print(json.dumps(a[0]) if len(a) == 1 else "areas=%d" % len(a))'; }

settings_close() {
  expect "the Settings window closes" ok ipc shell hide "$settings_kind" vgs.settings
  expect_poll "the Settings window is gone" 0 settings_count
}

# settings_section HEADING [SCOPE_TYPE SCOPE_TEXT] TYPE TEXT: the page's
# section headed HEADING, through the item TYPE TEXT, inside the first
# shown SCOPE_TYPE that draws SCOPE_TEXT when one is named, in its scroll
# area's content coordinates, as
# `START END HEIGHT`: the heading's top, that item's bottom, and the area's
# height. The bar spans the area, so its top is the area's.
settings_section() {
  local area header last
  area="$(settings_scroll)" && [[ $area == \{* ]] || { echo "area=${area:-unread}"; return 1; }
  header="$(ipc smoke windowGeometry "$settings_kind" vgs.settings SectionHeader "$1")" && [[ $header == \[* ]] || { echo "heading=${header:-unread}"; return 1; }
  if [[ $# -eq 5 ]]; then last="$(ipc smoke scopedWindowGeometry "$settings_kind" vgs.settings "$2" "$3" "$4" "$5")"
  else last="$(ipc smoke windowGeometry "$settings_kind" vgs.settings "$2" "$3")"
  fi
  [[ $last == \[* ]] || { echo "last-line=${last:-unread}"; return 1; }
  python3 -c 'import json,sys
a, h, l = (json.loads(v) for v in sys.argv[1:4])
top, y = a["bar"][1], a["contentY"]
print(int(h[1] - top + y), int(l[1] + l[3] - top + y), int(a["height"]))' "$area" "$header" "$last"
}

# settings_scroll_to Y: the page's scroll area moved to about contentY Y,
# held inside its content, by dragging its bar's thumb as the scrolled
# probe page's shot does: the thumb travels the bar less its own length
# while the content travels its height less the area's.
settings_scroll_to() {
  local area move tx ty
  area="$(settings_scroll)" && [[ $area == \{* ]] || return 1
  move="$(python3 -c 'import json,sys
a, want = json.loads(sys.argv[1]), int(sys.argv[2])
most = a["contentHeight"] - a["height"]
travel = a["bar"][3] - a["thumb"][3]
print(0 if most <= 0 or travel <= 0 else round((max(0, min(want, most)) - a["contentY"]) * travel / most))' "$area" "$1")" || return 1
  [[ $move -ne 0 ]] || return 0
  read -r tx ty < <(at_centre "$settings_surface" "$(python3 -c 'import json,sys; print(json.dumps(json.loads(sys.argv[1])["thumb"]))' "$area")") || return 1
  drag "$tx" "$ty" "$tx" "$((ty + move))"
}

# Whether every status row of plugin ID's page is reported.
page_reported() { # ID
  ipc smoke readInstance "$settings_kind" vgs.settings plugins | python3 -c 'import json,sys; r=[p for p in json.load(sys.stdin) if p["id"] == sys.argv[1]]; print(len(r) == 1 and len(r[0]["status"]) > 0 and all(s["report"] == "reported" for s in r[0]["status"]))' "$1"
}

# `ready` once the Jarvis service's first child has answered hello, as the
# probe reads it (jarvisProcess in scripts/smoke/Probe.qml); a restart
# never counts.
jarvis_started() { ipc smoke jarvisProcess | py_reply 'import json,sys; d=json.load(sys.stdin); print("ready" if d["retries"] == 0 and d["lifetime"]["kind"] == "ready" else "retries=%d kind=%s" % (d["retries"], d["lifetime"]["kind"]))'; }

# Whether the Jarvis page's Status rows draw its readiness row as ready.
jarvis_page_ready() {
  local label ready="Ready. The microphone is off"
  ! tree_has shell/plugins/vgs.jarvis/Service.qml "Jarvis is ready; microphone is off" || ready="Jarvis is ready; microphone is off"
  label="$(jarvis_status_label daemon)" || return 1
  ipc smoke itemTexts "$settings_kind" vgs.settings StatusRow | py_reply 'import json,sys; print(any(sys.argv[1] in r and sys.argv[2] in r for r in json.load(sys.stdin)))' "$label" "$ready"
}

jarvis_setup_requirements() {
  local commands command
  jarvis_shot_requirement_standins=()
  commands="$(python3 - "$repo/shell/plugins/vgs.jarvis/manifest.json" <<'PY'
import json,sys
with open(sys.argv[1]) as source:
    manifest=json.load(source)
for row in manifest["requirements"]:
    if not row.get("optional", False) and "command" in row:
        print(row["command"])
PY
)" || return 1
  while IFS= read -r command; do
    [[ $(shell_resolves "$command") == none ]] || continue
    printf '#!/bin/sh\nexit 99\n' >"$shim/$command"
    chmod 755 "$shim/$command"
    jarvis_shot_requirement_standins+=("$command")
  done <<<"$commands"
}

jarvis_restore_requirements() {
  local command
  for command in "${jarvis_shot_requirement_standins[@]}"; do
    rm -f -- "${shim:?}/$command"
  done
  rescan "the Jarvis console requirement stand-ins are removed"
}

jarvis_notice_close() {
  jarvis_setup_requirements || { fail "the Jarvis requirement stand-ins are not written"; return 1; }
  rescan "the scan that finds Jarvis's required commands"
  expect_poll "the scan that finds Jarvis's required commands closes its notice" 0 layer_count vgs:notice
  jarvis_restore_requirements
}

# Record the manager's state, not credentials. Stored secrets never enter
# manager rows; this is the same state the page uses to draw its fields.
page_state_record() { # IMAGE MODE ID
  local state theme
  theme="$(ipc smoke themeName)" || { fail "the $3 page theme is unreadable"; return 1; }
  capture_theme_check "$2" "$theme" || return 1
  state="$(ipc smoke readInstance "$settings_kind" vgs.settings plugins | py_reply 'import json,sys
rows=json.load(sys.stdin)
row=next((r for r in rows if r.get("id")==sys.argv[1]),None) if isinstance(rows,list) else None
keys=("enabled","kinds","settings","settingChoices","status","requirements","errors")
print("absent" if row is None or not all(k in row for k in keys) else json.dumps({k:row[k] for k in keys},sort_keys=True,separators=(",",":")))' "$3")" || { fail "the $3 page state is unreadable"; return 1; }
  [[ $state == \{* ]] || { fail "the $3 page state is $state"; return 1; }
  printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$1" "$2" "$capture_source" "$theme" "$3" "$state" >>"$SHOT_DIR/page-states.tsv"
}

# plugin_page_shots MODE ID [NAME [TAB]]: every screen of plugin ID's page.
# A requested Setup tab that is absent leaves Settings visible, so the
# captured strip proves that the plugin has no Setup tab.
plugin_page_shots() {
  local id="$2" name="${3:-plugin-pages-$1-$2}" requested="${4:-settings}" shown=Settings tabs image suffix=1 at cy ch h y=0
  expect "the window opens the $id page for screenshots" ok ipc smoke invokeInstance "$settings_kind" vgs.settings openPlugin "$id"
  expect_poll "the $id page is shown for screenshots" "\"$id\"" settings_page
  case "$requested" in
    setup)
      tabs="$(ipc smoke itemValues "$settings_kind" vgs.settings TabPages model | py_reply 'import json,sys; rows=json.load(sys.stdin); print("unreadable" if len(rows)!=1 or not isinstance(rows[0].get("model"),list) else "setup" if "Setup" in rows[0]["model"] else "absent")')" || { fail "the $id tab strip is unreadable"; return; }
      [[ $tabs != unreadable ]] || { fail "the $id tab strip is unreadable"; return; }
      if [[ $tabs == setup ]]; then settings_setup || return 1; shown=Setup; fi ;;
    details) page_details; shown=Details ;;
    settings) ;;
    *) fail "the requested tab is unknown: $requested"; return ;;
  esac
  if [[ $shown == Settings ]]; then
    settings_tab_click Settings || { fail "the click on the $id Settings tab failed"; return; }
    expect_poll "the $id Settings tab is shown for screenshots" Settings settings_tab_text
  fi
  at="$(ipc smoke scrollTo "$settings_kind" vgs.settings 0)" || at=""
  if [[ $at != "["* ]]; then
    fail "the $id page did not scroll to its top: ${at:-no reply}"
    return
  fi
  while :; do
    read -r cy ch h < <(python3 -c 'import json,sys; print(*(int(v) for v in json.loads(sys.argv[1])))' "$at")
    image="$name"
    (( suffix == 1 )) || image="$name-$suffix"
    take "$image"
    page_state_record "$image" "$1" "$id"
    printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$image" "$1" "$capture_source" "$id" "$requested" "$shown" "$cy" >>"$SHOT_DIR/pages.tsv"
    (( cy + h < ch )) || break
    y=$(( cy + h - 40 ))
    suffix=$(( suffix + 1 ))
    at="$(ipc smoke scrollTo "$settings_kind" vgs.settings "$y")" || at=""
    if [[ $at != "["* ]]; then
      fail "the $id page did not scroll to page $suffix: ${at:-no reply}"
      break
    fi
  done
}

info_entry() { # ID KEY
  python3 - "$tree/shell/plugins/$1/manifest.json" "$2" <<'PYINFO'
import json, sys
manifest = json.load(open(sys.argv[1]))
key = sys.argv[2]
for section in ("schema", "status"):
    entry = manifest.get(section, {}).get(key, {})
    if "info" not in entry:
        continue
    print("\t".join((section, entry["label"], entry["info"])))
    break
else:
    sys.exit("sandbox-shots: refused: info=%s reason=info-missing" % key)
PYINFO
}

info_close_click() {
  local rect x y
  rect="$(ipc smoke popupItemGeometry window vgs.settings Dialog "$1" Button Close)" || return 1
  [[ $rect == \[* ]] || { echo "info_close_click: no Close button in dialog $1: $rect" >&2; return 1; }
  read -r x y < <(at_centre vgs:dialog "$rect") || return 1
  click "$x" "$y"
}

# sandbox_vgshell ARGS...: bin/vgshell in the sandbox on the PATH every sandbox
# shell starts with, so the runner meets the commands the shell meets. The
# host's PATH can hold the browser-policy writer the run hides from every
# shell (shell_hidden_commands); the CLI would then judge the chromium
# target the settings scene ships set up and run its reload hook, which
# the theme judge refuses under the test-run marker, failing the apply.
sandbox_vgshell() { "${shell_env[@]}" PATH="$shell_start_path" "$repo/bin/vgshell" "$@"; }

# themes_restore MODE LABEL: vgs applied, which draws Black, then the mode's
# theme, after a scene applied another package.
themes_restore() {
  sandbox_vgshell theme apply vgs >/dev/null || fail "vgs applies after $2"
  expect_poll "Black is drawn after $2" 1 layer_count vgs:background
  set_mode "$1"
}

# browser_card_right: the centre of the card right of the selected one on
# a browser's rail, the selected card being the largest, as `X Y`.
browser_card_right() {
  ipc smoke descendantGeometry overlay vgs.themes | py_reply 'import json,sys
cards = [r["box"] for r in json.load(sys.stdin) if r["type"] == "AngledCard" and r["box"][2] > 0 and r["box"][3] > 0]
selected = max(cards, key=lambda b: b[2] * b[3]) if cards else None
right = [b for b in cards if selected is not None and b[0] > selected[0]]
b = min(right, key=lambda b: b[0]) if right else None
print("none" if b is None else "%d %d" % (b[0] + b[2] / 2, b[1] + b[3] / 2))'
}

rail_card_hovered() { ipc smoke itemValues overlay vgs.themes AngledCard hovered | py_reply 'import json,sys; print(any(v["hovered"] is True for v in json.load(sys.stdin)))'; }

# hover_card LABEL: the pointer on that card, held until a card reports it
# twice in a row. A tree whose cards draw no hover takes the shot once the
# pointer is there.
hover_card() {
  local at x y i held=0
  at="$(browser_card_right)" && [[ $at != none ]] || { fail "$1: no card right of the selected one"; return 1; }
  read -r x y <<<"$at"
  if ! "$card_hover_state"; then
    hover "$x" "$y" || { fail "$1: the hover failed"; return 1; }
    ok "$1 (the tree's cards draw no hover)"; return 0
  fi
  for i in $(seq 1 50); do
    hover "$((x + i % 2))" "$y" || { fail "$1: the hover failed"; return 1; }
    if [[ $(rail_card_hovered) == True ]]; then held=$((held + 1)); else held=0; fi
    if (( held >= 2 )); then ok "$1"; return 0; fi
    sleep 0.1
  done
  fail "$1: no card reported the pointer"
  return 1
}

settings_open_plugin_page() { # ID
  expect "the window opens the $1 page" ok ipc smoke invokeInstance "$settings_kind" vgs.settings openPlugin "$1"
  expect_poll "the $1 page is shown" "\"$1\"" settings_page
}

notify() { # APP SUMMARY BODY ACTIONS HINTS: prints the id
  "${shell_env[@]}" gdbus call --session --dest org.freedesktop.Notifications --object-path /org/freedesktop/Notifications \
    --method org.freedesktop.Notifications.Notify "$1" 0 "" "$2" "$3" "$4" "$5" 30000 | python3 -c 'import re,sys; print(re.search(r"uint32 (\d+)", sys.stdin.read()).group(1))'
}

notes() { ipc vgs.notifications invoke "$1" "${2:-}"; }

card_hovered() { ipc smoke layerItems vgs.notifications NotificationCard summary,hovered | py_reply 'import json,sys; print(any(v["hovered"] for s, r, v in json.load(sys.stdin) if v["summary"] == sys.argv[1]))' "$1"; }

card_centre() { ipc smoke layerItems vgs.notifications NotificationCard summary | python3 -c 'import json,sys; y0=int(sys.argv[2])
for screen, (x, y, w, h), v in json.load(sys.stdin):
    if v["summary"] == sys.argv[1]: print(x + w // 2, y0 + y + h // 2); break' "$1" "$bar_reserved"; }

on_screen() { notes status | python3 -c 'import json,sys; print(json.load(sys.stdin)["onScreen"])'; }

# nl_q TEXT: TEXT as a GVariant string, so gdbus never reads it as
# another type.
nl_q() { python3 -c 'import json,sys; print(json.dumps(sys.argv[1], ensure_ascii=False))' "$1"; }

nl_send() { # APP SUMMARY BODY ACTIONS HINTS
  notify "$(nl_q "$1")" "$(nl_q "$2")" "$(nl_q "$3")" "$4" "$5" >/dev/null || fail "notification-limits: \"$2\" could not be sent"
}

# The box around every card on screen, on the output: the stack's layer
# starts under the bar, as card_centre reads it.
nl_stack_box() { # [SUMMARY]
  ipc smoke layerItems vgs.notifications NotificationCard summary | py_reply 'import json,sys
boxes = [b for _, b, v in json.load(sys.stdin) if b[2] > 0 and b[3] > 0 and (not sys.argv[2] or v["summary"] == sys.argv[2])]
top = int(sys.argv[1])
if not boxes: print("absent"); sys.exit()
x0, y0 = min(b[0] for b in boxes), min(b[1] for b in boxes)
x1, y1 = max(b[0] + b[2] for b in boxes), max(b[1] + b[3] for b in boxes)
print(json.dumps([x0, top + y0, x1 - x0, y1 - y0]))' "$bar_reserved" "${1:-}"
}

# nl_settled CMD...: `same` when two readings of CMD a frame or more apart
# agree, else `moving`.
nl_settled() {
  local first second
  first="$("$@")" || return 1
  sleep 0.1
  second="$("$@")" || return 1
  [[ -n $first && $first != absent && $first == "$second" ]] && echo same || echo moving
}

# nl_hover_shot NAME SUMMARY: the pointer on that toast, its buttons shown
# once its lift and their fade, both look.motion.duration.short4 from the
# same hover, have ended.
nl_hover_shot() {
  local at box
  at="$(card_centre "$2")" || at=""
  [[ $at =~ ^[0-9]+\ [0-9]+$ ]] || { fail "$1: the toast \"$2\" has no card"; return; }
  # shellcheck disable=SC2086
  hover $at || { fail "$1: the hover over \"$2\" failed"; return; }
  expect_poll "$1: the toast reports the pointer" True card_hovered "$2"
  expect_poll "$1: the hovered cards hold still" same nl_settled nl_stack_box
  box="$(nl_stack_box)" || box=unreadable
  take_posed "$1"
  record_item "$1" "$box"
  park_pointer
}

# Scroll through the bar's own buttons before using a widget's geometry:
# clipped widgets keep their boxes, but take no pointer input there.
bar_widget_reveal() { # ID
  local action x y box rect previous=""
  smoke_poll_tries 200 1
  for _ in $(seq 1 "$smoke_poll_n"); do
    box="$(ipc smoke instanceGeometry "$(bar_key)" "$1")" || return 1
    if [[ $box == \[* && $box == "$previous" ]]; then
      action="$(ipc smoke barParticipationGeometry "$(bar_key)" | py_reply 'import json,sys
data=json.load(sys.stdin)
for section in data["sections"]:
    for widget in section["drop"]["widgets"]:
        if widget["locator"]["id"] != sys.argv[1]: continue
        shown=section["drop"].get("shown")
        x, width=widget["x"], widget["width"]
        side=section["section"]
        if shown is not None and x < shown["x"] - 0.5: print("bar-zone-" + side + "-start")
        elif shown is not None and x + width > shown["x"] + shown["width"] + 0.5: print("bar-zone-" + side + "-end")
        else: print("ready")
        sys.exit()
print("absent")' "$1")" || return 1
      case $action in
        ready) return 0 ;;
        bar-zone-*-start|bar-zone-*-end)
          # The bar is a mount, not a passive Layers entry.
          rect="$(ipc smoke descendantGeometry "$(bar_key)" vgs.bar | py_reply 'import json,sys
rows=json.load(sys.stdin)
print(json.dumps(next((r["box"] for r in rows if r["name"] == sys.argv[1] and r["visible"]), None)))' "$action")" || return 1
          [[ $rect == \[* ]] || return 1
          read -r x y <<<"$(centre_of "$rect")" || return 1
          hover "$((x + 1))" "$y" || return 1
          if [[ $(ipc smoke readMatchingDescendant "$(bar_key)" vgs.bar BarItem objectName "$action" hovered) != true ]]; then
            sleep 0.2
            continue
          fi
          click "$x" "$y" || return 1
          box="" ;;
        *) return 1 ;;
      esac
    fi
    previous="$box"
    sleep 0.2
  done
  return 1
}

# hover_widget LABEL ID [BOX_READER]: the pointer on the centre of bar
# widget ID, or of the box BOX_READER ID prints once the widget is
# revealed, arriving by two motions.
widget_box() { ipc smoke instanceGeometry "$(bar_key)" "$1"; }

hover_widget() {
  local at x y
  bar_widget_reveal "$2" || { fail "$1: widget $2 could not be revealed"; return 1; }
  at="$(centre_of "$("${3:-widget_box}" "$2")")" || at=none
  if [[ $at == none ]]; then fail "$1: widget $2 has no box"; return 1; fi
  read -r x y <<<"$at"
  if ! hover "$((x - 6))" "$y" || ! hover "$x" "$y"; then fail "$1: the hover failed"; return 1; fi
}

tooltip_opened() { ipc smoke readDescendant "$(bar_key)" "$1" Tooltip opened; }

# warden_put NAME AGE [KIND]: status-NAME.json with its time and every
# event's set AGE seconds before now, and every event's kind set to KIND
# when given, replaced into place by rename; prints the time.
warden_put() {
  python3 - "$warden_fixtures/status-$1.json" "$warden_dir" "$2" "${3:-}" <<'PY'
import json, os, sys, time
source, target, age, kind = sys.argv[1], sys.argv[2], int(sys.argv[3]), sys.argv[4]
doc = json.load(open(source))
moment = int(time.time()) - age
doc["time"] = moment
for event in doc["events"]:
    event["time"] = moment
    if kind:
        event["kind"] = kind
tmp = os.path.join(target, "status.tmp.%d" % os.getpid())
with open(tmp, "w") as out:
    json.dump(doc, out)
os.replace(tmp, os.path.join(target, "status.json"))
print(moment)
PY
}

warden_detail_state() { ipc vgs.agent-warden invoke status '' | py_reply 'import json,sys; d=json.load(sys.stdin).get("detail"); print(d["state"] if d else "unpublished")'; }

# warden_status NAME STATE: the warden's status-NAME.json written fresh,
# read back as STATE, so a surface never shows the status gone stale.
warden_status() {
  warden_put "$1" 0 >/dev/null || fail "writing the warden's $1 status failed"
  expect_poll "the warden reads its $1 status as $2" "$2" warden_detail_state
}

# The Agent Warden panel opened from its shield over a calm status and then
# a problem one, and the Updates window opened from its widget over the
# planted snapshot, with its System row expanded and then the pointer on
# a row. Nothing presses Refresh, so no check runs.
warden_panel_texts() { ipc smoke itemTexts panel vgs.agent-warden Panel; }

# The summary's cause title, which a tree from before vsys's status items
# draws in one line with its programs and a later tree as a row's title;
# under the quiet summary, the line that says vsys found nothing.
warden_panel_lines() {
  local line="$shots_vsys_title"
  [[ $warden_shot_vsys == memory ]] || line="vsys found no problems on this computer."
  warden_panel_texts | py_reply 'import json,sys; print(any(sys.argv[1] in t for t in json.load(sys.stdin)[0]))' "$line"
}

updates_window() {
  ipc_visibility open closed smoke readInstance window vgs.updates rows
}

updates_pending() { ipc vgs.updates invoke status '' | py_reply 'import json,sys; print(json.load(sys.stdin).get("pending"))'; }

updates_checking() { ipc vgs.updates invoke status '' | py_reply 'import json,sys; print(json.load(sys.stdin).get("checking"))'; }

shots_reboot_action() { ipc vgs.updates invoke status '' | py_reply 'import json,sys; v=json.load(sys.stdin).get("rebootNotice"); print(v.get("action", "unavailable") if isinstance(v,dict) else "unavailable")'; }

# updates_snapshot_plant: the updates snapshot fixture as the service's
# status cache, checked now, so the service runs no check while it is
# younger than the interval.
updates_snapshot_plant() {
  mkdir -p -- "$home/.local/state/vgshell/updates"
  python3 - "$checkout/scripts/smoke/fixtures/updates-status.json" "$home/.local/state/vgshell/updates/status.json" <<'PY' || fail "planting the updates snapshot failed"
import json, sys, time
doc = json.load(open(sys.argv[1]))
now = int(time.time() * 1000)
doc["checkedAt"] = now
for source in doc["sources"]:
    source["checkedAt"] = now
json.dump(doc, open(sys.argv[2], "w"))
PY
}

# Capture's enablement and placement, `ENABLED PLACED` as listPlugins
# reads them, or `absent`.
capture_shot_state() { ipc shell listPlugins | py_reply 'import json,sys; r=[p for p in json.load(sys.stdin)["plugins"] if p["id"]=="vgs.capture"]; print(*([r[0]["enabled"], r[0]["placed"]] if r else ["absent"]))'; }

capture_shot_known() { [[ $1 == "True True" || $1 == "True False" || $1 == "False True" || $1 == "False False" ]]; }

# capture_shot_set LABEL VERB ID VALUE: setPlugin<VERB> must answer ok;
# any other answer, a refusal among them, is LABEL's one failure and
# returns 1 so the scene ends before its next shot.
capture_shot_set() { # LABEL VERB ID VALUE
  local before="$failures"
  expect "$1" ok ipc shell "setPlugin$2" "$3" "$4"
  [[ $failures == "$before" ]]
}

# capture_shot_return FOUND: Capture back to FOUND, as capture_shot_state
# read it when the scene started. The core refuses to place or unplace a
# disabled widget (PluginLogic.placedRefusal), and enabling an unplaced
# one places it (PluginLogic.withEnabled), so placement is set while
# Capture is enabled and an off Capture is turned off last.
capture_shot_return() { # FOUND
  local enabled="${1% *}" placed="${1#* }" now
  now="$(capture_shot_state)" || { fail "Capture's state is unreadable at its scene's end: $now"; return; }
  [[ $now != "$1" ]] || return 0
  if [[ ${now% *} == False ]]; then
    capture_shot_set "Capture enables to return to its found state" Enabled vgs.capture true || return 0
    expect_poll "Capture is built to return to its found state" True record_exists vgs.capture
  fi
  expect "Capture's widget returns to its found placement" ok ipc shell setPluginPlaced vgs.capture "${placed,,}"
  if [[ $enabled == False ]]; then
    expect "Capture returns to off" ok ipc shell setPluginEnabled vgs.capture false
    expect_poll "Capture's workers end as it returns to off" False record_exists vgs.capture
  fi
  expect_poll "Capture reads as its scene found it" "$1" capture_shot_state
}

# AI Usage's dropdown from its widget, at rest, then scrolled halfway down
# its body, where both dividers show.
usage_shot_rows() { ipc smoke readInstance panel vgs.ai-usage rows | py_reply 'import json,sys; r=json.load(sys.stdin); print(isinstance(r,list) and len(r) >= 3)'; }

# The open panel's reset calendar: whether every day it lists holds an
# account, and a click on its button, which draws no text and is found by
# its label.
usage_shot_calendar() { ipc smoke readInstance panel vgs.ai-usage calendar | py_reply 'import json,sys; d=json.load(sys.stdin); print(isinstance(d,list) and len(d) > 0 and all(len(day["accounts"]) > 0 for day in d))'; }

usage_shot_calendar_click() {
  local at x y
  at="$(centre_of "$(ipc smoke labelledGeometry panel vgs.ai-usage IconButton "$usage_calendar_label")")" && [[ $at != none ]] || return 1
  read -r x y <<<"$at"
  hover "$((x + 1))" "$y" && click "$x" "$y"
}

# AI Usage's Hidden accounts set to IDS, a JSON list of account ids.
usage_shot_hidden() { # IDS
  python3 - "$home/.config/vgshell/shell.json" "$1" <<'PY2' || return 1
import json, os, sys
path, ids = sys.argv[1:]
config = json.load(open(path))
rows = config.setdefault("plugins", [])
row = next((r for r in rows if r["id"] == "vgs.ai-usage"), None)
if row is None:
    row = {"id": "vgs.ai-usage"}
    rows.append(row)
row["hidden"] = [{"name": str(n + 1), "account": i} for n, i in enumerate(json.loads(ids))]
with open(path + ".tmp", "w") as out:
    json.dump(config, out)
os.replace(path + ".tmp", path)
PY2
  expect "AI Usage's hidden accounts reload" ok ipc shell reloadConfig
}

usage_shot_close() { # LABEL
  expect "AI Usage's panel $1 hides" ok ipc shell hide panel vgs.ai-usage
  expect_poll "AI Usage's panel $1 is gone" absent ipc smoke readInstance panel vgs.ai-usage rows
}

# jarvis_scripted_restore BEFORE_BACKEND BEFORE_ENGINE: the sandbox
# copies of the daemon and the engine scripted.js instruments, put back
# from their saved copies, without the fixture it placed beside them or
# the voice mute a console tour leaves.
jarvis_scripted_restore() {
  local backend="$repo/shell/plugins/vgs.jarvis/backend"
  cp -- "$1" "$backend/jarvisd.js"
  cp -- "$2" "$backend/ChainedEngine.js"
  rm -f -- "${backend:?}/scripted-fixture.js" "$home/.local/state/vgshell/jarvis/voice-mute.json"
}

# One talk with the scripted daemon (scripts/fixtures/jarvis/scripted.js),
# for the scenes that pose Jarvis's states: jarvis-states, jarvis-copy and
# jarvis-pill. A helper that opens a gate writes it in the calling scene's
# `gates` folder, the one it handed scripted.js.
jarvis_capture_state() { # phase|gateReason|approvalDrawn|REGION
  ipc smoke jarvisProcess | py_reply 'import json,sys
d=json.load(sys.stdin)["status"].get("detail")
if d is None: print("pending")
elif sys.argv[1]=="phase": print(d["phase"])
elif sys.argv[1]=="gateReason": print(d["state"]["gate"].get("reason", "none"))
elif sys.argv[1]=="approvalDrawn":
  a=d["state"]["approval"]
  print("drawn" if a["kind"]=="held" and a["shownAt"] is not None else "pending")
else: print(d["state"][sys.argv[1]]["kind"])' "$1"
}
jarvis_capture_look() {
  ipc smoke layerItems vgs.jarvis ParticleOrb active,phase | py_reply 'import json,sys
rows=[r[2] for r in json.load(sys.stdin) if r[2]["active"]]
print(rows[0]["phase"] if len(rows)==1 else "absent")'
}
# `settled` once a drawn Words view has revealed all the reply's words.
jarvis_capture_words() {
  ipc smoke layerItems vgs.jarvis Words settled,visible | py_reply 'import json,sys
rows=[r[2] for r in json.load(sys.stdin) if r[2]["visible"]]
print("none" if not rows else "settled" if all(r["settled"] for r in rows) else "progressing")'
}
jarvis_capture_intent() { # INTENT
  expect "Jarvis receives $1 for its image" "" ipc smoke invokeInstance service vgs.jarvis intent "$1"
}
jarvis_capture_stop() {
  expect "Jarvis stops the posed turn" ok ipc vgs.jarvis invoke stop ''
  expect_poll "Jarvis's posed capture closes" closed jarvis_capture_state capture
  expect_poll "Jarvis's posed turn ends" none jarvis_capture_state turn
  expect_poll "Jarvis's posed playback ends" idle jarvis_capture_state playback
  expect_poll "Jarvis's posed request ends" none jarvis_capture_state approval
}
jarvis_capture_voice() { # on|off: Jarvis's voice mute
  if [[ $(jarvis_capture_state voiceMute) != "$1" ]]; then
    expect "Jarvis's voice mute turns $1" ok ipc vgs.jarvis invoke voice-mute ''
  fi
  expect_poll "Jarvis's voice mute reads $1" "$1" jarvis_capture_state voiceMute
}
jarvis_capture_listen() {
  jarvis_capture_intent talk-down
  expect_poll "the scripted capture opens after presentation" open jarvis_capture_state capture
  expect_poll "the listening orb draws" listening jarvis_capture_look
}
# The scripted ear's final words end the capture and start the turn.
jarvis_capture_commit() {
  : >"$gates/final"
  expect_poll "the heard turn thinks" thinking jarvis_capture_state phase
}
jarvis_capture_say() { # TEXT
  expect "the real typed-turn entry starts thinking" ok ipc vgs.jarvis invoke say "$1"
  expect_poll "the typed turn thinks" thinking jarvis_capture_state phase
}
# The turn's held request, drawn on a presented frame.
jarvis_capture_hold() {
  : >"$gates/approve-action"
  expect_poll "the scripted request is held" held jarvis_capture_state approval
  expect_poll "the real held-request view draws" confirming jarvis_capture_look
  expect_poll "the held-request frame is acknowledged" drawn jarvis_capture_state approvalDrawn
}
# The card's Allow, through the call its button makes
# (Service.confirmApproval with source "button"), so the scene does not
# depend on how the card draws its answers.
jarvis_capture_confirm() {
  local hold
  hold="$(ipc smoke jarvisProcess | py_reply 'import json,sys
a=json.load(sys.stdin)["status"]["detail"]["state"]["approval"]
print(json.dumps({"args": [{"gen": a["gen"], "id": a["id"], "digest": a["digest"]}, "button"]}))')" ||
    { fail "the held request is unreadable"; return 1; }
  # Session refuses an answer within APPROVAL_DRAW_MS (700 ms) of the
  # presented frame that drew the request.
  sleep 1
  expect "the card's Allow answers the held request" "" ipc smoke invokeInstanceArgs service vgs.jarvis confirmApproval "$hold"
  expect_poll "the allowed task runs" acting jarvis_capture_state phase
}
# The running action that hold-tool kept open completes.
jarvis_capture_release() {
  rm -f -- "${gates:?}/hold-tool"
  : >"$gates/tool"
  expect_poll "the task ends" none jarvis_capture_state action
}
jarvis_capture_answer() {
  : >"$gates/brain"
  expect_poll "the scripted reply speaks" speaking jarvis_capture_state phase
  expect_poll "the speaking orb draws" speaking jarvis_capture_look
}
# A fresh daemon: a fault holds until a new talk, and the scripted
# capture holds a lost device, so each place and film starts from a new
# daemon with no gate left from the last.
jarvis_capture_restart() {
  expect "Jarvis stops before the next place" ok ipc shell setPluginEnabled vgs.jarvis false
  expect_poll "the last place's daemon is gone" absent ipc smoke jarvisProcess
  rm -f -- "${gates:?}"/{device-gone,device-lost,device-back,final,brain,played,tool,hold-tool,approve-action,no-answer,screen-task,fail-brain}
  expect "Jarvis starts for the next place" ok ipc shell setPluginEnabled vgs.jarvis true
  expect_poll "the next place's daemon answers" ready jarvis_started
  close_notices
}

# voice_dictates: whether the tree's Voice dictates through the core's
# `dictation` capability, over the daemon the core starts; a tree from
# before it follows voxtype's status stream itself.
voice_dictates() { grep -qF '"dictation"' "$tree/shell/plugins/vgs.voice/manifest.json"; }

voice_stand_ins() {
  printf 'true\n' >"$sandbox/voice-feedback-value"
  {
    printf '#!/usr/bin/env bash\n'
    printf 'voice_installed=%q voice_feedback=%q voice_feedback_sets=%q\n' "$voice_model_installed" "$sandbox/voice-feedback-value" "$sandbox/voice-feedback-sets"
    printf 'voice_feedback_unreadable=%q voice_feedback_refused=%q voice_feedback_dropped=%q\n' "$sandbox/voice-feedback-unreadable" "$sandbox/voice-feedback-refused" "$sandbox/voice-feedback-dropped"
    printf '. %q\n' "$repo/scripts/smoke/fixtures/voxtype/voxtype"
  } >"$shim/voxtype"
  cp -- "$repo/scripts/smoke/fixtures/voxtype/wtype" "$shim/wtype"
  chmod 755 "$shim/voxtype" "$shim/wtype"
}

voice_stand_ins_removed() { rm -f -- "${shim:?}/voxtype" "${shim:?}/wtype" "${voice_model_installed:?}"; }

# voxtype-audio-bridge's stand-in: a status line, then a frame every 50 ms
# until TERM. A tree whose Voice requires the bridge raises its requirement
# notice on an enable without it.
voice_bridge_stand_in() {
  cat >"$shim/voxtype-audio-bridge" <<'EOF'
#!/usr/bin/env bash
printf '{"status":"connected"}\n' || exit
trap 'exit 0' TERM
while :; do printf '{"peak":0.42,"rms":0.18,"vad":1,"ts_ms":0}\n' || exit; sleep 0.05; done
EOF
  chmod 755 "$shim/voxtype-audio-bridge"
}

# voice_enable_notice_closed LABEL: on a tree whose Voice requires voxtype,
# an enable that leaves voxtype or its bridge missing raises Voice's
# requirement notice, read and closed with Not now; a tree from before
# raises none, and closes nothing.
voice_enable_notice_closed() {
  tree_has shell/plugins/vgs.voice/manifest.json '"install": "on-request"' || return 0
  expect_poll "$1 raises Voice's requirement notice" '"vgs.voice"' notice_plugin
  close_notices
}

# The capability's state as Voice reads it: its daemon and what Voice
# shows of its own dictation.
voice_daemon() { ipc smoke readInstance service vgs.voice dictationState | py_reply 'import json,sys; d=json.load(sys.stdin); print(d["daemon"], d["phase"])'; }

# A failed Voice state must not produce an image labelled as that state.
# The scene keeps running so its stand-ins and enablement are restored.
voice_take() { # NAME
  if [[ $failures == "$voice_scene_failures" ]]; then take "$1"; fi
}

# Publish JSON under KEY through the held status provider, its reply.
# qs ipc call strips the brackets of an argument that opens with `[`
# (Probe.qml's invokeInstanceArgs), so a list goes with a leading space,
# which JSON.parse skips.
held_status_set() { # KEY JSON
  local value="$2"
  [[ $value == \[* ]] && value=" $value"
  ipc smoke heldStatusSet "$1" "$value"
}

# The Jarvis page's row actions, the daemon ready over the J09 world as the
# settings scene enables it: the steps on the plugin page, then two
# places of the Details tab whose status lines offer a step, the Browser
# driver line and the AI model section. Each shot puts its anchor `margin`
# px under the scroll area's top through the probe's scrollTo, so the
# pointer never crosses the page and a tree whose rows differ in height
# still draws the anchor at one place.
# jarvis_anchor TYPE TEXT: the top of the first shown TYPE reading TEXT in
# the page's scroll area's content coordinates.
jarvis_anchor() {
  local area box
  area="$(settings_scroll)" && [[ $area == \{* ]] || { echo "area=${area:-unread}"; return 1; }
  box="$(ipc smoke windowGeometry "$settings_kind" vgs.settings "$1" "$2")" && [[ $box == \[* ]] || { echo "anchor=${box:-unread}"; return 1; }
  python3 -c 'import json,sys
a, b = (json.loads(v) for v in sys.argv[1:3])
print(int(b[1] - a["bar"][1] + a["contentY"]))' "$area" "$box"
}

# jarvis_anchor_shot NAME TYPE TEXT [MARGIN]: the page scrolled to MARGIN
# pixels, 12 by default, above TYPE TEXT, taken.
jarvis_anchor_shot() {
  local top margin="${4:-12}"
  if top="$(jarvis_anchor "$2" "$3")"; then
    ipc smoke scrollTo "$settings_kind" vgs.settings "$((top - margin))" >/dev/null || fail "the scroll to the Jarvis page's $3 failed"
    park_pointer
    take "$1"
  else
    fail "the Jarvis page's $3 is unreadable: $top"
  fi
}

# jarvis_label_shot NAME TEXT [MARGIN]: jarvis_anchor_shot at a row's
# label by its displayed words, whichever control draws them: a Label, or
# an InfoButton where the row's entry carries `info`.
jarvis_label_shot() { jarvis_anchor_shot "$1" DisplayedText "$2" "${3:-12}"; }

# The before tree has a permanent Setup section. On Settings, the group
# disappears once the work is done. Frame the named section in that case.
jarvis_attention_shot() { # NAME SECTION_WHEN_READY
  local section=Setup span
  if ! "$has_setup_tab"; then
    span="$(ipc smoke sectionSpan "$settings_kind" vgs.settings "Needs attention")" || {
      fail "the Jarvis attention group could not be read"
      return 1
    }
    case "$span" in
      \[*) section="Needs attention" ;;
      absent) section="$2" ;;
      *) fail "the Jarvis attention group is unreadable: $span"; return 1 ;;
    esac
  fi
  jarvis_anchor_shot "$1" SectionHeader "$section"
}

# A completed Home folder step leaves the group. Its setting and the
# package and instructions readings stay together under Home.
jarvis_home_step_shot() { # NAME
  local drawn
  drawn="$(ipc smoke setupRows "$settings_kind" vgs.settings | py_reply 'import json,sys
print(sum(row["key"] == "setupHome" for row in json.load(sys.stdin)))')" || {
    fail "the Home folder step could not be read"
    return 1
  }
  if [[ $drawn == 1 ]]; then
    jarvis_label_shot "$1" "$(jarvis_status_label setupHome)" 96
  elif [[ $drawn == 0 ]] && ! "$has_setup_tab"; then
    jarvis_anchor_shot "$1" SectionHeader Home
  else
    fail "the Home folder step count is $drawn"
    return 1
  fi
}

# AI model and Voice each draw once while they need attention. A before
# tree keeps both steps, including their chips, after they are done.
jarvis_setup_drawn() {
  local status
  status="$(ipc smoke statusValues vgs.jarvis)" || return 1
  ipc smoke setupRows "$settings_kind" vgs.settings | py_reply 'import json,sys
rows=json.load(sys.stdin)
status=json.loads(sys.argv[1])
def drawn(key):
    found=[row for row in rows if row["key"]==key]
    if sys.argv[2]=="true":
        return len(found)==1 and bool(found[0]["chips"])
    step=status.get(key)
    if not isinstance(step,dict) or "tone" not in step:
        return False
    return len(found)==(0 if step["tone"]=="ok" else 1)
print(all(drawn(key) for key in ("setupModel","setupVoice")))' "$status" "$has_setup_tab"
}

jarvis_select_list_open() { ipc smoke readMatchingDescendant "$settings_kind" vgs.settings Select currentText "$1" listOpen; }

jarvis_voice_page() { # LABEL
  expect "enabling vgs.jarvis $1 is allowed" ok ipc shell setPluginEnabled vgs.jarvis true
  expect_poll "the Jarvis daemon answers hello $1" ready jarvis_started
  for _ in $(seq 1 25); do [[ $(notice_shown) != null ]] && break; sleep 0.2; done
  close_notices
  expect "the Settings window opens $1" ok ipc shell summon "$settings_kind" vgs.settings '{}'
  expect_poll "the Settings window maps $1" 1 settings_count
  expect "the window opens the Jarvis page $1" ok ipc smoke invokeInstance "$settings_kind" vgs.settings openPlugin vgs.jarvis
  expect_poll "the Jarvis page is shown $1" '"vgs.jarvis"' settings_page
  page_setup
  expect_poll "the Jarvis page shows its AI model and Voice steps as needed $1" True jarvis_setup_drawn
}

# The mapped floating terminal's whole hyprctl client entry.
clone_tui_client() { hypr -j clients | py_reply 'import json,sys; c=[c for c in json.load(sys.stdin) if c["class"] == "org.vgs.tui" and c["mapped"]]; print(json.dumps(c[0]) if len(c)==1 else "windows=%d" % len(c))'; }

# clone_box tui|settings: that window's [x, y, w, h] in logical pixels,
# as hyprctl places it, its border outside.
clone_box() {
  if [[ $1 == tui ]]; then
    clone_tui_client | py_reply 'import json,sys; t=sys.stdin.read(); print(json.dumps(json.loads(t)["at"] + json.loads(t)["size"]) if t.startswith("{") else t.strip())'
  else
    window_of Plugins at size | py_reply 'import json,sys; t=sys.stdin.read(); v=json.loads(t) if t.startswith("[") else None; print(json.dumps(v[0] + v[1]) if v else t.strip())'
  fi
}

# clone_record NAME KIND [PAGE_KIND]: shot NAME's crop in items.tsv, the
# box of window KIND, and with PAGE_KIND the box of that window as
# NAME@page.
clone_record() {
  record_item "$1" "$(clone_box "$2")"
  [[ $# -lt 3 ]] || record_item "$1@page" "$(clone_box "$3")"
}

# jarvis_home_setting CONFIG VALUE: the Jarvis home folder setting in the
# user's shell.json, "" for none, delivered by a reload.
jarvis_home_setting() {
  python3 - "$1" "$2" <<'PY' || fail "the Jarvis home folder setting is not written"
import json,os,sys
value=json.load(open(sys.argv[1])) if os.path.exists(sys.argv[1]) else {"version": 2}
row=next((r for r in value.setdefault("plugins",[]) if r["id"]=="vgs.jarvis"),None)
if row is None:
    row={"id":"vgs.jarvis"}; value["plugins"].append(row)
if sys.argv[2]: row["home"]=sys.argv[2]
else: row.pop("home",None)
open(sys.argv[1],"w").write(json.dumps(value))
PY
  expect "the Jarvis home folder setting is delivered" ok ipc shell reloadConfig
}

# The daemon's J09 world gives it a HOME of its own, so a folder the scene
# makes under the sandbox HOME is not the daemon's. jarvis_home_lease_on
# runs the daemon with the sandbox HOME until jarvis_home_lease_off puts the world's lease back. The world
# still owns every child and stand-in.
jarvis_home_lease_on() {
  local lease="$sandbox/jarvis-world/lease.sh"
  cp -- "$lease" "$sandbox/jarvis-home-lease-before" || return 1
  python3 - "$lease" "$home" <<'PYLEASE'
from pathlib import Path
import shlex,sys
Path(sys.argv[1]).write_text('\n'.join(['#!/bin/bash','set -euo pipefail','exec 3<&0',
    'exec bash "$1" "$2" -- bash -c \'export HOME="$1"; shift; exec node "$@" <&3 3<&-\' jarvis-home '+shlex.quote(sys.argv[2])+' "$3" --tree "$4"','']))
PYLEASE
}

jarvis_home_lease_off() {
  cp -- "$sandbox/jarvis-home-lease-before" "$sandbox/jarvis-world/lease.sh"
}

# The label the tree's manifest gives status entry KEY.
jarvis_status_label() { # KEY
  python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["status"][sys.argv[2]]["label"])' "$repo/shell/plugins/vgs.jarvis/manifest.json" "$1"
}

# Whether the Jarvis service has published status entry sessionStart.
jarvis_session_reported() {
  ipc smoke jarvisProcess | py_reply 'import json,sys; v=json.load(sys.stdin)["status"].get("sessionStart"); print("reported" if isinstance(v, dict) and "text" in v else "pending")'
}

# The kind of the daemon's main Jarvis reading the console draws.
jarvis_reach_kind() {
  ipc smoke jarvisProcess | py_reply 'import json,sys; v=json.load(sys.stdin)["status"].get("mainReach"); print(v.get("kind", "pending") if isinstance(v, dict) else "pending")'
}

# The text of status entry KEY of the Jarvis service, or "pending".
jarvis_status_text() { # KEY
  ipc smoke jarvisProcess | py_reply 'import json,sys; v=json.load(sys.stdin)["status"].get(sys.argv[1]); print(v["text"] if isinstance(v, dict) and "text" in v else "pending")' "$1"
}

# Press the button the captured tree draws. The before tree routes its
# action through the manager, including its separate Voice terminal.
voice_setup_press() { # LABEL [BUTTON]
  local key=setup state=needed
  case "${2:-}" in
    Install) state=missing ;;
    "$voice_stop_label") state=elsewhere; key=otherService ;;
  esac
  expect "$1: the Settings window opens" ok ipc shell summon "$settings_kind" vgs.settings '{}'
  expect_poll "$1: the Settings window maps" 1 settings_count
  if ! "$has_setup_tab"; then
    settings_open_plugin_page vgs.voice
    page_setup
    expect_poll "$1: Voice draws the $state state" "$state" voice_setup_state
    settings_press "${2:-Set up}" || { fail "$1: the Voice button could not be pressed"; return 1; }
  elif voice_dictates; then
    shots_baseline_safety expect "$1: the setup step is answered" ok settings_act vgs.voice "$key"
  else
    shots_baseline_safety expect "$1: Set up is answered" ok settings_open_tui vgs.voice setup
  fi
  settings_close
}

# Wait for the requested state, including the absence of Needs attention
# once the new page has no work left.
voice_setup_page() { # LABEL SHOT STATE
  expect "$1: the Settings window opens on Voice's page" ok ipc shell summon "$settings_kind" vgs.settings '{"plugin":"vgs.voice"}'
  expect_poll "$1: the Settings window maps" 1 settings_count
  expect_poll "$1: Voice's page is shown" '"vgs.voice"' settings_page
  if [[ $3 == missing ]] && voice_dictates; then
    expect_poll "$1: Voice publishes setup and otherService without voxtype" '["otherService", "setup"]' voice_setup_status_keys
  fi
  expect_poll "$1: Voice's status is reported" True page_reported vgs.voice
  page_setup
  expect_poll "$1: Voice draws the $3 state" "$3" voice_setup_state
  if [[ $3 == ready ]] && ! "$has_setup_tab"; then
    expect_poll "$1: the ready page has no Needs attention group" absent ipc smoke sectionSpan "$settings_kind" vgs.settings "Needs attention"
  else
    voice_setup_reveal || fail "$1: the setup work could not be scrolled into view"
    expect_poll "$1: the setup work, including its buttons, is in view" in-view voice_setup_in_view
  fi
  park_pointer
  voice_take "$2"
  settings_close
}

voice_setup_status_keys() { ipc smoke readInstance "$settings_kind" vgs.settings plugins | py_reply 'import json,sys; r=[p for p in json.load(sys.stdin) if p["id"] == "vgs.voice"]; print(json.dumps(sorted(s["key"] for s in r[0]["status"])) if len(r) == 1 else "absent")'; }

# The before tree can draw more than one section.
voice_setup_span() {
  local title span spans=() titles=("Needs attention")
  if "$has_setup_tab"; then titles=(Status Setup Requirements); fi
  for title in "${titles[@]}"; do
    span="$(ipc smoke sectionSpan "$settings_kind" vgs.settings "$title")" || return 1
    [[ $span == \[* ]] && spans+=("$span")
  done
  python3 -c 'import json,sys
s = [json.loads(v) for v in sys.argv[1:]]
print(json.dumps([min(v[0] for v in s), max(v[1] for v in s), s[0][2], s[0][3]]) if s else "absent")' "${spans[@]}"
}

# Scroll just enough to show the last button without hiding the heading.
voice_setup_reveal() {
  local span y
  span="$(voice_setup_span)" && [[ $span == \[* ]] || return 1
  y="$(python3 -c 'import json,sys; top, bottom, _, height = json.loads(sys.argv[1]); print(int(min(top, max(0, bottom - height))))' "$span")" || return 1
  ipc smoke scrollTo "$settings_kind" vgs.settings "$y" >/dev/null
}

# `in-view` once the sections lie whole in the page's view,
# else their span.
voice_setup_in_view() { voice_setup_span | py_reply 'import json,sys; t=sys.stdin.read(); s=json.loads(t) if t.startswith("[") else None; print("in-view" if s is not None and s[0] >= s[2] - 0.5 and s[1] <= s[2] + s[3] + 0.5 else t.strip())'; }

# The before tree retains Done steps. The new page shows each missing tool
# or open action, then drops the group once Voice is ready.
voice_setup_state() {
  ipc smoke setupRows "$settings_kind" vgs.settings | py_reply 'import json,sys
rows=json.load(sys.stdin)
def offers(key, action):
    return any(b["text"]==action and b["enabled"] for row in rows if row["key"]==key for b in row["buttons"])
old=sys.argv[1]=="true"
missing=any(row["key"]=="setup" and "Not installed" in row["lines"] for row in rows) if old else all(offers("tool:"+name, "Install") for name in ("voxtype","voxtype-audio-bridge"))
if missing:
    print("missing")
elif offers("otherService", sys.argv[2]):
    print("elsewhere")
elif offers("setup", "Set up"):
    print("needed")
elif old and any(row["key"]=="setup" and any(c[0]=="Done" for c in row["chips"]) for row in rows):
    print("ready")
elif not old and not any(row["kind"] for row in rows):
    print("ready")
else:
    print("pending")' "$has_setup_tab" "$voice_stop_label"
}

# Whether Voice's own setup state offers Set up, as its service holds it.
voice_setup_wanted() { ipc smoke readInstance service vgs.voice setupValue | py_reply 'import json,sys; a=json.load(sys.stdin).get("action"); print("none" if a == "" else a)'; }

# The run id of Set up's last ended run, or `none`.
voice_setup_run() { ipc shell lent | py_reply 'import json,sys; r=json.load(sys.stdin)["tui"]["runs"].get(sys.argv[1]) or {}; e=r.get("ended"); print(e["run"] if e else "none")' "$voice_setup_key"; }

# The code of Set up's ended run once it is another run than BEFORE and no
# run of the key is live, else `pending`.
voice_setup_code() { # BEFORE
  ipc shell lent | py_reply 'import json,sys; r=json.load(sys.stdin)["tui"]["runs"].get(sys.argv[2]) or {}; e=r.get("ended"); print(e["code"] if e and e["run"] != sys.argv[1] and r.get("running") is None else "pending")' "$1" "$voice_setup_key"
}

# The launcher state present, so the press launches: a host without
# xdg-terminal-exec left it missing at the shell's start, and one request
# then answers launcher-missing, launches nothing and probes again, now
# against the stand-in.
capture_terminal_launcher() { ipc shell lent | py_reply 'import json,sys; print(json.load(sys.stdin)["tui"]["launcher"])'; }

capture_terminal_ready() {
  if [[ $(capture_terminal_launcher) == missing ]]; then
    expect "a request before the stand-in's probe answers launcher-missing" "refused: tui=core/doctor reason=launcher-missing" ipc shell openTui core/doctor
  fi
  expect_poll "the launcher state is present for the capture run" present capture_terminal_launcher
}

# The System window as it opens with no System section enabled: the
# sidebar holds the Plugins row alone and the page its empty state. The
# sandbox starts the plugin disabled, so the scene enables it for the shot
# and disables it again. A tree that ships vgs.displays then takes System
# → Displays, system-<mode>-displays, over the device fakes' Pro Display
# XDR, placed on the output by the pane's own choice, and two Studio
# Displays the helper cannot place; the fakes' system tree keeps the
# core's step probe off the host's /sys and /dev. The arrangement shows two
# monitors: the shot's own output and a second nested Wayland output placed
# as the owner's portrait 5K is, left of and above it, which the scene
# removes after the shot. A headless output stays 0x0 in the sandbox
# (scripts/smoke/mode-hold.sh); a nested Wayland output takes the mode.
# A tree that ships vgs.sound then takes its Sound section,
# system-<mode>-sound, over the sandbox's private PipeWire
# (scripts/smoke/devices.sh), with a test stream that plays in the
# sandbox's environment alone, enabled for the shot and disabled again.
# A tree that ships vgs.mouse then takes its Mouse section,
# system-<mode>-mouse, over Hyprland's nested pointer list, enabled for
# the shot and disabled again, and the same section with Pointer speed
# set over the user's own line, system-<mode>-mouse-overridden: the user
# file sets the speed, so the layer applies the option, and a line after
# the VGS loading line of hyprland.lua sets another, as rows/mouse.sh
# plants it, so the row names that value and offers it. Both
# files go back as the take found them. Displays stays enabled through the
# other Hardware shots, so the sidebar shows the group as a user with
# several sections sees it.
system_shown() {
  ipc_visibility shown hidden smoke instanceGeometry window vgs.system
}

displays_listed() { ipc smoke readInstance service vgs.displays values | py_reply 'import json,sys; print(len(json.load(sys.stdin)["displays"]["items"]))'; }

# widget_right_click ID: a right click on the centre of plugin ID's bar
# widget, which opens its menu.
widget_right_click() { # ID
  local box x y
  box="$(ipc smoke instanceGeometry "$(bar_key)" "$1")" || return 1
  [[ $box == \[* ]] || return 1
  read -r x y < <(python3 -c 'import json,sys; x,y,w,h=json.loads(sys.argv[1]); print(int(x+w/2), int(y+h/2))' "$box") || return 1
  hover "$((x - 1))" "$y" && right_click "$x" "$y"
}

sound_lists_player() { ipc smoke itemTexts window vgs.sound FormRow | py_reply 'import json,sys; print(json.dumps(any("Smoke Player" in t for row in json.load(sys.stdin) for t in row)))'; }

printers_cups() { ipc smoke statusValues vgs.printers | py_reply 'import json,sys; v=json.load(sys.stdin).get("printers"); print("unpublished" if v is None else json.dumps(v["cups"]))'; }

# The core's requirement notice, raised by enabling the acme.needs
# fixture, which misses a command it needs; Escape closes it, and the
# fixture is disabled again so the next mode raises it anew.
notice_plugin() { notice_shown | py_reply 'import json,sys; s=json.load(sys.stdin); print(json.dumps(s[0] if s else None))'; }

notice_drawn_key() { ipc smoke noticeDrawn | py_reply 'import json,sys; print(json.dumps(json.load(sys.stdin)[sys.argv[1]]))' "$1"; }

notice_rows_hold() { ipc smoke noticeDrawn | py_reply 'import json,sys; print(str(any(sys.argv[1] in row for row in json.load(sys.stdin)["rows"])).lower())' "$1"; }

# notice_moved_from PLUGIN: `closed` once the shown notice is no longer
# PLUGIN's, JSON-quoted as notice_plugin prints it.
notice_moved_from() { local now; now="$(notice_plugin)" || return 1; if [[ $now != "$1" ]]; then echo closed; else echo "$now"; fi; }

# close_notices: every requirement notice the scene's enabling raised
# closed in queue order. The published queue supplies the count. The notices show one at a
# time; Escape closes the shown one once its layer maps and its dialog
# holds the keyboard, and the next then shows.
close_notices() {
  local shown count i
  count="$(ipc shell lent | py_reply 'import json,sys; n=json.load(sys.stdin)["notices"]; print(len(n["waiting"])+(n["shown"] is not None))')" || { fail "the requirement notice queue is unreadable"; return; }
  [[ $count =~ ^[0-9]+$ ]] || { fail "the requirement notice count is $count"; return; }
  for ((i=0; i<count; i++)); do
    shown="$(notice_plugin)" || shown=unread
    [[ $shown == null ]] && break
    expect_poll "the requirement notice of $shown maps" 1 layer_count vgs:notice
    expect_poll "the requirement notice of $shown holds the keyboard" true ipc smoke noticeFocused
    type_keys -k Escape || fail "sending Escape to the requirement notice of $shown failed"
    expect_poll "Escape closes the requirement notice of $shown" closed notice_moved_from "$shown"
  done
  expect_poll "Escape closed every requirement notice" null notice_shown
  expect_poll "the requirement notice layer is gone" 0 layer_count vgs:notice
}

backend_widget_shots() { # NAME MODE
  park_pointer
  take "$1-$2-bar"
  hover_widget "the pointer rests on the $1 widget" "vgs.$1" || return
  expect_poll "the $1 tooltip opens over its backend fixture" true tooltip_opened "vgs.$1"
  take_posed "$1-$2-tooltip"
  park_pointer
  expect_poll "the $1 tooltip closes" false tooltip_opened "vgs.$1"
}

# The pane and widget shots run over the design's tailnet, whose account
# list is accounts.json, so the account row and its list name one account,
# and with the two devices connected in of the smoke row's inbound.ss,
# from an `ss` stand-in, since the sandbox's own sockets hold no tailnet.
tailscale_shot_prepare() {
  devices_ready tailscale-shot || return 1
  printf '#!/usr/bin/env bash\nexec cat -- %q\n' "$checkout/scripts/fixtures/tailscale/inbound.ss" >"$shim/ss.next" \
    && chmod 755 "$shim/ss.next" && mv -f -- "$shim/ss.next" "$shim/ss" || { fail "the Tailscale shot's ss stand-in could not be written"; return 1; }
  device_reply tailscale 0 "$(<"$repo/scripts/fixtures/tailscale/sheet.json")" status --json
  device_reply tailscale 0 "$(<"$repo/scripts/fixtures/tailscale/accounts.json")" switch --list --json
  device_reply tailscale 0 "$(<"$repo/scripts/fixtures/tailscale/suggest-none.txt")" exit-node suggest
  device_reply tailscale 0 "$(id -un)" get operator
  device_reply systemctl 0 "" is-active --quiet tailscaled.service
  expect "Tailscale enables for its shot" ok ipc shell setPluginEnabled vgs.tailscale true
  tree_rescan "the Tailscale shot reads the running daemon"
}

# The spinner keeps the bar's own foreground while the item's tone, which
# BarItem.foreground reads, can be a warning. A theme colour reads as
# "#aarrggbb" and an item's as its rgba number, which is signed.
tailscale_starting_ink() {
  local spinner asked foreground
  spinner="$(ipc smoke readDescendant "$(bar_key)" vgs.tailscale Spinner color)" || return 1
  asked="$(ipc smoke readDescendant "$(bar_key)" vgs.tailscale BarItem spinnerColor)" || return 1
  foreground="$(ipc smoke themeValue bar.foreground)" || return 1
  python3 -c 'import json,sys
def argb(value):
    color = json.loads(value)
    if isinstance(color, str):
        digits = color.removeprefix("#")
        return int(digits if len(digits) == 8 else "ff" + digits, 16)
    if color["valid"] is not True:
        raise ValueError(value)
    return int(color["rgba"]) & 0xffffffff
try:
    spinner, asked, foreground = map(argb, sys.argv[1:])
    print("matched" if spinner == asked == foreground else f"different spinner=#{spinner:08x} asked=#{asked:08x} foreground=#{foreground:08x}")
except (KeyError, TypeError, ValueError):
    print("unreadable", *sys.argv[1:])' "$spinner" "$asked" "$foreground"
}

tailscale_starting_shot() { # MODE
  local starting
  starting="$(python3 -c 'import json,sys; value=json.load(open(sys.argv[1])); value["BackendState"]="Starting"; print(json.dumps(value))' "$repo/scripts/fixtures/tailscale/running.json")" || { fail "the starting Tailscale fixture is unreadable"; return; }
  device_reply tailscale 0 "$starting" status --json
  expect "Tailscale refreshes over its starting fixture" ok ipc vgs.tailscale invoke refresh ""
  expect_poll "the starting Tailscale widget spins" true ipc smoke readDescendant "$(bar_key)" vgs.tailscale BarItem spinning
  expect "the starting Tailscale spinner uses its bar foreground" matched tailscale_starting_ink
  park_pointer
  take "tailscale-$1-starting-widget"
  device_reply tailscale 0 "$(<"$repo/scripts/fixtures/tailscale/sheet.json")" status --json
  expect "Tailscale restores its running fixture" ok ipc vgs.tailscale invoke refresh ""
  expect_poll "the restored Tailscale widget stops spinning" false ipc smoke readDescendant "$(bar_key)" vgs.tailscale BarItem spinning
}

tailscale_shot_finish() {
  expect "Tailscale disables after its shot" ok ipc shell setPluginEnabled vgs.tailscale false
  device_reply_clear tailscale
  device_reply_clear systemctl
  rm -f -- "${shim:?}/ss"
}

tailscale_shot_end() { ipc smoke revealText window vgs.system Field "$tailscale_poll_label" | py_reply 'import sys; s=sys.stdin.read().strip(); print("scrolled" if s.replace(".", "", 1).isdigit() else s)'; }

tailscale_shot_panel() {
  ipc_visibility shown hidden smoke instanceGeometry panel vgs.tailscale
}

tailscale_shot_read() { ipc smoke readDescendant window vgs.tailscale TailscaleBody tailscale | py_reply 'import json,sys; v=json.load(sys.stdin); print(json.dumps([v["state"], len(v["accounts"])]))'; }

# tailscale-flyout, taken only when named: the Tailscale flyout and bar icon
# in each state the design's sheets draw (VGS-1923 sheet spec sheets 1 to 5
# and the VGS-1937 revision's v2-bar-icons and v2-tailscale-flyout), over
# the design's stand-in tailnet, scripts/fixtures/tailscale/sheet.json, and
# for a search past its ceiling sheet-cities.json, which adds Mullvad's
# further cities. Each shot's live reading goes to tailscale-states.tsv: scene, file and the
# published state, the flyout's view, the item holding the keys and the
# bar icon, read just before the shot. A stand-over of the tailscale
# stand-in answers `status --json` as a daemon that is off while its
# marker exists; the core's steps read through the stand-in linked into the
# fakes' system tree, as scene_tailscale-locked links it.
tailscale_fixture() { printf '%s/scripts/fixtures/tailscale/%s' "$repo" "$1"; }

# tailscale_flyout_published [KEY]: the published [state, text], or KEY of
# the `tailscale` value as JSON.
tailscale_flyout_published() {
  ipc smoke statusValues vgs.tailscale | py_reply 'import json,sys
v = json.load(sys.stdin).get("tailscale")
key = sys.argv[1] if len(sys.argv) > 1 else ""
print("unpublished" if v is None else json.dumps(v[key] if key else [v["state"], v["text"]]))' "$@"
}

tailscale_flyout_setup() { ipc smoke statusValues vgs.tailscale | py_reply 'import json,sys; v=json.load(sys.stdin).get("setup"); print("unpublished" if v is None else v.get("action", "none"))'; }

tailscale_flyout_focus() { ipc smoke activeFocusItem panel vgs.tailscale; }

# tailscale_flyout_tab_to WANT: Tab until the flyout's keys are on WANT, up
# to 20 presses, each waiting up to 1 s for the reading to move.
tailscale_flyout_tab_to() { # WANT
  local at before
  at="$(tailscale_flyout_focus)" || at=unreadable
  for _ in $(seq 1 20); do
    [[ $at == "$1" ]] && return 0
    before="$at"
    type_keys -k Tab || { fail "Tab in the Tailscale flyout failed at $at"; return 1; }
    for _ in $(seq 1 10); do
      at="$(tailscale_flyout_focus)" || at=unreadable
      [[ $at != "$before" ]] && break
      sleep 0.1
    done
  done
  [[ $at == "$1" ]] || { fail "Tab never reached $1 in the Tailscale flyout: at $at"; return 1; }
}

vpn_shot_scanner() {
  mkdir -p -- "$vpn_shot_plugins/lib" "$vpn_shot_plugins/etc" || return
  cp -p -- "$repo/bin/vgshell-scan" "$vpn_shot_scan_kept" || return
  python3 -B "$checkout/scripts/smoke/mutate.py" --vpn-scanner-directories "$sandbox" vpn-shot-plugins || return
  printf '[VPN Connection]\nname=openvpn\nservice=org.freedesktop.NetworkManager.openvpn\nprogram=/usr/lib/nm-openvpn-service\n' \
    >"$vpn_shot_plugins/lib/nm-openvpn-service.name"
}

# vpn_shot_plant: the list, the one detail read of the four profiles in the
# sorted uuid order the service asks for, and Home tunnel's address, from
# the fixtures.
vpn_shot_plant() {
  local fixtures="$repo/scripts/fixtures/vpn" list details uuid argv=() names='Home tunnel|Office VPN|Travel L2TP|Campus AnyConnect'
  list="$(grep -E "^($names):" "$fixtures/list.txt")" || return 1
  device_reply nmcli 0 "$list" -t -f NAME,UUID,TYPE,STATE connection show
  local uuids=("$vpn_shot_home" "$vpn_shot_office" "$vpn_shot_travel" "$vpn_shot_campus")
  for uuid in $(printf '%s\n' "${uuids[@]}" | sort); do argv+=(uuid "$uuid"); done
  details="$(python3 - "$fixtures/details.txt" "${argv[@]}" <<'PY'
import sys
blocks = {}
for block in open(sys.argv[1]).read().strip().split("\n\n"):
    blocks[block.split("\n", 1)[0].split(":", 1)[1]] = block
wanted = sys.argv[3::2]
missing = [uuid for uuid in wanted if uuid not in blocks]
if missing: sys.exit("vpn-shot: details missing " + " ".join(missing))
print("\n\n".join(blocks[uuid] for uuid in wanted))
PY
)" || return 1
  device_reply nmcli 0 "$details" -t -f connection.uuid,vpn.service-type,vpn.data,wireguard.peers connection show "${argv[@]}"
  device_reply nmcli 0 "$(<"$fixtures/address.txt")" -t -f GENERAL.STATE,IP4.ADDRESS connection show uuid "$vpn_shot_home"
}

vpn_shot_read() { ipc smoke readMatchingDescendant "$1" vgs.vpn "$2" objectName "$3" "$4"; } # HOST TYPE NAME PROPERTY

vpn_shot_status() { ipc smoke statusValues vgs.vpn | py_reply 'import json,sys; v=json.load(sys.stdin).get("profiles"); print("unpublished" if v is None else json.dumps(v[sys.argv[1]]))' "$1"; }

# Record the published state beside every section crop, including its end,
# so a sheet's caption reads the state this run actually drew.
vpn_shot_record() { # NAME MODE
  local state
  state="$(ipc smoke statusValues vgs.vpn | py_reply 'import json,sys; print(json.dumps(json.load(sys.stdin),sort_keys=True,separators=(",",":")))')" || { fail "the VPN shot state is unreadable"; return 1; }
  printf '%s\t%s\t%s\t%s\n' "$1" "$2" "$capture_source" "$state" >>"$SHOT_DIR/vpn-states.tsv"
}

backend_locked_shots() { # MODE ID BODY DATA
  local locked_id="$2" locked_body="$3" locked_data="$4" locked_name="${2#vgs.}"
  local locked=false link="$devices_system_root/usr/bin/tailscale"
  tree_has "shell/plugins/$locked_id/Panel.qml" body.unlock && locked=true
  devices_ready backend-locked-shot || return 0
  device_reply nmcli 0 "" -t -f NAME,TYPE,STATE connection show
  device_reply tailscale 0 "$(<"$repo/scripts/fixtures/tailscale/mullvad.json")" status --json
  device_reply tailscale 0 "$(<"$repo/scripts/fixtures/tailscale/accounts.json")" switch --list --json
  device_reply tailscale 0 "$(<"$repo/scripts/fixtures/tailscale/suggest-none.txt")" exit-node suggest
  device_reply tailscale 0 "" get operator
  device_reply systemctl 0 "" is-active --quiet tailscaled.service
  shots_baseline_safety expect "the core's system steps resolve in the fakes' tree for the locked VPN shot" prefixed devices_system_tree
  ln -sfn -- "$shim/tailscale" "$link"
  expect "VPN enables for its locked shot" ok ipc shell setPluginEnabled "$locked_id" true
  expect_poll "VPN's widget is built for its locked shot" True record_exists "$locked_id"
  tree_rescan "a scan probes Tailscale's access step for the locked VPN shot"
  expect_poll "an unset operator offers Allow for the locked VPN shot" allow vpn_locked_setup
  click_centre "$(bar_key)" "$locked_id" || fail "the click on the VPN widget failed for its locked shot"
  expect_poll "the VPN widget opens its locked dropdown" shown vpn_locked_panel
  expect_poll "the locked dropdown reads the running tailnet" '"running"' vpn_locked_state
  take "${locked_name}-locked-$1-flyout"

  if vpn_locked_hover "the pointer rests on the locked header switch" Switch ""; then
    vpn_locked_wait "$locked" "the pointer opens the switch's reason" open vpn_locked_tip
    take_posed "${locked_name}-locked-$1-switch-hover"
  fi

  park_pointer
  if vpn_locked_tab_to '["Switch",""]'; then
    vpn_locked_wait "$locked" "Tab reaches the locked header switch" '["Switch",""]' ipc smoke activeFocusItem panel "$locked_id"
    vpn_locked_wait "$locked" "keyboard focus opens the switch's reason" open vpn_locked_tip
    take_posed "${locked_name}-locked-$1-switch-focus"
    if type_keys -k Tab; then
      vpn_locked_wait "$locked" "Tab reaches the switch's unlock mark" "[\"IconButton\",\"$locked_unlock\"]" ipc smoke activeFocusItem panel "$locked_id"
      take_posed "${locked_name}-locked-$1-mark-focus"
    else
      fail "Tab from the locked header switch failed"
    fi
  fi

  expect "the locked dropdown hides before sign-in" ok ipc shell hide panel "$locked_id"
  device_reply tailscale 0 "$(<"$repo/scripts/fixtures/tailscale/logged-out.json")" status --json
  expect "VPN refreshes over the signed-out stand-in" ok ipc "$locked_id" invoke refresh ""
  expect_poll "VPN publishes the signed-out tailnet" '"signed-out"' vpn_locked_published
  click_centre "$(bar_key)" "$locked_id" || fail "the click on the VPN widget failed for its locked sign-in shot"
  expect_poll "the VPN widget opens its signed-out dropdown" shown vpn_locked_panel
  expect_poll "the locked dropdown reads the signed-out tailnet" '"signed-out"' vpn_locked_state
  if vpn_locked_hover "the pointer rests on the locked Sign in" Button "${locked_name}-sign-in"; then
    vpn_locked_wait "$locked" "the pointer opens Sign in's reason" open vpn_locked_tip
    take_posed "${locked_name}-locked-$1-sign-in-hover"
  fi

  park_pointer
  expect "the signed-out dropdown hides" ok ipc shell hide panel "$locked_id"
  expect "VPN disables after its locked shot" ok ipc shell setPluginEnabled "$locked_id" false
  rm -f -- "$link"
  device_reply_clear tailscale
  device_reply_clear nmcli
  device_reply_clear systemctl
  tree_rescan "a scan finds no Tailscale after the locked VPN shot"
}

vpn_locked_setup() { ipc smoke statusValues "$locked_id" | py_reply 'import json,sys; v=json.load(sys.stdin).get("setup"); print("unpublished" if v is None else v.get("action", "none"))'; }

vpn_locked_published() { ipc smoke statusValues "$locked_id" | py_reply 'import json,sys; v=json.load(sys.stdin).get(sys.argv[1]); print("unpublished" if v is None else json.dumps(v["state"]))' "$locked_data"; }

vpn_locked_state() { ipc smoke readDescendant panel "$locked_id" "$locked_body" "$locked_data" | py_reply 'import json,sys; print(json.dumps(json.load(sys.stdin)["state"]))'; }

vpn_locked_tip() {
  local chrome
  chrome="$(shot_chrome_read)" || return
  [[ $chrome == *tooltip* ]] && echo open || echo closed
}

# vpn_locked_point TYPE NAME: `X Y`, where the pointer rests on the first
# shown TYPE under the VPN flyout whose objectName is NAME, enabled or not:
# itemGeometry finds enabled controls alone, and an older tree disables
# these. A Switch is pointed on its track, the Rectangle child that
# leaves out the unlock mark the switch is wider by; another item on its
# centre. descendantGeometry's boxes are mapToGlobal's, the frame
# itemGeometry hands point_item for a panel item, so they are layout
# positions; `absent` without such an item.
vpn_locked_point() { # TYPE NAME
  ipc smoke descendantGeometry panel "$locked_id" | py_reply '
import json, sys
items, (kind, name) = json.load(sys.stdin), sys.argv[1:]
at = next((i for i, item in enumerate(items) if item["type"] == kind and item.get("name", "") == name and item["visible"]), None)
box = None if at is None else items[at]["box"]
if box is not None and kind == "Switch":
    box = next((item["box"] for item in items if item["parent"] == at and item["type"].endswith("Rectangle")), None)
print("absent" if box is None else "%d %d" % (box[0] + box[2] / 2, box[1] + box[3] / 2))' "$1" "$2"
}

# vpn_locked_hover LABEL TYPE NAME: the pointer on vpn_locked_point's
# point by two motions, without reading a hover state, which a plainly
# disabled control never reports.
vpn_locked_hover() { # LABEL TYPE NAME
  local at x y
  at="$(vpn_locked_point "$2" "$3")" || at=unreadable
  [[ $at =~ ^[0-9]+\ [0-9]+$ ]] || { fail "$1: no shown $2 \"$3\" in the VPN flyout: $at"; return 1; }
  read -r x y <<<"$at"
  if hover "$((x - 6))" "$y" && hover "$x" "$y"; then ok "$1"; else fail "$1: the hover failed"; return 1; fi
}

# vpn_locked_tab_to WANT: Tab, up to 8 presses, until the flyout's focused
# item reads WANT; each press waits up to 1 s for the reading to move, so
# a reading taken before the key landed never adds a press. An older
# tree's disabled switch takes no focus, so this ends at the bound there.
vpn_locked_tab_to() { # WANT
  local at before
  at="$(ipc smoke activeFocusItem panel "$locked_id")" || at=unreadable
  # The locked Tailscale flyout opens on its body and reaches the header
  # switch only after wrapping past its rows and footer: 10 stops.
  for _ in $(seq 1 20); do
    [[ $at == "$1" ]] && return 0
    before="$at"
    type_keys -k Tab || { fail "Tab in the locked VPN dropdown failed"; return 1; }
    for _ in $(seq 1 10); do
      at="$(ipc smoke activeFocusItem panel "$locked_id")" || at=unreadable
      [[ $at != "$before" ]] && break
      sleep 0.1
    done
  done
}

# vpn_locked_wait LOCKED LABEL WANT CMD...: expect_poll on a tree that draws
# the lock; on an older tree, which may never reach WANT, 25 reads 0.2 s
# apart that end at WANT or log the last reading.
vpn_locked_wait() { # LOCKED LABEL WANT CMD...
  local locked="$1" label="$2" want="$3" got=unread
  shift 3
  if "$locked"; then expect_poll "$label" "$want" "$@"; return; fi
  for _ in $(seq 1 25); do
    got="$("$@")" || got=unreadable
    [[ $got == "$want" ]] && return 0
    sleep 0.2
  done
  printf 'sandbox-shots: vpn-locked tree=%s step=%s want=%s read=%s\n' "${rev:-checkout}" "$label" "$want" "$got"
}

vpn_locked_panel() {
  ipc_visibility shown hidden smoke instanceGeometry panel "$locked_id"
}

network_shot_shown() {
  ipc_visibility shown hidden smoke instanceGeometry window vgs.network
}

network_shot_other_reveal() {
  local label
  label="$(ipc smoke readMatchingDescendant window vgs.network Button objectName network-other text |
    py_reply 'import json,sys; value=json.load(sys.stdin); assert isinstance(value,str) and value; print(value)')" || return 1
  ipc smoke revealText window vgs.system Button "$label" |
    py_reply 'import json,sys; assert type(json.load(sys.stdin)) in (int,float)' || return 1
  click_in 'window:System Settings' window vgs.network Button "$label" || return 1
  echo opened
}

network_shot_panel() {
  ipc_visibility shown hidden smoke instanceGeometry panel vgs.network
}

network_shot_names() { ipc smoke readDescendant window vgs.network NetworkBody rows | py_reply 'import json,sys; print(json.dumps([[r["name"],r["security"],r["known"]] for r in json.load(sys.stdin)]))'; }

network_shot_known() { ipc smoke statusValues vgs.network | py_reply 'import json,sys; print(any(r["known"] for r in json.load(sys.stdin)["network"]["wifi"]))'; }

# Source drift is terminal for a shell. Capture one theme per world and
# never accept Restart; the world's existing owner ends the captured shell.
# restart_shot_armed: `armed` once the core's source watcher is ready and
# has seen no change, else its state.
restart_shot_armed() {
  ipc smoke coreWatchState | py_reply 'import json,sys; s=json.load(sys.stdin); print("armed" if s["ready"] and not s["changed"] and s["error"] == "" else json.dumps(s))'
}

restart_shot_owed() {
  ipc shell lent | py_reply 'import json,sys; print(json.dumps(json.load(sys.stdin)["notices"]["restart"]))'
}

lock_core() { ipc shell lent | py_reply 'import json,sys; l=json.load(sys.stdin)["lock"]; print(json.dumps([l["requested"], l["secure"], l["content"]]))'; }

# The googledrive scene stages each state through vgs.google-drive's own
# runner, bin/google-drive, and plants no status: the plugin's
# GoogleDriveLogic.js, run under node, reads the values the service
# published and names the state, which each state's shots wait for.
# scripts/test-google-drive-scene.js holds the scene to that rule.
# cs_code FIELD...: what GoogleDriveLogic.js makes of the published values,
# one word per FIELD: cause, the headline's cause; kind, the last error's
# kind or none; hidden, whether the bar widget hides; paused, whether
# every pair is paused.
cs_code() {
  ipc vgs.google-drive invoke status "" | node -e '
const [lib, logic, textList, ...fields] = process.argv.slice(1);
const text = require("fs").readFileSync(0, "utf8");
let cloud;
try { cloud = JSON.parse(text).cloud; } catch (e) { console.log("unreadable=" + text.trim().slice(0, 80)); process.exit(1); }
if (cloud === undefined || cloud === null) { console.log("unpublished"); process.exit(0); }
const { load } = require(lib);
// A captured tree need not ship bindings its logic never imports.
const modules = { get "qs.Commons 1.0"() { return { TextList: load(textList) }; } };
const L = load(logic, modules), now = Date.now();
const read = { cause: L.headline(cloud, now).cause, kind: cloud.lastError === null ? "none" : cloud.lastError.kind, hidden: L.widgetView(cloud, now).hidden, paused: cloud.paused };
console.log(fields.map(f => String(read[f])).join(" "));' "$tree/bin/lib/qml-library.js" "$tree/shell/plugins/vgs.google-drive/GoogleDriveLogic.js" "$repo/shell/Commons/TextList.js" "$@"
}

# cs_panel_shown: `shown` while the Google Drive popover is up, else
# `hidden`. cs_notes_line: the line the popover's notes fold into, "" with
# none.
cs_panel_shown() {
  ipc_visibility shown hidden smoke instanceGeometry panel vgs.google-drive
}

cs_notes_line() { ipc smoke readInstance panel vgs.google-drive review | python3 -c 'import json,sys; print(json.load(sys.stdin)["notesLine"])'; }

# cs_gone_row MODE STATE: the last note's file taken away from this
# computer and its name clicked, as a file deleted between syncs is, then
# the popover as that click leaves it, and the file back. A tree that
# answers the click on the row keeps the popover open; one that does not
# closes it, so the popover is opened again for the caller to hide.
cs_gone_row() {
  local m="$1" s="$2" file name rect x y n box
  file="$(ipc smoke readInstance panel vgs.google-drive review | python3 -c 'import json,sys; notes=[r for r in json.load(sys.stdin)["notes"] if r["file"] is not None]; print(notes[-1]["file"] if notes else "")')" || file=""
  if [[ -z $file ]]; then fail "googledrive scene: the popover holds no note with a file ($s)"; return; fi
  name="${file##*/}"
  mv -- "$file" "$file.away" || { fail "googledrive scene: $file could not be taken away"; return; }
  rect="$(ipc smoke itemGeometry panel vgs.google-drive LinkText "$name")" || rect=absent
  if [[ $rect == \[* ]]; then
    read -r x y < <(python3 -c 'import json,sys; x,y,w,h=json.loads(sys.argv[1]); print(int(x+w/2), int(y+h/2))' "$rect")
    hover "$((x + 1))" "$y" && click "$x" "$y" || fail "the click on the gone file's name failed ($s)"
    for n in $(seq 1 30); do
      if box="$(cs_panel_shown)" && [[ $box == hidden ]]; then break; fi
      if box="$(ipc smoke readInstance panel vgs.google-drive goneFiles 2>/dev/null)" && [[ $box == \[\"* ]]; then break; fi
      sleep 0.2
    done
    # The row's new line grows the body below the fold the scroll left.
    ipc smoke scrollTo panel vgs.google-drive 1000000 >/dev/null 2>&1 || true
    sleep 0.6
    take "googledrive-$m-$s-popover-gone"
    box="$(ipc smoke instanceGeometry panel vgs.google-drive)" || box=absent
    [[ $box != \[* ]] || record_item "googledrive-$m-$s-popover-gone" "$box"
  else
    fail "the gone file's name is not drawn ($s): $rect"
  fi
  mv -- "$file.away" "$file"
  if ! box="$(cs_panel_shown)"; then
    fail "the Google Drive popover state is unreadable after the gone file ($s)"
  elif [[ $box == hidden ]]; then
    click_centre "$(bar_key)" vgs.google-drive || fail "the click on Google Drive's icon failed after the gone file ($s)"
    expect_poll "the popover opens again after the gone file ($s)" shown cs_panel_shown
  fi
}

# cs_popover MODE STATE: the popover a click on the bar icon opens,
# anchored under it, then, while it holds notes, with them unfolded by a
# click on their line, and at its end when it scrolls then. Each image is
# the popover's box.
cs_popover() {
  local m="$1" s="$2" box notes notes_open rect x y at
  click_centre "$(bar_key)" vgs.google-drive || { fail "the click on Google Drive's icon failed ($s)"; return; }
  expect_poll "the click on the icon opens the Google Drive popover ($s)" shown cs_panel_shown
  summon_drawn panel vgs.google-drive || fail "the Google Drive popover never drew ($s)"
  take "googledrive-$m-$s-popover"
  box="$(ipc smoke instanceGeometry panel vgs.google-drive)" || box=absent
  record_item "googledrive-$m-$s-popover" "$box"
  notes="$(cs_notes_line)" || notes=""
  if [[ -n $notes ]]; then
    rect="$(ipc smoke itemGeometry panel vgs.google-drive "$notes_row" "$notes")" || rect=absent
    if [[ $rect == \[* ]]; then
      read -r x y < <(python3 -c 'import json,sys; x,y,w,h=json.loads(sys.argv[1]); print(int(x+w/2), int(y+h/2))' "$rect")
      hover "$((x + 1))" "$y" && click "$x" "$y" || fail "the click on the notes line failed ($s)"
      expect_poll "the notes line unfolds the notes ($s)" true ipc smoke readInstance panel vgs.google-drive notesOpen
      if notes_open="$(ipc smoke readInstance panel vgs.google-drive notesOpen)" && [[ $notes_open == true ]]; then
        take "googledrive-$m-$s-popover-notes"
        box="$(ipc smoke instanceGeometry panel vgs.google-drive)" || box=absent
        record_item "googledrive-$m-$s-popover-notes" "$box"
        # The probe's reply is [contentY, contentHeight, height].
        at="$(ipc smoke scrollTo panel vgs.google-drive 1000000)" || at=""
        if [[ $at != \[* ]]; then
          fail "the Google Drive popover did not scroll ($s): ${at:-no reply}"
        elif [[ $at != \[0,* ]]; then
          take "googledrive-$m-$s-popover-notes-end"
          record_item "googledrive-$m-$s-popover-notes-end" "$box"
        fi
        [[ $s != 8-one-needs ]] || cs_gone_row "$m" "$s"
      fi
    else
      fail "the popover's notes line is not drawn ($s): $rect"
    fi
  fi
  expect "the Google Drive popover hides ($s)" ok ipc shell hide panel vgs.google-drive
  expect_poll "the Google Drive popover is gone ($s)" hidden cs_panel_shown
}

# cs_shots MODE STATE CAUSE [KIND]: once the code reads the published
# values as CAUSE, and the last error as KIND when given, the bar with
# the widget, its tooltip and its popover unless the code hides it, and
# every screen of the Google Drive page, each image named for its tab.
cs_shots() {
  local m="$1" s="$2" want="$3" fields=(cause) hidden box name f tab at
  local guide="Open the step-by-step guide" guide_shown
  if [[ $# -gt 3 ]]; then want+=" $4"; fields+=(kind); fi
  expect "Google Drive reads its record again ($s)" ok ipc vgs.google-drive invoke refresh ""
  expect_poll "Google Drive's code reads the published values as $s" "$want" cs_code "${fields[@]}"
  hidden="$(cs_code hidden)"
  expect_poll "the Google Drive widget is shown as its code decides ($s)" "$([[ $hidden == true ]] && echo false || echo true)" ipc smoke readInstance "$(bar_key)" vgs.google-drive visible
  if [[ $hidden == false ]]; then
    take "googledrive-$m-$s-bar"
    box="$(ipc smoke instanceGeometry "$(bar_key)" vgs.google-drive)" || box=absent
    record_item "googledrive-$m-$s-bar" "$box"
    if hover_widget "the pointer rests on Google Drive's widget ($s)" vgs.google-drive; then
      expect_poll "Google Drive's tooltip opens ($s)" true tooltip_opened vgs.google-drive
      take_posed "googledrive-$m-$s-bar-tooltip"
    fi
    park_pointer
    cs_popover "$m" "$s"
  fi
  expect "the Settings window opens ($s)" ok ipc shell summon "$settings_kind" vgs.settings '{}'
  expect_poll "the Settings window maps ($s)" 1 settings_count
  local tabs=(settings)
  if "$has_setup_tab"; then tabs+=(setup); fi
  for tab in "${tabs[@]}" details; do
    plugin_page_shots "$m" vgs.google-drive "googledrive-$m-$s-page-$tab" "$tab"
    if [[ $tab == settings && $cs_guide_step == True ]]; then
      case "$s" in
        1-first-run|2-no-keys) guide_shown=True ;;
        3-no-pair) guide_shown=False ;;
        *) continue ;;
      esac
      expect_poll "the Google Drive guide callout is visible ($s)" "$guide_shown" cs_guide_shown "$guide"
    fi
  done
  # With keys stored the guide moves to Details on trees that name its
  # step. Earlier trees keep the guide link above the setup work.
  if [[ $s == 3-no-pair ]]; then
    if [[ $cs_guide_step == True ]]; then
      if ! at="$(ipc smoke revealText "$settings_kind" vgs.settings Button "$guide")" || [[ ! $at =~ ^[0-9]+([.][0-9]+)?$ ]]; then
        row_class=operation fail "the Google Drive Details tab did not reveal the guide: ${at:-no reply}"
      fi
      link_hover_shot "googledrive-$m-$s-page-details-hover-guide" "$guide" Button
      link_focus_shot "googledrive-$m-$s-page-details-focus-guide" "$guide" Button
    fi
    page_setup
    tab="${tabs[-1]}"
    at="$(ipc smoke scrollTo "$settings_kind" vgs.settings 0)" && [[ $at == "["* ]] || fail "the Google Drive $tab tab did not scroll to its top: ${at:-no reply}"
    if [[ $cs_guide_step == False ]]; then
      link_hover_shot "googledrive-$m-$s-page-$tab-hover-guide" "$guide"
    fi
    # Needs attention can push the first Replace link below the guide's screen.
    if ! at="$(ipc smoke revealText "$settings_kind" vgs.settings RowAction Replace)" || [[ ! $at =~ ^[0-9]+([.][0-9]+)?$ ]]; then
      row_class=operation fail "the Google Drive $tab tab did not reveal Replace: ${at:-no reply}"
    fi
    link_hover_shot "googledrive-$m-$s-page-$tab-hover-replace" Replace
    if [[ $cs_guide_step == False ]]; then
      link_focus_shot "googledrive-$m-$s-page-$tab-focus-guide" "$guide"
    fi
    link_focus_shot "googledrive-$m-$s-page-$tab-focus-replace" Replace
  fi
  box="$(one_window Plugins)"
  for f in "$SHOT_DIR/googledrive-$m-$s-page"*.png; do
    name="${f##*/}"
    record_item "${name%.png}" "$box"
  done
  settings_close
}

sysmon_shot_placed() { ipc shell listShellConfig | py_reply 'import json,sys; l=json.load(sys.stdin)["bar"]["layout"]; print(" ".join(e["id"] for s in ("left","center","right") for e in l.get(s,[])))'; }

# The bar holds System Monitor alone, placed by the shell's own placement
# write: a bar.layout entry holds an id and no setting
# (ConfigLogic.configError). A disabled plugin's entry draws nothing and its
# removal is refused, so it stays.
sysmon_shot_layout() {
  local placed id reply
  placed="$(sysmon_shot_placed)" || { fail "the bar layout is unreadable"; return; }
  [[ $placed != vgs.sysmon ]] || return 0
  for id in $placed; do
    [[ $id != vgs.sysmon ]] || continue
    reply="$(ipc shell setPluginPlaced "$id" false)" || reply="unanswered"
    [[ $reply == ok || $reply == "refused: placed=$id reason=disabled" ]] || fail "the bar gives up $id for the sysmon shots: got $reply"
  done
  expect "System Monitor is placed" ok ipc shell setPluginPlaced vgs.sysmon true
  expect "System Monitor sits at the right" ok ipc shell movePluginWidget vgs.sysmon right 0
  expect_poll "the sysmon layout settles" true ipc smoke configSettled
  # Every write answers with the judge's verdict on the user file as the
  # shell last read it: a refused layout answers user-config=malformed here.
  expect "the judge accepts the written bar layout" ok ipc shell setPluginEnabled vgs.sysmon true
}

# Each setting goes into the plugin's row through the Settings window's own
# write, the one its fields call.
sysmon_shot_settings() { # MASK CPU_TEMP GPU_TEMP UNIT SWAP
  local expected key value
  sysmon_shot_layout
  expect "Settings opens for the sysmon settings" ok ipc shell summon "$settings_kind" vgs.settings '{}'
  while read -r key value; do
    expect "Settings writes System Monitor's $key" ok ipc smoke invokeInstance "$settings_kind" vgs.settings applySetting "{\"id\":\"vgs.sysmon\",\"key\":\"$key\",\"value\":$value}"
  done < <(python3 -c 'import json,sys;m=int(sys.argv[1])
for k,v in [("showCpu",bool(m&1)),("showMemory",bool(m&2)),("showGpu",bool(m&4)),("cpuTemperature",sys.argv[2]=="true"),("gpuTemperature",sys.argv[3]=="true"),("memoryUnit",sys.argv[4]),("showSwap",sys.argv[5]=="true")]: print(k,json.dumps(v))' "$@")
  settings_close
  expect_poll "the sysmon configuration settles" true ipc smoke configSettled
  expected="$(python3 -c 'import json,sys;m=int(sys.argv[1]);print(json.dumps([bool(m&1),bool(m&2),bool(m&4),sys.argv[2]=="true",sys.argv[3]=="true",sys.argv[4],sys.argv[5]=="true"]))' "$@")" || { fail "the sysmon shot settings are unreadable"; return; }
  expect_poll "the sysmon widget has current toggles" "$expected" sysmon_shot_toggles
  expect "the fixture holds the widget status" held ipc smoke holdStatus "$(bar_key)" vgs.sysmon
}

sysmon_shot_toggles() { ipc smoke readInstance "$(bar_key)" vgs.sysmon settings | py_reply 'import json,sys; s=json.load(sys.stdin);print(json.dumps([s.get("showCpu"),s.get("showMemory"),s.get("showGpu"),s.get("cpuTemperature"),s.get("gpuTemperature"),s.get("memoryUnit"),s.get("showSwap")]))'; }

sysmon_shot_fixture() {
  local readings
  readings="$(cat -- "$checkout/scripts/smoke/fixtures/sysmon/$1.json")" || { fail "the $1 fixture is unreadable"; return; }
  expect "the $1 readings publish" ok ipc smoke heldStatusSet readings "$readings"
}

# terminal_world_style WORLD: the capture theme's gum target rendered under
# WORLD/state/vgshell/theme and a WORLD/kitty.conf in the theme's colours,
# with no theme apply or reload; WORLD/bin, the terminal's own commands,
# made empty. Shared by the scenes that shoot a real TUI in kitty.
terminal_world_style() { # WORLD
  mkdir -p -- "$1/state/vgshell/theme" "$1/bin"
  node - "$repo" "$theme_file" "$1" "$fixture_targets/gum" <<'TERMINALSTYLE'
const fs=require('node:fs'),path=require('node:path');
const [repo,theme,world,dir]=process.argv.slice(2),load=require(path.join(repo,'bin/lib/qml-library.js')).load;
const logic=load(path.join(repo,'shell/Commons/ThemeLogic.js')),tokens=load(path.join(repo,'shell/Commons/Tokens.js')).TOKENS;
const render=require(path.join(repo,'bin/lib/theme-render.js'));
const pkg=logic.accept(tokens,fs.readFileSync(theme,'utf8'));
if(!pkg.ok)throw new Error(logic.refusalLine(pkg));
const terminal=logic.acceptTerminal(fs.readFileSync(path.join(repo,'themes',pkg.name==='vgs'?'vgs':'catalog/'+pkg.name,'terminal.json'),'utf8'));
if(!terminal.ok || terminal.slots===null)throw new Error('the capture theme has no terminal palette');
const judged=render.acceptTarget(logic,'gum',fs.readFileSync(path.join(dir,'target.json'),'utf8'));
if(!judged.ok)throw new Error(render.refusalLine('gum',judged));
const target=judged.target,templates=new Map(target.files.map(file=>[file.template,fs.readFileSync(path.join(dir,file.template),'utf8')]));
const result=render.renderTarget(logic,tokens,target,templates,{values:pkg.values,slots:terminal.slots,curated:new Map(),installed:false});
if(!result.ok)throw new Error(render.refusalLine('gum',result));
for(const file of result.files)fs.writeFileSync(path.join(world,'state/vgshell/theme',file.destination),file.bytes);
const color=key=>'#'+pkg.values.color[key].slice(1,7);
fs.writeFileSync(path.join(world,'kitty.conf'),`background ${color('background')}\nforeground ${color('text')}\nconfirm_os_window_close 0\nshell_integration disabled\nenable_audio_bell no\n`);
TERMINALSTYLE
}

# terminal_world_gum WORLD VERB: WORLD/bin/gum, the real gum that first
# makes WORLD/drawn when it is asked VERB, the question the shot waits for.
terminal_world_gum() { # WORLD VERB
  local gum_bin
  gum_bin="$(command -v gum)" || { fail "terminal_world_gum: gum is missing"; return 1; }
  {
    printf '#!/usr/bin/env bash\nset -euo pipefail\n'
    printf 'marker=%q gum=%q verb=%q\n' "$1/drawn" "$gum_bin" "$2"
    printf '[[ ${1:-} != "$verb" ]] || : >"$marker"\nexec "$gum" "$@"\n'
  } >"$1/bin/gum" && chmod 755 "$1/bin/gum"
}

# terminal_shot WORLD NAME APP_ID TITLE ARGV...: kitty in WORLD's colours,
# with WORLD/bin first on its PATH, of class APP_ID and title TITLE,
# running ARGV, shot as NAME once WORLD/drawn exists and the window maps,
# then closed. A stand-in in WORLD/bin makes WORLD/drawn through
# $TERMINAL_SHOT_READY or the gum terminal_world_gum writes.
terminal_shot() { # WORLD NAME APP_ID TITLE ARGV...
  local world="$1" name="$2" app_id="$3" title="$4" kitty_bin address
  shift 4
  kitty_bin="$(command -v kitty)" || { fail "$name: kitty is missing"; return 1; }
  rm -f -- "${world:?}/drawn"
  spawn_display "$world/$name.log" "${shell_env[@]}" PATH="$world/bin:$shell_start_path" TERM=xterm-256color XDG_STATE_HOME="$world/state" TERMINAL_SHOT_READY="$world/drawn" -- \
    "$kitty_bin" --config "$world/kitty.conf" --class "$app_id" --title "$title" "$@" || return 1
  terminal_shot_ready() {
    [[ -e $world/drawn ]] || { echo waiting; return; }
    hypr -j clients | py_reply 'import json,sys; print("ready" if any(c["class"]==sys.argv[1] and c["mapped"] for c in json.load(sys.stdin)) else "waiting")' "$app_id"
  }
  expect_poll "the $title terminal draws its question" ready terminal_shot_ready
  # The marker is made just before the last write reaches the terminal,
  # and nothing reads kitty's cells back, so the shot waits a second for
  # kitty to draw that write.
  sleep 1
  park_pointer
  take_posed "$name"
  address="$(hypr -j clients | py_reply 'import json,sys; rows=[c for c in json.load(sys.stdin) if c["class"]==sys.argv[1] and c["mapped"]]; print(rows[0]["address"] if len(rows)==1 else "none")' "$app_id")" || return 1
  [[ $address == 0x* ]] || { fail "the $title terminal window is unreadable"; return 1; }
  expect "the $title terminal closes" ok hypr dispatch "hl.dsp.window.close({ window = \"address:$address\" })"
  rm -f -- "${world:?}/drawn"
  expect_poll "the $title terminal is gone" waiting terminal_shot_ready
}

# Idle covers stay off during page captures. A lock or screensaver would
# cover a long page set; no sleep hook should run from its idle state.
lock_row_quiet() {
  python3 - "$home/.config/vgshell/shell.json" "$repo" <<'PY' || fail "writing the quiet idle rows failed"
import json, os, sys
path = sys.argv[1]
config = json.load(open(path))
rows = config.setdefault("plugins", [])
for id, values in (("vgs.lock", {"lockBeforeSleep": False, "idleLockSeconds": 0}), ("vgs.screensaver", {"idleEnabled": False})):
    if not os.path.isfile(os.path.join(sys.argv[2], "shell/plugins", id, "manifest.json")): continue
    row = next((r for r in rows if r.get("id") == id), None)
    if row is None:
        row = {"id": id}
        rows.append(row)
    row.update(values)
with open(path + ".tmp", "w") as out:
    json.dump(config, out)
os.replace(path + ".tmp", path)
PY
}

# Release the probe through its fixture owner. The product judge decides
# which requested provider conflicts with the fixture's capabilities.
capture_probe_release() {
  local conflicts
  [[ ${#enable_ids[@]} -gt 0 && -f $home/.config/vgshell/plugins/acme.probe/manifest.json ]] || return 0
  conflicts="$("$node_bin" - "$checkout" "$repo" "$home/.config/vgshell/plugins/acme.probe/manifest.json" "${enable_ids[@]}" <<'JS'
const fs = require("node:fs");
const path = require("node:path");
const [checkout, tree, fixture, ...ids] = process.argv.slice(2);
const { load } = require(path.join(checkout, "bin/lib/qml-library.js"));
const logic = load(path.join(tree, "shell/Core/PluginLogic.js"));
const probe = JSON.parse(fs.readFileSync(fixture, "utf8"));
const held = Object.fromEntries(probe.capabilities.map(name => [name, probe.id]));
console.log(ids.filter(id => logic.lendRefusal(held, JSON.parse(fs.readFileSync(path.join(tree, "shell/plugins", id, "manifest.json"), "utf8")), "bundled") !== "").join(","));
JS
  )" || { fail "the requested providers' fixture conflicts are unreadable"; return 1; }
  [[ -n $conflicts ]] || return 0
  expect "the probe releases its capabilities for $conflicts" ok ipc shell setPluginEnabled acme.probe false
  expect_poll "the probe's exclusive providers are gone" False record_exists acme.probe
}

# Apply requested states after every scene fixture has been installed.
# On-demand window and pane hosts own their own first build in the scene.
capture_plugin_states() { # MODE
  local id active_bar live
  active_bar="$(ipc shell listShellConfig | py_reply 'import json,sys; print(json.load(sys.stdin)["bar"]["id"])')" || { fail "the active bar is unreadable"; return 1; }
  for id in "${disable_ids[@]}"; do
    if [[ $id == "$active_bar" ]]; then
      printf 'sandbox-shots: state mode=%s id=%s requested=off reason=active-bar\n' "$1" "$id"
      continue
    fi
    expect "disabling $id for the run is allowed" ok ipc shell setPluginEnabled "$id" false
    expect_poll "$id publishes off for the run" False plugin_enabled "$id"
    expect_poll "$id has no instance for the off run" False record_exists "$id"
  done
  capture_probe_release || return 1
  for id in "${enable_ids[@]}"; do
    if [[ $id == vgs.local-sync ]]; then local_sync_stand_ins "$sandbox/local-sync-enabled" || fail "the Local Sync stand-ins for the run could not be written"; fi
    expect "enabling $id for the run is allowed" ok ipc shell setPluginEnabled "$id" true
    expect_poll "$id publishes on for the run" True plugin_enabled "$id"
    live="$(python3 -c 'import json,sys; kinds=json.load(open(sys.argv[1]))["kinds"]; print(any(k in kinds for k in ("service","bar","background")))' "$repo/shell/plugins/$id/manifest.json")" || { fail "the $id host kinds are unreadable"; return 1; }
    [[ $live != True ]] || expect_poll "$id is built for its live host" True record_exists "$id"
  done
  close_notices
}

# The published inventory supplies actual state for every plugin, including
# required active surfaces not present in a requested state list.
capture_state_record() { # SCENE MODE
  local state theme
  theme="$(ipc smoke themeName)" || { fail "the capture theme is unreadable"; return 1; }
  capture_theme_check "$2" "$theme" || return 1
  state="$(ipc shell listPlugins | py_reply 'import json,sys
rows=json.load(sys.stdin).get("plugins")
enabled,disabled=(set(a.split()) for a in sys.argv[1:])
def state(r):
    value={k:r[k] for k in ("id","enabled","kinds","requirements")}
    value["requested"]="on" if r["id"] in enabled else "off" if r["id"] in disabled else "unchanged"
    value["reason"]="active-bar" if value["requested"]=="off" and r["enabled"] and "bar" in r["kinds"] else ""
    return value
print("absent" if not isinstance(rows,list) or not rows else json.dumps([state(r) for r in rows],sort_keys=True,separators=(",",":")))' "${enable_ids[*]}" "${disable_ids[*]}")" || { fail "the capture plugin state is unreadable"; return 1; }
  [[ $state == \[* ]] || { fail "the capture plugin state is $state"; return 1; }
  printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$1" "$2" "$capture_source" "$theme" "${enable_ids[*]}" "${disable_ids[*]}" "$state" >>"$SHOT_DIR/plugin-states.tsv"
}

# The title of vsys's one summary warning in the warden's panel, in vsys's
# wording since VSY-279.
shots_vsys_title='1 group is near the memory threshold'
# One shot per page of the gallery's scrolling list, a page's height less
# 40 px apart so each page repeats the last lines of the one before, up to
# gallery_pages pages.
gallery_pages=12
jarvis_shot_requirement_standins=()
# The agent warden's runtime dir and vsys's own status fixtures.
warden_dir="$rt_dir/agent-warden"
warden_fixtures="$repo/scripts/smoke/fixtures/agent-warden"
# The stand-in vsys's summary: `memory`, its one memory warning, or
# `quiet`, a summary that finds nothing (warden_shot_vsys_put).
warden_shot_vsys=memory
# voice_stand_ins: the smoke's voxtype stand-in and its wtype
# (scripts/smoke/fixtures/voxtype/) in the shell's stand-in directory, so
# the daemon the core starts for Voice hears no microphone and types
# nothing. Its copy answers the config and info verbs from this run's
# files, as rows/voice.sh's does: dictation sounds read on, and the model
# reads installed once voice_model_installed exists.
voice_model_installed="$sandbox/voice-model-installed"
# The themes panel summoned over the shipped and catalog packages, the
# light catalog package installed and a refused one: its top, the pointer
# on a row, its catalog scrolled into view, a click on the vgs row held
# behind a gate and the partial result the gate lets through. The stand-in
# runner answers every apply with the exit code and result in
# themes_answer only after release. If the gate stays closed for 120 s the
# stand-in fails without a result. Other commands go to the real runner. The core
# keeps the last apply result for the shell's life (ThemeRunner.qml), so
# the scene ends on a second click answered with a quiet result, and the
# next pass opens a panel that draws no line under the vgs row. For the
# scene a dark mode's theme file holds the shipped vgs bytes, so its row
# is current and not modified, as the installed light package's is in
# light. The dark and light passes, narrow ones included, must draw the
# same rows, badges and lines at the top and after the failure, the badge
# aside that marks the mode's own theme: the first of them sets each
# stage's reference.
themes_mismatch="$home/.config/vgshell/themes/mismatch"
# VPN reads the stand-in profiles of scripts/fixtures/vpn/ through the nmcli
# stand-in: Home tunnel connected with its server and address, Office VPN,
# Travel L2TP and Campus AnyConnect off, as the VGS-1937 v2 sheets draw
# them. A failed connect of Travel L2TP leaves it needing its password; a
# held connect of Office VPN shows the bar's spinner, and a later connect
# that NetworkManager answers with its VPN-service-not-found error, then a
# scan that finds the OpenVPN plugin gone, leave Office VPN needing the
# plugin, its switch disabled. The scanner reads the scene's own plugin
# directories (vpn_shot_scanner), so the host's installed plugins decide
# nothing. The bar strip
# shows the connected, the connecting and the warning icon; the flyout and
# the System Settings section show a profile expanded, the remove
# confirmation, the missing plugin and the no-profile state. Travel L2TP's
# switch opens the password prompt: in the flyout empty, with typed text
# and, after a password connect NetworkManager answers with Unknown
# reason, with its retry line; in the section, after a plain connect
# leaves it needing its password again. The section's end and every
# screen of the plugin's Settings page then show Connect automatically
# over two saved Wi-Fi profiles (vpn_shot_auto). Where the tree ships the kill
# switch (vpn_kill_shots), its row shows in each state, at the ends of
# the section and the flyout; a tree without it takes the same frames.
vpn_shot_home=9d76b882-ead1-4c49-8675-7be6431d5f71
vpn_shot_office=95ea5c2d-312f-4a84-8fd1-9ebc0a4a7581
vpn_shot_travel=5b1c0a9e-2f43-4d7a-9a51-0c3e6e1d2b84
# Lab tunnel's uuid, which the shots' profile list leaves out: the block
# holding for a profile no longer listed.
vpn_shot_unlisted=c41d7e02-58b3-4a6f-9e1d-3f2a0b8c7d65
vpn_shot_campus=2e8f4d1a-7c6b-4f3e-8a29-6d5b4c3a2f10
# vpn_shot_scanner: the sandbox copy of the scanner reads the scene's
# plugin directories for NetworkManager's, as rows/vpn.sh's copy does,
# with the OpenVPN plugin's service file in them; the scene keeps the
# copy to put back.
vpn_shot_plugins="$sandbox/vpn-shot-plugins"
vpn_shot_scan_kept="$sandbox/vgshell-scan.vpn-shot-kept"

for scene in "${scene_names[@]}"; do
  if [[ -n ${scene_inputs[$scene]+used} ]]; then scene_hook "$scene" init; fi
done
for scene in "${setups[@]}"; do scene_hook "$scene" setup; done
glass_setup || exit 1

park_pointer
take "00-desktop"

# An inherited trap can see the same subshell failure again in its parent.
# The sandbox marker preserves the first command and source for this run.
# Shell quoting keeps a heredoc in one physical diagnostic line.
set -E
trap 'sandbox_shots_status=$?; if [[ $- == *e* ]]; then if [[ ! -e $sandbox/shots-aborted ]]; then : >"$sandbox/shots-aborted"; printf "sandbox-shots: aborted scene=%s mode=%s command=%q source=%s:%s status=%s\n" "${scene:-setup}" "${mode:-setup}" "$BASH_COMMAND" "${BASH_SOURCE[0]}" "$LINENO" "$sandbox_shots_status" >&2; fi; exit "$sandbox_shots_status"; fi' ERR

shots_scene_complete=false
shots_scene_loop() {
  for mode in "${mode_list[@]}"; do
    if [[ ${#enable_ids[@]} -gt 0 || ${#disable_ids[@]} -gt 0 ]]; then capture_plugin_states "$mode"; fi
    for scene in "${scenes[@]}"; do
      set_mode "$mode" || { fail "the $scene $mode capture theme could not be set"; continue; }
      scene_desktop "$scene" "$mode" || { fail "the $scene $mode desktop could not be set"; continue; }
      capture_state_record "$scene" "$mode" || continue
      shots_scene_run "scene_$scene" "$mode"
    done
  done
  shots_scene_complete=true
}
# Bash drops the whole top-level command on an expansion error such as
# $(( 1.5 )), with no failed command for the ERR trap to see. eval turns
# that drop into status 1, so the trap names the scene and fails the run.
eval shots_scene_loop
# A bad array index can also drop eval without a failure status (VGS-3011).
# Only reaching the end of the loop proves every scene ran.
[[ $shots_scene_complete == true ]] || { printf 'sandbox-shots: incomplete scene=%s mode=%s\n' "$scene" "$mode" >&2; exit 1; }

# No scene may authenticate against the host user: harness.sh's sentinels
# log any call, and a logged one fails the run (rows/auth-sentinel.sh).
if [[ -s $auth_log ]]; then fail "a scene reached an authentication sentinel: $(tr '\n' ';' <"$auth_log")"; else ok "no scene reached an authentication sentinel"; fi
echo "sandbox-shots: dir=$SHOT_DIR shots=$(wc -l <"$SHOT_DIR/shots.tsv" 2>/dev/null || echo 0) failures=$failures"
[[ $failures -eq 0 ]] || exit 1
if [[ $unmeasured -ne 0 || ${#not_measured_rows[@]} -gt 0 ]]; then
  printf 'sandbox-shots: status=not-measured scenes=%s rows=%s\n' "$unmeasured" "$(IFS=,; echo "${not_measured_rows[*]}")"
  exit 77
fi
if [[ $baseline_side == before ]]; then
  shots_baseline_io seal "$baseline_ledger" "$self" "" "${shots_source_args[@]}" 3>&"$shots_baseline_fd"
  shots_baseline_sealed=true
  exec {shots_baseline_fd}>&-
elif [[ $baseline_side == after ]]; then
  shots_baseline_io inputs "$baseline_ledger" "$self" "" "${shots_source_args[@]}"
fi
