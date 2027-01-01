#!/usr/bin/env bash
# `vgshell pkg run`, `install` and `remove` (bin/vgshell-pkg) and the step runner
# they start, bin/lib/pkg-run.sh. Every command a row reaches is a stub on a
# PATH that holds nothing else but the tools the runner needs: sudo, doas
# and run0 record their argv and run the rest; pacman, paru, apt-get and
# dnf record theirs and print a fixed package list for a picker's query;
# fzf records its argv and its input and answers from a file. No row
# reaches a real package manager or a real elevation command.
#
# Rows run on a pseudo-terminal script(1) opens, apart from the no-terminal
# row, which runs under `setsid -w` with no controlling terminal. The user
# layer of shell.json is a scratch file per row. The row that asks which
# manager to pick from reads a fixture os-release bound over
# /etc/os-release under `unshare -rm`; without user namespaces that row
# cannot run and the suite exits 77 after every other row.
#
# Each control runs a row against a copy of the tree with one rule removed
# from bin/vgshell-pkg or bin/lib/pkg-run.sh, and that row must fail.
set -euo pipefail

source "$(dirname -- "$(readlink -f -- "${BASH_SOURCE[0]}")")/vgshell-rows.sh"
# The review result owner stays outside Codex's writable /tmp root.
review_runtime_parent="$("$node_bin" -e 'process.stdout.write(require(process.argv[1]).protectedParent())' "$repo/scripts/fixtures/pkg-review/world.js")" || exit 1
review_runtime="$(mktemp -d "$review_runtime_parent/vgs-pkg-run.XXXXXXXX")" || exit 1
rt_empty="$review_runtime"
trap 'rm -rf -- "${review_runtime:?}"; rows_cleanup' EXIT
for tool in script setsid timeout unshare; do
  command -v "$tool" >/dev/null || { echo "test-vgshell-pkg-run: status=not-measured missing=$tool"; exit 77; }
done
script_bin="$(command -v script)"

# The tools the runner and the stubs need, and nothing that changes a
# package.
tools="$tmp/tools"; mkdir -p "$tools"
for tool in bash python3 readlink dirname sleep cat env mktemp mkdir rm chmod; do
  found="$(command -v "$tool")" || { echo "test-vgshell-pkg-run: status=not-measured missing=$tool"; exit 77; }
  ln -s -- "$found" "$tools/$tool"
done
ln -s -- "$node_bin" "$tools/node"

# Stubs, one directory per group so a row's PATH names exactly the ones it
# offers. Each writes one line per call to $LOG: its name, then each
# argument in brackets.
record='printf "%s" "${0##*/}" >>"$LOG"; for a; do printf " [%s]" "$a" >>"$LOG"; done; echo >>"$LOG"'
stub() { # DIR NAME BODY
  mkdir -p "$1"
  printf '#!/bin/sh\n%s\n%s\n' "$record" "$3" >"$1/$2"
  chmod +x "$1/$2"
}
for e in sudo doas run0; do
  # sudo -k and the keepalive's -n take no command to run.
  stub "$tmp/elevate-$e" "$e" 'case "$1" in -k) exit 0 ;; -n) shift ;; esac
exec "$@"'
done
managers="$tmp/managers"
stub "$managers" pacman 'case " $* " in *" -Q "*) exit 1 ;; esac
case "$1" in -Slq) printf "alpha\nbeta\ngamma\n" ;; -Qqe) printf "alpha\n" ;; esac
[ "${STUB_FAIL:-}" != "$1" ] || { [ -z "${STUB_SAY:-}" ] || printf "%s\n" "$STUB_SAY"; exit 7; }'
stub "$managers" paru 'case "$1" in -Slqa) printf "aurpkg\n" ;; esac'
stub "$managers" apt-get '[ "${STUB_FAIL:-}" != "$1" ] || exit 7'
# mise records the directory its step runs in.
stub "$managers" mise 'pwd >"$LOG.cwd"'
# dnf 4 prints its metadata notice on stdout unless -q is given, and with
# the format's own newline a blank line after each name, one name per arch.
stub "$managers" dnf 'quiet=no
for a; do [ "$a" != -q ] || quiet=yes; done
case " $* " in *" repoquery "*)
  [ "$quiet" = yes ] || echo "Last metadata expiration check: 0:04:12 ago on Mon 28 Sep 2026 22:10:03 PDT."
  printf "zsh\n\nzsh\n\nfish\n\n" ;;
esac'
# fzf answers its Nth call with $ANSWERS/N and exits with $ANSWERS/N.status,
# 0 when absent; its input lands in $ANSWERS/N.input.
stub "$tmp/picker" fzf 'n=$(( $(cat "$ANSWERS/calls" 2>/dev/null || echo 0) + 1 ))
echo "$n" >"$ANSWERS/calls"
cat >"$ANSWERS/$n.input"
cat "$ANSWERS/$n" 2>/dev/null
exit "$(cat "$ANSWERS/$n.status" 2>/dev/null || echo 0)"'

# Package admission is real; this legacy argv suite submits decline without
# replacing the shared review owner. Review behavior has its own fixture suite.
cat >"$tools/gum" <<'SH'
#!/bin/sh
case "$1" in choose) printf 'Install without review\n' ;; style) shift; printf '%s\n' "$@" ;; esac
SH
chmod +x "$tools/gum"

log="$tmp/log"; answers="$tmp/answers"; cfg="$tmp/cfg"
tree="$tmp/tree"
# A tree holding bin/vgshell-pkg, bin/lib and shell/Core as copies, so a
# control can rewrite any of them, the repository's shell/Commons, shell/Ui and config/
# linked, and bin/vgshell, whose `plugin rescan` a run ends with: with no lock
# file in the rows' runtime directory it prints shell=not-running.
make_tree() { # DIR
  mkdir -p "$1/bin" "$1/shell"
  cp -- "$repo/VERSION" "$1/"
  cp -- "$repo/bin/vgshell-pkg" "$repo/bin/vgshell" "$1/bin/"
  cp -R -- "$repo/bin/lib" "$1/bin/lib"
  cp -R -- "$repo/shell/Core" "$1/shell/Core"
  ln -s -- "$repo/shell/Commons" "$1/shell/Commons"
  ln -s -- "$repo/shell/Ui" "$1/shell/Ui"
  ln -s -- "$repo/config" "$1/config"
  ln -s -- "$repo/packaging" "$1/packaging"
}
make_tree "$tree"

# pkg TREE PATH_DIRS [VAR=VALUE...] -- ARGS: bin/vgshell-pkg on a pseudo-terminal
# with a fresh log, answers and user config directory, PATH the directories
# named (colon-separated) then the tools. PKG_ANSWERS, set before the call
# and emptied by it, holds fzf's answers in order, `status=N` for an exit
# status alone. PKG_CWD, when set, is the directory it starts in. Output
# lands in $tmp/out, the exit
# status in $status. PKG_TTY=none runs it with no controlling terminal
# instead, stderr in $tmp/err. PKG_NODE, when set, runs in node's place.
pkg() {
  local at="$1" dirs="$2" extra=() cmd prefix=()
  shift 2
  while [[ $1 != -- ]]; do extra+=("$1"); shift; done
  shift
  rm -rf -- "$log" "$log.cwd" "$answers" "$tmp/planted"
  : >"$log"
  mkdir -p "$answers" "$cfg/vgshell" "$tmp/home"
  "$node_bin" - "$cfg/vgshell/shell.json" "${PKG_CONFIG:-null}" <<'CONFIG'
const fs=require("node:fs"),value=JSON.parse(process.argv[3])||{};
value.version=6;value.packages??={};value.packages.review??={enabled:false,agent:"",command:""};
fs.writeFileSync(process.argv[2],JSON.stringify(value));
CONFIG
  local i=1 answer
  for answer in "${PKG_ANSWERS[@]}"; do
    [[ $answer == status=* ]] && printf '%s' "${answer#status=}" >"$answers/$i.status" || printf '%s' "$answer" >"$answers/$i"
    i=$((i + 1))
  done
  PKG_ANSWERS=()
  local env_words=(env -i PATH="$dirs:$tools" HOME="$tmp/home" XDG_CONFIG_HOME="$cfg" XDG_RUNTIME_DIR="$rt_empty" XDG_CACHE_HOME="$review_runtime/cache" XDG_STATE_HOME="$tmp/state" XDG_DATA_HOME="$tmp/data"
    LC_ALL=C LOG="$log" ANSWERS="$answers" "${extra[@]}")
  status=0
  if [[ ${PKG_TTY:-} == none ]]; then
    setsid -w "${env_words[@]}" "${PKG_NODE:-$node_bin}" "$at/bin/vgshell-pkg" "$@" </dev/null >"$tmp/out" 2>"$tmp/err" || status=$?
  else
    cmd="$(printf '%q ' "${env_words[@]}" "${PKG_NODE:-$node_bin}" "$at/bin/vgshell-pkg" "$@")"
    if [[ -n ${PKG_OS_RELEASE:-} ]]; then
      prefix=(unshare -rm sh -c 'mount --bind "$1" /etc/os-release && shift && exec "$@"' sh "$PKG_OS_RELEASE")
    fi
    ( cd -- "${PKG_CWD:-.}" && SHELL="$BASH" timeout 30 "${prefix[@]}" "$script_bin" -qec "$cmd" /dev/null ) </dev/null >"$tmp/out" 2>&1 || status=$?
  fi
}
PKG_ANSWERS=()
sudo_path="$managers:$tmp/elevate-sudo"
log_is() { [[ "$(sed '/^paru .*\[-Qua\]/d' "$log")" == "$1" ]] || { printf 'log: [%s]\nwant: [%s]\n' "$(cat -- "$log")" "$1" >"$tmp/why"; return 1; }; }
out_has() { grep -qF -- "$1" "$tmp/out"; }
# The output's words in order, colour dropped, as a step wider than the
# terminal shows them wrapped over several lines.
out_has_words() {
  local output
  output="$(sed -E $'s/\e\\[[0-9;]*m//g; s/^   │ (↳ )?//' "$tmp/out" | tr -s '\r\n ' '   ')" || return
  grep -qF -- "$1" <<<"$output"
}
lines() { printf '%s\n' "$@"; }

# Each row takes the tree it runs and answers 0 when every expectation holds.
row_no_terminal() {
  PKG_TTY=none pkg "$1" "$sudo_path" -- ensure-helper
  [[ $status == 1 && "$(head -n 1 "$tmp/err")" == "vgshell: refused: ensure-helper=no-terminal" ]] && log_is "" || return 1
  PKG_TTY=none pkg "$1" "$sudo_path" -- run install --manager pacman foo
  [[ $status == 1 && "$(head -n 1 "$tmp/err")" == "vgshell: refused: run=no-terminal" ]] && log_is ""
}
row_shell_process() {
  pkg "$1" "$sudo_path" VGSHELL_RUNNER_PID=4242 -- ensure-helper
  [[ $status == 1 ]] && out_has "vgshell: refused: caller=shell verb=ensure-helper" && log_is "" || return 1
  pkg "$1" "$sudo_path" VGSHELL_RUNNER_PID=4242 -- run install --manager pacman foo
  [[ $status == 1 ]] && out_has "vgshell: refused: caller=shell verb=run" && log_is ""
}
row_pacman_install() {
  pkg "$1" "$sudo_path" -- run install --manager pacman foo bar
  [[ $status == 0 ]] && out_has "   │ sudo pacman -S --needed -- foo bar" && log_is "$(lines \
    "sudo [-k]" "sudo [/usr/bin/true]" \
    "sudo [pacman] [-S] [--needed] [--] [foo] [bar]" "pacman [-S] [--needed] [--] [foo] [bar]" \
    "sudo [-k]")"
}
row_engine_archive() {
  local file="$tmp/engine local.deb"
  printf 'engine fixture\n' >"$file"
  stub "$managers" dpkg-deb 'cat "$ENGINE_METADATA"'
  printf 'Package: vgshell-quickshell\nVersion: 0.3.2+git2b4501a+vgs5-1\nArchitecture: amd64\n' >"$tmp/engine-metadata"
  pkg "$1" "$sudo_path" ENGINE_METADATA="$tmp/engine-metadata" -- run engine-archive --manager apt "$file"
  [[ $status == 0 ]] && grep -qxF "apt-get [install] [--] [$file]" "$log" || return 1
  printf 'Package: quickshell\nVersion: 0.3.2\nArchitecture: amd64\n' >"$tmp/engine-metadata"
  pkg "$1" "$sudo_path" ENGINE_METADATA="$tmp/engine-metadata" -- run engine-archive --manager apt "$file"
  [[ $status == 1 ]] && ! grep -q '^apt-get ' "$log" || return 1
  pkg "$1" "$sudo_path" -- run install --manager apt "$file"
  [[ $status == 1 ]] && ! grep -q '^apt-get ' "$log"
}
row_engine_rebuild() {
  local at="$1"
  pkg "$at" "$sudo_path" -- plan reinstall aur vgshell-quickshell
  [[ $status == 0 ]] && "$node_bin" -e 'const assert=require("node:assert/strict"), fs=require("node:fs");
    assert.deepEqual(JSON.parse(fs.readFileSync(process.argv[1], "utf8")).steps, [["paru", "-S", "--", "vgshell-quickshell"]]);' "$tmp/out" || return 1

  PKG_CONFIG='{"packages":{"review":{"enabled":true,"agent":"","command":""}}}' pkg "$at" "$sudo_path" -- run engine-rebuild
  [[ $status == 0 ]] && grep -qEx 'paru \[--review\] \[--nosudoloop\] \[--fm\] \[.+/review\] \[--makepkg\] \[.+/build\] \[--nofailfast\] \[--batchinstall\] \[-S\] \[--rebuild=yes\] \[--nokeepsrc\] \[--\] \[aur/vgshell-quickshell\]' "$log" || return 1

  stub "$tmp/yay-only" yay ''
  pkg "$at" "$tmp/yay-only:$tmp/elevate-sudo" -- run engine-rebuild
  [[ $status == 0 ]] && grep -qxF 'yay [-S] [--rebuild] [--keepsrc=false] [--] [aur/vgshell-quickshell]' "$log" || return 1

  pkg "$at" "$sudo_path" -- run engine-rebuild other
  [[ $status == 2 && ! -s $log ]] || return 1
  PKG_TTY=none pkg "$at" "$sudo_path" -- run engine-rebuild
  [[ $status == 1 && ! -s $log ]]
}
row_apt_upgrade() {
  pkg "$1" "$sudo_path" -- run upgrade --manager apt
  [[ $status == 0 ]] && log_is "$(lines \
    "sudo [-k]" "sudo [/usr/bin/true]" \
    "sudo [apt-get] [update]" "apt-get [update]" \
    "sudo [apt-get] [full-upgrade]" "apt-get [full-upgrade]" \
    "sudo [-k]")"
}
# An upgrade keeps the packages after --ignore out, through the table's
# option, and a manager without one refuses them before any step.
row_pacman_ignore() {
  pkg "$1" "$sudo_path" -- run upgrade --manager pacman --ignore foo bar
  [[ $status == 0 ]] && log_is "$(lines \
    "sudo [-k]" "sudo [/usr/bin/true]" \
    "sudo [pacman] [-Syu] [--ignore] [foo] [--ignore] [bar]" "pacman [-Syu] [--ignore] [foo] [--ignore] [bar]" \
    "sudo [-k]")"
}
row_aur_ignore() {
  pkg "$1" "$managers:$tmp/elevate-sudo" -- run upgrade --manager aur --ignore aurpkg
  [[ $status == 0 ]] && log_is "$(lines "paru [--skipreview] [--batchinstall] [-Sua] [--ignore] [aurpkg]" "sudo [-k]" "paru [--gendb]" "sudo [-k]")"
}
row_ignore_unsupported() {
  pkg "$1" "$sudo_path" -- run upgrade --manager apt --ignore foo
  [[ $status == 1 ]] && out_has "vgshell: refused: manager=apt option=ignore reason=unsupported" && log_is "" || return 1
  # A verified-file run refuses before its pacman -Q, download or root step.
  pkg "$1" "$sudo_path" -- run upgrade --manager verified-file --ignore gliff
  [[ $status == 1 ]] && out_has "vgshell: refused: manager=verified-file option=ignore reason=unsupported" && log_is "" || return 1
  pkg "$1" "$sudo_path" -- run upgrade --manager verified-file --config "$tmp/pacman.conf"
  [[ $status == 1 ]] && out_has "vgshell: refused: manager=verified-file option=config reason=unsupported" && log_is ""
}
row_upgrade_config() {
  local manager
  for manager in pacman aur; do
    pkg "$1" "$sudo_path" -- run upgrade --manager "$manager" --config "$tmp/config with spaces" --ignore held
    [[ $status == 0 ]] || return 1
    case "$manager" in
      pacman) grep -qxF "pacman [--config] [$tmp/config with spaces] [-Syu] [--ignore] [held]" "$log" || return 1 ;;
      aur) log_is "$(lines "paru [--config] [$tmp/config with spaces] [--skipreview] [--batchinstall] [-Sua] [--ignore] [held]" "sudo [-k]" "paru [--config] [$tmp/config with spaces] [--gendb]" "sudo [-k]")" || return 1 ;;
    esac
  done
  for manager in apt mise; do
    pkg "$1" "$sudo_path" -- run upgrade --manager "$manager" --config "$tmp/unused"
    [[ $status == 1 && ! -s $log ]] || return 1
  done
  pkg "$1" "$sudo_path" -- run install --manager pacman --config "$tmp/unused" foo
  [[ $status == 0 ]] || return 1
  pkg "$1" "$sudo_path" -- run upgrade --manager pacman --config
  [[ $status == 2 && ! -s $log ]]
}
row_first_failure() {
  pkg "$1" "$sudo_path" STUB_FAIL=update -- run upgrade --manager apt
  [[ $status == 7 ]] && log_is "$(lines \
    "sudo [-k]" "sudo [/usr/bin/true]" "sudo [apt-get] [update]" "apt-get [update]" "sudo [-k]")"
}
# A failed install the presenter records: the owner keeps the failed
# step's output and its outcome carries the last lines, the mirror's
# password masked (PackageReview.failureLines). The presenter stand-in runs
# node as its child with the outcome channel, as `vgshell-tui present`
# does, and the row's PATH adds the tools the step's transcript and its
# cut need.
presenter="$tmp/presenter"
printf '#!/bin/sh\nVGS_TUI_OUTCOME_PID=$$ "$NODE" "$@"\n' >"$presenter"; chmod +x "$presenter"
transcript_tools="$tmp/transcript-tools"; mkdir -p "$transcript_tools"
for tool in script stat tail timeout awk grep head; do
  found="$(command -v "$tool")" || { echo "test-vgshell-pkg-run: status=not-measured missing=$tool"; exit 77; }
  ln -s -- "$found" "$transcript_tools/$tool"
done
row_failed_lines() {
  local want
  rm -f -- "${tmp:?}/outcome"; : >"$tmp/outcome"; chmod 600 "$tmp/outcome"
  PKG_NODE="$presenter" pkg "$1" "$sudo_path:$transcript_tools" NODE="$node_bin" STUB_FAIL=-S STUB_SAY="error: failed retrieving file from https://smoke:mirror-secret@mirror.invalid/core" \
    VGS_TUI_OUTCOME="$tmp/outcome" VGS_TUI_RECORD_KEY=core/requirements-install VGS_TUI_RECORD_RUN=7-1 -- run install --manager pacman foo
  want='{"kind":"package-failed","manager":"pacman","helper":null,"status":7,"lines":["error: failed retrieving file from https://\u2026@mirror.invalid/core"]}'
  [[ $status == 7 && "$(cat -- "$tmp/outcome")" == "$("$node_bin" -e 'process.stdout.write(JSON.stringify(JSON.parse(process.argv[1])) + "\n")' "$want")" ]] ||
    { printf 'outcome: [%s]\nwant: [%s]\n' "$(cat -- "$tmp/outcome")" "$want" >"$tmp/why"; return 1; }
}
row_doas() {
  pkg "$1" "$managers:$tmp/elevate-doas:$tmp/elevate-run0" -- run remove --manager pacman foo
  [[ $status == 0 ]] && log_is "$(lines "doas [pacman] [-Rns] [--] [foo]" "pacman [-Rns] [--] [foo]")"
}
row_run0() {
  pkg "$1" "$managers:$tmp/elevate-run0" -- run upgrade --manager dnf
  [[ $status == 0 ]] && log_is "$(lines "run0 [dnf] [upgrade]" "dnf [upgrade]")"
}
row_configured() {
  PKG_CONFIG='{ "packages": { "elevate": "doas" } }' pkg "$1" "$sudo_path:$tmp/elevate-doas" -- run upgrade --manager pacman
  [[ $status == 0 ]] && log_is "$(lines "doas [pacman] [-Syu]" "pacman [-Syu]")"
}
row_configured_absent() {
  PKG_CONFIG='{ "packages": { "elevate": "run0" } }' pkg "$1" "$sudo_path" -- run upgrade --manager pacman
  [[ $status == 1 ]] && out_has "vgshell: refused: elevate=run0 reason=absent source=packages.elevate" && log_is ""
}
row_configured_unknown() {
  PKG_CONFIG='{ "packages": { "elevate": "pkexec" } }' pkg "$1" "$sudo_path" -- run upgrade --manager pacman
  [[ $status == 1 ]] && out_has "vgshell: refused: user-config=malformed path=$cfg/vgshell/shell.json error=packages.elevate must be one of sudo, doas, run0, got \"pkexec\"" && log_is ""
}
row_no_elevator() {
  pkg "$1" "$managers" -- run upgrade --manager pacman
  [[ $status == 1 ]] && out_has "vgshell: refused: elevate=none candidates=sudo,doas,run0" && log_is ""
}
row_literal_name() {
  local name="\$(touch\${IFS}$tmp/planted)"
  pkg "$1" "$sudo_path" -- run install --manager pacman "$name"
  [[ $status == 0 && ! -e $tmp/planted ]] && grep -qxF "pacman [-S] [--needed] [--] [$name]" "$log"
}
row_home_directory() {
  mkdir -p "$tmp/project"
  printf '[tools]\nnode = "18"\n' >"$tmp/project/mise.toml"
  PKG_CWD="$tmp/project" pkg "$1" "$managers" -- run upgrade --manager mise
  [[ $status == 0 && "$(cat "$log.cwd" 2>/dev/null)" == "$tmp/home" ]] && log_is "mise [upgrade]"
}
# An update runs as an install does, in the terminal with each step shown:
# mise's names the latest version of each tool, and pacman's is its
# install behind the elevation command.
row_update() {
  pkg "$1" "$managers" -- run update --manager mise pi npm:agent-browser
  [[ $status == 0 ]] && out_has_words "env MISE_MINIMUM_RELEASE_AGE=0 mise use --global pi@latest npm:agent-browser@latest" &&
    log_is "mise [use] [--global] [pi@latest] [npm:agent-browser@latest]" || return 1
  pkg "$1" "$sudo_path" -- run update --manager pacman foo
  [[ $status == 0 ]] && out_has "sudo pacman -S --needed -- foo" && log_is "$(lines \
    "sudo [-k]" "sudo [/usr/bin/true]" \
    "sudo [pacman] [-S] [--needed] [--] [foo]" "pacman [-S] [--needed] [--] [foo]" \
    "sudo [-k]")" || return 1
  pkg "$1" "$managers" -- run update --manager mise
  [[ $status == 2 ]] && out_has "vgshell: refused: names=missing" && log_is ""
}
# An update installs the packages after --install in the same run: in the
# update's own step for pacman, whose steps are the same, and in an install
# step before it for mise. An empty tail is a bad invocation.
row_update_installs() {
  pkg "$1" "$sudo_path" -- run update --manager pacman foo --install bar baz
  [[ $status == 0 ]] && log_is "$(lines \
    "sudo [-k]" "sudo [/usr/bin/true]" \
    "sudo [pacman] [-S] [--needed] [--] [foo] [bar] [baz]" "pacman [-S] [--needed] [--] [foo] [bar] [baz]" \
    "sudo [-k]")" || return 1
  pkg "$1" "$managers" -- run update --manager mise pi --install node
  [[ $status == 0 ]] && log_is "$(lines "mise [use] [--global] [node]" "mise [use] [--global] [pi@latest]")" || return 1
  pkg "$1" "$managers" -- run update --manager mise pi --install
  [[ $status == 2 ]] && out_has "vgshell: refused: option=--install value=missing" && log_is ""
}
row_aur_unelevated() {
  pkg "$1" "$managers:$tmp/elevate-sudo" -- run install --manager aur aurpkg
  [[ $status == 0 ]] && log_is "$(lines "paru [--skipreview] [--batchinstall] [-S] [--needed] [--] [aurpkg]" "sudo [-k]" "paru [--gendb]" "sudo [-k]")"
}
row_picker_install() {
  PKG_ANSWERS=($'beta\ngamma\n')
  pkg "$1" "$sudo_path:$tmp/picker" VGS_TUI_SUCCESS='#112233' -- install --manager pacman
  [[ $status == 0 && "$(cat "$answers/1.input")" == "$(lines alpha beta gamma)" ]] && log_is "$(lines \
    "pacman [-Slq]" \
    "fzf [--multi] [--preview='pacman' '-Sii' {1}] [--preview-label=alt-p: toggle description, alt-j/k: scroll, tab: multi-select] [--preview-label-pos=bottom] [--preview-window=down:65%:wrap] [--bind=alt-p:toggle-preview] [--bind=alt-d:preview-half-page-down,alt-u:preview-half-page-up] [--bind=alt-k:preview-up,alt-j:preview-down] [--color=pointer:#112233,marker:#112233]" \
    "sudo [-k]" "sudo [/usr/bin/true]" \
    "sudo [pacman] [-S] [--needed] [--] [beta] [gamma]" "pacman [-S] [--needed] [--] [beta] [gamma]" \
    "sudo [-k]")"
}
row_picker_remove() {
  PKG_ANSWERS=($'alpha\n')
  pkg "$1" "$sudo_path:$tmp/picker" -- remove --manager pacman
  [[ $status == 0 ]] && grep -qF "[--preview='pacman' '-Qi' {1}]" "$log" && grep -qF "[--color=pointer:red,marker:red]" "$log" &&
    grep -qxF "pacman [-Qqe]" "$log" && grep -qxF "sudo [pacman] [-Rns] [--] [alpha]" "$log"
}
row_picker_cancelled() {
  PKG_ANSWERS=(status=130)
  pkg "$1" "$sudo_path:$tmp/picker" -- install --manager pacman
  [[ $status == 130 ]] && [[ "$(grep -c -e '^sudo' -e '^pacman \[-S\]' "$log")" == 0 ]]
}
row_picker_nothing() {
  PKG_ANSWERS=(status=1)
  pkg "$1" "$sudo_path:$tmp/picker" -- install --manager pacman
  [[ $status == 0 ]] && [[ "$(grep -c -e '^sudo' "$log")" == 0 ]]
}
row_aur_picker() {
  PKG_ANSWERS=($'aurpkg\n')
  pkg "$1" "$sudo_path:$tmp/picker" -- install --manager aur
  [[ $status == 0 ]] && grep -qF "[--preview='paru' '-Siia' {1}]" "$log" && [[ "$(grep -c '^sudo' "$log")" == 2 ]] &&
    grep -qxF "paru [--skipreview] [--batchinstall] [-S] [--needed] [--] [aurpkg]" "$log"
}
row_picker_unsupported() {
  pkg "$1" "$managers:$tmp/picker:$tmp/elevate-sudo" -- remove --manager aur
  [[ $status == 1 ]] && out_has "vgshell: refused: manager=aur picker=remove reason=unsupported" && log_is ""
}

row_dnf_picker() {
  PKG_ANSWERS=($'fish\n')
  pkg "$1" "$sudo_path:$tmp/picker" -- install --manager dnf
  [[ $status == 0 && "$(cat "$answers/1.input")" == "$(lines zsh fish)" ]] && grep -qxF "sudo [dnf] [install] [fish]" "$log"
}
row_picker_without_fzf() {
  pkg "$1" "$sudo_path" -- install --manager pacman
  [[ $status == 1 ]] && out_has "vgshell: refused: picker=fzf reason=absent" && log_is ""
}

# The public operation reaches the shared installer with stand-ins. The
# build publishes its helper only on success, just as makepkg -si does.
row_ensure_helper() {
  local at="$1" failure expected helper_bin="$tmp/helper-bin"
  mkdir -p "$helper_bin"
  ln -sf -- "$managers/pacman" "$helper_bin/pacman"
  stub "$helper_bin" git 'if [ "$1" != clone ]; then exec /usr/bin/git "$@"; fi
[ "${HELPER_FAILURE:-}" != clone ] || exit 6
for destination; do :; done
mkdir -p "$destination"
printf "pkgbase = paru\npkgname = paru\n" >"$destination/.SRCINFO"
printf "pkgname=paru\n" >"$destination/PKGBUILD"
/usr/bin/git -C "$destination" init --quiet --template=
/usr/bin/git -C "$destination" add --force --all -- .
GIT_AUTHOR_NAME=Fixture GIT_AUTHOR_EMAIL=fixture@example.invalid GIT_COMMITTER_NAME=Fixture GIT_COMMITTER_EMAIL=fixture@example.invalid /usr/bin/git -C "$destination" commit --quiet -m recipe
printf "%s\\n" "$destination" >"$LOG.build"'
  stub "$helper_bin" pacman-conf 'printf "%s\n" "$HELPER_BIN/db"'
  stub "$helper_bin" makepkg '[ "${HELPER_FAILURE:-}" != build ] || exit 8
printf "#!/bin/sh\\nexit 0\\n" >"$HELPER_BIN/paru"
chmod +x "$HELPER_BIN/paru"'
  while read -r failure expected; do
    rm -f -- "$helper_bin/paru" "$log.build"
    PKG_OS_RELEASE="$tmp/os-release-arch" pkg "$at" "$helper_bin:$tmp/elevate-sudo" HELPER_BIN="$helper_bin" HELPER_FAILURE="$failure" -- ensure-helper
    [[ $status == "$expected" ]] || return 1
    grep -qxF 'pacman [-S] [--needed] [--] [base-devel] [git]' "$log" || return 1
    if [[ -f $log.build ]]; then [[ ! -e $(cat "$log.build") ]] || return 1; fi
    case "$failure" in
      none) grep -qxF 'makepkg [-si]' "$log" && [[ -x $helper_bin/paru ]] || return 1 ;;
      clone) ! grep -q '^makepkg ' "$log" || return 1 ;;
    esac
  done <<'ROWS'
clone 6
build 8
none 0
ROWS
  PKG_OS_RELEASE="$tmp/os-release-arch" pkg "$at" "$helper_bin:$tmp/elevate-sudo" -- ensure-helper
  [[ $status == 0 ]] && log_is ""
}

# loads: bin/vgshell-tui shell/plugins/vgs.updates/manifest.json -- the automatic package fixture copies the presenter and links the plugin directory
# The disposable copy binds os-release and the absolute sudo executable.
# The stand-in records the exact privileged call without executing pacman.
row_auto_update() {
  "$node_bin" - "$repo" "$1" "$tmp" <<'JS'
const assert = require("node:assert/strict");
const fs = require("node:fs"), path = require("node:path"), cp = require("node:child_process");
const [repo, tree, tmp] = process.argv.slice(2);
const world = require(path.join(repo, "scripts/fixtures/pkg-review/world.js"));
const bin = path.join(tree, "bin");
const app = path.join(bin, "vgshell-tui");
fs.copyFileSync(path.join(repo, "bin/vgshell-tui"), app);
fs.mkdirSync(path.join(tree, "shell/plugins"), { recursive: true });
fs.symlinkSync(path.join(repo, "shell/plugins/vgs.updates"), path.join(tree, "shell/plugins/vgs.updates"));
function bind(file, pattern, value) {
    const source = fs.readFileSync(file, "utf8");
    assert.equal(source.split(pattern).length, 2);
    assert.equal(fs.lstatSync(file).isSymbolicLink(), false);
    fs.writeFileSync(file, source.replace(pattern, value));
}
const osRelease = path.join(tree, "os-release");
fs.writeFileSync(osRelease, "ID=arch\n");
bind(path.join(bin, "vgshell-pkg"), '"/etc/os-release"', JSON.stringify(osRelease));
bind(path.join(bin, "vgshell-pkg"), 'claimAutoSlot(run, owner.settings.autoTime, new Date())',
    'claimAutoSlot(run, owner.settings.autoTime, new Date(2026, 10, 1, 3, 0))');
const sudo = path.join(tree, "sudo");
bind(path.join(tree, "shell/Core/PackageManagers.js"), '"/usr/bin/sudo"', JSON.stringify(sudo));
const script = (file, content) => {
    fs.rmSync(file, { force: true });
    fs.writeFileSync(file, "#!/bin/sh\nset -eu\n" + content + "\n", { mode: 0o755 });
};
script(path.join(bin, "vgshell-sudo-grant"), String.raw`
test "$#" = 1
test "$1" = auto-status
echo access >>"$REVIEW_WORLD/calls"
case "$SCENARIO" in
  grant) echo auto-access=inactive ;;
  broad) echo sudo-grant=active until=indefinite root-half=current ;;
  malformed) printf 'auto-access=active\nextra\n' ;;
  unsafe)
    echo auto-access=active
    echo 'vgs-sudo-grant: refused: auto-access=unknown repo=local cause=signatures' >&2
    exit 1 ;;
  *) echo auto-access=active ;;
esac`);
script(path.join(bin, "vgshell"), 'test "$*" = "self status --json --aur-result"; cat >"$REVIEW_WORLD/aur-row"; cat "$REVIEW_WORLD/self"');
// Outcomes with a new hc, and which ones must leave the core alone.
const skipped = ["current", "newer", "stopped"];
const refused = ["ambiguous", "outside", "linkedRoot", "wrongBinary", "badStatus", "duplicateAddress"];
const herdrCases = {
    "only-mise": "finished", "mise-failed": "finished", "system-fail": "finished",
    restartFailed: "failed", stale: "failed", changedCore: "failed",
    fewer: "unknown", replaced: "unknown", changedHolder: "unknown"
};
for (const name of skipped) herdrCases[name] = "skipped";
for (const name of refused) herdrCases[name] = "failed";
const scenarios = [
    ["fedora", "finished", 0], ["debian", "finished", 0], ["nixos", "finished", 0],
    ["only-mise", "finished", 0],
    ...Object.keys(herdrCases).filter(name => !name.includes("-")).map(name => [name, "finished", 1]),
    ["off", "inactive", 0],
    ["missed", "inactive", 0],
    ["battery", "skipped", 0],
    ["power-unread", "failed", 0],
    ["grant", "failed", 0],
    ["broad", "failed", 0],
    ["malformed", "failed", 0],
    ["unsafe", "failed", 0],
    ["revoked", "failed", 0],
    ["doas", "failed", 0],
    ["inhibitor", "failed", 0],
    ["system-fail", "failed", 1],
    ["busy", "skipped", 0],
    ["clean", "finished", 1],
    ["release", "finished", 1],
    ["mise-failed", "finished", 1],
    ["mise-absent", "finished", 1],
    ["partial", "incomplete", 1],
    ["inventory", "incomplete", 1],
    ["engine", "failed", 1],
    ["engine-unread", "failed", 1],
    ["only-system", "finished", 1],
    ["only-aur", "finished", 0],
    ["only-aur-command", "finished", 0],
    ["only-vgs", "finished", 0],
    ["only-vgs-engine", "failed", 0]
];
// The four switches of a scenario: the one it names, else the system and
// mise, whose steps these rows judge.
const switchesOf = scenario => Object.fromEntries(["System", "Mise", "Aur", "Vgs"].map(name =>
    ["auto" + name, scenario.startsWith("only-") ? scenario.split("-")[1] === name.toLowerCase() : ["System", "Mise"].includes(name)]));
async function exercise() {
for (const [scenario, expected, system] of scenarios) {
    const nonArch = { fedora: ["ID=fedora\nVERSION_ID=44", "dnf5"], debian: ["ID=debian\nVERSION_CODENAME=forky", "apt-get"], nixos: ["ID=nixos", "nix"] }[scenario];
    fs.writeFileSync(osRelease, (nonArch?.[0] || "ID=arch") + "\n");
    const root = fs.mkdtempSync(path.join(tmp, "auto-"));
    const w = world.create(root, { settings: { enabled: false, agent: "codex", command: "" } });
    const write = (name, text) => fs.writeFileSync(path.join(root, name), text);
    const tool = (name, text) => script(path.join(root, "tools", name), text);
    const engine = /^(?:only-vgs-)?engine/.test(scenario), switches = switchesOf(scenario);
    const config = { version: 6, plugins: [{ id: "vgs.updates", autoUpdate: scenario !== "off", ...switches,
        autoTime: scenario === "missed" ? "04:00" : "03:00", snapshot: "auto", aurCommand: scenario === "only-aur-command" ? "paru -Sua --ignore foreign" : "" }],
        packages: { review: { enabled: false, agent: "codex", command: "" } } };
    if (scenario === "doas") config.packages.elevate = "doas";
    write("config/vgshell/shell.json", JSON.stringify(config));
    const self = scenario === "release" ? { package: "vgshell", behind: true, step: "none", reason: "package-manager" }
        : { package: "vgshell-git", behind: !engine, step: engine ? "none" : "rebuild", reason: null };
    write("self", JSON.stringify({ ...self, error: null }));
    write("calls", "");
    write("installed", "widget 1-1\nvgshell-git 1-1\nforeign 1-1\n");
    // An earlier night's packages, neither of them pending by now.
    const prepared = path.join(w.env.XDG_CACHE_HOME, "vgshell/package-build/prepared"), record = path.join(prepared, "record.json");
    if (scenario.startsWith("only-")) {
        fs.mkdirSync(prepared, { recursive: true, mode: 0o700 });
        for (const base of ["earlier", "vgshell"]) fs.mkdirSync(path.join(prepared, "packages", base), { recursive: true });
        fs.writeFileSync(record, JSON.stringify({ run: "auto-0", closed: false, entries: ["earlier", "vgshell"].map(name =>
            ({ state: "ready", base: name, names: [name], installed: { [name]: null }, rebuild: false, tree: "0".repeat(40), version: "2-1", sources: [], concerns: [], reviewed: true, files: [], qt: null })) }), { mode: 0o600 });
    }
    const env = { ...w.env, VGSHELL_RUNNER_PID: "4242", SCENARIO: scenario };
    // Embed fixture paths in the disposable stand-in. No caller values
    // may reach this process through the environment.
    fs.writeFileSync(sudo, "#!" + process.execPath + "\n" + `
const fs = require("node:fs");
const assert = require("node:assert/strict");
const root = ${JSON.stringify(root)};
fs.appendFileSync(root + "/calls", "system\\n");
assert.deepEqual(process.argv.slice(2), ["-n", "-k", "-u", "root", "--", "/usr/bin/pacman", "-Syu", "--noconfirm"]);
assert.deepEqual({ ...process.env }, { PATH: "/usr/bin", LC_ALL: "C" });
assert.equal(process.cwd(), "/");
assert.equal(fs.readFileSync(0).length, 0);
console.log("https://user:private@example.invalid/token");
if (${JSON.stringify(scenario)} === "system-fail") process.exit(7);
fs.writeFileSync(root + "/installed", "widget 2-1\\nvgshell-git 1-1\\nforeign 1-1\\n");
`, { mode: 0o755 });
    const target = herdrCases[scenario], install = path.join(root, "data/mise/installs/http-herdr-core/0.1.23");
    const hc = path.join(install, "hc");
    const socket = path.join(w.env.XDG_RUNTIME_DIR, "herdr-core/default.sock");
    env.HC_SOCKET = path.join(path.dirname(socket), "other.sock");
    env.HC_SESSION = "other";
    const row = { installed: true, active: true, version: "0.1.23", install_path: install };
    write("mise.json", JSON.stringify(target || !switches.autoMise ?
        { "http:herdr-core": scenario === "ambiguous" ? [row, row] : [row] } : {}));
    tool("hc", 'echo forbidden >>"$REVIEW_WORLD/calls"; exit 1');
    if (scenario === "linkedRoot") {
        fs.mkdirSync(path.dirname(install), { recursive: true });
        fs.symlinkSync(path.join(root, "tools"), install);
    } else fs.mkdirSync(install, { recursive: true });
    if (scenario === "outside") fs.symlinkSync(path.join(root, "tools/hc"), hc);
    else if (scenario !== "linkedRoot") script(hc, String.raw`
test "$PWD" = "$HOME"
if read -r line; then exit 1; fi
case "$*" in
  --version) echo "hc ${scenario === "wrongBinary" ? "0.1.22" : "0.1.23"}"; exit ;;
  "server restart --json")
    test "$HC_SOCKET" = "$XDG_RUNTIME_DIR/herdr-core/default.sock"
    test "$HC_SESSION" = default
    echo restart >>"$REVIEW_WORLD/calls" ;;
  *) echo forbidden >>"$REVIEW_WORLD/calls"; exit 1 ;;
esac
if [ "$SCENARIO" = restartFailed ]; then
  echo 'https://user:private@example.invalid/failed' >&2
  exit 9
fi
: >"$REVIEW_WORLD/restarted"
echo '{}'
`);
    if (scenario !== "mise-absent") tool("mise", String.raw`
test "$PWD" = "$HOME"
case "$*" in
  "ls --installed --json")
    test "${switches.autoMise}" = true || echo forbidden >>"$REVIEW_WORLD/calls"
    cat "$REVIEW_WORLD/mise.json"; exit ;;
  upgrade) ;;
  *) echo forbidden >>"$REVIEW_WORLD/calls"; exit 1 ;;
esac
test "$MISE_MINIMUM_RELEASE_AGE" = 0
test "$VGSHELL_RUNNER_PID" = 4242
set +u
test -z "$VGS_TUI_OUTCOME"
set -u
if read -r line; then exit 1; fi
echo mise >>"$REVIEW_WORLD/calls"
if [ "$SCENARIO" = mise-failed ]; then
  echo "Could not download https://user:private@example.invalid/tool" >&2
  exit 8
fi
`);
    tool("checkupdates", String.raw`
if flock -n "$XDG_RUNTIME_DIR/vgshell/pkg-check.lock" /usr/bin/true; then exit 9; fi
echo locked >>"$REVIEW_WORLD/calls"
if [ "$SCENARIO" = revoked ]; then
  sed -i 's/"autoUpdate":true/"autoUpdate":false/' "$XDG_CONFIG_HOME/vgshell/shell.json"
fi
if [ "$SCENARIO" = inventory ]; then
  echo "https://user:private@example.invalid/mirror" >&2
  exit 1
fi
echo "widget 1-1 -> 2-1"
`);
    tool("busctl", scenario === "power-unread" ? "exit 1" : "echo b " + (scenario === "battery"));
    tool("systemd-inhibit", String.raw`
test "$1 $2 $3" = "--no-ask-password --what=sleep:shutdown --mode=block"
test "$SCENARIO" != inhibitor || exit 1
while [ "$1" != -- ]; do shift; done
shift
echo held >>"$REVIEW_WORLD/calls"
status=0
"$@" || status=$?
exit "$status"
`);
    for (const name of ["sudo", "snapper", "makepkg", "codex"])
        tool(name, 'echo forbidden >>"$REVIEW_WORLD/calls"; exit 1');
    tool("pacman", String.raw`
if [ "$1" = -Qql ]; then
  case "$SCENARIO" in
    engine-unread) exit 3 ;;
    engine*|*-engine) echo "$REVIEW_WORLD/engine/bin/quickshell"; exit ;;
  esac
  echo "error: package 'vgshell-quickshell' was not found" >&2
  exit 1
fi
test "$1" = -Q
test "$SCENARIO" != partial
cat "$REVIEW_WORLD/installed"
`);
    fs.mkdirSync(path.join(root, "engine/bin"), { recursive: true });
    script(path.join(root, "engine/bin/quickshell"), String.raw`
test "$1" = --private-check-compat
printf '\033[31mCOMPATIBILITY WARNING: Quickshell was built against Qt 6.9.0 but the system has updated to Qt 6.9.1 without rebuilding the package. This is likely to cause crashes, so you must rebuild the quickshell package.\n\033[0m'
exit 1
`);
    tool("paru", String.raw`
case "$*" in
  -Qua) echo "foreign 1-1 -> 2-1" ;;
  "-Po -- "*)
    test -s "$XDG_STATE_HOME/vgshell/updates/auto/outcome.json"
    echo "plan $3" >>"$REVIEW_WORLD/calls"
    exit 1 ;;
  *) echo forbidden >>"$REVIEW_WORLD/calls"; exit 1 ;;
esac
`);
    if (nonArch) {
        tool(nonArch[1], 'echo forbidden >>"$REVIEW_WORLD/calls"; exit 1');
        fs.rmSync(path.join(root, "tools/checkupdates"));
        if (scenario !== "fedora") fs.rmSync(path.join(root, "tools/pacman"));
        else tool("pacman", 'echo forbidden >>"$REVIEW_WORLD/calls"; exit 1');
    }
    const runner = ["auto-present", "--run", "auto-1"];
    const command = scenario === "busy" ? ["flock", path.join(w.env.XDG_RUNTIME_DIR, "vgs-tui-updates.lock"), app, ...runner] : [app, ...runner];
    // Plain JSON-RPC on a private socket. A post-restart terminal may end
    // or be replaced even when the aggregate live count stays the same.
    const server = require("node:net").createServer(client => {
        client.once("data", data => {
            const { id, method } = JSON.parse(data);
            const after = fs.existsSync(path.join(root, "restarted"));
            const changed = name => after && scenario === name;
            const version = scenario === "current" ? "0.1.23" : scenario === "newer" ? "0.1.30" :
                after && !changed("stale") ? "0.1.23" : "0.1.9";
            const live = changed("fewer") ? 0 : scenario === "duplicateAddress" ? 2 : 1;
            const result = method === "server.status" ? {
                version, core: { id: changed("changedCore") ? "other" : "test" }, live,
                holders: [{ instance: changed("changedHolder") ? "other" : "first", terminals: live }]
            } : { terminals: Array.from({ length: live }, () => ({ state: "live", address: changed("replaced") ? "t2" : "t1", pid: 123 })) };
            assert.ok(["server.status", "terminal.list"].includes(method));
            client.end(JSON.stringify({ jsonrpc: "2.0", id, result: scenario === "badStatus" ? {} : result }) + "\n");
        });
    });
    if (target) {
        fs.mkdirSync(path.dirname(socket));
        await new Promise(resolve => server.listen(scenario === "stopped" ? env.HC_SOCKET : socket, resolve));
    }
    const run = await new Promise(resolve => cp.execFile(command[0], command.slice(1), { env, timeout: 30000 },
        error => resolve({ status: error ? error.code : 0, signal: error?.signal || null })));
    if (server.listening) server.close();
    const calls = fs.readFileSync(path.join(root, "calls"), "utf8").split("\n").filter(Boolean);
    const state = path.join(root, "state/vgshell/updates/auto");
    const file = path.join(state, "outcome.json");
    const result = fs.existsSync(file) ? JSON.parse(fs.readFileSync(file, "utf8")) : null;
    const detail = scenario + ": " + JSON.stringify({ exit: run.status, signal: run.signal, calls, result });
    assert.equal(run.signal, null, detail);
    assert.equal(calls.filter(line => line === "system").length, system, "system " + detail);
    assert.equal(calls.includes("forbidden"), false, detail);
    if (nonArch) {
        assert.deepEqual(calls, ["held", "mise"], detail);
        assert.deepEqual([result.systemExit, result.packages, result.mise.status], [null, [], "finished"], detail);
    }
    if (system) {
        assert.deepEqual(calls.slice(0, 4), ["held", "locked", "access", "system"], detail);
        const aur = JSON.parse(fs.readFileSync(path.join(root, "aur-row"), "utf8"));
        assert.equal(aur.source, "aur");
        assert.equal(aur.count, 1);
    }
    if (expected === "inactive") {
        assert.equal(result, null, detail);
        continue;
    }
    assert.ok(result, detail);
    assert.equal(result.status, expected, detail);
    assert.equal(result.run, "auto-1", scenario);
    const log = fs.readFileSync(path.join(state, result.log), "utf8");
    assert.equal(log.includes("user:private"), false, scenario + ": masking");
    assert.equal(JSON.stringify(result).includes("user:private"), false, scenario + ": outcome masking");
    const skipMise = expected === "skipped" || scenario === "power-unread" || !switches.autoMise;
    const miseStatus = skipMise ? "skipped" : scenario === "mise-absent" ? "unavailable" :
        scenario === "mise-failed" ? "failed" : "finished";
    assert.equal(result.mise.status, miseStatus, detail);
    assert.equal(result.mise.exit, miseStatus === "finished" ? 0 : miseStatus === "failed" ? 8 : null, detail);
    assert.equal(calls.filter(line => line === "mise").length, skipMise || scenario === "mise-absent" ? 0 : 1, detail);
    const restart = target && !skipped.includes(scenario) && !refused.includes(scenario);
    assert.deepEqual(calls.filter(line => line === "restart"), restart ? ["restart"] : [], detail);
    if (target) {
        assert.equal(result.herdr?.status, target, detail);
        assert.equal(result.herdr.exit, restart ? scenario === "restartFailed" ? 9 : 0 : null, detail);
        if (scenario === "restartFailed") assert.equal(result.herdr.cause, "https://…@example.invalid/failed", detail);
        if (restart) assert.ok(calls.indexOf("mise") < calls.indexOf("restart"), detail);
        assert.ok(result.herdr.cause && log.includes("Herdr " + target + " " + result.herdr.cause), detail);
        if (target === "failed" || target === "unknown") assert.equal(run.status, 1, detail);
        if (system && scenario !== "system-fail") assert.equal(result.packages.find(pkg => pkg.name === "widget").result, "updated", detail);
    } else assert.equal(result.herdr, undefined, detail);
    // Only the packages of a switch that is on are prepared, once the
    // outcome is published, and a switch that is off is every row's cause.
    assert.deepEqual(calls.filter(line => line.startsWith("plan ")), { "only-aur": ["plan foreign"], "only-vgs": ["plan vgshell-git"], "only-vgs-engine": ["plan vgshell-quickshell"] }[scenario] || [], detail);
    if (scenario.startsWith("only-")) {
        assert.equal(calls.includes("access"), switches.autoSystem, detail);
        for (const [source, on] of [["pacman", switches.autoSystem], ["aur", switches.autoAur], ["vgs", switches.autoVgs]])
            for (const pkg of result.packages.filter(pkg => (pkg.reason === "qt-mismatch" ? "vgs" : pkg.reason || pkg.source) === source))
                assert.equal(pkg.cause.startsWith("Auto update is off for "), !on, pkg.name + " " + detail);
        // A source that is off keeps nothing of an earlier night.
        const { run, entries } = JSON.parse(fs.readFileSync(record, "utf8")), kept = [...(switches.autoAur ? ["earlier"] : []), ...(switches.autoVgs ? ["vgshell"] : [])];
        assert.equal(run, kept.length ? "auto-1" : "auto-0", detail);
        assert.deepEqual(entries.filter(entry => entry.state === "ready").map(entry => entry.base), kept, detail);
        assert.deepEqual(fs.readdirSync(path.join(prepared, "packages")), kept, detail);
        assert.equal(entries.filter(entry => entry.state === "waiting").length, kept.length, detail);
    }
    assert.ok(log.includes("mise " + miseStatus), detail);
    if (scenario === "mise-failed") {
        assert.equal(run.status, 1, detail);
        assert.equal(result.unchanged, 2, detail);
        assert.equal(result.mise.cause, "Could not download https://…@example.invalid/tool", detail);
    }
    // UpdatesLogic.autoAccessNeeded consumes the inactive grant's exact cause.
    if (scenario === "grant") assert.equal(result.cause, "System updates need permission. Set up access in Updates.", detail);
    if (scenario === "unsafe") assert.match(result.cause, /repo=local cause=signatures/, detail);
    if (["grant", "broad", "malformed", "unsafe"].includes(scenario))
        assert.deepEqual(calls, ["held", "locked", "access", "mise"], detail);
    if (scenario === "revoked") assert.match(result.cause, /auto-update=consent/, detail);
    if (scenario === "doas") assert.equal(calls.includes("access"), false, detail);
    if (scenario === "malformed" || scenario === "broad") assert.match(result.cause, /auto-access=unknown/, detail);
    if (system) {
        assert.equal(result.systemExit, scenario === "system-fail" ? 7 : 0, detail);
        const waiting = result.packages.filter(pkg => pkg.source === "aur" || pkg.source === "vgs");
        const expectedWaiting = [["foreign", "aur", "aur"]];
        if (scenario === "release") expectedWaiting.push(["vgshell", "vgs", "vgs"]);
        else if (scenario === "engine") expectedWaiting.push(["vgshell-quickshell", "aur", "qt-mismatch"]);
        else if (!engine) expectedWaiting.push(["vgshell-git", "aur", "vgs"]);
        assert.deepEqual(waiting.map(pkg => [pkg.name, pkg.source, pkg.reason]), expectedWaiting, detail);
        for (const pkg of waiting) {
            assert.equal(pkg.result, "unchanged", detail);
            assert.ok(pkg.cause, detail);
            assert.ok(log.split("\n").includes([pkg.name, pkg.result, pkg.cause].join(" ")), detail);
        }
    }
    if (scenario === "clean") {
        assert.equal(result.unchanged, 2);
        assert.equal(result.restart, false);
        assert.equal(result.packages.find(pkg => pkg.name === "widget").result, "updated");
        const repeated = cp.spawnSync(app, ["auto-present", "--run", "auto-2"], { env, encoding: "utf8", timeout: 30000 });
        assert.equal(repeated.status, 1);
        assert.equal(fs.readFileSync(path.join(root, "calls"), "utf8").split("system").length, 2);
    }
    if (scenario === "partial") {
        assert.equal(result.unchanged, null);
        assert.equal(result.packages.find(pkg => pkg.name === "widget").result, "unknown");
    }
    if (scenario === "inventory") {
        assert.equal(result.unchanged, null);
        assert.equal(result.inventory[0].source, "pacman");
    }
    if (engine) {
        assert.equal(result.engine.state, scenario === "engine-unread" ? "unread" : "mismatch", detail);
        assert.ok(result.engine.cause, detail);
    }
}
}
exercise().catch(error => { console.error(error); process.exit(1); });
JS
}
rows=(no_terminal shell_process pacman_install apt_upgrade pacman_ignore aur_ignore ignore_unsupported upgrade_config first_failure doas run0 configured configured_absent
  configured_unknown no_elevator literal_name update update_installs aur_unelevated picker_install picker_remove picker_cancelled
  picker_nothing aur_picker picker_unsupported picker_without_fzf dnf_picker home_directory)
rows+=(engine_archive engine_rebuild failed_lines)
for r in "${rows[@]}"; do
  rm -f -- "$tmp/why"
  if "row_$r" "$tree"; then ok "$r"; else fail "$r: status=$status $(cat -- "$tmp/why" 2>/dev/null) out=[$(tr '\n' '|' <"$tmp/out")]"; fi
done

# The scheduled fixture binds its own os-release and configuration and
# replaces the CLI endpoint. Keep those stand-ins out of the helper rows.
make_tree "$tmp/auto-tree"
check "Auto update holds the package admission and waiting package boundaries" row_auto_update "$tmp/auto-tree"

# Without --manager, install asks which manager to pick from when pacman's
# AUR overlay offers a picker beside it: a fixture os-release names Arch,
# bound over /etc/os-release, so the answer does not depend on the host.
chooser_status=77
printf 'NAME="Arch Linux"\nID=arch\n' >"$tmp/os-release-arch"
if unshare -rm true 2>/dev/null; then
  check "a review world builds where /run/user holds no folder of this user's" \
    unshare -rm sh -c 'mount -t tmpfs -o ro none /run/user && exec "$@"' sh \
    "$node_bin" -e '
const assert=require("node:assert/strict"),fs=require("node:fs"),os=require("node:os"),path=require("node:path");
const root=fs.mkdtempSync(path.join(os.tmpdir(),"review-world-no-user-"));
try{
 const world=require(process.argv[1]).create(root);
 const temporary=fs.realpathSync(world.env.TMPDIR);
 for(const key of ["XDG_RUNTIME_DIR","XDG_CACHE_HOME"]){
  const folder=fs.realpathSync(world.env[key]);
  assert.ok(folder!=="/tmp"&&!folder.startsWith("/tmp/"),key+": outside /tmp");
  assert.ok(folder!==temporary&&!folder.startsWith(temporary+path.sep),key+": outside TMPDIR");
 }
}finally{fs.rmSync(root,{recursive:true,force:true});}
' "$repo/scripts/fixtures/pkg-review/world.js"
  PKG_ANSWERS=($'aur\n' $'aurpkg\n')
  pkg_in_arch() {
    local cmd
    rm -rf -- "$log" "$answers"; : >"$log"; mkdir -p "$answers"
    printf '%s' "${PKG_ANSWERS[0]}" >"$answers/1"; printf '%s' "${PKG_ANSWERS[1]}" >"$answers/2"
    cmd="$(printf '%q ' env -i PATH="$sudo_path:$tmp/picker:$tools" HOME="$tmp/home" XDG_CONFIG_HOME="$cfg" XDG_RUNTIME_DIR="$rt_empty" XDG_CACHE_HOME="$review_runtime/cache" XDG_STATE_HOME="$tmp/state" XDG_DATA_HOME="$tmp/data" LC_ALL=C LOG="$log" ANSWERS="$answers" "$node_bin" "$tree/bin/vgshell-pkg" install)"
    status=0
    SHELL="$BASH" timeout 30 unshare -rm sh -c 'mount --bind "$1" /etc/os-release && shift && exec "$@"' sh "$tmp/os-release-arch" \
      "$script_bin" -qec "$cmd" /dev/null </dev/null >"$tmp/out" 2>&1 || status=$?
  }
  pkg_in_arch
  check "install without a manager asks between pacman and the AUR" test "$(cat "$answers/1.input" 2>/dev/null)" == "$(lines pacman aur)"
  check "the AUR answer opens the helper's picker and installs through it" log_is "$(lines "fzf [--prompt=Install from> ] [--color=pointer:yellow]" \
    "paru [-Slqa]" \
    "fzf [--multi] [--preview='paru' '-Siia' {1}] [--preview-label=alt-p: toggle description, alt-j/k: scroll, tab: multi-select] [--preview-label-pos=bottom] [--preview-window=down:65%:wrap] [--bind=alt-p:toggle-preview] [--bind=alt-d:preview-half-page-down,alt-u:preview-half-page-up] [--bind=alt-k:preview-up,alt-j:preview-down] [--color=pointer:green,marker:green]" \
    "paru [--skipreview] [--batchinstall] [-S] [--needed] [--] [aurpkg]" "sudo [-k]" "paru [--gendb]" "sudo [-k]")"
  chooser_status=0
  if row_ensure_helper "$tree"; then ok ensure_helper; else fail "ensure_helper: status=$status out=[$(cat "$tmp/out")]"; fi
fi

# Controls: each copy removes one rule, and the row that holds it must fail.
# control NAME FILE NEEDLE REPLACEMENT ROW: FILE relative to the tree.
control() {
  local dir="$tmp/control-$1"
  make_tree "$dir"
  check "the $1 control's text occurs once in $2" \
    python3 -c 'import sys; sys.exit(0 if open(sys.argv[1]).read().count(sys.argv[2]) == 1 else 1)' "$repo/$2" "$3"
  python3 -c 'import sys; p, a, b = sys.argv[1:]; s = open(p).read(); open(p, "w").write(s.replace(a, b))' "$dir/$2" "$3" "$4"
  check "the $1 mutant differs from $2" test "$(cmp -s "$repo/$2" "$dir/$2"; echo $?)" == 1
  if "row_$5" "$dir"; then fail "the $1 mutant passes row $5"; else ok "the $1 mutant fails row $5"; fi
}
control archive-metadata bin/vgshell-pkg 'if (metadata.error || metadata.status !== 0 || metadata.stdout !==' 'if (false && metadata.stdout !==' engine_archive
control auto-power bin/vgshell-pkg 'return power.stdout === "b true\n";' 'return false;' auto_update
control auto-access bin/vgshell-pkg '        autoAccess();' '        void 0;' auto_update
control auto-system-switch bin/vgshell-pkg 'if (!owner.settings.autoSystem) {' 'if (false) {' auto_update
control auto-switch-builds bin/vgshell-pkg 'pkg.reason && settings[AUTO_SWITCH[pkg.reason]])' 'pkg.reason)' auto_update
control auto-switch-keeps bin/vgshell-pkg 'pkgPrepare().drop(' 'void (' auto_update
control auto-command-unread bin/vgshell-pkg 'wanted, settings.aurCommand, installedNow' 'wanted, "", installedNow' auto_update
control auto-engine bin/vgshell-pkg 'autoEngine(result, pending);' 'void result;' auto_update
control auto-mise-after-failure bin/vgshell-pkg 'const powered = externalPower && result.status !== "skipped";' 'const powered = externalPower && result.status === "finished";' auto_update
control auto-herdr-current bin/vgshell-pkg 'if (tool.version.localeCompare(before.version, "en", { numeric: true }) <= 0)' 'if (false)' auto_update
control runs-without-terminal bin/lib/judge-files.js 'fs.closeSync(fs.openSync("/dev/tty", "r+"));' ';' no_terminal
control elevates-in-shell bin/lib/judge-files.js 'if (process.env.VGSHELL_RUNNER_PID !== undefined)' 'if (false)' shell_process
if [[ $chooser_status == 0 ]]; then
  control helper-build-skipped shell/Core/PackageManagers.js 'var BOOTSTRAP_BUILD = ["makepkg", "-si"];' 'var BOOTSTRAP_BUILD = ["true"];' ensure_helper
fi
control no-sudo-session bin/lib/pkg-run.sh $'if [[ $elevator == sudo ]]; then\n  vgs_tui_sudo_session start' $'if false; then\n  vgs_tui_sudo_session start' apt_upgrade
control runs-past-failure bin/lib/pkg-run.sh '[[ $status -eq 0 ]] || exit "$status"' ':' first_failure
control shell-string bin/lib/pkg-run.sh '  "${step[@]}" || status=$?' '  bash -c "${step[*]}" || status=$?' literal_name
control bare-command bin/lib/pkg-run.sh '  vgs_tui_commands "${shown% }"' '  vgs_tui_text "${shown% }"' pacman_install
control caller-directory bin/lib/pkg-review.js 'cwd: cwd || process.env.HOME || "/", env });' 'cwd, env });' home_directory
control update-keeps-version shell/Core/PackageManagers.js 'update: [["env", "MISE_MINIMUM_RELEASE_AGE=0", "{bin}", "use", "--global", "{names@latest}"]],' 'update: [["{bin}", "use", "--global", "{names}"]],' update
control always-elevates bin/vgshell-pkg '    if (!plan.elevate) return null;' '    if (false) return null;' aur_unelevated
control ignores-configuration bin/vgshell-pkg 'table.elevator(configuredElevator(), onPath)' 'table.elevator(undefined, onPath)' configured
control unquoted-preview bin/lib/judge-files.js '    return "'"'"'" + word.replace' '    return word; "'"'"'" + word.replace' picker_install
control fixed-colour bin/vgshell-pkg 'return value !== undefined && HEX_COLOUR.test(value) ? value : fallback;' 'return fallback;' picker_install
control dnf-notice shell/Core/PackageManagers.js 'list: ["{bin}", "-q", "repoquery", "--available",' 'list: ["{bin}", "repoquery", "--available",' dnf_picker
control fzf-looked-up-late bin/vgshell-pkg '        if (!onPath("fzf")) refuse("picker=fzf reason=absent");' '' picker_without_fzf
control drops-config shell/Core/PackageManagers.js 'if (config !== undefined) argv.splice(1, 0, "--config", config);' ';' upgrade_config
control file-options-unchecked bin/vgshell-pkg '        if (!checked.ok) refuse(checked.error);' '' ignore_unsupported
control drops-ignore bin/vgshell-pkg 'return run(action, manager === null ? primaryId() : manager, names, ignored, installs, config);' 'return run(action, manager === null ? primaryId() : manager, names, [], installs, config);' pacman_ignore
control drops-install bin/vgshell-pkg 'return run(action, manager === null ? primaryId() : manager, names, ignored, installs, config);' 'return run(action, manager === null ? primaryId() : manager, names, ignored, [], config);' update_installs
control empty-install-tail bin/vgshell-pkg '            if (installs.length === 0) usage("option=--install value=missing");' '' update_installs
control unkept-output bin/vgshell-pkg '&& pkgRetry().reporting()) ?' '&& false) ?' failed_lines
control cancel-runs-nothing bin/vgshell-pkg '    if (r.status === 130) return { cancelled: true };' '' picker_cancelled

if [[ $failures -gt 0 ]]; then echo "test-vgshell-pkg-run: failed=$failures"; exit 1; fi
if [[ $chooser_status == 77 ]]; then echo "test-vgshell-pkg-run: status=not-measured missing=user-namespaces"; exit 77; fi
"$node_bin" "$repo/scripts/fixtures/pkg-review/copy-test.js"
"$node_bin" "$repo/scripts/fixtures/pkg-review/runtime-test.js"
"$node_bin" "$repo/scripts/fixtures/pkg-review/failure-test.js"
"$node_bin" "$repo/scripts/fixtures/pkg-review/recipes-test.js"
echo "test-vgshell-pkg-run: ok"
