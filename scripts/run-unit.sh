#!/usr/bin/env bash
# Start one Home validation run as a user service under the shared slot gate.
# Usage: scripts/run-unit.sh KIND ITEM TREE ARG...
#   validate ITEM WORKTREE BASE_SHA [run-id=ID] [changed=SHA] [local-voice|local-voice-validation]
#   rows ITEM WORKTREE ROW[,ROW...] LOG_DIR
#   shots ITEM TREE SCENE[,SCENE...] OUT_DIR [REV | pages=LIST | mode=dark|light [OPTION...]]
#     Mode options: baseline=before|after ledger=PATH pages=LIST scale=N size=WxH
#                   ground=light|dark|busy glass-style=auto|light|dark|clear plugin-set=default info=LIST rev=REV
#   laneshots ITEM WORKTREE SCRIPT SHA256 REV OUT_DIR LEDGER before|after|none SCENE [OPTION...]
#     Options: info=LIST size=WxH scale=N mode=dark|light ground=light|dark|busy glass-style=auto|light|dark|clear
#   trace ITEM WORKTREE SCRIPT SHA256 ROW[,ROW...]
#     Declare the script's qml-smoke --rows selection for duration estimates.
#   calibrate ITEM WORKTREE SHADER OUT_FILE [RUNS]
#   measure ITEM WORKTREE SHADER
#   qmlunit ITEM WORKTREE TEST[,TEST...]
#   firstbar ITEM WORKTREE N
#   selftest ITEM WORKTREE HEAD OUT_FILE BRAIN local TTS_TEXT...
#   full ITEM WORKTREE HEAD OUT_DIR
# On successful submission prints unit=NAME for the overseer. The unit runs
# independently of this command and reports its result to the user journal.
set -euo pipefail
export LC_ALL=C

fail() {
  printf 'run-unit: %s\n' "$1" >&2
  exit 2
}

check_commit() {
  local field=$1 sha=$2
  [[ $sha =~ ^[0-9a-f]{40}$ ]] && git -C "$wt" cat-file -e "$sha^{commit}" ||
    fail "bad $field: expected a commit in the worktree"
}

check_head() {
  local actual
  actual=$(git -C "$wt" rev-parse HEAD) || fail 'cannot read worktree HEAD'
  [[ $1 =~ ^[0-9a-f]{40}$ && $1 == "$actual" ]] || fail 'bad head: worktree HEAD differs'
}

check_scratch() {
  local field=$1 path=$2 resolved
  [[ $path == "$wt"/tmp/?* ]] || fail "bad $field: must be under the worktree's tmp/"
  resolved=$(realpath -m -- "$path") || fail "bad $field: cannot resolve path"
  [[ $resolved == "$path" ]] || fail "bad $field: expected a canonical path under the worktree's tmp/"
}

check_seal() {
  local script=$1 expected=$2 actual
  check_scratch script "$script"
  [[ -f $script && $expected =~ ^[0-9a-f]{64}$ ]] || fail 'bad script or sha256'
  # The capture runner re-enters the fence as a directly executed command.
  [[ $kind != laneshots || -x $script ]] || fail 'bad script: laneshots runner must be executable'
  actual=$(sha256sum < "$script") || fail 'cannot read sealed script'
  [[ ${actual%% *} == "$expected" ]] || fail 'bad script: sha256 differs'
}

check_rows() {
  local rows=$1
  [[ $rows =~ ^[a-z0-9,-]+$ ]] || fail 'bad rows'
  # A row that cannot run alone must not take a place in the queue.
  (cd -- "$wt" && scripts/qml-smoke.sh --rows "$rows" --list-rows >/dev/null) || fail 'bad rows: qml-smoke refused the selection'
}

(( $# >= 3 )) || fail 'expected KIND ITEM TREE ARG...'
kind=$1 item=$2 wt=$3
shift 3
[[ $item =~ ^VGS-[0-9]+$ ]] || fail 'bad item'

base_root=/home/method/dev/.worktrees/vgshell
name=${wt#"$base_root"/}
[[ $wt == "$base_root"/"$name" && $name != */* ]] || fail 'bad worktree'
[[ $name == vgs-?* || ( $kind == shots && $name == base-?* ) ]] || fail 'bad worktree'
physical=$(realpath -e -- "$wt") || fail 'cannot resolve worktree'
[[ -d $wt && $physical == "$wt" ]] || fail 'bad worktree'
top=$(git -C "$wt" rev-parse --show-toplevel) || fail 'cannot read worktree root'
[[ $top == "$wt" ]] || fail 'bad worktree root'

starter=$(realpath -e -- "${BASH_SOURCE[0]}") || fail 'cannot resolve starter'
slot=${starter%/*}/nested-slot.sh
[[ -f $slot ]] || fail 'missing nested-slot.sh beside starter'

envs=()
gate=(--item "$item")
local_voice=/home/method/.local/share/vgshell/jarvis/local
case $kind in
  validate)
    (( $# >= 1 )) || fail 'validate needs BASE_SHA'
    base=$1
    shift
    check_commit base "$base"
    id=
    voice=local-voice-validation
    for extra in "$@"; do
      case $extra in
        run-id=*)
          id=${extra#run-id=}
          [[ $id =~ ^[A-Za-z0-9._:-]+$ ]] || fail 'bad run-id'
          ;;
        local-voice|local-voice-validation) voice=$extra ;;
        changed=*)
          base=${extra#changed=}
          check_commit changed "$base"
          ;;
        *) fail 'bad validate option' ;;
      esac
    done
    if [[ $voice == local-voice ]]; then
      models=$local_voice/models
    else
      # Use the complete prepared model tree with the local runtime's Python.
      models=
      for candidate in /home/method/.cache/vgshell/validation/local-models-*; do
        if [[ -d $candidate ]]; then
          models=$candidate
          break
        fi
      done
      [[ -n $models ]] || fail 'no validation model tree'
    fi
    envs+=("--setenv=JARVIS_LOCAL_MODELS=$models" "--setenv=JARVIS_LOCAL_PYTHON=$local_voice/venv/bin/python")
    cmd=("$wt/.agents/skills/orch/scripts/orch-runtime" validate entry --foreground
         --worktree "$wt" --validate-mode range --base "$base")
    gate+=(--run-kind validation)
    # The lane supplies an admitted run ID. Micro lanes can omit it.
    [[ -z $id ]] || cmd+=(--run-id "$id")
    # The confined lane cannot build into the runtime cache used by the unit.
    "$wt/.agents/skills/orch/scripts/setup" >/dev/null 2>&1 || {
      printf 'run-unit: setup failed for %s\n' "$wt" >&2
      exit 69
    }
    ;;
  full)
    (( $# == 2 )) || fail 'full needs HEAD OUT_DIR'
    head=$1 out=$2
    check_head "$head"
    changes=$(git -C "$wt" status --porcelain --untracked-files=no) || fail 'cannot read worktree status'
    [[ -z $changes ]] || fail 'dirty worktree'
    check_scratch out "$out"
    [[ ! -e $out ]] || fail 'bad out: expected a new directory'
    mkdir -p -- "$out"
    # Log and report the full-run exit status. This run has no validation receipt.
    cmd=(/usr/bin/bash -c '"$0" --full >"$1/validate.log" 2>&1; rc=$?; echo "validate-full exit=$rc"; exit "$rc"'
         "$wt/scripts/validate" "$out")
    ;;
  rows)
    (( $# == 2 )) || fail 'rows needs ROWS LOG_DIR'
    rows=$1 out=$2
    check_scratch out "$out"
    check_rows "$rows"
    mkdir -p -- "$out"
    cmd=("$wt/scripts/qml-smoke.sh" --rows "$rows" --log-dir "$out")
    gate+=(--tests "rows:$rows")
    ;;
  firstbar)
    (( $# == 1 )) || fail 'firstbar needs N'
    runs=$1
    [[ $runs =~ ^[1-9]$ ]] || fail 'bad runs'
    cmd=("$wt/scripts/qml-smoke.sh" --first-bar-runs "$runs")
    gate+=(--tests "firstbar:$runs")
    ;;
  shots)
    (( $# >= 2 )) || fail 'shots needs SCENE OUT_DIR'
    scene=$1 out=$2 rev=${3:-}
    [[ $scene =~ ^[a-z0-9][a-z0-9-]*(,[a-z0-9][a-z0-9-]*)*$ ]] || fail 'bad scene'
    check_scratch out "$out"
    cmd=("$wt/scripts/sandbox-shots.sh" --out "$out")
    mode= side= ledger= pages= info= default_plugin_set=false
    case $rev in
      pages=*)
        (( $# == 3 )) || fail 'bad shots options'
        pages=${rev#pages=}
        [[ $pages =~ ^[a-z0-9.,-]+$ ]] || fail 'bad pages'
        cmd+=(--pages "$pages" --modes dark,light)
        ;;
      mode=*)
        mode=${rev#mode=}
        [[ $mode == dark || $mode == light ]] || fail 'bad mode'
        cmd+=(--modes "$mode")
        for extra in "${@:4}"; do
          case $extra in
            baseline=before|baseline=after) side=${extra#baseline=} ;;
            ledger=*)
              ledger=${extra#ledger=}
              check_scratch ledger "$ledger"
              [[ $ledger == "$wt"/tmp/*/* ]] || fail 'bad ledger: expected a subdirectory of tmp/'
              ;;
            scale=*)
              scale=${extra#scale=}
              [[ $scale =~ ^[0-9]+(\.[0-9]+)?$ ]] || fail 'bad scale'
              cmd+=(--scale "$scale")
              ;;
            size=*)
              size=${extra#size=}
              [[ $size =~ ^[0-9]+x[0-9]+$ ]] || fail 'bad size'
              cmd+=(--size "$size")
              ;;
            ground=light|ground=dark|ground=busy) cmd+=(--ground "${extra#ground=}") ;;
            glass-style=auto|glass-style=light|glass-style=dark|glass-style=clear) cmd+=(--glass-style "${extra#glass-style=}") ;;
            pages=*)
              pages=${extra#pages=}
              [[ $pages =~ ^[a-z0-9.,:-]+$ ]] || fail 'bad pages'
              cmd+=(--pages "$pages")
              ;;
            # Fixture inputs must be set inside the fence, which clears its caller's environment.
            plugin-set=default) default_plugin_set=true ;;
            info=*)
              info=${extra#info=}
              [[ $info =~ ^[a-z0-9.-]+:[a-zA-Z0-9_-]+(,[a-z0-9.-]+:[a-zA-Z0-9_-]+)*$ ]] || fail 'bad info'
              cmd+=(--info "$info")
              ;;
            rev=*)
              previous=${extra#rev=}
              check_commit rev "$previous"
              cmd+=(--rev "$previous")
              ;;
            *) fail 'bad shots option' ;;
          esac
        done
        if [[ -n $side ]]; then
          [[ -n $ledger ]] || fail 'baseline needs ledger='
          [[ $side == after || ! -e $ledger ]] || fail 'bad ledger: before needs a fresh ledger per mode'
          mkdir -p -- "${ledger%/*}"
          cmd+=(--baseline-side "$side" --baseline-ledger "$ledger")
        fi
        ;;
      *)
        (( $# <= 3 )) || fail 'bad shots options'
        if [[ -n $rev ]]; then
          check_commit rev "$rev"
          cmd+=(--rev "$rev" --modes dark,light)
        fi
        ;;
    esac
    IFS=, read -ra scenes <<< "$scene"
    cmd+=("${scenes[@]}")
    if [[ $default_plugin_set == true ]]; then
      fence=("$wt/scripts/smoke/gpu-fence.sh" --out "$out" --out "$wt/tmp/display-record" --out "$wt/tmp/qml-smoke")
      [[ -z $ledger ]] || fence+=(--out "${ledger%/*}")
      cmd=("${fence[@]}" -- env plugin_set=default "${cmd[@]}")
    fi
    mkdir -p -- "$out"
    shot_key="shots:$scene:$mode:$side"
    if [[ $scene == *plugin-pages* || -n $pages || -n $info ]]; then
      shot_key+=":pages=$pages:info=$info"
    fi
    gate+=(--tests "$shot_key")
    if [[ $scene != *,* && $info != *,* && ( $scene != plugin-pages || ( -n $pages && $pages != *,* ) ) ]]; then
      gate+=(--run-kind capture)
    fi
    ;;
  qmlunit)
    (( $# == 1 )) || fail 'qmlunit needs TEST[,TEST...]'
    tests=$1
    [[ $tests =~ ^[a-z0-9_]+(,[a-z0-9_]+)*$ ]] || fail 'bad tests'
    cmd=("$wt/scripts/qml-unit.sh")
    IFS=, read -ra test_names <<< "$tests"
    for test_name in "${test_names[@]}"; do
      test_file=$wt/scripts/qml-tests/tst_$test_name.qml
      [[ -f $test_file ]] || fail "no test tst_$test_name.qml"
      cmd+=("$test_file")
    done
    gate+=(--tests "qmlunit:$tests")
    ;;
  laneshots)
    (( $# >= 7 )) || fail 'laneshots needs SCRIPT SHA256 REV OUT_DIR LEDGER SIDE SCENE'
    script=$1 sum=$2 rev=$3 out=$4 ledger=$5 side=$6 scene=$7
    [[ $script == "$wt"/tmp/*/sandbox-shots*.sh ]] || fail 'bad script'
    check_seal "$script" "$sum"
    check_commit rev "$rev"
    check_scratch out "$out"
    [[ ! -e $out ]] || fail 'bad out: expected a new directory'
    # An after-only shot with no comparison has no baseline ledger.
    case $side in
      before|after)
        check_scratch ledger "$ledger"
        [[ $ledger == *.jsonl ]] || fail 'bad ledger: expected .jsonl'
        ;;
      none) [[ $ledger == - ]] || fail 'bad ledger: use - with side none' ;;
      *) fail 'bad side' ;;
    esac
    [[ $scene =~ ^[a-z0-9][a-z0-9-]*$ ]] || fail 'bad scene'
    modes=dark,light info=
    options=()
    for extra in "${@:8}"; do
      case $extra in
        info=*)
          info=${extra#info=}
          [[ $info =~ ^[a-z0-9.-]+:[a-zA-Z0-9_-]+(,[a-z0-9.-]+:[a-zA-Z0-9_-]+)*$ ]] || fail 'bad info'
          options+=(--info "$info")
          ;;
        size=*)
          size=${extra#size=}
          [[ $size =~ ^[1-9][0-9]{2,3}x[1-9][0-9]{2,3}$ ]] || fail 'bad size'
          options+=(--size "$size")
          ;;
        scale=*)
          scale=${extra#scale=}
          [[ $scale =~ ^[1-3]$ ]] || fail 'bad scale'
          options+=(--scale "$scale")
          ;;
        mode=dark|mode=light) modes=${extra#mode=} ;;
        ground=light|ground=dark|ground=busy) options+=(--ground "${extra#ground=}") ;;
        glass-style=auto|glass-style=light|glass-style=dark|glass-style=clear) options+=(--glass-style "${extra#glass-style=}") ;;
        *) fail 'bad laneshots option' ;;
      esac
    done
    mkdir -p -- "$out"
    cmd=(/usr/bin/bash "$script" --out "$out" --rev "$rev" --modes "$modes" "${options[@]}")
    [[ $side == none ]] || cmd+=(--baseline-side "$side" --baseline-ledger "$ledger")
    cmd+=("$scene")
    shot_key="laneshots:$scene:$modes:$side"
    [[ -z $info ]] || shot_key+=":info=$info"
    gate+=(--tests "$shot_key")
    if [[ $scene != plugin-pages && $info != *,* ]]; then gate+=(--run-kind capture); fi
    ;;
  selftest)
    (( $# >= 5 )) || fail 'selftest needs HEAD OUT_FILE BRAIN local TTS_TEXT...'
    head=$1 out=$2 brain=$3 voice=$4 speech="${*:5}"
    check_head "$head"
    check_scratch out "$out"
    [[ $out == *.json && ! -e $out ]] || fail 'bad out: expected a new .json file'
    [[ $brain =~ ^cli:[0-9a-f]{32}$ ]] || fail 'bad brain'
    [[ $voice == local ]] || fail 'bad voice: local only'
    [[ $speech =~ ^[A-Za-z0-9\ .,?!-]{1,200}$ ]] || fail 'bad text'
    envs+=("--setenv=JARVIS_LOCAL_MODELS=$local_voice/models"
           "--setenv=JARVIS_LOCAL_PYTHON=$local_voice/venv/bin/python"
           --setenv=VOXTYPE_MODELS=/home/method/.local/share/voxtype/models)
    cmd=("$wt/scripts/jarvis-selftest.sh" --tts "$speech" --brain "$brain" --voice local --out "$out")
    gate+=(--tests "selftest:$voice")
    ;;
  calibrate)
    (( $# == 2 || $# == 3 )) || fail 'calibrate needs SHADER OUT_FILE [RUNS]'
    shader=$1 out=$2 runs=${3:-3}
    [[ $shader =~ ^[a-z0-9-]+$ ]] || fail 'bad shader'
    check_scratch out "$out"
    [[ $out == *.json && ! -e $out ]] || fail 'bad out: expected a new .json file'
    [[ $runs =~ ^[1-9]$ ]] || fail 'bad runs'
    cmd=("$wt/scripts/measure-shader.sh" --shader "$shader" --calibrate "$out" --runs "$runs")
    gate+=(--tests "calibrate:$shader:$runs")
    ;;
  measure)
    (( $# == 1 )) || fail 'measure needs SHADER'
    shader=$1
    [[ $shader =~ ^[a-z0-9-]+$ ]] || fail 'bad shader'
    cmd=("$wt/scripts/measure-shader.sh" --shader "$shader")
    gate+=(--tests "measure:$shader")
    ;;
  trace)
    (( $# == 3 )) || fail 'trace needs SCRIPT SHA256 ROWS'
    script=$1 sum=$2 rows=$3
    [[ $script == "$wt"/tmp/*/*.sh ]] || fail 'bad script'
    check_seal "$script" "$sum"
    check_rows "$rows"
    cmd=(/usr/bin/bash "$script")
    gate+=(--tests "trace:$rows")
    ;;
  *) fail 'bad kind' ;;
esac

# The overseer marks a run exclusive when it needs Home empty. A run for a
# fault the owner currently meets gets the next eligible slot ahead of ordinary runs.
[[ ${RUN_UNIT_EXCLUSIVE:-} == 1 ]] && gate+=(--exclusive)
[[ ${RUN_UNIT_OWNER_FAULT:-} == 1 ]] && gate+=(--owner-fault)

stamp=$(date -u +%s)
unit="$item-$kind-$stamp-$RANDOM"
# The user service manager can supply environment variables. A fresh service
# must take its own slot before the gate marks the child as holding one.
systemd-run --user --slice=agents.slice --unit "$unit" --collect --expand-environment=no "${envs[@]}" \
  --setenv=NESTED_SLOT_HELD=0 --property=TasksMax=4096 --working-directory="$wt" \
  /usr/bin/bash "$slot" "${gate[@]}" -- "${cmd[@]}"
printf 'unit=%s\n' "$unit"
