#!/usr/bin/env bash
# Controls for scripts/validate. Each case runs a copy of the script in a
# scratch repository, a base branch `trunk` with its remote-tracking ref and
# a feature branch on top, and asserts the exit status and the keyed lines
# the script's header promises: the nightly input hash, the branch point,
# change selection of table rows and nested smoke rows, row record reuse
# across a stopped run and a restack, the nested smoke runner's --rows
# expansion and first-failure stop, --skip-unprepared, scratch paths, the
# private-name scan, the row weight bound, the stop's deadline, the shared
# hold during shutdown and the reap of a killed run's scratch.
set -euo pipefail

self="$(readlink -f -- "${BASH_SOURCE[0]}")"
repo="$(cd -- "$(dirname -- "$self")/.." && pwd)"
tmp="$(mktemp -d "$TMPDIR/test-validate.XXXXXX")" || exit 1
trap 'rm -rf -- "${tmp:?}"' EXIT

# Every git and validate call runs with this environment and nothing else.
# Fixed identities and dates make every fixture's trunk the same commit.
# Resolve node before replacing HOME: a version-manager shim may need the
# developer's configuration, which does not belong in the test environment.
node_bin="$(node -e 'process.stdout.write(process.execPath)')"
mkdir -p "$tmp/home/.config" "$tmp/home/.cache" "$tmp/home/.local/share" "$tmp/home/.local/state" "$tmp/runtime"
chmod 700 "$tmp/runtime"
base_env=(env -i PATH="$(dirname -- "$node_bin"):$PATH" HOME="$tmp/home" LC_ALL=C GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
  XDG_CONFIG_HOME="$tmp/home/.config" XDG_CACHE_HOME="$tmp/home/.cache" XDG_DATA_HOME="$tmp/home/.local/share" XDG_STATE_HOME="$tmp/home/.local/state" XDG_RUNTIME_DIR="$tmp/runtime"
  TMPDIR="$tmp"
  GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.invalid GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.invalid
  GIT_AUTHOR_DATE=2026-01-01T00:00:00Z GIT_COMMITTER_DATE=2026-01-01T00:00:00Z)

failures=0
test_args=()
ok() { printf '  ok    %s\n' "$*"; }
fail() { failures=$((failures + 1)); printf '  FAIL  %s\n' "$*"; }

# Independent cases run side by side, at most nproc at once: each job
# writes its lines to its own log and its failure count beside it, and the
# logs print in case order. A job that ended before writing its count, as
# `set -e` or a fixture's `exit` ends it, is one failure.
parallel_cases() { # WORKER PREFIX SPEC...
  local worker="$1" prefix="$2" max active=0 i count
  shift 2
  local -a specs=("$@")
  max="$(nproc)"
  for i in "${!specs[@]}"; do
    (
      # shellcheck disable=SC2030 # the job's own count, by design
      failures=0
      "$worker" "${specs[i]}"
      printf '%s\n' "$failures" >"$tmp/$prefix-$i.failures"
    ) >"$tmp/$prefix-$i.log" 2>&1 &
    active=$((active + 1))
    if ((active >= max)); then
      wait -n || true
      active=$((active - 1))
    fi
  done
  wait
  for i in "${!specs[@]}"; do
    cat -- "$tmp/$prefix-$i.log"
    if count="$(cat -- "$tmp/$prefix-$i.failures" 2>/dev/null)" && [[ $count =~ ^[0-9]+$ ]]; then
      # shellcheck disable=SC2031 # the parent's count, which the jobs left alone
      failures=$((failures + count))
    else
      fail "${specs[i]%%|*}: the case's job ended before it reported"
    fi
  done
}

# A fresh scratch repository at $1: trunk holds the script and what it
# sources or runs on every run: the settings loader, the core row list,
# the scratch reaper, the harness's leading comment block with its
# `loads:` directives, the md-refs checker with
# the document validate cites and an exclusion list that keeps these
# borrowed files' own references out of scope, the load reading with the
# readers it imports, a settings file naming trunk as the base branch, and
# a file under shell/ and config/, roots the monitor rule check refuses
# when they list none; refs/remotes/origin/trunk points at it; HEAD is a feature branch on top.
# The repository is built once and each fixture is its own copy of it.
fresh() {
  local dir="$1"
  if [[ -e $dir ]]; then
    echo "test-validate: fixture=exists path=$dir" >&2; exit 1
  fi
  cp -a -- "$tmp/template" "$dir"
}
template() {
  local dir="$tmp/template"
  mkdir -p "$dir/scripts/smoke" "$dir/.agents/skills/orch/scripts/lib" "$dir/.agents/skills/commit-guards" "$dir/tools" "$dir/docs/architecture" "$dir/bin/lib"
  cp -- "$repo/scripts/validate" "$dir/scripts/validate"
  cp -- "$repo/docs/architecture/validation.md" "$dir/docs/architecture/validation.md"
  cp -- "$repo/scripts/smoke/row-inputs.sh" "$repo/scripts/smoke/reap.sh" "$dir/scripts/smoke/"
  awk '!/^#/ { exit } { print }' "$repo/scripts/smoke/harness.sh" >"$dir/scripts/smoke/harness.sh"
  # Rows run through a transparent world stand-in, and the installed-engine
  # check before the nested smoke row passes.
  printf '#!/bin/sh\nwhile [ "$1" != -- ]; do shift; done\nshift\nexec "$@"\n' >"$dir/scripts/smoke/gpu-fence.sh"
  chmod +x "$dir/scripts/smoke/gpu-fence.sh"
  printf 'console.log(JSON.stringify({status: "pass"}));\n' >"$dir/scripts/check-packaging.js"
  cp -- "$repo/.agents/skills/orch/scripts/lib/kendex-env.sh" "$dir/.agents/skills/orch/scripts/lib/kendex-env.sh"
  cp -R -- "$repo/.agents/skills/commit-guards/scripts" "$dir/.agents/skills/commit-guards/"
  printf '# kendex-guard-dialect: legacy-glob\n.agents/*\tcopies of checkers, whose citations name their own repository\n' >"$dir/tools/md-excludes"
  printf 'docs/architecture/validation.md\tborrowed citation target, whose links name the full repository\n' >>"$dir/tools/md-excludes"
  cp -- "$repo/scripts/row_loads.py" "$repo/scripts/qml_controls.py" "$repo/scripts/qml_source.py" "$repo/scripts/shell_source.py" "$dir/scripts/"
  cp -- "$repo/bin/vgshell-scan" "$dir/bin/vgshell-scan"
  cp -- "$repo/bin/lib/dbus_wire.py" "$dir/bin/lib/dbus_wire.py"
  printf '%s\tborrowed reader, whose citations name the full repository\n' bin/vgshell-scan bin/lib/dbus_wire.py 'scripts/qml_*.py' >>"$dir/tools/md-excludes"
  printf '[env]\nWORKTREE_DEFAULT_BRANCH = "trunk"\n' >"$dir/kendex.settings.toml"
  # The copied extensionless scripts need the repository's source discovery setting.
  grep '^COMMIT_GUARDS_MD_REFS_SOURCE_PATHS[[:space:]]*=' "$repo/kendex.settings.toml" >>"$dir/kendex.settings.toml"
  mkdir -p "$dir/shell" "$dir/config"
  printf 'clean\n' | tee "$dir/shell/clean.txt" >"$dir/config/clean.txt"
  "${base_env[@]}" git -C "$dir" init -q -b trunk
  "${base_env[@]}" git -C "$dir" add -A
  "${base_env[@]}" git -C "$dir" commit -q -m base
  "${base_env[@]}" git -C "$dir" update-ref refs/remotes/origin/trunk HEAD
  "${base_env[@]}" git -C "$dir" checkout -q -b feature
}
template
trunk="$("${base_env[@]}" git -C "$tmp/template" rev-parse refs/remotes/origin/trunk)"

# row NAME DIR WANT_EXIT EXTRA_ENV LINE...: run `scripts/validate repo` in
# DIR under EXTRA_ENV (words of NAME=VALUE, or "") and assert its exit
# status and that each LINE is a whole line of its output. A LINE written
# !TEXT asserts instead that TEXT appears nowhere in the output.
row() {
  local name="$1" dir="$2" want_exit="$3" extra="$4" out status=0 line missing="" present=""
  shift 4
  # shellcheck disable=SC2086
  out="$(cd -- "$dir" && "${base_env[@]}" $extra bash scripts/validate "${test_area:-repo}" "${test_args[@]}" 2>&1)" || status=$?
  for line in "$@"; do
    if [[ $line == '!'* ]]; then
      ! grep -qF -e "${line:1}" <<<"$out" || present+="[${line:1}]"
    else
      grep -qxF -e "$line" <<<"$out" || missing+="[$line]"
    fi
  done
  if [[ $status == "$want_exit" && -z $missing && -z $present ]]; then ok "$name"; else fail "$name: exit=$status want=$want_exit missing=$missing present=$present"; printf '%s\n' "$out" | sed 's/^/        /'; fi
}

# row_re: row, where a LINE written %REGEX asserts that REGEX matches a
# line of the output.
row_re() {
  local name="$1" dir="$2" want_exit="$3" extra="$4" out status=0 line missing="" present=""
  shift 4
  # shellcheck disable=SC2086
  out="$(cd -- "$dir" && "${base_env[@]}" $extra bash scripts/validate "${test_area:-repo}" "${test_args[@]}" 2>&1)" || status=$?
  for line in "$@"; do
    if [[ ${line:0:1} == '!' ]]; then
      ! grep -qF -e "${line:1}" <<<"$out" || present+="[${line:1}]"
    elif [[ ${line:0:1} == '%' ]]; then
      grep -qE -e "${line:1}" <<<"$out" || missing+="[${line:1}]"
    else
      grep -qxF -e "$line" <<<"$out" || missing+="[$line]"
    fi
  done
  if [[ $status == "$want_exit" && -z $missing && -z $present ]]; then ok "$name"; else fail "$name: exit=$status want=$want_exit missing=$missing present=$present"; printf '%s\n' "$out" | sed 's/^/        /'; fi
}

# plant FILE OLD NEW: replace the one occurrence of OLD in FILE, a copy of a
# script under test, with NEW; a count other than one stops the suite.
plant() {
  python3 - "$@" <<'PY'
from pathlib import Path
import sys
path, old, new = Path(sys.argv[1]), sys.argv[2], sys.argv[3]
source = path.read_text()
assert source.count(old) == 1, old
path.write_text(source.replace(old, new))
PY
}
# commit DIR MESSAGE: commit every change in DIR.
commit() {
  "${base_env[@]}" git -C "$1" add -A
  "${base_env[@]}" git -C "$1" commit -q -m "$2"
}

# Nightly consumes the package input hash across main landings, so an edit
# to another area's row of scripts/validate leaves it unchanged.
d="$tmp/input-hash"; fresh "$d"
mkdir -p "$d/packaging/arch/vgshell"
printf 'recipe\n' >"$d/packaging/arch/vgshell/PKGBUILD"
printf '#!/bin/sh\nexit 99\n' >"$d/scripts/arch-packages.sh"
if before="$(cd -- "$d" && "${base_env[@]}" "$BASH" scripts/validate package --input-hash)" &&
   plant "$d/scripts/validate" 'logic|duration formatter|' 'logic|unrelated duration formatter|' &&
   after="$(cd -- "$d" && "${base_env[@]}" "$BASH" scripts/validate package --input-hash)" &&
   [[ $before =~ ^[a-f0-9]{64}$ && $after == "$before" ]]; then
  ok "input hash ignores unrelated-row"
else
  fail "input hash unrelated-row: before=[${before-}] after=[${after-}]"
fi

# The branch point reads the configured branch without an environment
# override.
d="$tmp/branch-point"; fresh "$d"
sed -n '/^branch_point() {/,/^}/p' "$d/scripts/validate" >"$d/branch-point.sh"
status=0
out="$(cd -- "$d" && "${base_env[@]}" "$BASH" -c 'repo=$PWD; source branch-point.sh; branch_point' 2>&1)" || status=$?
if [[ $status == 0 && $out == "$trunk" ]]; then
  ok "branch point reads the settings branch with no environment override"
else
  fail "branch point: status=$status output=[$out]"
fi

# Keep the same mixed-case name outside the install roots for every run.
# The names file, beside the checkout so it is no changed input, holds
# made-up names after a blank line, padded and with a CRLF ending: a blank
# line read as a name would match every file.
d="$tmp/installed-names"; fresh "$d"
mkdir -p "$d/scripts/fixtures" "$d-names/vgshell" "$d-no-names" "$d-unreadable-names/vgshell/private-names"
printf 'ZoRbLaX\n' >"$d/scripts/fixtures/sync-job.txt"
printf '\n  zorblax \r\nquuxhost-9\n' >"$d-names/vgshell/private-names"
commit "$d" outside-install-roots
printf 'updated\n' >>"$d/config/clean.txt"
test_area=tools test_args=(--changed HEAD)
row_re "private names outside the install roots pass the scan" "$d" 0 "XDG_CONFIG_HOME=$d-names" \
  '%validate: secs=[0-9]+ exit=0 row=installation sources contain no private names$'
cp -- "$d/scripts/fixtures/sync-job.txt" "$d/config/clean.txt"
row_re "with no names file the scan says it checked no names" "$d" 0 "XDG_CONFIG_HOME=$d-no-names" \
  'validate: no private-names file, so no names were checked' \
  '%validate: secs=[0-9]+ exit=0 row=installation sources contain no private names$'
# The same tree as the pass above: a recorded pass must not hide the file.
row "the installation source scan refuses a mixed-case private name" "$d" 1 "XDG_CONFIG_HOME=$d-names" \
  'validate: refused: installed-names' 'config/clean.txt' '!scripts/fixtures/sync-job.txt'
row_re "an unreadable names file fails the scan" "$d" 1 "XDG_CONFIG_HOME=$d-unreadable-names" \
  '%^validate: unreadable: installed-names path=.*/vgshell/private-names$' \
  '%validate: secs=[0-9]+ exit=1 row=installation sources contain no private names$'

# A plugin README reaches product rows through their real input patterns.
# A mixed change keeps that reach, except through a wildcard input of a qml
# row, which starts the shell.
d="$tmp/readme-scope"; fresh "$d"
mkdir -p "$d/shell/plugins/vgs.keyboard"
cp -- "$repo/shell/plugins/vgs.keyboard/README.md" "$d/shell/plugins/vgs.keyboard/README.md"
commit "$d" readme
printf '\nchanged\n' >>"$d/shell/plugins/vgs.keyboard/README.md"
printf '# mixed change\n' >>"$d/kendex.settings.toml"
test_area=all test_args=(--changed HEAD --list)
row "mixed README selection retains the folder's readers and starts no shell" "$d" 0 "" \
  'scripts/test-keyboard-ui.sh' installed_names_check '!scripts/qml-smoke.sh' '!scripts/test-qml-smoke.sh'

# The disabled-control reason checker reaches its own row, not the full
# battery: removing that row makes the change an unknown input.
d="$tmp/disabled-reasons-scope"; fresh "$d"
cp -- "$repo/scripts/check-disabled-reasons.py" "$d/scripts/check-disabled-reasons.py"
commit "$d" checker
printf '# changed\n' >>"$d/scripts/check-disabled-reasons.py"
test_area=all test_args=(--changed HEAD --list)
row "a disabled-reason checker change selects its row alone" "$d" 0 "" \
  'python3 scripts/check-disabled-reasons.py' '!validate: selection=full'

# The runner controls select by the harness files they exercise. Plant
# controls that copy product fixtures, just as the shipped controls do.
d="$tmp/plan-product"; fresh "$d"
mkdir -p "$d/shell/plugins/acme.widget"
for control in test-qml-smoke.sh test-gpu-fence.sh test-qml-unit.sh; do
  printf '#!/bin/bash\ncp shell/plugins/acme.widget/Panel.qml "$TMPDIR/panel.qml"\n' >"$d/scripts/$control"
done
printf '#!/bin/bash\nexit 99\n' >"$d/scripts/qml-unit.sh"
printf '#!/bin/bash\nexit 99\n' >"$d/scripts/qml-smoke.sh"
product_panel=shell/plugins/acme.widget/Panel.qml
raw_source=shell/plugins/vgs.ai-usage/backend/usage.js
library_child=shell/Commons/CommentChild.js
mkdir -p -- "$d/${raw_source%/*}" "$d/${library_child%/*}"
printf 'Item {\n    // An ordinary comment.\n}\n' >"$d/$product_panel"
printf 'const ORIGIN = "https://api.anthropic.com";\n' >"$d/$raw_source"
printf 'AI Usage\n' >"$d/shell/plugins/vgs.ai-usage/README.md"
cat >"$d/scripts/test-ai-usage.js" <<'JS'
const fs = require("node:fs");
const source = fs.readFileSync("shell/plugins/vgs.ai-usage/backend/usage.js", "utf8");
if (source.split('const ORIGIN = "https://api.anthropic.com";').length !== 2) process.exit(99);
JS
cp -- "$d/scripts/test-ai-usage.js" "$d/scripts/check-comment-logic.js"
printf 'process.exit(99);\n' >"$d/scripts/check-comment-unrelated.js"
cp -- "$repo/bin/lib/qml-library.js" "$d/bin/lib/qml-library.js"
cat >"$d/scripts/check-comment-library.js" <<'JS'
const { load } = require("../bin/lib/qml-library.js");
if (load("shell/Commons/CommentParent.js").answer !== 42) process.exit(99);
JS
printf '.pragma library\n.import "CommentChild.js" as Child\nvar answer = Child.answer;\n' >"$d/shell/Commons/CommentParent.js"
printf '.pragma library\n.import "CommentFirst.js" as First\n.import "CommentSecond.js" as Second\nvar answer = First.value + Second.value;\n' >"$d/$library_child"
printf '.pragma library\nvar value = 20;\n' >"$d/shell/Commons/CommentFirst.js"
printf '.pragma library\nvar value = 22;\n' >"$d/shell/Commons/CommentSecond.js"
plant "$d/scripts/validate" $'rows=(\n' $'rows=(\n  "logic|raw source comment reader|node scripts/check-comment-logic.js|"\n  "logic|unrelated comment reader|node scripts/check-comment-unrelated.js|"\n  "manifests|canonical comment library reader|node scripts/check-comment-library.js|"\n'
commit "$d" controls
printf 'changed\n' >"$d/$product_panel"
test_area=all test_args=(--changed HEAD --list)
row "product boot selects smoke without harness controls" "$d" 0 "" \
  "scripts/qml-smoke.sh" installed_names_check "!scripts/test-qml-smoke.sh" "!scripts/test-qml-unit.sh" \
  "!scripts/test-gpu-fence.sh" "!scripts/test-validate.sh"

"${base_env[@]}" git -C "$d" restore --worktree -- "$product_panel"
plant "$d/$product_panel" '// An ordinary comment.' $'/* An ordinary comment\n       on two lines. */'
row "unreached source comments select offline checks and QML units" "$d" 0 "" \
  whitespace_check md_refs_check installed_names_check 'python3 scripts/check-user-commands.py' \
  'python3 scripts/check-keyboard.py shell' 'python3 scripts/check-pointer-cursor.py' '!scripts/qml-smoke.sh' 'scripts/qml-unit.sh --offscreen' 'scripts/qml-unit.sh --shaders' \
  '!node scripts/test-ai-usage.js' '!node scripts/check-comment-logic.js' '!node scripts/check-comment-library.js'
test_area=qml
row "explicit QML keeps ordinary source comment reach" "$d" 0 "" 'scripts/qml-smoke.sh'
"${base_env[@]}" git -C "$d" restore --worktree -- "$product_panel"

printf '// const ORIGIN = "https://api.anthropic.com";\n' >>"$d/$raw_source"
test_area=offline
row "raw CLI and logic readers keep ordinary source comment reach" "$d" 0 "" \
  'node scripts/test-ai-usage.js' 'node scripts/check-comment-logic.js' installed_names_check \
  '!node scripts/check-comment-unrelated.js' '!node scripts/check-comment-library.js' '!scripts/qml-smoke.sh' '!validate: load-unread'
test_area=all
row "raw comment readers select QML units without nested smoke" "$d" 0 "" \
  'node scripts/test-ai-usage.js' 'node scripts/check-comment-logic.js' installed_names_check \
  'python3 scripts/check-keyboard.py shell' 'python3 scripts/check-pointer-cursor.py' '!scripts/qml-smoke.sh' 'scripts/qml-unit.sh --offscreen' 'scripts/qml-unit.sh --shaders'
"${base_env[@]}" git -C "$d" restore --worktree -- "$raw_source"

printf '\nInstructions only.\n' >>"$d/shell/plugins/vgs.ai-usage/README.md"
test_area=offline
row "ordinary Markdown omits the reader whose input pattern covers it" "$d" 0 "" \
  whitespace_check md_refs_check installed_names_check '!node scripts/test-ai-usage.js' '!node scripts/check-comment-logic.js'
"${base_env[@]}" git -C "$d" restore --worktree -- shell/plugins/vgs.ai-usage/README.md

(cd -- "$d" && "${base_env[@]}" node scripts/check-comment-library.js)
plant "$d/$library_child" '.import "CommentSecond.js" as Second' $'// Break the consecutive header imports.\n.import "CommentSecond.js" as Second'
library_status=0
library_error="$(cd -- "$d" && "${base_env[@]}" node scripts/check-comment-library.js 2>&1)" || library_status=$?
if [[ $library_status == 2 && $library_error == 'qml-library: refused: import='*CommentChild.js ]]; then
  ok "the canonical library reader refuses the changed child header"
else
  fail "canonical library reader: status=$library_status output=[$library_error]"
fi
row "a canonical library reader keeps transitive comment reach outside CLI and logic" "$d" 0 "" \
  'node scripts/check-comment-library.js' installed_names_check '!node scripts/test-ai-usage.js' '!node scripts/check-comment-logic.js' \
  '!node scripts/check-comment-unrelated.js' '!scripts/qml-smoke.sh' '!validate: load-unread'
test_area=all
for spec in 'qml-smoke.sh test-qml-smoke.sh' 'smoke/gpu-fence.sh test-gpu-fence.sh' 'qml-unit.sh test-qml-unit.sh'; do
  read -r runner control <<<"$spec"
  "${base_env[@]}" git -C "$d" restore --worktree -- scripts shell
  printf '# harness change\n' >>"$d/scripts/$runner"
  row "$runner selects its harness control" "$d" 0 "" "scripts/$control"
done

d="$tmp/plan-smoke-mutation"; fresh "$d"
cp -- "$repo/scripts/test-smoke-mutate.py" "$d/scripts/test-smoke-mutate.py"
for file in mutate.py startup-controls.py mutation_core.py; do
  printf '# mutation fixture input\n' >"$d/scripts/smoke/$file"
done
mkdir -p "$d/scripts/fixtures/jarvis"
printf '// mutation fixture input\n' >"$d/scripts/fixtures/jarvis/scripted.js"
commit "$d" smoke-mutation
printf '# a changed writer\n' >>"$d/scripts/smoke/mutation_core.py"
test_area=tools
row "the smoke mutation writer selects its registered controls" "$d" 0 "" \
  'python3 scripts/test-smoke-mutate.py' '!validate: selection=full'

d="$tmp/plan-smoke-abandon"; fresh "$d"
cp -- "$repo/scripts/check-smoke-abandon.py" "$repo/scripts/test-check-smoke-abandon.py" "$d/scripts/"
mkdir -p "$d/scripts/smoke/rows"
printf ':\n' >"$d/scripts/smoke/rows/sample.sh"
commit "$d" smoke-abandon
printf '# a changed smoke row\n' >>"$d/scripts/smoke/rows/sample.sh"
row "smoke row source selects the abandonment inventory" "$d" 0 "" \
  'python3 scripts/check-smoke-abandon.py --report' '!python3 scripts/test-check-smoke-abandon.py' '!validate: selection=full'
for input in check-smoke-abandon.py shell_source.py; do
  "${base_env[@]}" git -C "$d" restore --worktree -- scripts
  printf '# a changed input\n' >>"$d/scripts/$input"
  row "$input selects the abandonment inventory and controls" "$d" 0 "" \
    'python3 scripts/check-smoke-abandon.py --report' 'python3 scripts/test-check-smoke-abandon.py' '!validate: selection=full'
done

d="$tmp/plan-runner-updates"; fresh "$d"
mkdir -p "$d/scripts/smoke/rows"
printf '# changed\n' >"$d/scripts/smoke/rows/updates.sh"
test_area=qml test_args=(--changed HEAD --list)
row "updates retains only reached runner controls" "$d" 0 "" '!scripts/test-qml-smoke.sh'
test_args=()

# Give the VPN decisions row command files that read the named fixtures.
vpn_table_owner() { # DIR FILE...
  local dir="$1"
  shift
  {
    printf 'const fs = require("node:fs");\n'
    printf 'fs.readFileSync("scripts/fixtures/vpn/%s");\n' "$@"
  } >"$dir/scripts/test-vpn-logic.js"
}

# Nested smoke row selection, read through the qml-smoke.sh command a
# `--list` prints. The fixture's runner stands in for scripts/qml-smoke.sh
# and lists the rows of its scripts/smoke/rows.list, skipping comments and
# blank lines: the core rows, launcher, notifications and other, each
# reading its own files; no case changes other's, so a plan that reaches
# every other row still names its rows. Variant loads adds an updates row
# that reads a planted widget drawing a planted BarItem.qml and Badge.qml by
# a planted qs.Ui qmldir; markdown adds a jarvis row whose directive names a planted
# plugin's folder, README included; table-owned adds a vpn row that reads
# scripts/fixtures/vpn/details.txt, which the VPN decisions table row owns
# and the nested smoke table row does not; plugin adds a widget row that
# names the planted plugin acme.widget, whose manifest's entry is Panel.qml,
# beside Other.qml that no entry loads and helper.py, residue, judged by a
# stand-in PluginLogic.js that accepts a manifest unless it holds
# `refused`; loader gives the launcher plugin's Panel.qml a Loader whose
# source is computed.
smoke_fixture() { # DIR [VARIANT]
  local dir="$1" variant="${2-}" row
  fresh "$dir"
  mkdir -p "$dir/scripts/smoke/rows" "$dir/shell/Core" "$dir/shell/plugins/acme.launcher" "$dir/shell/plugins/acme.notify" "$dir/shell/plugins/acme.other"
  printf '%s\n' '# The rows, in run order.' '' bar hyprland-consent launcher notifications other start-order auth-sentinel >"$dir/scripts/smoke/rows.list"
  printf '#!/usr/bin/env bash\nif [[ ${1-} == --list-rows ]]; then awk '"'"'!/^#/ && NF'"'"' "$(dirname -- "$0")/smoke/rows.list"; fi\n' >"$dir/scripts/qml-smoke.sh"
  chmod +x "$dir/scripts/qml-smoke.sh"
  printf '# The harness.\n# loads: scripts/smoke/verdict.sh -- the harness reads its verdict\n' >"$dir/scripts/smoke/harness.sh"
  printf 'failures=0\n' >"$dir/scripts/smoke/verdict.sh"
  for row in Bar Consent Start Auth; do printf 'clean\n' >"$dir/shell/Core/$row.qml"; done
  for row in launcher notify other; do printf 'clean\n' >"$dir/shell/plugins/acme.$row/Panel.qml"; done
  printf '# loads: shell/Core/Bar.qml -- the row reads it\n' >"$dir/scripts/smoke/rows/bar.sh"
  printf '# loads: shell/Core/Consent.qml -- the row reads it\n' >"$dir/scripts/smoke/rows/hyprland-consent.sh"
  printf '# loads: shell/Core/Start.qml -- the row reads it\n' >"$dir/scripts/smoke/rows/start-order.sh"
  printf '# loads: shell/Core/Auth.qml -- the row reads it\n' >"$dir/scripts/smoke/rows/auth-sentinel.sh"
  printf '# loads: shell/plugins/acme.launcher/* -- the row reads it\n' >"$dir/scripts/smoke/rows/launcher.sh"
  printf '# loads: shell/plugins/acme.notify/* -- the row reads it\n' >"$dir/scripts/smoke/rows/notifications.sh"
  printf '# loads: shell/plugins/acme.other/* -- the row reads it\n' >"$dir/scripts/smoke/rows/other.sh"
  if [[ $variant == probe ]]; then
    printf '# loads: scripts/smoke/Probe.qml -- the harness installs the probe\n' >>"$dir/scripts/smoke/harness.sh"
    printf '# loads: scripts/smoke/rows/other.sh -- the row reads its state\nipc smoke probeRead\n' >>"$dir/scripts/smoke/rows/launcher.sh"
    printf 'ipc smoke unrelatedRead\n' >>"$dir/scripts/smoke/rows/notifications.sh"
    mkdir -p "$dir/scripts/smoke/fixtures/capture"
    printf 'source "$source_repo/scripts/smoke/fixtures/capture/probe-notifications.sh"\ncheck_probe_notifications\n' >"$dir/scripts/smoke/rows/probe-shell.sh"
    printf 'check_probe_notifications() { ipc smoke probeRead; }\n' >"$dir/scripts/smoke/fixtures/capture/probe-notifications.sh"
    printf 'python3 -B "$repo/scripts/smoke/probe-latency.py"\n' >"$dir/scripts/smoke/rows/probe-python.sh"
    printf 'import subprocess\nsubprocess.run(["vgshell", "ipc", "smoke", "probeRead"], check=True)\n' >"$dir/scripts/smoke/probe-latency.py"
    sed -i 's/^start-order$/probe-shell\nprobe-python\nstart-order/' "$dir/scripts/smoke/rows.list"
    cat >"$dir/scripts/smoke/Probe.qml" <<'QML'
import Quickshell
import Quickshell.Io

Scope {
    id: root
    readonly property int probeValue: 1
    function readProbeValue() {
        return probeValue + 2;
    }
    IpcHandler {
        target: "smoke"
        function probeRead(): int { return root.readProbeValue(); }
        function unrelatedRead(): int { return 42; }
    }
}
QML
  fi
  if [[ $variant == table-owned ]]; then
    mkdir -p "$dir/scripts/fixtures/vpn"
    printf 'details\n' >"$dir/scripts/fixtures/vpn/details.txt"
    vpn_table_owner "$dir" details.txt
    cat >"$dir/scripts/smoke/rows/vpn.sh" <<'ROW'
cat -- "$repo/scripts/fixtures/vpn/details.txt"
ROW
    sed -i 's/^start-order$/vpn\nstart-order/' "$dir/scripts/smoke/rows.list"
  fi
  if [[ $variant == loads ]]; then
    # A planted widget the row reads, which draws a shared BarItem and
    # through it a Badge, each by the qs.Ui qmldir.
    mkdir -p "$dir/shell/plugins/acme.updates" "$dir/shell/Ui/controls" "$dir/shell/Ui/feedback"
    printf 'import qs.Ui\n\nBarItem {}\n' >"$dir/shell/plugins/acme.updates/Widget.qml"
    printf 'module qs.Ui\nBarItem 1.0 controls/BarItem.qml\nBadge 1.0 feedback/Badge.qml\n' >"$dir/shell/Ui/qmldir"
    printf 'import QtQuick\nimport qs.Ui\n\nItem {\n    Badge {}\n}\n' >"$dir/shell/Ui/controls/BarItem.qml"
    printf 'import QtQuick\n\nItem {}\n' >"$dir/shell/Ui/feedback/Badge.qml"
    printf 'cat -- "$repo/shell/plugins/acme.updates/Widget.qml"\n' >"$dir/scripts/smoke/rows/updates.sh"
    sed -i 's/^start-order$/updates\nstart-order/' "$dir/scripts/smoke/rows.list"
  fi
  if [[ $variant == plugin ]]; then
    mkdir -p "$dir/shell/plugins/acme.widget" "$dir/bin/lib"
    printf '{"id": "acme.widget", "entryPoints": {"panel": "Panel.qml"}}\n' >"$dir/shell/plugins/acme.widget/manifest.json"
    printf 'import QtQuick\n\nItem {}\n' | tee "$dir/shell/plugins/acme.widget/Panel.qml" >"$dir/shell/plugins/acme.widget/Other.qml"
    printf 'pass\n' >"$dir/shell/plugins/acme.widget/helper.py"
    printf 'exports.load = file => require(require("path").resolve(file));\n' >"$dir/bin/lib/qml-library.js"
    printf '%s\n' 'exports.CAPABILITIES = [];' 'exports.validateManifest = (manifest, dir) => manifest.refused ? { ok: false, error: "refused" } : { ok: true, manifest };' >"$dir/shell/Core/PluginLogic.js"
    printf 'ipc acme.widget open\n' >"$dir/scripts/smoke/rows/widget.sh"
    sed -i 's/^start-order$/widget\nstart-order/' "$dir/scripts/smoke/rows.list"
  fi
  if [[ $variant == mutation* ]]; then
    mkdir -p "$dir/shell/plugins/vgs.themes" "$dir/scripts/fixtures/jarvis" "$dir/bin/lib"
    cp -- "$repo/scripts/smoke/rows/add-widget.sh" "$dir/scripts/smoke/rows/"
    cp -- "$repo/scripts/smoke/mutate.py" "$repo/scripts/smoke/mutation_core.py" "$dir/scripts/smoke/"
    cp -- "$repo/scripts/fixtures/jarvis/scripted.js" "$dir/scripts/fixtures/jarvis/"
    cp -- "$repo/shell/plugins/vgs.themes/manifest.json" "$dir/shell/plugins/vgs.themes/"
    printf 'import QtQuick\nItem {}\n' >"$dir/$themes_panel"
    printf 'exports.load = file => require(require("path").resolve(file));\n' >"$dir/bin/lib/qml-library.js"
    printf '%s\n' 'exports.CAPABILITIES = [];' 'exports.validateManifest = manifest => ({ ok: true, manifest });' >"$dir/shell/Core/PluginLogic.js"
    if [[ $variant == mutation-started ]]; then
      printf '\nexpect "Themes starts" ok ipc shell setPluginEnabled vgs.themes true\n' >>"$dir/scripts/smoke/rows/add-widget.sh"
    fi
    sed -i 's/^start-order$/add-widget\nstart-order/' "$dir/scripts/smoke/rows.list"
  fi
  if [[ $variant == loader ]]; then
    printf 'import QtQuick\n\nLoader {\n    source: view + ".qml"\n}\n' >"$dir/shell/plugins/acme.launcher/Panel.qml"
  fi
  if [[ $variant == markdown ]]; then
    # A planted plugin whose folder the row names, with a README.
    mkdir -p "$dir/shell/plugins/acme.jarvis"
    printf 'clean\n' >"$dir/shell/plugins/acme.jarvis/Service.qml"
    printf '# Jarvis\n' >"$dir/shell/plugins/acme.jarvis/README.md"
    printf '# loads: shell/plugins/acme.jarvis/* -- the row reads its plugin\n' >"$dir/scripts/smoke/rows/jarvis.sh"
    sed -i 's/^start-order$/jarvis\nstart-order/' "$dir/scripts/smoke/rows.list"
  fi
  "${base_env[@]}" git -C "$dir" add -A
  # Rows whose command files read the smoke rows run on a change to them;
  # their stand-ins pass.
  printf 'raise SystemExit(0)\n' | tee "$dir/scripts/test-smoke-dumps.py" >"$dir/scripts/check-smoke-hidden.py"
  "${base_env[@]}" git -C "$dir" add -A
  "${base_env[@]}" git -C "$dir" commit -q -m smoke-rows
}
smoke_core='bar,hyprland-consent'
smoke_tail='start-order,auth-sentinel'
smoke_launcher="scripts/qml-smoke.sh --rows $smoke_core,launcher,$smoke_tail"
smoke_notify="scripts/qml-smoke.sh --rows $smoke_core,notifications,$smoke_tail"
smoke_both="scripts/qml-smoke.sh --rows $smoke_core,launcher,notifications,$smoke_tail"
themes_panel="shell/plugins/vgs.themes/$(node -p 'require(process.argv[1]).entryPoints.panel' "$repo/shell/plugins/vgs.themes/manifest.json")"
# name|changed path|wanted plan, empty for no nested smoke|fixture
# variant|a line its stderr must hold, or empty
smoke_cases=(
  "a shared component selects the rows that draw it through another file|shell/Ui/feedback/Badge.qml|scripts/qml-smoke.sh --rows $smoke_core,updates,$smoke_tail|loads|"
  "a plugin README selects no row whose directive names its folder|shell/plugins/acme.jarvis/README.md||markdown|"
  "a path another table row owns selects the smoke rows that read it|scripts/fixtures/vpn/details.txt|scripts/qml-smoke.sh --rows $smoke_core,vpn,$smoke_tail|table-owned|"
  "a plugin's entry selects the row that names its id|shell/plugins/acme.widget/Panel.qml|scripts/qml-smoke.sh --rows $smoke_core,widget,$smoke_tail|plugin|"
  "a plugin's residue selects the row that names its id|shell/plugins/acme.widget/helper.py|scripts/qml-smoke.sh --rows $smoke_core,widget,$smoke_tail|plugin|"
  "a plugin file no entry loads selects no row that names its id|shell/plugins/acme.widget/Other.qml|scripts/qml-smoke.sh --rows $smoke_core,$smoke_tail|plugin|"
  "a sandbox recipe for Themes does not select Add Widget|$themes_panel|scripts/qml-smoke.sh --rows $smoke_core,$smoke_tail|mutation|"
  "starting Themes makes its panel select Add Widget|$themes_panel|scripts/qml-smoke.sh --rows $smoke_core,add-widget,$smoke_tail|mutation-started|"
  "a computed Loader source leaves the rows that load its file untraced|shell/plugins/acme.other/Panel.qml|scripts/qml-smoke.sh --rows $smoke_core,launcher,other,$smoke_tail|loader|validate: load-unread path=shell/plugins/acme.launcher/Panel.qml line=4 site=loader-source"
)
for i in "${!smoke_cases[@]}"; do
  IFS='|' read -r name file wanted variant line <<<"${smoke_cases[i]}"
  d="$tmp/smoke-rows-$i"; smoke_fixture "$d" "$variant"
  # A comment, so the changed stand-in runner still lists its rows.
  printf '# changed\n' >>"$d/$file"
  # These cases prove ordinary input reach, not the text-only exception,
  # so the change is a mixed one.
  [[ $variant == loads ]] || printf '# mixed change\n' >>"$d/kendex.settings.toml"
  status=0
  out="$(cd -- "$d" && "${base_env[@]}" bash scripts/validate qml --changed HEAD --list 2>"$tmp/smoke-rows.err")" || status=$?
  plan="$(grep '^scripts/qml-smoke.sh' <<<"$out" || true)"
  if [[ $status == 0 && $plan == "$wanted" ]] && { [[ -z $line ]] || grep -qxF -e "$line" "$tmp/smoke-rows.err"; }; then
    ok "$name"
  else
    fail "$name: exit=$status plan=$plan"; sed 's/^/        /' "$tmp/smoke-rows.err"
  fi
done

# A shared view can qualify on complete visual operands: literals, and a
# token swapped for another of its group. A reached nested row, which
# would check that view, remains in the main area's full plan. The token
# table is the shipped one, read through its owner.
d="$tmp/visual-text"; smoke_fixture "$d" table-owned
panel=shell/plugins/acme.launcher/Panel.qml
mkdir -p "$d/shell/Commons"
cp -- "$repo/shell/Commons/Tokens.js" "$repo/shell/Commons/ThemeLogic.js" "$repo/shell/Commons/Glass.js" "$d/shell/Commons/"
cp -- "$repo/bin/lib/qml-library.js" "$d/bin/lib/"
cp -- "$repo/scripts/check-design-tokens.py" "$d/scripts/"
printf 'module qs.Commons\nsingleton Theme 1.0 Theme.qml\n' >"$d/shell/Commons/qmldir"
printf 'pragma Singleton\nimport Quickshell\n\nSingleton {\n    readonly property var radius: ({})\n}\n' >"$d/shell/Commons/Theme.qml"
cat >"$d/$panel" <<'QML'
import QtQuick
import qs.Commons

Rectangle {
    id: card
    border.color: Theme.color.border
    radius: Theme.radius.sm
    z: Theme.space.xs
    width: 30
        + card.border.width
    implicitHeight: card.width + 12

    Text {
        text: "Before"
    }

    property string templateContents: `
        radius: 40
    `
    onWidthChanged: {
        text: "Handler";
    }
}
QML
commit "$d" view
cp -a -- "$d" "$tmp/visual-restack"
test_area=all test_args=(--changed HEAD --list)
plant "$d/$panel" 'Theme.radius.sm' 'Theme.radius.md'
plant "$d/$panel" 'text: "Before"' 'text: "After"'
row "a token swap and displayed text select offline checks and QML units" "$d" 0 "" \
  'validate: selection=visual-text' whitespace_check md_refs_check 'scripts/qml-unit.sh --offscreen' 'scripts/qml-unit.sh --shaders' \
  '!scripts/qml-smoke.sh' '!scripts/test-qml-unit.sh'
test_area=offline
row "the offline area includes QML units for a styling diff" "$d" 0 "" \
  'scripts/qml-unit.sh --offscreen' 'scripts/qml-unit.sh --shaders' '!scripts/qml-smoke.sh' '!scripts/test-qml-unit.sh'
test_args=(--full --list)
row "the full offline area includes QML units" "$d" 0 "" 'scripts/qml-unit.sh --offscreen' 'scripts/qml-unit.sh --shaders' '!scripts/qml-smoke.sh'
test_area=qml
row "the full batch area keeps the nested smoke runner" "$d" 0 "" scripts/qml-smoke.sh
test_area=all test_args=(--changed HEAD --list)
printf 'different test input\n' >"$d/scripts/fixtures/vpn/details.txt"
row "a styling diff mixed with a text fixture retains ordinary input reach" "$d" 0 "" \
  "scripts/qml-smoke.sh --rows $smoke_core,launcher,vpn,$smoke_tail" '!validate: selection=visual-text'
"${base_env[@]}" git -C "$d" restore --worktree -- "$panel" scripts/fixtures/vpn/details.txt
for spec in 'computed binding|card.width + 12|card.width + 16' \
            'multiline binding operand|width: 30|width: 32' \
            'multiline template contents|radius: 40|radius: 80' \
            'JavaScript handler label|"Handler"|"New handler"' \
            'token path the table lacks|Theme.radius.sm|Theme.radius.huge' \
            'token from another group|Theme.radius.sm|Theme.space.sm' \
            'token of a property outside the visual set|Theme.space.xs|Theme.space.sm'; do
  IFS='|' read -r kind old new <<<"$spec"
  plant "$d/$panel" "$old" "$new"
  row "a changed $kind selects the nested readers" "$d" 0 "" \
    "scripts/qml-smoke.sh --rows $smoke_core,launcher,$smoke_tail"
  "${base_env[@]}" git -C "$d" restore --worktree -- "$panel"
done

# A qmldir can give a local type a standard visual name. Its value may
# have arbitrary behavior even though the changed line looks like styling.
printf 'Rectangle 1.0 Custom.qml\n' >"$d/${panel%/*}/qmldir"
printf 'import QtQuick\nItem { property int radius: 0 }\n' >"$d/${panel%/*}/Custom.qml"
commit "$d" shadow-type
plant "$d/$panel" 'Theme.radius.sm' 'Theme.radius.md'
row "a locally named visual type retains ordinary input reach" "$d" 0 "" \
  "scripts/qml-smoke.sh --rows $smoke_core,launcher,$smoke_tail"

# A restack whose reach cannot be read, here through an untraced smoke
# row, keeps the full area even though the diff qualifies on its own.
d="$tmp/visual-restack"
printf '# loads: absent -- the row has no readable input set\n' >>"$d/scripts/smoke/rows/other.sh"
commit "$d" untraced
validated="$("${base_env[@]}" git -C "$d" rev-parse HEAD)"
"${base_env[@]}" git -C "$d" checkout -q trunk
printf '# Incoming\n' >"$d/docs/incoming.md"
commit "$d" main
"${base_env[@]}" git -C "$d" update-ref refs/remotes/origin/trunk HEAD
"${base_env[@]}" git -C "$d" checkout -q feature
"${base_env[@]}" git -C "$d" rebase -q trunk
plant "$d/$panel" 'Theme.radius.sm' 'Theme.radius.md'
test_args=(--changed "$validated" --list)
row_re "a styling diff with an unreadable restack reach selects the full area" "$d" 0 "" \
  'validate: selection=full reason=diff-unreadable' '%^scripts/qml-smoke[.]sh( --rows .*)?$' '!validate: selection=visual-text'
test_args=(--changed HEAD --list)

# Instruction Markdown under shell/ is no product input.
d="$tmp/instructions"; fresh "$d"
mkdir -p "$d/shell/Ui"
printf '# Ui\n' >"$d/shell/Ui/AGENTS.md"
commit "$d" instructions
printf '\nA rule.\n' >>"$d/shell/Ui/AGENTS.md"
row "instruction Markdown under shell selects text checks" "$d" 0 "" \
  whitespace_check md_refs_check '!scripts/qml-unit.sh' '!scripts/qml-smoke.sh'

# Probe-local edits reach the direct caller and its state producer, a
# sourced shell helper, and a first-hop Python caller, but not the
# independent notification row. The seam cases both leave a named
# caller on the attributable side, so no-caller fallback cannot pass them.
probe_value='    readonly property int probeValue: 1'
# name|fixture setup|old text|new text (\n is a line break)|plan scope
probe_cases=(
  "a probe function reaches its IPC callers||return probeValue + 2;|return probeValue + 3;|scoped"
  "a probe property reaches its IPC callers||probeValue: 1|probeValue: 4|scoped"
  "a probe IPC function reaches its rows||return root.readProbeValue();|return root.readProbeValue() + 1;|scoped"
  "a top-level probe edit reaches every row||target: \"smoke\"|target: \"changed\"|all"
  "a probe hunk with no attributable old side reaches every row|old-side|    id: root|    id: root\\n$probe_value|all"
  "a probe hunk with no attributable new side reaches every row||$probe_value\\n||all"
  "a startup use of a changed probe function reaches every row|startup|return probeValue + 2;|return probeValue + 3;|all"
  "an unreadable probe comparison reaches every row|unread|return probeValue + 2;|return probeValue + 3;|all"
)
for i in "${!probe_cases[@]}"; do
  IFS='|' read -r name setup old new scope <<<"${probe_cases[i]}"
  d="$tmp/probe-reach-$i"; smoke_fixture "$d" probe
  probe="$d/scripts/smoke/Probe.qml"
  probe_env=()
  case "$setup" in
    old-side) plant "$probe" "$probe_value"$'\n' ''; commit "$d" probe-without-property ;;
    startup)
      plant "$probe" '    id: root' $'    id: root\n    Component.onCompleted: root.readProbeValue()'
      commit "$d" probe-startup-caller ;;
    unread)
      # Fail only the probe reader's comparison. The outer selector still
      # sees the changed file, and the failed comparison emits a valid hunk
      # to catch an implementation that ignores the producer's exit status.
      probe_bin="$tmp/probe-bin-$i"
      mkdir -- "$probe_bin"
      cat >"$probe_bin/git" <<'SH'
#!/usr/bin/env bash
if [[ ${1-} == diff && ${2-} == --no-ext-diff && ${*: -1} == scripts/smoke/Probe.qml ]]; then
  "$REAL_GIT" "$@" || exit "$?"
  exit 1
fi
exec "$REAL_GIT" "$@"
SH
      chmod +x "$probe_bin/git"
      probe_env=(PATH="$probe_bin:$(dirname -- "$node_bin"):$PATH" REAL_GIT="$(command -v git)") ;;
  esac
  plant "$probe" "${old//\\n/$'\n'}" "${new//\\n/$'\n'}"
  wanted='scripts/qml-smoke.sh'
  [[ $scope != scoped ]] || wanted+=" --rows $smoke_core,launcher,other,probe-shell,probe-python,$smoke_tail"
  status=0
  out="$(cd -- "$d" && "${base_env[@]}" "${probe_env[@]}" bash scripts/validate qml --changed HEAD --list 2>"$tmp/probe-reach.err")" || status=$?
  plan="$(grep '^scripts/qml-smoke.sh' <<<"$out" || true)"
  if [[ $status == 0 && $plan == "$wanted" ]] &&
      { [[ $scope != all ]] || grep -qxF 'validate: smoke-rows=all reason=harness-input path=scripts/smoke/Probe.qml' "$tmp/probe-reach.err"; }; then
    ok "$name"
  else
    fail "$name: exit=$status plan=$plan"; sed 's/^/        /' "$tmp/probe-reach.err"
  fi
done

# The self-check row `validation inputs are read` sees malformed smoke
# directives and unexplained table patterns. It prints the operation that
# fails if the capability judge refuses a manifest or node is missing.
# name|fixture variant|control to plant, if any|file to plant
# in|line to append|wanted exit|wanted line
reads_cases=(
  "the self-check passes the neutral fixture|||||0|"
  "a malformed harness directive fails the self-check|||scripts/smoke/harness.sh|# loads: scripts/smoke/verdict.sh|1|validate: smoke-input malformed path=scripts/smoke/harness.sh line=3; fix the directive: loads: GLOB [GLOB...] -- REASON"
  "a malformed row directive beside a harness site fails the self-check||site|scripts/smoke/rows/other.sh|# loads: shell/plugins/acme.other/Panel.qml|1|validate: smoke-input malformed path=scripts/smoke/rows/other.sh line=2; fix the directive: loads: GLOB [GLOB...] -- REASON"
  "a manual table input needs a reason||reason|||1|validate: table-input row=unreasoned control reason=missing"
  "a refused manifest reports the capability judge's exit|plugin||shell/plugins/acme.widget/manifest.json|{\"refused\": true}|77|smoke-reads: reading=unfinished reason=qml-loads-failed operation=capability-manifests status=1 "
  "missing node names the capability judge operation|plugin|no-node|||77|smoke-reads: reading=unfinished reason=qml-loads-failed operation=capability-manifests cause=node-missing"
)
for i in "${!reads_cases[@]}"; do
  IFS='|' read -r name variant site file text wanted line <<<"${reads_cases[i]}"
  d="$tmp/smoke-reads-$i"; smoke_fixture "$d" "$variant"
  extra_env=()
  if [[ $site == site ]]; then
    printf '%s\n' 'harness_dir="$repo/scripts/smoke"' 'harness_name="$(harness_pick)"' 'python3 "$harness_dir/$harness_name.py"' >>"$d/scripts/smoke/harness.sh"
  elif [[ $site == reason ]]; then
    plant "$d/scripts/validate" $'rows=(\n' $'rows=(\n  "logic|unreasoned control|true|scripts/fixtures/probe.py"\n'
  elif [[ $site == no-node ]]; then
    tool_bin="$tmp/path-without-node"
    mkdir -p "$tool_bin"
    for tool in awk bash dirname env git mktemp nproc python3 readlink sed; do
      ln -s -- "$(command -v "$tool")" "$tool_bin/$tool"
    done
    extra_env=(PATH="$tool_bin")
  fi
  if [[ $file == */manifest.json ]]; then printf '%s\n' "$text" >"$d/$file"; elif [[ -n $file ]]; then printf '%s\n' "$text" >>"$d/$file"; fi
  status=0
  out="$(cd -- "$d" && "${base_env[@]}" "${extra_env[@]}" bash scripts/validate --row HEAD -1 -- smoke_reads_named 2>&1)" || status=$?
  if [[ $status == "$wanted" ]] && { [[ -z $line ]] || grep -qF -e "$line" <<<"$out"; }; then
    ok "$name"
  else
    fail "$name: exit=$status want=$wanted"; sed 's/^/        /' <<<"$out"
  fi
done

# A load the reading cannot read selects its row. The dyn row runs the
# stand-in its dyn_pick names, a computed path under scripts/fixtures/vpn/,
# which the VPN decisions row owns and the nested smoke row's inputs do not
# hold. Unread, the row's reach cannot be traced: the nested smoke runs it
# on a change no row's inputs hold and names the site. Covered by a
# directive, the row is traced: a change to a stand-in selects it, and one
# to another file of the folder selects no nested smoke.
# name|directive|changed path|wanted plan|wanted line
dyn_cases=(
  "a load the reading cannot read selects its row||scripts/fixtures/vpn/b.py|scripts/qml-smoke.sh --rows $smoke_core,dyn,$smoke_tail|validate: load-unread path=scripts/smoke/rows/dyn.sh line=3 site=path"
  "a directive over a computed load traces its row|# loads: scripts/fixtures/vpn/*.py -- dyn_pick names the stand-in|scripts/fixtures/vpn/b.py|scripts/qml-smoke.sh --rows $smoke_core,dyn,$smoke_tail|"
  "a traced row's unread folder file selects no nested smoke|# loads: scripts/fixtures/vpn/*.py -- dyn_pick names the stand-in|scripts/fixtures/vpn/details.txt||"
)
for i in "${!dyn_cases[@]}"; do
  IFS='|' read -r name directive file wanted line <<<"${dyn_cases[i]}"
  d="$tmp/smoke-dyn-$i"; smoke_fixture "$d"
  mkdir -p "$d/scripts/fixtures/vpn"
  printf 'pass\n' | tee "$d/scripts/fixtures/vpn/a.py" >"$d/scripts/fixtures/vpn/b.py"
  printf 'details\n' >"$d/scripts/fixtures/vpn/details.txt"
  vpn_table_owner "$d" a.py b.py details.txt
  printf '%s\n' 'dyn_dir="$repo/scripts/fixtures/vpn"' 'dyn_name="$(dyn_pick)"' ${directive:+"$directive"} 'python3 "$dyn_dir/$dyn_name.py"' >"$d/scripts/smoke/rows/dyn.sh"
  sed -i 's/^start-order$/dyn\nstart-order/' "$d/scripts/smoke/rows.list"
  "${base_env[@]}" git -C "$d" add -A
  "${base_env[@]}" git -C "$d" commit -q -m dyn
  printf '# changed\n' >>"$d/$file"
  printf '# mixed change\n' >>"$d/kendex.settings.toml"
  status=0
  out="$(cd -- "$d" && "${base_env[@]}" bash scripts/validate qml --changed HEAD --list 2>"$tmp/smoke-dyn.err")" || status=$?
  plan=""
  if plan="$(sed -n '/^scripts\/qml-smoke.sh/p' <<<"$out")" && [[ $status == 0 && $plan == "$wanted" ]] && { [[ -z $line ]] || grep -qxF -e "$line" "$tmp/smoke-dyn.err"; }; then
    ok "$name"
  else
    fail "$name: exit=$status plan=$plan"; sed 's/^/        /' "$tmp/smoke-dyn.err"
  fi
done

# A fix round after a rebase: the lane validated its launcher change at
# $lane, main then changed acme.notify, the lane rebased onto it and edits
# launcher again. --changed $lane selects the lane's own paths only.
d="$tmp/smoke-rebase"; smoke_fixture "$d"
"${base_env[@]}" git -C "$d" branch -q -f trunk HEAD
"${base_env[@]}" git -C "$d" update-ref refs/remotes/origin/trunk HEAD
printf 'lane\n' >>"$d/shell/plugins/acme.launcher/Panel.qml"
"${base_env[@]}" git -C "$d" commit -q -am lane
lane="$("${base_env[@]}" git -C "$d" rev-parse HEAD)"
"${base_env[@]}" git -C "$d" checkout -q trunk
printf 'main\n' >>"$d/shell/plugins/acme.notify/Panel.qml"
"${base_env[@]}" git -C "$d" commit -q -am main
"${base_env[@]}" git -C "$d" update-ref refs/remotes/origin/trunk HEAD
"${base_env[@]}" git -C "$d" checkout -q feature
"${base_env[@]}" git -C "$d" rebase -q trunk
printf 'fix\n' >>"$d/shell/plugins/acme.launcher/Panel.qml"
status=0
out="$(cd -- "$d" && "${base_env[@]}" bash scripts/validate qml --changed "$lane" --list 2>"$tmp/smoke-rebase.err")" || status=$?
plan="$(grep '^scripts/qml-smoke.sh' <<<"$out" || true)"
if [[ $status == 0 && $plan == "$smoke_launcher" ]]; then
  ok "a fix round after a rebase selects the lane's own paths"
else
  fail "a fix round after a rebase selects the lane's own paths: exit=$status plan=$plan"; sed 's/^/        /' "$tmp/smoke-rebase.err"
fi

# A tracked-file list whose git command fails runs every row and names why,
# even when the command wrote the whole list first. The git stand-in fails
# only that read, `git ls-files -z`, and passes every other call through.
real_git="$(command -v git)"
mkdir -p "$tmp/failing-ls-files"
printf '#!/bin/sh\nif [ "$*" = "ls-files -z" ]; then "%s" ls-files -z; exit 1; fi\nexec "%s" "$@"\n' "$real_git" "$real_git" >"$tmp/failing-ls-files/git"
chmod +x "$tmp/failing-ls-files/git"
d="$tmp/smoke-rows-tracked-list"; smoke_fixture "$d"
printf '# changed\n' >>"$d/shell/plugins/acme.launcher/Panel.qml"
test_area=qml test_args=(--changed HEAD --list)
row "a tracked-file list whose read fails runs every row" "$d" 0 "PATH=$tmp/failing-ls-files:$(dirname -- "$node_bin"):$PATH" \
  "scripts/qml-smoke.sh" "validate: smoke-rows=all reason=tracked-list-unreadable"
test_args=()

# The row records. A lane's run is stopped while the nested smoke runs, and
# the next run on the lane's tree reruns only what did not end. The
# fixture's smoke stand-in writes what scripts/qml-smoke.sh and harness.sh
# write for the records under VGS_SMOKE_RESULTS_DIR: each row's partial
# record, result, judge readings and row-secs line, and the attempt's
# outside-failures and closing reading. The row named in .git/hang reports
# its PIDs in .git/hung and waits to be stopped; on its TERM it takes the
# closing reading itself, or, under the .git/teardown knob, ends through
# the real teardown.sh, whose closing reading the real
# qml_smoke_judge_reading writes once its TERM-then-KILL wait is over. The
# fatal-controls stand-in, which validate starts only once the nested
# smoke row has ended, writes .git/controls-started as it starts. The
# lane's change stays uncommitted and --changed HEAD scopes the runs to it.
# A control is a copy of validate with OLD replaced by NEW.
reuse_fixture() { # DIR [OLD NEW]
  local dir="$1"
  smoke_fixture "$dir"
  if [[ $# -eq 3 ]]; then plant "$dir/scripts/validate" "$2" "$3"; fi
  # Observe the production wait without changing its lifetime or outcome.
  plant "$dir/scripts/validate" $'rows_wait() {\n' $'rows_wait() {\n  : > "$(git rev-parse --git-dir)/group-wait"\n'
  cat >"$dir/scripts/qml-smoke.sh" <<'SH'
#!/usr/bin/env bash
list="$(dirname -- "$0")/smoke/rows.list"
if [[ ${1-} == --list-rows ]]; then awk '!/^#/ && NF' "$list"; exit 0; fi
git_dir="$(git rev-parse --absolute-git-dir)"
hang="$(cat -- "$git_dir/hang" 2>/dev/null || true)"
rows=",${2-},"
driver="$(mktemp -d "${VGS_SMOKE_RESULTS_DIR:?}/qml-smoke-resume.XXXXXX")"
a="$driver/1"
mkdir -p "$a/results" "$a/partial"
printf '0\0' >"$a/outside-failures"
close() { printf -- '- close 0 0 intact\n' >>"$a/judge-readings"; }
for row in $(awk '!/^#/ && NF' "$list"); do
  [[ $rows == ,, || $rows == *",$row,"* ]] || continue
  printf '%s start 0 0 intact\n' "$row" >>"$a/judge-readings"
  printf '0\0' >"$a/partial/$row"
  if [[ $row == "$hang" ]]; then
    if [[ -e $git_dir/teardown ]]; then
      # The real teardown takes the closing reading through the real reader
      # as this process ends on the stop's TERM.
      qml_smoke_attempt=$a pgids=() source_repo="$git_dir/real"
      smoke_judge_reading() { printf '0 0 intact\n'; }
      source "$source_repo/scripts/smoke/judge-reading.sh"
      source "$source_repo/scripts/smoke/teardown.sh"
    else
      trap 'close; kill "$waiting" 2>/dev/null; exit 143' TERM
    fi
    sleep 600 &
    waiting=$!
    printf '%s %s\n' "$$" "$waiting" >"$git_dir/hung"
    wait "$waiting"
  fi
  printf '%s end 0 0 intact\n' "$row" >>"$a/judge-readings"
  printf 'qml-smoke: row-secs row=%s secs=3 cpu_some_pct=0.1 load1=0.1\n' "$row" >>"$a/run.log"
  printf '0\0' >"$a/results/$row"
done
close
SH
  printf '#!/usr/bin/env bash\n: >"$(git rev-parse --absolute-git-dir)/controls-started"\n' >"$dir/scripts/test-qml-smoke.sh"
  chmod +x "$dir/scripts/test-qml-smoke.sh"
  commit "$dir" stand-ins
  # The real teardown and closing-reading writer, which the smoke stand-in
  # sources under the teardown knob, with a world check that passes. They
  # sit in the git directory, so no input of the lane's tree changes.
  local real="$dir/.git/real/scripts/smoke"
  mkdir -p -- "$real"
  cp -- "$repo/scripts/smoke/teardown.sh" "$real/teardown.sh"
  sed -n '/^qml_smoke_judge_reading() {/,/^}/p' "$repo/scripts/qml-smoke.sh" >"$real/judge-reading.sh"
  grep -q '^qml_smoke_judge_reading() {' "$real/judge-reading.sh" ||
    fail "$dir: scripts/qml-smoke.sh holds no qml_smoke_judge_reading"
  printf '#!/bin/sh\n[ "$1" = --check ]\n' >"$real/gpu-fence.sh"
  chmod +x "$real/gpu-fence.sh"
  printf 'lane\n' >>"$dir/shell/plugins/acme.launcher/Panel.qml"
  printf 'lane\n' >>"$dir/shell/plugins/acme.notify/Panel.qml"
  # The fatal-controls row runs after the nested smoke.
  printf '# lane\n' >>"$dir/scripts/test-qml-smoke.sh"
}
# reuse_cut DIR SIGNAL [ENV...]: run `validate qml --changed HEAD` in DIR,
# with each NAME=VALUE of ENV, until the notifications row reports that it
# waits, then stop validate. SIGNAL TERM sends validate a TERM. SIGNAL UNIT
# stops the run as a unit's stop does (systemd.kill(5),
# KillMode=control-group): validate runs in a session of its own, and every
# process of that session gets a TERM at once, validate's first, as the
# unit holds them in the order they started, so a row's leader ends with
# the rest of its group. SIGNAL LEADER forces the other order of that stop:
# it TERMs only the nested smoke row's leader, waits until validate has
# reaped it and entered the group wait (or the control started the next
# row too soon), and only then TERMs the stand-in and its wait, whose
# teardown then takes the closing reading; validate then ends by itself,
# red for the stopped row. Asserts the exit SIGNAL gives. SIGNAL `-` lets
# the run end by itself. The run's log is DIR.cut.log.
reuse_cut() { # DIR SIGNAL [ENV...]
  local dir="$1" signal="$2" git_dir pid tick status=0 want=143 sid stat file leader
  local -a hung fields members launch=(bash) cut_env=("${@:3}")
  git_dir="$("${base_env[@]}" git -C "$dir" rev-parse --absolute-git-dir)"
  [[ $signal == - ]] || printf 'notifications\n' >"$git_dir/hang"
  # -w: setsid forks when its caller leads a group, and then waits for it.
  [[ $signal != UNIT ]] || launch=(setsid -w bash)
  (cd -- "$dir" && exec "${base_env[@]}" "${cut_env[@]}" "${launch[@]}" scripts/validate qml --changed HEAD) >"$dir.cut.log" 2>&1 &
  pid=$!
  if [[ $signal == - ]]; then
    wait "$pid" || true
    return 0
  fi
  # A bound on the wait for the reported state, not a reading.
  for ((tick = 0; tick < 600; tick++)); do
    if [[ -s $git_dir/hung ]] || ! kill -0 "$pid" 2>/dev/null; then break; fi
    sleep 0.1
  done
  if [[ ! -s $git_dir/hung ]]; then
    fail "$dir: the stand-in notifications never waited"; sed 's/^/        /' "$dir.cut.log"
    kill -KILL "$pid" 2>/dev/null || true; wait "$pid" || true; return 0
  fi
  if [[ $signal == UNIT ]]; then
    # The session is the one setsid made: the stand-in's, led by validate,
    # which is this job or its one child, and never this suite's own.
    read -r -a hung <"$git_dir/hung"
    read -r stat <"/proc/${hung[0]}/stat" && read -r -a fields <<<"${stat##*) }" && sid=${fields[3]}
    read -r stat <"/proc/$$/stat" && read -r -a fields <<<"${stat##*) }"
    if [[ -z ${sid-} || $sid == "${fields[3]}" ]] || ! read -r stat <"/proc/$sid/stat" ||
       { read -r -a fields <<<"${stat##*) }"; [[ $sid != "$pid" && ${fields[1]} != "$pid" ]]; }; then
      fail "$dir: the cut run's session is not validate's own"
      kill -KILL "$pid" "${hung[@]}" 2>/dev/null || true; wait "$pid" || true; return 0
    fi
    members=()
    for file in /proc/[0-9]*/stat; do
      read -r stat 2>/dev/null <"$file" || continue
      read -r -a fields <<<"${stat##*) }"
      file="${file#/proc/}"
      [[ ${fields[3]} != "$sid" || ${file%/stat} == "$sid" ]] || members+=("${file%/stat}")
    done
    ((${#members[@]} == 0)) || mapfile -t members < <(printf '%s\n' "${members[@]}" | sort -n)
    # A member may end before its turn; the TERM reaches every other.
    kill -TERM -- "$sid" "${members[@]}" 2>/dev/null || true
  elif [[ $signal == LEADER ]]; then
    want=1
    # The leader leads the stand-in's group and is validate's own child.
    read -r -a hung <"$git_dir/hung"
    leader=""
    read -r stat <"/proc/${hung[0]}/stat" && read -r -a fields <<<"${stat##*) }" && leader=${fields[2]}
    if [[ -z $leader || $leader == "${hung[0]}" ]] || ! read -r stat <"/proc/$leader/stat" ||
       { read -r -a fields <<<"${stat##*) }"; [[ ${fields[1]} != "$pid" ]]; }; then
      fail "$dir: the stand-in's group is not led by a child of validate"
      kill -KILL "$pid" "${hung[@]}" 2>/dev/null || true; wait "$pid" || true; return 0
    fi
    kill -TERM "$leader"
    # A bound on the wait for the reported states, not a reading.
    for ((tick = 0; tick < 600; tick++)); do
      [[ -e /proc/$leader || ( ! -e $git_dir/group-wait && ! -e $git_dir/controls-started ) ]] || break
      sleep 0.1
    done
    if [[ -e /proc/$leader || ( ! -e $git_dir/group-wait && ! -e $git_dir/controls-started ) ]]; then
      fail "$dir: validate never reaped the smoke row's leader and handled its group"
      kill -KILL "$pid" "${hung[@]}" 2>/dev/null || true; wait "$pid" || true; return 0
    fi
    if [[ -e $git_dir/controls-started ]]; then
      [[ -e $git_dir/expect-no-wait ]] || fail "$dir: the next row started before the smoke group ended"
    else
      [[ ! -e $git_dir/expect-no-wait ]] || fail "$dir: the no-wait control unexpectedly waited for the group"
    fi
    kill -TERM "${hung[@]}" 2>/dev/null || true
  else
    kill -s "$signal" "$pid"
  fi
  # The redirection keeps bash's own report of a killed job off the log.
  { wait "$pid"; } 2>/dev/null || status=$?
  rm -f -- "${git_dir:?}/hang" "${git_dir:?}/hung" "${git_dir:?}/teardown" "${git_dir:?}/controls-started" "${git_dir:?}/tree-fail"
  [[ $status == "$want" ]] || { fail "$dir: the cut run exited $status, not $want"; sed 's/^/        /' "$dir.cut.log"; }
}
# The tree-fail knob's git stand-in: it fails `git write-tree` while the
# knob and the waiting stand-in's report are both in the git directory, so
# the run reads its start tree and not its end tree, and passes every other
# call through.
mkdir -p "$tmp/failing-write-tree"
printf '#!/bin/sh\nif [ "${1-}" = write-tree ] && g="$("%s" rev-parse --absolute-git-dir)" && [ -e "$g/tree-fail" ] && [ -s "$g/hung" ]; then exit 128; fi\nexec "%s" "$@"\n' "$real_git" "$real_git" >"$tmp/failing-write-tree/git"
chmod +x "$tmp/failing-write-tree/git"
# name|signal|knob|control|wanted lines, ^ between them. A control
# collect-first collects the records before the rows stop; reaped collects
# a smoke row as validate reaps its leader, before its group ends.
reuse_cases=(
  "a run its unit stops during a smoke row keeps the smoke rows that ended before the stop|UNIT|teardown||validate: reused secs=3 smoke=launcher^validate: rerun secs=unknown smoke=notifications^$smoke_notify"
  "control: a unit's stop collected before the closing reading keeps no smoke row|UNIT|teardown|collect-first|validate: rerun secs=3 smoke=launcher^$smoke_both"
  "a stop whose smoke row leader validate reaps before the closing reading keeps the smoke rows that ended before it|LEADER|teardown||validate: reused secs=3 smoke=launcher^validate: rerun secs=unknown smoke=notifications^$smoke_notify"
  "control: a smoke row collected as validate reaps its leader keeps no smoke row|LEADER|teardown|reaped|validate: rerun secs=3 smoke=launcher^$smoke_both"
  "a cut run whose end tree cannot be read keeps the rows it finished and reruns the open one|TERM|tree-fail||validate: reused secs=3 smoke=launcher^validate: rerun secs=unknown smoke=notifications^$smoke_notify"
)
reuse_case() { # SPEC
  local name signal knob mutant wanted d git_dir
  local -a lines cut_env=()
  IFS='|' read -r name signal knob mutant wanted <<<"$1"
  d="$tmp/reuse-${name//[^a-z]/-}"
  case "$mutant" in
    collect-first) reuse_fixture "$d" "trap 'set +e; stop_rows; records_finish; " "trap 'set +e; records_finish; stop_rows; " ;;
    reaped) reuse_fixture "$d" '      rows_wait "$pid"' '      :' ;;
    *) reuse_fixture "$d" ;;
  esac
  git_dir="$("${base_env[@]}" git -C "$d" rev-parse --absolute-git-dir)"
  : >"$git_dir/$knob"
  [[ $knob != tree-fail ]] || cut_env=("PATH=$tmp/failing-write-tree:$(dirname -- "$node_bin"):$PATH")
  [[ $mutant != reaped ]] || : >"$git_dir/expect-no-wait"
  reuse_cut "$d" "$signal" "${cut_env[@]}"
  if [[ $knob == tree-fail ]] && { ! grep -q '^validate: row-records=kept reason=end-tree-unreadable tree=[0-9a-f]' "$d.cut.log" ||
       grep -q '^validate: row-records=void' "$d.cut.log"; }; then
    fail "$name: the cut run did not keep its records on its start tree"
  fi
  IFS='^' read -r -a lines <<<"$wanted"
  test_area=qml test_args=(--changed HEAD --list)
  row "$name" "$d" 0 "" "${lines[@]}"
}
parallel_cases reuse_case reuse "${reuse_cases[@]}"

# A restack after a pass: the lane's commits move onto a new trunk commit.
# With the default incoming path, the next run lists reused row records.
# With an explicit incoming path, the next run compares to the passed head
# and lists whether smoke runs. In `unit` the lane changes scripts/qml-unit.sh;
# in `qml` it changes the launcher and notifications through reuse_fixture.
restack_cases=(
  "a restack that changes no input of a table row reuses its pass|unit|%validate: reused secs=[0-9]+ row=qml unit tests$"
  "a restack that changes no input of a smoke row reuses its pass|qml|validate: reused secs=3 smoke=launcher^validate: reused secs=3 smoke=notifications"
  "a restack that reaches only a smoke core companion reuses the pass without selecting smoke|qml|%validate: reused restack base=[0-9a-f]+ area=qml$^validate: selected=0 area=qml|.kendex-lock.json"
  "a restack that reaches a selected smoke input keeps the core rows|qml|$smoke_launcher|shell/plugins/acme.launcher/Shared.qml"
  "a restack with an unmapped incoming input selects the full smoke area|qml|scripts/qml-smoke.sh^validate: selection=full reason=diff-unreadable|unmapped.py"
  "a restack with an untraced smoke reader selects the full smoke area|qml|%scripts/qml-smoke[.]sh( --rows .*)?$^validate: selection=full reason=diff-unreadable|.kendex-lock.json|untraced"
)
restack_case() { # SPEC
  local name kind wanted incoming variant d stand_in validated
  local -a lines
  IFS='|' read -r name kind wanted incoming variant <<<"$1"
  d="$tmp/restack-${name//[^a-z]/-}"
  if [[ $kind == qml ]]; then
    reuse_fixture "$d"
    if [[ $incoming == .kendex-lock.json ]]; then
      # This file belongs only to the core smoke row and the repo-wide checks.
      printf 'base\n' >"$d/$incoming"
      printf '# loads: .kendex-lock.json -- the core row reads the lock\n' >>"$d/scripts/smoke/rows/bar.sh"
      if [[ $variant == untraced ]]; then
        printf '# loads: absent -- the row has no readable input set\n' >>"$d/scripts/smoke/rows/other.sh"
      fi
      "${base_env[@]}" git -C "$d" add -- "$incoming" scripts/smoke/rows
      "${base_env[@]}" git -C "$d" commit -q -m 'core row inputs'
    fi
  else
    fresh "$d"
    for stand_in in scripts/qml-unit.sh scripts/test-qml-unit.sh; do
      printf '#!/usr/bin/env bash\nexit 0\n' >"$d/$stand_in"
      chmod +x "$d/$stand_in"
    done
    commit "$d" stand-ins
  fi
  "${base_env[@]}" git -C "$d" branch -q -f trunk HEAD
  "${base_env[@]}" git -C "$d" update-ref refs/remotes/origin/trunk HEAD
  if [[ $kind == qml ]]; then
    reuse_cut "$d" -
  else
    printf '# lane\n' >>"$d/scripts/qml-unit.sh"
    (cd -- "$d" && exec "${base_env[@]}" bash scripts/validate unit) >"$d.first.log" 2>&1 || true
  fi
  commit "$d" lane
  validated="$("${base_env[@]}" git -C "$d" rev-parse HEAD)"
  "${base_env[@]}" git -C "$d" checkout -q trunk
  printf 'main\n' >>"$d/${incoming:-.kendex-lock.json}"
  commit "$d" main
  "${base_env[@]}" git -C "$d" update-ref refs/remotes/origin/trunk HEAD
  "${base_env[@]}" git -C "$d" checkout -q feature
  "${base_env[@]}" git -C "$d" rebase -q trunk
  IFS='^' read -r -a lines <<<"$wanted"
  test_area=$kind test_args=(--list)
  if [[ -n $incoming ]]; then
    if ! grep -qxF 'validate: ok' "$d.cut.log"; then
      fail "$name: the original run did not pass"
      sed 's/^/        /' "$d.cut.log"
      return
    fi
    test_args+=(--changed "$validated")
  fi
  row_re "$name" "$d" 0 "" "${lines[@]}"
  if [[ $incoming == .kendex-lock.json && -z $variant ]]; then
    test_area=all
    row_re "a smoke-free restack reuses its pass and keeps required repository checks" "$d" 0 "" \
      "%validate: reused restack base=$validated area=all$" '!scripts/qml-smoke.sh' whitespace_check md_refs_check private_keys_check
  fi
}
parallel_cases restack_case restack "${restack_cases[@]}"
test_args=()

# The rows a run of the real runner holds, in a scratch tree whose list
# holds the core rows: top calls a function only own defines, own's
# directives name base's file and part's, a row file the tree has and the
# list does not, which is own's own; the core row start-order's directive
# names seat's. The tree's fence logs its call and
# its harness stands in, printing each row it is handed and answering the
# step the runner takes after hyprland-consent, so the run starts no
# compositor and no shell. The run prints the named and the expanded set
# once, which a lane reads to see what its retry ran, and runs the rows in
# list order: the rows top's chain reaches two reads deep and the row a
# core row reads.
d="$tmp/runner-reads"
mkdir -p "$d/scripts/smoke/rows"
cp -- "$repo/scripts/qml-smoke.sh" "$d/scripts/qml-smoke.sh"
# The fixture exercises row selection inside one attempt, not the
# world/resume driver.
plant "$d/scripts/qml-smoke.sh" 'if [[ -z ${qml_smoke_attempt:-} ]]; then' 'if false; then'
plant "$d/scripts/qml-smoke.sh" 'if [[ -n $first_bar_runs || -n ${qml_smoke_attempt:-} ]]; then' 'if true; then'
cp -- "$repo/scripts/smoke/row-inputs.sh" "$d/scripts/smoke/row-inputs.sh"
cp -- "$repo/scripts/row_loads.py" "$repo/scripts/shell_source.py" "$d/scripts/"
printf '%s\n' '# Rows.' bar hyprland-consent seat base own top start-order auth-sentinel >"$d/scripts/smoke/rows.list"
for smoke_row_name in bar hyprland-consent seat base auth-sentinel; do
  printf ':\n' >"$d/scripts/smoke/rows/$smoke_row_name.sh"
done
printf '# loads: scripts/smoke/rows/seat.sh -- the seat seat leaves\n' >"$d/scripts/smoke/rows/start-order.sh"
printf '# loads: scripts/smoke/rows/part.sh scripts/smoke/rows/base.sh -- the state base leaves\nown_helper() { :; }\n' >"$d/scripts/smoke/rows/own.sh"
printf 'own_helper\n' >"$d/scripts/smoke/rows/top.sh"
printf '# Run by own.sh.\n' >"$d/scripts/smoke/rows/part.sh"
printf '#!/usr/bin/env bash\necho fence >>"%s"\n' "$d/fence.log" >"$d/scripts/smoke/gpu-fence.sh"
chmod +x "$d/scripts/smoke/gpu-fence.sh"
mkdir -p "$d/sandbox/evidence/failed" "$d/sandbox/results"
printf 'sandbox=%q\nqml_smoke_attempt=$sandbox\nfailures=0\nnot_measured_rows=()\nleak_seq=0\n' "$d/sandbox" >"$d/scripts/smoke/harness.sh"
printf '%s\n' 'smoke_row() { printf "row=%s\n" "$1"; }' 'compositor_logs_on() { :; }' 'ok() { :; }' 'smoke_outcome_journal() { :; }' 'smoke_judge_reading() { echo 0 0 intact; }' 'smoke_finish() { :; }' >>"$d/scripts/smoke/harness.sh"
smoke_deep=(bar hyprland-consent seat base own top start-order auth-sentinel)
status=0
out="$("${base_env[@]}" bash "$d/scripts/qml-smoke.sh" --rows top 2>&1)" || status=$?
if [[ $status == 0 && $out == "qml-smoke: rows named=top run=$(IFS=,; printf '%s' "${smoke_deep[*]}")"$'\n'"$(printf 'row=%s\n' "${smoke_deep[@]}")" && $(<"$d/fence.log") == fence ]]; then
  ok "a run prints the named and the expanded rows once and runs them in list order"
else
  fail "the runner's expanded run: exit=$status output=$out"
fi

# --skip-unprepared leaves out a row the host cannot prepare and names it:
# a `$NAME` input while NAME is unset, a `device:` input that matches no
# character device, and a `bus:user` input with no user bus. Each row's
# stand-in reads not measured, as the real row does unprepared.
d="$tmp/unprepared"; fresh "$d"
plant "$d/scripts/validate" $'rows=(\n' $'rows=(\n  "logic|prepared row|scripts/check-prepared.sh|\\$VGS_TEST_PREPARED"\n'
commit "$d" prepared-row
printf '#!/bin/sh\nexit 77\n' >"$d/scripts/check-prepared.sh"; chmod +x "$d/scripts/check-prepared.sh"
test_area=logic test_args=(--changed HEAD --skip-unprepared)
row "--skip-unprepared names an unset prepared row and runs nothing" "$d" 0 "" \
  "validate: unselected unset=VGS_TEST_PREPARED row=prepared row" "validate: ok" '!exit=77 row=prepared row'
d="$tmp/device-unprepared"; fresh "$d"
plant "$d/scripts/validate" $'rows=(\n' $'rows=(\n  "logic|device row|scripts/check-device.sh|device:'"$d"$'/absent-device*"\n'
commit "$d" device-row
printf '#!/bin/sh\nexit 77\n' >"$d/scripts/check-device.sh"; chmod +x "$d/scripts/check-device.sh"
row "--skip-unprepared names an absent declared device and runs nothing" "$d" 0 "" \
  "validate: unselected missing=device:$d/absent-device* row=device row" "validate: ok" '!exit=77 row=device row'
# The real kill switch fresh-start row declares the user bus it needs, so a
# host without one, as the nightly's container, leaves it unselected. The
# stand-in reads not measured for --start, as the real test does without a
# bus, and passes for the sibling sandbox row that shares its script.
d="$tmp/bus-unprepared"; fresh "$d"
printf '#!/bin/sh\n[ "$1" = --start ] && exit 77\nexit 0\n' >"$d/scripts/test-vpn-kill-switch-unit.sh"
chmod +x "$d/scripts/test-vpn-kill-switch-unit.sh"
mkdir -m 700 -- "$d-run"
test_area=cli test_args=(--changed HEAD --skip-unprepared)
row "--skip-unprepared leaves the kill switch start row out without a user bus" "$d" 0 "XDG_RUNTIME_DIR=$d-run" \
  "validate: unselected missing=bus:user row=VPN kill switch fresh systemd start" "validate: ok" '!exit=77 row=VPN kill switch fresh systemd start'
test_args=()

# No two scratch holders of one run get one path. The holders share the
# run's root and run side by side, so a name drawn from RANDOM and made
# without exclusive creation can go to two of them. The file BASH_ENV names
# makes RANDOM a plain variable, so every draw in validate and its rows is
# one number.
printf 'unset RANDOM\nRANDOM=7\n' >"$tmp/one-draw"
d="$tmp/scratch-own-path"; fresh "$d"
test_area=repo
row "each scratch holder of one run gets a path of its own" "$d" 0 "BASH_ENV=$tmp/one-draw" "validate: ok"

# Rows run side by side. jobs_fixture DIR SCRIPT ROW...: a fixture whose
# table holds only the ROWs, each a whole quoted table entry, beside
# scripts/SCRIPT, read from stdin.
jobs_fixture() {
  local dir="$1" script="$2"
  shift 2
  fresh "$dir"
  cat >"$dir/scripts/$script"
  chmod +x "$dir/scripts/$script"
  fixture_table "$dir" "$@"
}
fixture_table() { # DIR ROW...
  local dir="$1"
  shift
  python3 - "$dir/scripts/validate" "$@" <<'PY'
from pathlib import Path
import re
import sys
path = Path(sys.argv[1])
rows = "\n".join("  " + row for row in sys.argv[2:])
source, count = re.subn(r'rows=\(\n.*?\n\)\n', 'rows=(\n' + rows + '\n)\n', path.read_text(), count=1, flags=re.S)
assert count == 1
path.write_text(source)
PY
  "${base_env[@]}" git -C "$dir" add -A
  "${base_env[@]}" git -C "$dir" commit -q -m jobs-rows
}

# The world and the smoke runner are stand-ins. Only the four core smoke
# rows are selected, so the log can name that selection without launching it.
d="$tmp/smoke-prerequisites"
jobs_fixture "$d" qml-smoke.sh \
  '"unit|unit prerequisite|bash scripts/prerequisite.sh unit|"' \
  '"qml|qml prerequisite|bash scripts/prerequisite.sh qml|"' \
  '"qml|nested smoke|scripts/qml-smoke.sh|scripts/prerequisite.sh @alone|entry|the fixture scopes the smoke on a prerequisite edit"' \
  '"qml|after smoke|bash scripts/prerequisite.sh after|"' <<'SH'
#!/bin/sh
if [ "$1" = --list-rows ]; then cat scripts/smoke/rows.list; exit; fi
echo "smoke started $*"
SH
mkdir -p "$d/scripts/smoke/rows"
for smoke_row_name in bar hyprland-consent extra start-order auth-sentinel; do
  printf ':\n' >"$d/scripts/smoke/rows/$smoke_row_name.sh"
  printf '%s\n' "$smoke_row_name" >>"$d/scripts/smoke/rows.list"
done
printf ':\n' >"$d/scripts/prerequisite.sh"
commit "$d" prerequisites
test_area=all test_args=(--changed HEAD)
for spec in 'unit|1' 'qml|1' 'unit|77' 'unit|0'; do
  IFS='|' read -r prerequisite wanted <<<"$spec"
  printf '[ "$1" != %s ] || exit %s\n' "$prerequisite" "$wanted" >"$d/scripts/prerequisite.sh"
  if [[ $wanted == 1 ]]; then
    row "$prerequisite failure stops at the nested smoke barrier" "$d" 1 "" \
      "validate: failed=$prerequisite prerequisite (exit 1)" \
      "validate: smoke-rows=not-run rows=$smoke_core,$smoke_tail reason=prerequisite-failed" \
      'validate: not-run reason=prerequisite-failed row=after smoke' \
      'validate: lanes=all selection=subset' '!smoke started' '!== after smoke'
  else
    row_re "prerequisite exit $wanted lets nested smoke start" "$d" "$wanted" "" \
      "%validate: secs=[0-9]+ exit=$wanted row=unit prerequisite$" \
      '%validate: secs=[0-9]+ exit=0 row=qml prerequisite$' \
      '%validate: secs=[0-9]+ exit=0 row=after smoke$' \
      "smoke started --rows $smoke_core,$smoke_tail --fail-fast" '!reason=prerequisite-failed'
  fi
done
row_re 'reused prerequisite passes let nested smoke start' "$d" 0 "" \
  '%validate: reused secs=[0-9]+ row=unit prerequisite$' \
  '%validate: reused secs=[0-9]+ row=qml prerequisite$' \
  '!== unit prerequisite' '!== qml prerequisite' \
  "smoke started --rows $smoke_core,$smoke_tail --fail-fast" 'validate: ok'
test_args=()

# Both production drivers run, with the fence and world replaced by a
# disposable harness. Its trace marks restoration after the sourced row
# returns, and close after the world exits, without duplicating either loop.
d="$tmp/smoke-stop"
smoke_fixture "$d"
cp -- "$repo/scripts/qml-smoke.sh" "$d/scripts/"
cp -- "$repo/scripts/smoke/verdict.sh" "$d/scripts/smoke/"
cat >"$d/scripts/smoke/gpu-fence.sh" <<'SH'
#!/usr/bin/env bash
set -euo pipefail
while (($#)); do
  case "$1" in
    --check) exit 0 ;;
    --fresh|--vpn-state) shift ;;
    --out) shift 2 ;;
    --) shift; exec "$@" ;;
    *) exec "$@" ;;
  esac
done
exit 2
SH
cat >>"$d/scripts/smoke/harness.sh" <<'SH'
source "$repo/scripts/smoke/verdict.sh"
git_dir="$repo/.git"
sandbox="$(mktemp -d "$qml_smoke_attempt/fixture.XXXXXX")"
rt_dir="$sandbox"
evidence="$smoke_log_dir/smoke-evidence-${sandbox##*/}"
mkdir -p -- "$sandbox/evidence/failed"
printf '%s\0' "$sandbox" "$sandbox" "$sandbox" "$qml_smoke_completion" >"$qml_smoke_attempt/world"
trap '
  fixture_status=$?
  printf "%s\n" close >>"$git_dir/trace"
  printf -- "- close 0 0 intact\n" >>"$qml_smoke_attempt/judge-readings"
  printf "completion=%s\nworld_exit=%s\nrecorder_exit=0\n" "$qml_smoke_completion" "$fixture_status" >"$sandbox/teardown"
  printf "{}\n" >"$sandbox/completeness.json"
  printf "%s\n" "$qml_smoke_completion" >>"$git_dir/attempts"
' EXIT
smoke_judge_reading() { printf '0 0 intact\n'; }
compositor_logs_on() { :; }
ok() { :; }
smoke_row() {
  local smoke_row_name="$1"
  printf 'start %s\n' "$1" >>"$git_dir/trace"
  mkdir -p -- "$evidence/$1/row"
  # loads: scripts/smoke/rows/*.sh -- the fixture sources the named row
  source "$repo/scripts/smoke/rows/$1.sh" >"$evidence/$1/row/$1.out" 2>&1
  printf 'restore %s\n' "$1" >>"$git_dir/trace"
  printf 'qml-smoke: row-secs row=%s secs=3\n' "$1"
}
smoke_finish() { smoke_verdict "$failures" "$behaviour_failures"; }
SH
cat >>"$d/scripts/smoke/rows/notifications.sh" <<'SH'
case "${VGS_FIXTURE_FAULT:?}" in
  ordinary) fail notifications ;;
  fatal) printf '%s\n' "$fixture_absent" ;;
  native) exit 1 ;;
  unmeasured) exit 77 ;;
esac
SH
cat >"$d/scripts/after-smoke.sh" <<'SH'
printf '%s\n' after >>.git/trace
SH
fixture_table "$d" \
  '"qml|nested smoke|scripts/qml-smoke.sh|shell/* @alone|entry|the fixture starts the smoke driver"' \
  '"qml|after smoke|bash scripts/after-smoke.sh|"'
# Bind D117 to a baseline that already holds the entire fixture. Smoke
# writes diagnostics below its default output dir, not into that input tree.
"${base_env[@]}" git -C "$d" update-ref refs/remotes/origin/trunk HEAD
printf '/tmp/qml-smoke/\n' >>"$d/.git/info/exclude"
for plugin in launcher notify other; do printf 'lane\n' >>"$d/shell/plugins/acme.$plugin/Panel.qml"; done
printf ':\n' >>"$d/scripts/after-smoke.sh"
smoke_stop_template="$d"
test_area=qml
core_prefix=$'start bar\nrestore bar\nstart hyprland-consent\nrestore hyprland-consent'
prefix="$core_prefix"$'\nstart launcher\nrestore launcher\nstart notifications'
suffix=$'start other\nrestore other\nstart start-order\nrestore start-order\nstart auth-sentinel\nrestore auth-sentinel\nclose\nafter'
for spec in 'default|ordinary' 'default|fatal' 'default|unmeasured' 'keep-going|fatal' 'keep-going|native' 'full|ordinary' 'default|none'; do
  IFS='|' read -r mode fault <<<"$spec"
  d="$tmp/smoke-stop-$mode-$fault"
  cp -a -- "$smoke_stop_template" "$d"
  smoke_env="VGS_VALIDATE_JOBS=1 VGS_FIXTURE_FAULT=$fault"
  failure_line=()
  case "$fault" in
    fatal) failure_line=('qml-smoke: row-result row=notifications status=failed cause=fatal-bash') ;;
    native) failure_line=('qml-smoke: row-result row=notifications status=failed cause=native-exit exit=1') ;;
  esac
  test_args=(--changed HEAD)
  case "$mode" in
    keep-going) test_args+=(--keep-going) ;;
    full) test_args=(--full) ;;
  esac
  expected="$prefix"
  case "$fault" in
    fatal|native|unmeasured) expected+=$'\nclose' ;;
    *) expected+=$'\nrestore notifications' ;;
  esac
  if [[ $fault == unmeasured ]]; then
    expected+=$'\nafter'
    row 'a native exit 77 stays not measured' "$d" 77 "$smoke_env" \
      'validate: status=not-measured skipped=nested smoke' '!validate: smoke-failed=' '!cause=native-exit'
  elif [[ $fault == native ]]; then
    expected+=$'\nafter'
    row 'a native row failure is attributed without restarting smoke' "$d" 1 "$smoke_env" \
      'validate: smoke-failed=notifications' 'validate: smoke-unreached=other,start-order,auth-sentinel' \
      'validate: failed=nested smoke (exit 1)' "${failure_line[@]}"
  elif [[ $mode == default && $fault != none ]]; then
    [[ $fault != ordinary ]] || expected+=$'\nclose'
    row "$mode $fault stops the smoke and the later table row" "$d" 1 "$smoke_env" \
      'validate: smoke-failed=notifications' 'validate: smoke-unreached=other,start-order,auth-sentinel' \
      'validate: failed=nested smoke (exit 1)' 'validate: not-run reason=nested-smoke-failed row=after smoke' \
      'validate: lanes=qml selection=subset' '!validate: row-records=void' "${failure_line[@]}"
  elif [[ $fault == none ]]; then
    expected+=$'\n'"$suffix"
    row 'a passing lane runs every selected row' "$d" 0 "$smoke_env" 'validate: ok'
  else
    # Fatal recovery replays the core needed by the independent rows.
    [[ $fault != fatal ]] || expected+=$'\n'"$core_prefix"
    expected+=$'\n'"$suffix"
    [[ $mode != full ]] || failure_line+=('validate: reuse=off reason=full')
    row "$mode continues after a $fault failure" "$d" 1 "$smoke_env" \
      'validate: smoke-failed=notifications' 'validate: failed=nested smoke (exit 1)' \
      '!validate: smoke-unreached=' "${failure_line[@]}"
  fi
  if [[ $(<"$d/.git/trace") == "$expected" ]]; then
    ok "$mode $fault preserves row order, restoration and world close"
  else
    fail "$mode $fault: unexpected row trace"; sed 's/^/        /' "$d/.git/trace"
  fi
  if [[ $mode == full ]]; then
    if python3 - "$d/.git/attempts" <<'PY'
import json
from pathlib import Path
import sys

attempt, = Path(sys.argv[1]).read_text().splitlines()
record = Path(attempt)
driver = record.parent.parent
run = json.loads((driver / "completion.json").read_text())
assert run["exit"] == 1 and run["attempts"] == [attempt]
assert json.loads(record.read_text())["joins"] == {"fence": True, "reader": True}
assert (record.parent / "run.log").is_file()
PY
    then
      ok 'full validation retains its completion authority and attempt log'
    else
      fail 'full validation loses its completion authority or attempt log'
    fi
  fi
  if [[ $mode == default && $fault != none && $fault != unmeasured ]]; then
    : >"$d/.git/trace"
    row "$fault keeps only prior proved passes on the same head" "$d" 0 "VGS_VALIDATE_JOBS=1 VGS_FIXTURE_FAULT=none" \
      'validate: reused secs=3 smoke=launcher' 'validate: rerun secs=unknown smoke=other' \
      '!validate: reused secs=3 smoke=notifications' 'validate: ok'
    if [[ $(<"$d/.git/trace") == "$core_prefix"$'\nstart notifications\nrestore notifications\n'"$suffix" ]]; then
      ok "$fault retry runs the failed and unreached rows without repeating the prior pass"
    else
      fail "$fault retry: unexpected row trace"; sed 's/^/        /' "$d/.git/trace"
    fi
  fi
done
test_args=()

# Every row keeps the quiet-host hold, vgs-smoke-hold in the common git
# directory, shared while it runs, as a smoke row does, so another unit's
# timed window and the row exclude each other. A flock of the fixture's
# hold stands in for that window. The two contenders check for contention
# on their own lock descriptors. This works in the control's PID namespace
# where /proc/locks did not expose the queued flocks.
d="$tmp/row-hold"
jobs_fixture "$d" test-row-hold.sh '"tools|held row|scripts/test-row-hold.sh|"' <<'SH'
#!/bin/sh
echo row-start >>.git/order
[ -e .git/await-window ] || exit 0
i=0
until [ -e .git/window-probed ]; do
  if [ "$i" -ge 50 ]; then echo no-probe >>.git/order; exit 1; fi
  sleep 0.1
  i=$((i + 1))
done
echo row-end >>.git/order
SH
: >"$d/.git/vgs-smoke-hold"
: >"$d/.git/vgs-smoke-turn"
real_flock="$(command -v flock)"
mkdir -- "$d/flock-probe"
cat >"$d/flock-probe/flock" <<'SH'
#!/bin/sh
# Before the real shared take, tell the test whether this descriptor is
# blocked by the fixture's held window.
if [ "${5:-}" = -s ]; then
  probe=0
  "$REAL_FLOCK" -n -E 75 -s "$6" || probe=$?
  [ "$probe" -ne 0 ] || "$REAL_FLOCK" -u "$6"
  [ "$probe" -ne 75 ] || : >"$ROW_PROBE"
fi
exec "$REAL_FLOCK" "$@"
SH
chmod +x "$d/flock-probe/flock"
# A held window: the row starts only after the window ends.
mkfifo "$d/.git/held" "$d/.git/release"
(exec 9<"$d/.git/vgs-smoke-hold"; flock -x 9; echo held >"$d/.git/held"; read -r _ <"$d/.git/release"; echo window-end >>"$d/.git/order") &
window=$!
read -r _ <"$d/.git/held"
(cd -- "$d" && exec "${base_env[@]}" PATH="$d/flock-probe:$(dirname -- "$node_bin"):$PATH" \
  REAL_FLOCK="$real_flock" ROW_PROBE="$d/.git/row-blocked" VGS_VALIDATE_JOBS=2 bash scripts/validate tools --full) >"$d.out" 2>&1 &
pid=$!
for _ in $(seq 1 50); do [[ -e $d/.git/row-blocked ]] && break; sleep 0.1; done
echo go >"$d/.git/release"
wait "$window"
status=0; wait "$pid" || status=$?
first="$(tr '\n' ' ' <"$d/.git/order")"
# A running row: its shared lock blocks the window until the row ends.
: >"$d/.git/await-window"
: >"$d/.git/order"
(cd -- "$d" && exec "${base_env[@]}" VGS_VALIDATE_JOBS=2 bash scripts/validate tools --full) >>"$d.out" 2>&1 &
pid=$!
for _ in $(seq 1 50); do [[ -s $d/.git/order ]] && break; sleep 0.1; done
(
  exec 9<"$d/.git/vgs-smoke-hold"
  probe=0
  flock -n -E 75 -x 9 || probe=$?
  printf '%s\n' "$probe" >"$d/.git/window-probe-status"
  : >"$d/.git/window-probed"
  flock -x 9
  echo window >>"$d/.git/order"
)
second_status=0; wait "$pid" || second_status=$?
second="$(tr '\n' ' ' <"$d/.git/order")"
row_probe=unblocked; [[ ! -e $d/.git/row-blocked ]] || row_probe=blocked
window_probe="$(cat -- "$d/.git/window-probe-status")"
if [[ $status == 0 && $second_status == 0 && $row_probe == blocked && $window_probe == 75 && $first == 'window-end row-start ' && $second == 'row-start row-end window ' ]]; then
  ok "a row waits behind a held window, and a held window waits for a running row"
else
  fail "row hold: exit=$status/$second_status row=$row_probe window-probe=$window_probe first=[$first] second=[$second]"; sed 's/^/        /' "$d.out"
fi

# The table selector adds the first run and copy inputs and walks sources
# and imports in process. The last row maps the fixtures so a missing
# dependency cannot pass via the unmapped-path full selection.
d="$tmp/derived-table"
jobs_fixture "$d" selector.sh \
  '"tools|source and boundaries|scripts/selector.sh|"' \
  '"tools|JavaScript loads|node scripts/selector/main.js|"' \
  '"tools|Python loads|python3 scripts/selector/main.py|"' \
  '"tools|QML loads|qml shell/Selector/Entry.qml|"' \
  '"tools|fixture owner|true|scripts/selector/* shell/Selector/*"' <<'SH'
#!/bin/bash
source scripts/selector/source.sh
bash scripts/selector/child.sh
cp shell/Selector/Copy.qml "$TMPDIR/copy.qml"
SH
mkdir -p "$d/scripts/selector" "$d/shell/Selector"
cat >"$d/scripts/selector/source.sh" <<'SH'
source scripts/selector/source-leaf.sh
# loads: scripts/selector/declared-input.sh -- selector_helper names this fixture
source "$selector_helper"
SH
printf 'source scripts/selector/child-leaf.sh\n' >"$d/scripts/selector/child.sh"
printf 'require("./bridge.js");\n' >"$d/scripts/selector/main.js"
printf 'require("./node-leaf.js");\n' >"$d/scripts/selector/bridge.js"
printf 'import bridge\n' >"$d/scripts/selector/main.py"
printf 'import py_leaf\n' >"$d/scripts/selector/bridge.py"
printf 'import QtQuick\nNamed {}\n' >"$d/shell/Selector/Entry.qml"
printf 'import "qml-leaf.js" as Library\nItem {}\n' >"$d/shell/Selector/Named.qml"
printf 'import "copy-leaf.js" as Library\nItem {}\n' >"$d/shell/Selector/Copy.qml"
touch "$d/scripts/selector/"{source-leaf.sh,declared-input.sh,child-leaf.sh,node-leaf.js,py_leaf.py} "$d/shell/Selector/"{qml-leaf.js,copy-leaf.js}
commit "$d" modules
test_area=tools test_args=(--changed HEAD --list)
for spec in \
  'scripts/selector/source-leaf.sh|scripts/selector.sh' \
  'scripts/selector/declared-input.sh|scripts/selector.sh' \
  'scripts/selector/child.sh|scripts/selector.sh' \
  'scripts/selector/child-leaf.sh|!scripts/selector.sh' \
  'shell/Selector/Copy.qml|scripts/selector.sh' \
  'shell/Selector/copy-leaf.js|!scripts/selector.sh' \
  'scripts/selector/node-leaf.js|node scripts/selector/main.js' \
  'scripts/selector/py_leaf.py|python3 scripts/selector/main.py' \
  'shell/Selector/qml-leaf.js|qml shell/Selector/Entry.qml'; do
  IFS='|' read -r file command <<<"$spec"
  "${base_env[@]}" git -C "$d" restore --worktree -- scripts/selector shell/Selector
  printf '\n# change\n' >>"$d/$file"
  row "table reach of ${file##*/}" "$d" 0 "" "$command" "!validate: selection=full"
done
"${base_env[@]}" git -C "$d" restore --worktree -- scripts/selector shell/Selector
"${base_env[@]}" git -C "$d" rm -q -- scripts/selector/node-leaf.js
row "a removed literal in-process dependency still reaches its row" "$d" 0 "" \
  "node scripts/selector/main.js" "!validate: selection=full"
"${base_env[@]}" git -C "$d" restore --source=HEAD --staged --worktree -- scripts/selector/node-leaf.js
printf 'source "$selector_uncovered"\n' >>"$d/scripts/selector/source.sh"
commit "$d" unread-source
printf '\n# unrelated\n' >>"$d/scripts/selector/child-leaf.sh"
row "an unread sourced dependency requires its row" "$d" 0 "" "scripts/selector.sh" \
  "validate: load-unread path=scripts/selector/source.sh line=4 site=source"
test_args=()

# Rows start while their weights fit the core count, which OMP_NUM_THREADS
# sets for nproc, and VGS_VALIDATE_JOBS=32 never binds. Each row adds the
# weight its arguments name to the weight in flight under a lock, records
# the sum and holds it 0.5 s, so rows started too eagerly are seen
# together. A row given PEERS first waits up to 5 s for that many rows of
# its weight to have started, which proves rows still run at once; one
# that gives up marks the run, and the rows after it give up at once. The
# rows declared heavier than 8 count as 8, so they run at all.
d="$tmp/weigh-heavy"
heavy=('"tools|heavy a|scripts/test-weigh.sh a 3 2|%weight=3"' '"tools|heavy b|scripts/test-weigh.sh b 3 2|%weight=3"')
for name in c d e f; do heavy+=("\"tools|heavy $name|scripts/test-weigh.sh $name 3|%weight=3\""); done
heavy+=('"tools|whole g|scripts/test-weigh.sh g 8|%weight=all"' '"tools|over h|scripts/test-weigh.sh h 8|%weight=12"')
jobs_fixture "$d" test-weigh.sh "${heavy[@]}" <<'SH'
#!/bin/sh
exec 9>.git/weigh.lock
flock 9
sum=$(($(cat .git/in-flight 2>/dev/null || echo 0) + $2))
echo "$sum" >.git/in-flight
echo "$sum" >>.git/sums
: >".git/started-$2-$1"
flock -u 9
i=0
while [ -n "$3" ] && [ "$(ls .git | grep -c "^started-$2-")" -lt "$3" ]; do
  if [ -e .git/alone ] || [ "$i" -ge 50 ]; then : >.git/alone; echo "weigh: $1 ran alone"; exit 1; fi
  sleep 0.1
  i=$((i + 1))
done
sleep 0.5
flock 9
echo $(($(cat .git/in-flight) - $2)) >.git/in-flight
SH
status=0
out="$(cd -- "$d" && "${base_env[@]}" OMP_NUM_THREADS=8 VGS_VALIDATE_JOBS=32 bash scripts/validate tools --full 2>&1)" || status=$?
peak="$(sort -n -- "$d/.git/sums" | tail -n 1)" || peak=unreadable
if [[ $status == 0 && $peak == 8 && -e $d/.git/started-8-g && -e $d/.git/started-8-h ]] && grep -qxF 'validate: ok' <<<"$out"; then
  ok "heavy rows on 8 cores pass and never hold more than 8 in flight"
else
  fail "heavy rows on 8 cores: exit=$status peak=$peak, or a row heavier than the cores never started"; printf '%s\n' "$out" | sed 's/^/        /'
fi

# A TERM to validate ends every running row's processes, though the rows
# ignore TERM and hold the stop's wait to its deadline KILL, and removes the
# run's scratch root before that KILL. A unit's stop KILLs validate 10 s
# after its TERM (TimeoutStopSec=10), so a root that waited for the rows
# would outlive the stop. Each row holds a lock with a sleep that outlives
# the stop, so a free lock proves the row's processes ended. validate runs
# in a session and process group of its own; setsid execs it in place, since
# the job that runs it leads no group, so the job's pid is validate's. secs
# runs from the TERM to validate's end, cleared says the run's TMPDIR holds
# no validate root, read every 0.1 s until validate ends, and freed counts
# the locks free within 1 s of that end. The rows keep the shared hold until
# the KILL, so an exclusive take still blocked once the root is gone proves
# the root went first. The take must succeed after shutdown.
d="$tmp/jobs-deadline"
jobs_fixture "$d" test-hold.sh '"tools|hold a|scripts/test-hold.sh a|"' '"tools|hold b|scripts/test-hold.sh b|"' <<'SH'
#!/bin/sh
trap '' TERM
exec 9>".git/lock-$1"
flock 9
: >".git/ready-$1"
sleep 14
SH
mkdir -p "$d/tmp"
(cd -- "$d" && exec "${base_env[@]}" TMPDIR="$d/tmp" OMP_NUM_THREADS=2 VGS_VALIDATE_JOBS=2 setsid bash scripts/validate tools --full) >"$d.out" 2>&1 &
pid=$!
for _ in $(seq 1 100); do
  [[ -e $d/.git/ready-a && -e $d/.git/ready-b ]] && break
  sleep 0.1
done
started=$SECONDS
kill -s TERM "$pid"
# validate's end as a zombie (proc(5) state Z) ends the read.
cleared=false
while [[ $cleared == false ]]; do
  if ! compgen -G "$d/tmp/validate-*" >/dev/null; then
    cleared=true
  else
    read -r line 2>/dev/null <"/proc/$pid/stat" || break
    line="${line##*) }"
    [[ ${line%% *} != Z ]] || break
    sleep 0.1
  fi
done
hold_during=not-run
if [[ $cleared == true ]]; then
  hold_during=0
  flock -x -E 75 -w 1 "$d/.git/vgs-smoke-hold" true || hold_during=$?
fi
status=0
wait "$pid" || status=$?
secs=$((SECONDS - started))
freed=0
for lock in "$d/.git/lock-a" "$d/.git/lock-b"; do
  if flock -w 1 "$lock" true; then freed=$((freed + 1)); fi
done
hold_after=0
flock -x -E 75 -w 1 "$d/.git/vgs-smoke-hold" true || hold_after=$?
if [[ $status == 143 && $freed == 2 && $secs -ge 8 && $cleared == true &&
      -e $d/.git/ready-a && -e $d/.git/ready-b && $hold_during == 75 && $hold_after == 0 ]]; then
  ok "rows keep the shared hold through TERM until deadline KILL, and scratch goes before that KILL"
else
  fail "rows that ignore TERM: exit=$status freed=$freed secs=$secs cleared=$cleared hold-during=$hold_during hold-after=$hold_after"
  sed 's/^/        /' "$d.out"
fi

# A run SIGKILLed once its root and changed-paths file exist leaves both;
# the next run removes them at its start and names the root, and leaves
# the root of a run still alive alone. Each run's one row writes its pid
# and, while .git/hold exists, holds until the case KILLs it, so the pid
# file is the barrier that both scratch paths exist. An old-form root and
# changed-paths file, aged past 10800 s and named for the live run's pid,
# survive too: older code held neither open, so only that pid shows they are
# a live run's.
reap_start() { # DIR TMPDIR: start a held run; sets reap_pid and reap_root
  local made
  (cd -- "$1" && exec "${base_env[@]}" TMPDIR="$2" setsid bash scripts/validate repo --changed HEAD) >"$1.out" 2>&1 &
  reap_pid=$!
  for _ in $(seq 1 100); do [[ -s $1/.git/row-pid ]] && break; sleep 0.1; done
  [[ -s $1/.git/row-pid ]] || return 1
  made=("$2/validate-$reap_pid-"*)
  [[ ${#made[@]} -eq 1 && -d ${made[0]} ]] || return 1
  reap_root="${made[0]}"
}
reap_lines() { # OUTPUT: its `validate: cleanup=` lines
  local line
  while IFS= read -r line; do [[ $line != 'validate: cleanup='* ]] || printf '%s\n' "$line"; done <<<"$1"
}
reap_scratch="$tmp/reap-tmp"
mkdir -- "$reap_scratch"
for name in killed live next; do
  jobs_fixture "$tmp/reap-$name" test-held.sh '"repo|held|scripts/test-held.sh|"' <<'SH'
#!/bin/sh
[ -e .git/hold ] || exit 0
echo $$ >.git/row-pid.part && mv .git/row-pid.part .git/row-pid
exec sleep 300
SH
done
: >"$tmp/reap-killed/.git/hold"
: >"$tmp/reap-live/.git/hold"
if reap_start "$tmp/reap-killed" "$reap_scratch" && killed_root="$reap_root" killed_pid="$reap_pid" &&
   killed_paths="$(find "$killed_root" -maxdepth 1 -type f)" && [[ -n $killed_paths && $killed_paths != *$'\n'* ]] &&
   reap_start "$tmp/reap-live" "$reap_scratch" && live_root="$reap_root" live_pid="$reap_pid"; then
  old_root="$reap_scratch/validate-$live_pid-OldRoot1" old_paths="$reap_scratch/validate-$live_pid-OldFile1"
  mkdir -- "$old_root"
  : >"$old_paths"
  touch -d @1 -- "$old_root" "$old_paths"
  kill -KILL "$killed_pid"
  wait "$killed_pid" 2>/dev/null || true
  status=0
  out="$(cd -- "$tmp/reap-next" && "${base_env[@]}" TMPDIR="$reap_scratch" bash scripts/validate repo --changed HEAD 2>&1)" || status=$?
  reap_want="$(printf '%s\n' "validate: cleanup=reaped path=$killed_root" \
    "validate: cleanup=kept path=$old_root reason=owner-unproved" "validate: cleanup=kept path=$old_paths reason=owner-unproved" | sort)"
  if [[ $status == 0 && ! -e $killed_root && ! -e $killed_paths && -d $live_root && -d $old_root && -f $old_paths &&
        "$(reap_lines "$out" | sort)" == "$reap_want" ]]; then
    ok "a run removes a killed run's root and changed-paths file at its start, names the root, and leaves a live run's roots of either form"
  else
    fail "the reap at a run's start: exit=$status killed-root=$([[ -e $killed_root ]] && echo kept || echo gone) live-root=$([[ -d $live_root ]] && echo kept || echo gone) old-form=$([[ -d $old_root && -f $old_paths ]] && echo kept || echo gone)"
    printf '%s\n' "$out" | sed 's/^/        /'
  fi
  kill -KILL "$(<"$tmp/reap-live/.git/row-pid")" 2>/dev/null || true
  wait "$live_pid" 2>/dev/null || true
else
  fail "the reap case could not hold its runs"; sed 's/^/        /' "$tmp/reap-killed.out" "$tmp/reap-live.out" 2>/dev/null
  [[ -z ${reap_pid:-} ]] || kill -KILL "$reap_pid" 2>/dev/null || true
fi
for name in killed live; do
  [[ ! -s $tmp/reap-$name/.git/row-pid ]] || kill -KILL "$(<"$tmp/reap-$name/.git/row-pid")" 2>/dev/null || true
done

# lslocks can see no entries in a nested PID namespace. Read the
# holders' descriptors in the same namespace as this fixture instead.
smoke_lock_fds() { # GIT-DIR held|released
  python3 - "$@" <<'PYCODE'
from pathlib import Path
import os
import select
import signal
import sys
import time

git_dir = Path(sys.argv[1]).resolve()
paths = {str(git_dir / f"vgs-smoke-{name}") for name in ("hold", "turn")}

def descriptors():
    for fd in Path("/proc").glob("[0-9]*/fd/*"):
        try:
            target = os.readlink(fd)
        except (FileNotFoundError, PermissionError, ProcessLookupError):
            continue
        if target in paths:
            yield fd, target

if sys.argv[2] == "held":
    sys.exit(0 if any(target == str(git_dir / "vgs-smoke-hold") for _, target in descriptors()) else 1)

deadline = time.monotonic() + 3
while True:
    remaining = list(descriptors())
    if not remaining:
        sys.exit(0)
    if time.monotonic() >= deadline:
        break
    time.sleep(0.1)
for fd, path in remaining:
    pid = int(fd.parent.parent.name)
    print(f"lock descriptor still open: pid={pid} path={path}", file=sys.stderr)
    # Clean only this fixture's holder, after binding its process identity.
    try:
        handle = os.pidfd_open(pid)
        try:
            if os.readlink(fd) == path:
                signal.pidfd_send_signal(handle, signal.SIGKILL)
                poller = select.poll()
                poller.register(handle, select.POLLIN)
                poller.poll(1000)
        finally:
            os.close(handle)
    except (FileNotFoundError, ProcessLookupError):
        pass
sys.exit(1)
PYCODE
}

# Signal the row group before the driver, as a service stop can. Keep a
# second row active without a hold until the driver reaps the first
# group's leader. Its payload ignores TERM and keeps working in teardown.
stop_hold() { # SIGNAL EXPECTED-EXIT
  local signal="$1" want="$2" d="$tmp/stop-hold-$1" pid leader stat parent group tick status=0 during=0
  jobs_fixture "$d" test-stop-hold.sh \
    '"tools|stop first group|scripts/test-stop-hold.sh first|"' \
    '"tools|keep validator active|scripts/test-stop-hold.sh peer||entry"' <<'SH'
#!/usr/bin/env bash
read -r stat </proc/self/stat
read -r _ _ group _ <<<"${stat##*) }"
if [[ $1 == first ]]; then trap '' TERM; fi
printf '%s\n' "$group" >".git/ready-$1"
if [[ $1 == peer ]]; then exec sleep 45; fi
until [[ -e .git/end-first ]] || ((SECONDS >= 30)); do sleep 0.05; done
SH
  (cd -- "$d" && exec "${base_env[@]}" OMP_NUM_THREADS=2 VGS_VALIDATE_JOBS=2 \
    setsid env --default-signal=INT "$BASH" scripts/validate tools --full) >"$d.out" 2>&1 &
  pid=$!
  for ((tick = 0; tick < 100; tick++)); do
    [[ -s $d/.git/ready-first && -s $d/.git/ready-peer ]] && break
    sleep 0.1
  done
  if [[ -s $d/.git/ready-first && -s $d/.git/ready-peer ]] && read -r leader <"$d/.git/ready-first" &&
     read -r stat 2>/dev/null <"/proc/$leader/stat" &&
     read -r _ parent group _ <<<"${stat##*) }" && [[ $parent == "$pid" && $group == "$leader" ]] &&
     smoke_lock_fds "$d/.git" held && kill -TERM -- "-$leader"; then
    for ((tick = 0; tick < 100; tick++)); do
      [[ -e /proc/$leader ]] || break
      sleep 0.1
    done
    [[ ! -e /proc/$leader ]] || fail "$signal: validator did not reap the first group's leader"
  else
    fail "$signal: could not verify the active rows and shared lock descriptor"
  fi
  kill -s "$signal" "$pid" || true
  flock -x -E 75 -w 3 "$d/.git/vgs-smoke-hold" true || during=$?
  : >"$d/.git/end-first"
  [[ $during == 75 ]] || fail "$signal: exclusive lock during teardown exited $during, expected 75"
  wait "$pid" || status=$?
  [[ $status == "$want" ]] || fail "$signal: validator exit=$status expected=$want"
  if smoke_lock_fds "$d/.git" released; then
    ok "$signal: stopped validator releases both smoke locks"
  else
    fail "$signal: a smoke lock survived the validator's exit"
  fi
}
stop_hold TERM 143
stop_hold INT 130

if [[ $failures -gt 0 ]]; then
  echo "test-validate: failed=$failures"
  exit 1
fi
echo "test-validate: ok"
