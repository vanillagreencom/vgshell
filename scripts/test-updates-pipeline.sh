#!/usr/bin/env bash
# Controls for the vgs.updates update pipeline: tui/update.sh and
# tui/update-source.sh over tui/pipeline.sh and bin/facts, and tui/log.sh,
# which shows the log the pipeline writes. Each row runs a
# copy of the plugin on a pseudo-terminal script(1) opens, as
# `vgshell-tui present` runs it, under an explicit environment whose PATH
# holds only stand-ins and the few tools the pipeline runs. VGS_TUI_LIB
# names a fixture tree holding the shipped bin/lib/tui.sh, the loader and
# judge-files.js bin/facts reads, and a stand-in
# vgshell. Every stand-in appends its name and arguments to one calls file, so
# a row reads the order of every step and its argv. No row reaches a real
# vgshell, package manager, sudo, doas, snapshot tool or live session. The reboot
# row stands a copied `sleep` in for an earlier Hyprland upgrade and removes
# its file while it runs, so /proc names its executable deleted. That old
# condition must not ask about reboot in a plugins-only run. The stand-in pacman-conf
# names a RootDir in the fixture, where a reboot row puts the CachyOS
# reboot hook, and the stand-in findmnt names the mounted file systems.
#
# Package review behavior lives in fixtures/pkg-review/runtime-test.js. This
# suite retains the pipeline's caller-order contract and other step results.
#
# Each control runs a row against a copy of the plugin whose
# tui/pipeline.sh drops one rule, and that row must fail.
# loads: bin/lib/engine.js -- facts invokes the Qt compatibility reader from the copied install tree
set -euo pipefail

# shellcheck source=scripts/vgshell-rows.sh
source "$(dirname -- "$(readlink -f -- "${BASH_SOURCE[0]}")")/vgshell-rows.sh"
for tool in script flock; do
  command -v "$tool" >/dev/null || { echo "test-updates-pipeline: status=not-measured missing=$tool"; exit 77; }
done
plugin="$tmp/plugin"
cp -R -- "$repo/shell/plugins/vgs.updates" "$plugin"
tree="$tmp/tree"
mkdir -p "$tree/bin/lib" "$tree/shell/Commons" "$tree/shell/Core"
cp -- "$repo/bin/lib/tui.sh" "$repo/bin/lib/qml-library.js" "$repo/bin/lib/judge-files.js" "$repo/bin/lib/pkg-config.js" "$tree/bin/lib/"
cp -- "$repo/bin/lib/self.js" "$repo/bin/lib/engine.js" "$repo/bin/lib/owned-group.py" "$repo/bin/lib/pkg-review.js" "$tree/bin/lib/"
cp -- "$repo/bin/vgshell-pkg" "$tree/bin/"
# Keep the shipped run parser and stop at the package table, before the
# attended owner can act. Only the dependency case uses this fixture.
python3 - "$tree/bin/vgshell-pkg" "$tree/bin/check-run-arguments" <<'PY'
from pathlib import Path
import sys
source = Path(sys.argv[1]).read_text()
call = "return run(action, manager === null ? primaryId() : manager, names, ignored, installs, config);"
assert source.count(call) == 1
Path(sys.argv[2]).write_text(source.replace(call, """
        const checked = table.plan(manager, action, names, onPath, ignored, config);
        if (!checked.ok) refuse(checked.error);
        return;
"""))
PY
cp -- "$repo/shell/Commons/PageReference.js" "$tree/shell/Commons/"
cp -- "$repo/shell/Core/PackageReview.js" "$repo/shell/Core/PackageManagers.js" "$repo/shell/Core/ConfigLogic.js" "$tree/shell/Core/"
printf '0.1.0\n' >"$tree/VERSION"
calls="$tmp/calls"; fix="$tmp/fix"; rt="$tmp/rt"; state="$tmp/state"
mkdir -p "$fix" "$rt" "$state"
log="$state/vgshell/updates/update.log"
outcome="$state/vgshell/updates/outcome.json"
# Keep the test terminal's input open like a live terminal. An early EOF
# from /dev/null can be echoed by the nested script(1) log recorder.
mkfifo "$tmp/terminal-input"
exec {terminal_input}<>"$tmp/terminal-input"

# Stand-ins. Each first appends `<name> <arguments>` to $CALLS as one whole
# line, written with a single append so stand-ins that run at once never mix
# their records.
stubs="$tmp/stubs"; snapper_dir="$tmp/snapper-bin"; tools="$tmp/tools"
mkdir -p "$stubs/engine/bin" "$snapper_dir" "$tools"
record='_r="${0##*/}"; for a; do _r="$_r $a"; done; printf "%s\n" "$_r" >>"$CALLS"'
stub() { # DIR NAME BODY
  printf '#!/bin/sh\n%s\n%s\n' "$record" "$3" >"$1/$2"
  chmod +x "$1/$2"
}
# vgshell answers each read from $FIX; pacman's plan names the elevator in
# $FIX/elevator; `pkg detect` fails with 5 while $FIX/fail-detect exists.
# `pkg run` for a manager ID ends, however its steps ended, with the scan
# line bin/vgshell-pkg's rescanShell prints on stdout, `shell=rescan-started`,
# unless its fixture ends on the `rescan=` refusal instead. It fails with 9
# for $FIX/fail-<id>, after a
# coloured error line on stderr ending in a carriage return; exits 130, as
# a Ctrl-C ends it, for $FIX/interrupt-<id>; leaves pacman's question
# unanswered on stderr, as a no does, for $FIX/decline-<id>, and before its
# closing `rescan=` refusal for $FIX/decline-rescan-<id>; fails after a
# question answered yes for $FIX/answered-<id>; ends on its closing
# `rescan=` refusal after an error line for $FIX/rescan-<id>. For
# $FIX/order-<id> it writes pacman's size summary to stdout and then its
# question to stderr with no newline, and records in $FIX/terminals
# whether stdin, stdout and stderr are terminals; $FIX/relay-<id> does
# the same through use-pty-relay, as sudo's use_pty runs pacman. For
# $FIX/ask-<id> it asks pacman's [Y/n] and reads the answer, for
# $FIX/ask-default-no-<id> a [y/N]; both then exit 1, as a no does. For
# $FIX/unprefixed-<id> it fails after an error line the error table does
# not name; for $FIX/keyed-<id> after a refusal's key line alone; for
# $FIX/locked-<id>, $FIX/unreachable-<id> and $FIX/unfetched-<id> after
# pacman's lock, database download and package download errors. For
# $FIX/faulted-<id> it fails as pacman's failed commit does, in its order
# and streams, after a mirror's failed download the next mirror served:
# pm_printf's `error: ` line, a conflict between two targets, and the
# filesystem conflict on
# stderr, then `Errors occurred, no packages were upgraded.` on stdout
# (pacman src/pacman/sync.c sync_prepare_execute and src/pacman/util.c
# pm_printf, master read through the GitLab API on 2026-10-17; both
# strings are in pacman 7.1.0's /usr/bin/pacman). The signature fixture
# puts the trust diagnostic before pacman's cache question and commit
# error. The preceding-transaction version puts a later sync between
# that diagnostic and a commit whose signer is unknown to the reader. For
# $FIX/transcript-gone-<id> it removes the run's transcript and fails, and
# for $FIX/transcript-replaced-<id> it puts an empty file at the
# transcript's path, which script(1) no longer writes, and fails; for
# $FIX/transcript-lost-<id> it removes the transcript and succeeds. `plugin|theme update` for an ID
# declines, as its [y/N] question answered no does, for $FIX/decline-<id>,
# and refuses an offline fetch with git's message for $FIX/offline-<id>.
# `pkg ensure-helper` fails while $FIX/fail-ensure-helper exists and ends 0
# with the review's skip line, installing nothing, while
# $FIX/skip-ensure-helper does.
# `self status` fails while $FIX/fail-self-status exists, `pkg orphan-info`
# while $FIX/fail-orphan-info does, `pkg review-custom-consent` while
# $FIX/fail-consume does and refuses as the owner's No does while
# $FIX/decline-consent does. `pkg run remove` fails with a lock error for
# $FIX/fail-remove, declines at pacman's question for $FIX/decline-remove,
# and exits 130 for $FIX/interrupt-remove.
# `restart` while $FIX/fail-restart does and `power reboot` while
# $FIX/fail-reboot does. `ipc call ... check` leaves $FIX/ended-at-check when the run had
# recorded its end, and $FIX/outcome-at-check when the outcome file was
# written, before it was asked. With $FIX/check-on-terminal it prints a
# marker on the terminal so the reboot row can read the final output order.
# `pkg owner` answers only while $FIX/owner exists, with a new version
# after its first answer when $FIX/owner-changes does.
# `pkg review-custom-mode` fails with 4 while $FIX/fail-custom-mode exists.
# `pkg run` for a manager ID ends its caller, the pipeline's run, with
# the signal $FIX/kill-run-<id> names, else SIGUSR1, a signal the pipeline
# traps none of.
# pipeline() reads 137 as its own deadline kill, so the case cannot send
# KILL. SIGUSR1 is not KILL's equal: bash runs the run subshell's EXIT trap
# on it and skips that trap on KILL (bash 5.3.20: exit 138 with the trap
# run, 137 with nothing). The case still proves the no-cause outcome: the
# part file is written before the step, and no trap inside the run writes
# outcome facts, so only the outer EXIT writer records the end.
# `pkg check --json --source <id>` answers $FIX/check-<id>.json, else one
# pending update; a file source answers no row, as one with none of its
# packages installed does, while $FIX/unused-file-source exists.
stub "$tree/bin" vgshell 'pkg_run() {
  [ ! -e "$FIX/kill-run-$5" ] || { signal=USR1; [ ! -s "$FIX/kill-run-$5" ] || read -r signal <"$FIX/kill-run-$5"; kill -"$signal" "$PPID"; exit 9; }
  if [ -e "$FIX/devel-status" ] && [ "$5" = aur ]; then
    ( shift 5; paru -Sua "$@" ) || exit "$?"
  fi
  case "$5" in pacman|aur) [ ! -e "$FIX/transaction" ] || "$FIX/transaction" "$5" "$@" || exit "$?" ;; esac
  [ ! -e "$FIX/build-$5" ] || { printf "==> ERROR: A failure occurred in build().\n    Aborting...\n" >&2; exit 4; }
  [ ! -e "$FIX/interrupt-$5" ] || exit 130
  [ ! -e "$FIX/fail-$5" ] || { printf "\033[31merror:\033[0m failed to install crush\r\n" >&2; exit 9; }
  [ ! -e "$FIX/decline-$5" ] || { printf ":: Proceed with installation? [Y/n] " >&2; exit 1; }
  [ ! -e "$FIX/decline-rescan-$5" ] || { printf ":: Proceed with installation? [Y/n] vgshell: refused: rescan=refused\nthe plugin files changed; run vgshell ipc call shell rescanPlugins\n" >&2; exit 1; }
  [ ! -e "$FIX/answered-$5" ] || { printf ":: Proceed with installation? [Y/n] error: failed to commit transaction (conflicting files)\n" >&2; exit 1; }
  [ ! -e "$FIX/rescan-$5" ] || { printf "error: failed to commit transaction (conflicting files)\nvgshell: refused: rescan=refused\nthe plugin files changed; run vgshell ipc call shell rescanPlugins\n" >&2; exit 1; }
  [ ! -e "$FIX/order-$5" ] || { t=""; for fd in 0 1 2; do [ -t "$fd" ] && t="$t$fd"; done; echo "$t" >"$FIX/terminals"; order; }
  [ ! -e "$FIX/relay-$5" ] || exec use-pty-relay /bin/sh -c "$(sed -n "/^order() {/,/^}/p" "$0"); order"
  [ ! -e "$FIX/ask-$5" ] || { printf ":: Proceed with installation? [Y/n] " >&2; read -r answer; exit 1; }
  [ ! -e "$FIX/ask-default-no-$5" ] || { printf ":: Remove the old kernel? [y/N] " >&2; read -r answer; exit 1; }
  [ ! -e "$FIX/unprefixed-$5" ] || { printf "mise ERROR Failed to install core:node@22.0.0\n" >&2; exit 1; }
  [ ! -e "$FIX/keyed-$5" ] || { printf "vgshell: refused: step=failed exit=1\n" >&2; exit 1; }
  [ ! -e "$FIX/locked-$5" ] || { printf "error: failed to init transaction (unable to lock database)\nerror: could not lock database: File exists\n" >&2; exit 1; }
  [ ! -e "$FIX/unreachable-$5" ] || { printf ":: Synchronizing package databases...\nerror: failed retrieving file \047core.db\047 from mirror.example.org : Could not resolve host: mirror.example.org\nerror: failed to synchronize all databases (failed to retrieve some files)\n" >&2; exit 1; }
  [ ! -e "$FIX/unfetched-$5" ] || { printf "error: failed retrieving file \047crush-2-1-x86_64.pkg.tar.zst\047 from mirror.example.org : Could not resolve host: mirror.example.org\nerror: failed to commit transaction (failed to retrieve some files)\n" >&2; exit 1; }
  [ ! -e "$FIX/faulted-$5" ] || { printf "error: failed retrieving file \047crush-2-1-x86_64.pkg.tar.zst\047 from mirror.example.org : Could not resolve host: mirror.example.org\nerror: failed to commit transaction (conflicting files)\n/usr/bin/shared exists in both \047widget\047 and \047viewer\047\ncrush: /usr/bin/crush exists in filesystem\n" >&2; printf "Errors occurred, no packages were upgraded.\n"; exit 1; }
  if [ -e "$FIX/signature-$5" ] || [ -e "$FIX/signature-generic-$5" ] || [ -e "$FIX/signature-stale-$5" ]; then
    signature_error="invalid or corrupted package"
    printf "error: crush: signature from \"Fixture Signing Key <fixture@example.invalid>\" is unknown trust\n" >&2
    if [ -e "$FIX/signature-stale-$5" ]; then
      printf ":: Synchronizing package databases...\n"
    else
      printf ":: File /var/cache/pacman/pkg/crush-2-1-x86_64.pkg.tar.zst is corrupted (invalid or corrupted package (PGP signature)).\n:: Do you want to delete it? [Y/n] n\n"
    fi
    [ ! -e "$FIX/signature-$5" ] || signature_error="$signature_error (PGP signature)"
    printf "error: failed to commit transaction (%s)\n" "$signature_error" >&2
    printf "Errors occurred, no packages were upgraded.\n"
    exit 1
  fi
  [ ! -e "$FIX/transcript-gone-$5" ] || { rm -f -- "${VGS_TUI_TRANSCRIPT:?}"; printf "error: failed to install crush\n" >&2; exit 1; }
  [ ! -e "$FIX/transcript-replaced-$5" ] || { rm -f -- "${VGS_TUI_TRANSCRIPT:?}"; : >"$VGS_TUI_TRANSCRIPT"; printf "error: failed to install crush\n" >&2; exit 1; }
  [ ! -e "$FIX/transcript-lost-$5" ] || { rm -f -- "${VGS_TUI_TRANSCRIPT:?}"; exit 0; }
  if [ "$5" = pacman ] && [ -e "$FIX/qt-after-system" ]; then cp -- "$FIX/qt-after-system" "$FIX/installed-qt"; fi
}
order() {
  printf "Total Download Size:    952.82 MiB\nTotal Installed Size:  3120.40 MiB\nNet Upgrade Size:        12.04 MiB\n"
  printf "\n:: Proceed with installation? [Y/n] " >&2
  exit 1
}
case "$1 $2" in
  "pkg review-run")
    [ ! -e "$FIX/refuse-review-run" ] || { printf "vgshell: refused: review=directory-unsafe\n" >&2; exit 1; }
    d="$(mktemp -d "$FIX/update-XXXXXXXX")" || exit 1
    printf "%s\n" "$d" >"$FIX/current-run"
    printf "%s\n" "$d" ;;
  "pkg review-custom-mode")
    [ ! -e "$FIX/fail-custom-mode" ] || exit 4
    exec node -e "console.log(require(process.argv[1]).customMode(JSON.parse(process.argv[2])))" "${0%/*}/lib/pkg-review.js" "$3" ;;
  "pkg review-custom-consent")
    [ ! -e "$FIX/fail-consume" ] || exit 3
    [ ! -e "$FIX/decline-consent" ] || { printf "vgshell: refused: declined=review-unavailable\nThe AUR packages were not updated.\n" >&2; exit 1; } ;;
  "pkg orphan-info") [ ! -e "$FIX/fail-orphan-info" ] || exit 1; shift; exec node "$(cat "${0%/*}/review-owner")" "$@" ;;
  # scripts/fixtures/pkg-review/runtime-test.js holds the owner: its build,
  # its tree and its retry.
  "pkg ensure-helper")
    [ ! -e "$FIX/fail-ensure-helper" ] || exit 1
    [ ! -e "$FIX/skip-ensure-helper" ] || printf "vgshell: package-review: paru skipped: the review flagged a planted download.\n" >&2 ;;
  "restart ")
    if [ -e "$FIX/no-desktop" ]; then printf "vgshell: refused: hyprland=unreachable\n" >&2; exit 69; fi
    if [ -e "$FIX/restart-unavailable" ]; then printf "vgshell: refused: ipc=unavailable\n" >&2; exit 69; fi
    [ ! -e "$FIX/fail-restart" ] || exit 1 ;;
  "power reboot") [ ! -e "$FIX/fail-reboot" ] || exit 1 ;;
  "plugin settings") cat "$FIX/settings.json" ;;
  "pkg detect") [ ! -e "$FIX/fail-detect" ] || exit 5; cat "$FIX/detect.json" ;;
  "pkg plan")
    case "$4" in
      pacman) echo "{\"manager\":\"pacman\",\"binary\":\"pacman\",\"action\":\"upgrade\",\"elevate\":true,\"steps\":[[\"pacman\",\"-Syu\"]],\"elevator\":{\"ok\":true,\"command\":\"$(cat "$FIX/elevator")\"}}" ;;
      apt) echo "{\"manager\":\"apt\",\"binary\":\"apt-get\",\"action\":\"upgrade\",\"elevate\":true,\"steps\":[[\"apt-get\",\"update\"],[\"apt-get\",\"full-upgrade\"]],\"elevator\":{\"ok\":true,\"command\":\"$(cat "$FIX/elevator")\"}}" ;;
      dnf) echo "{\"manager\":\"dnf\",\"binary\":\"dnf5\",\"action\":\"upgrade\",\"elevate\":true,\"steps\":[[\"dnf5\",\"upgrade\"]],\"elevator\":{\"ok\":true,\"command\":\"$(cat "$FIX/elevator")\"}}" ;;
      deb-file) echo "{\"manager\":\"deb-file\",\"binary\":\"apt-get\",\"action\":\"upgrade\",\"elevate\":true,\"steps\":[[\"apt-get\",\"install\"]],\"elevator\":{\"ok\":true,\"command\":\"$(cat "$FIX/elevator")\"}}" ;;
      rpm-file) echo "{\"manager\":\"rpm-file\",\"binary\":\"dnf5\",\"action\":\"upgrade\",\"elevate\":true,\"steps\":[[\"dnf5\",\"upgrade\"]],\"elevator\":{\"ok\":true,\"command\":\"$(cat "$FIX/elevator")\"}}" ;;
      verified-file) echo "{\"manager\":\"verified-file\",\"binary\":\"pacman\",\"action\":\"upgrade\",\"elevate\":true,\"steps\":[[\"pacman\",\"-U\",\"--needed\",\"--\"]],\"elevator\":{\"ok\":true,\"command\":\"$(cat "$FIX/elevator")\"}}" ;;
      flatpak) echo "{\"manager\":\"flatpak\",\"binary\":\"flatpak\",\"action\":\"upgrade\",\"elevate\":false,\"steps\":[[\"flatpak\",\"update\"]],\"elevator\":null}" ;;
      mise) echo "{\"manager\":\"mise\",\"binary\":\"mise\",\"action\":\"upgrade\",\"elevate\":false,\"steps\":[[\"env\",\"MISE_MINIMUM_RELEASE_AGE=0\",\"mise\",\"upgrade\"]],\"elevator\":null}" ;;
      aur) echo "{\"manager\":\"aur\",\"binary\":\"paru\",\"action\":\"upgrade\",\"elevate\":false,\"steps\":[[\"paru\",\"-Sua\"]],\"elevator\":null}" ;;
      *) echo "vgshell: refused: manager=$4 action=upgrade reason=unsupported" >&2; exit 1 ;;
    esac ;;
  "self status") [ ! -e "$FIX/fail-self-status" ] || exit 3; cat "$FIX/self.json" ;;
  "self build-version")
    if [ -e "$FIX/fail-build-version" ]; then
      echo "vgshell: refused: remote=build-version" >&2
      exit 1
    fi
    [ "$3" = bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb ] || exit 99
    echo 0.1.0.r738.gbbbbbbb ;;
  "self update") echo "ok updated=vgs from=a to=b" ;;
  "plugin outdated") cat "$FIX/plugins.json" ;;
  "theme outdated") cat "$FIX/themes.json" ;;
  "pkg run")
    if [ -e "$FIX/check-run-arguments" ] && [ "$5" = aur ]; then
      shift
      node "${0%/*}/check-run-arguments" "$@" || exit "$?"
      set -- pkg "$@"
    fi
    if [ "$3" = engine-rebuild ]; then
      [ ! -e "$FIX/engine-build-fails" ] || { printf "error: engine compilation stopped\n" >&2; exit 9; }
      [ ! -e "$FIX/engine-build-skipped" ] || { printf "vgshell: package-review: You skipped the engine rebuild.\n"; exit 0; }
      [ ! -e "$FIX/engine-build-stale" ] || exit 0
      cp -- "$FIX/installed-qt" "$FIX/built-qt"
      exit "$?"
    fi
    if [ "$3" = remove ]; then
      [ ! -e "$FIX/fail-remove" ] || { printf "error: failed to init transaction (unable to lock database)\n" >&2; exit 1; }
      [ ! -e "$FIX/interrupt-remove" ] || exit 130
      printf ":: Do you want to remove these packages? [Y/n] " >&2
      [ ! -e "$FIX/decline-remove" ] || { printf "n\n" >&2; echo "shell=rescan-started"; exit 1; }
      printf "y\n" >&2
    fi
    if [ "$3" = reinstall ] && [ "$5" = aur ]; then
      shift 5
      exec paru -S "$@"
    fi
    st=0
    ( pkg_run "$@" ) || st=$?
    [ -e "$FIX/rescan-$5" ] || [ -e "$FIX/decline-rescan-$5" ] || echo "shell=rescan-started"
    exit "$st" ;;
  "plugin update"|"theme update")
    if [ "$1" = theme ] && [ -x "$FIX/theme-update" ]; then exec "$FIX/theme-update" "$@"; fi
    for id; do :; done
    [ ! -e "$FIX/busy-$id" ] || { printf "vgshell: refused: theme=%s reason=busy\nanother theme command holds the theme lock\n" "$id" >&2; exit 75; }
    [ ! -e "$FIX/decline-$id" ] || { printf "Update %s with the changes above? [y/N] vgshell: refused: declined=%s\nthe checkout stays at its commit\n" "$id" "$id" >&2; exit 1; }
    [ ! -e "$FIX/offline-$id" ] || { printf "vgshell: refused: fetch=%s\nfatal: unable to access https://example.org/acme.git/: Could not resolve host: example.org\n" "$id" >&2; exit 1; } ;;
  "pkg check")
    case "$5" in *-file) [ ! -e "$FIX/unused-file-source" ] || { echo "[]"; exit 0; } ;; esac
    if [ -e "$FIX/check-$5.json" ]; then cat "$FIX/check-$5.json"
    else echo "[{\"source\":\"$5\",\"count\":1,\"packages\":[{\"name\":\"crush\",\"old\":\"1-1\",\"new\":\"2-1\"}],\"checkedAt\":\"x\",\"error\":null}]"
    fi ;;
  "ipc call")
    case "$5" in
      check)
        d="$(cat "$FIX/current-run")"
        [ ! -e "$d/ended" ] || : >"$FIX/ended-at-check"
        [ ! -e "$XDG_STATE_HOME/vgshell/updates/outcome.json" ] || : >"$FIX/outcome-at-check"
        [ ! -e "$FIX/check-on-terminal" ] || printf "updates-test: recheck\n" >/dev/tty
        if [ -e "$FIX/real-ipc" ]; then exec "$FIX/real-ipc" "$@"; fi
        if [ -e "$FIX/ipc-check-refuses" ]; then echo "refused: ipc=check reason=test"; exit 8; fi
        echo started ;;
    esac ;;
  "pkg owner")
    [ -e "$FIX/owner" ] || exit 1
    v=1
    if [ -e "$FIX/owner-asked" ] && [ -e "$FIX/owner-changes" ]; then v=2; fi
    : >"$FIX/owner-asked"
    echo "{\"manager\":\"pacman\",\"package\":\"vgshell-git\",\"version\":\"0.1.0.r$v\"}" ;;
  "pid ") [ -e "$FIX/running" ] || exit 69; echo 42 ;;
esac'
printf '%s\n' "$repo/bin/vgshell-pkg" >"$tree/bin/review-owner"
# gum confirm answers the exit status in $FIX/answer-<question>, 0 when
# absent: `skip` for the review's Skip or Install anyway, `reboot` for the
# reboot question; style prints its lines.
stub "$stubs" gum 'case "$1" in
  confirm)
    for q; do :; done
    case "$q" in "Start the update?"*) f=start ;; *Restart*) f=reboot ;; Skip*) f=skip ;; Continue*) f=continue ;; *) f=other ;; esac
    if [ "$f" = reboot ]; then
      d="$(cat "$FIX/current-run")"
      [ ! -e "$d/ended" ] || : >"$FIX/ended-at-reboot"
    fi
    st=0; [ ! -e "$FIX/answer-$f" ] || read -r st <"$FIX/answer-$f"; exit "$st" ;;
  choose)
    st=0; [ ! -e "$FIX/review-choice-exit" ] || read -r st <"$FIX/review-choice-exit"
    [ "$st" = 0 ] || exit "$st"
    if [ -e "$FIX/answer-review" ]; then cat "$FIX/answer-review"; else echo Yes; fi ;;
  style) while [ "$#" -gt 0 ] && [ "$1" != -- ]; do shift; done; [ "$#" -gt 0 ] && shift; for a; do printf "%s\n" "$a"; done ;;
esac'
# sudo refuses every authorization and every command while
# $FIX/sudo-refuses exists; doas runs its command.
stub "$stubs" sudo 'case "$1" in -k) exit 0 ;; esac
[ ! -e "$FIX/sudo-refuses" ] || exit 1
case "$1" in -n|/usr/bin/true) exit 0 ;; esac
exec "$@"'
stub "$stubs" doas 'exec "$@"'
# The review's credential drops (PackageManagers.CREDENTIAL_DROPS) never run
# here; a call is recorded, and nothing reaches the host's run0 or pkcheck.
stub "$stubs" run0 'exit 97'
stub "$stubs" pkcheck 'exit 97'
# use-pty-relay COMMAND...: COMMAND on a pseudo-terminal of its own, as
# sudo's use_pty runs it (sudo src/exec_pty.c): its stdout, and its stderr
# when that is a terminal, go through the new terminal, whose output is
# relayed apart from a stderr that is not a terminal, which passes to the
# command unchanged. The relay holds what it read until the question
# reaches the run's terminal, $TERMINAL_OUT, or 2 s pass, the order a
# loaded relay loop gives; that bound is the wait before an in-order relay
# releases both streams.
cat >"$stubs/use-pty-relay" <<'SH'
#!/usr/bin/env bash
hold() {
  local i=0
  while (( i < 40 )) && ! grep -qF "Proceed with installation" "$TERMINAL_OUT"; do sleep 0.05; i=$((i + 1)); done
  cat
}
cmd="$(printf '%q ' "$@")"
if [[ -t 2 ]]; then
  SHELL="$BASH" script -qfec "$cmd" /dev/null | hold
else
  SHELL="$BASH" script -qfec "$cmd 2>&3" /dev/null 3>&2 | hold
fi
exit "${PIPESTATUS[0]}"
SH
chmod +x "$stubs/use-pty-relay"
stub "$snapper_dir" snapper 'case "$*" in
  "--csvout list-configs") printf "config,subvolume\nroot,/\n" ;;
  *create*) [ ! -e "$FIX/fail-snapper" ] || exit 1 ;;
esac'
# pacman -Q answers $FIX/installed, and from its second answer on
# $FIX/installed-after when that exists, and fails while
# $FIX/fail-pacman-q exists, or only after the first read while
# $FIX/fail-pacman-q-after exists; pacman -Q NAME answers NAME's line of
# $FIX/installed.
stub "$stubs" pacman 'case "$1" in
  --config) shift 2; [ "$1" != -Qmq ] || { [ ! -e "$FIX/foreign" ] || cat "$FIX/foreign"; exit 0; }; exit 1 ;;
  -Sl) cat "$FIX/sl-$2" ;;
  -Qql)
    [ "$2:$3" = --:vgshell-quickshell ] || exit 99
    [ ! -e "$FIX/engine-files-unread" ] || { printf "error: could not open the package database\n" >&2; exit 1; }
    if [ ! -f "$FIX/built-qt" ]; then
      printf "error: package \047vgshell-quickshell\047 was not found\n" >&2
      exit 1
    fi
    printf "%s\n" "${0%/*}/engine/bin/quickshell" ;;
  -Q)
    [ ! -e "$FIX/fail-pacman-q" ] || [ -n "${2:-}" ] || exit 1
    [ ! -e "$FIX/fail-pacman-q-after" ] || [ ! -e "$FIX/installed-asked" ] || [ -n "${2:-}" ] || exit 1
    if [ -n "${2:-}" ]; then
      while read -r n v; do [ "$n" != "$2" ] || { echo "$n $v"; exit 0; }; done <"$FIX/installed"
      exit 1
    fi
    f="$FIX/installed"
    if [ -e "$FIX/installed-asked" ] && [ -e "$FIX/installed-after" ]; then f="$FIX/installed-after"; fi
    : >"$FIX/installed-asked"
    cat "$f" ;;
  *) [ -e "$FIX/orphans" ] || exit 1; cat "$FIX/orphans" ;;
esac'
stub "$stubs/engine/bin" quickshell '[ "$*" = --private-check-compat ] || exit 99
[ ! -e "$FIX/engine-probe-fails" ] || { printf "error: Qt could not load https://fixture-user:fixture-password@example.invalid/qt\n" >&2; exit 1; }
built="$(cat "$FIX/built-qt")"; installed="$(cat "$FIX/installed-qt")"
[ "$built" != "$installed" ] || exit 0
printf "\033[31mCOMPATIBILITY WARNING: Quickshell was built against Qt %s but the system has updated to Qt %s without rebuilding the package. This is likely to cause crashes, so you must rebuild the quickshell package.\n\033[0m" "$built" "$installed"
exit 1'
stub "$stubs" pacman-conf 'if [ "$1" = --config ]; then
  [ "$3" != DBPath ] || echo "$FIX/db/"
  exit 0
fi
case "$1 ${3:-}" in
  "DBPath ") echo "$FIX/db/" ;;
  "RootDir ") [ ! -e "$FIX/fail-rootdir" ] || exit 1; echo "$FIX/root/" ;;
  "--repo-list ") cat "$FIX/repos" ;;
  "--repo Server") cat "$FIX/server-$2" ;;
  "--repo SigLevel") [ ! -e "$FIX/siglevel-$2" ] || cat "$FIX/siglevel-$2" ;;
  "SigLevel ") echo PackageRequired ;;
esac'
# No sequence assertion observes flock. Its fixed node program can contain
# newlines, which this line-based command log cannot represent.
ln -s -- "$tools/flock" "$stubs/flock"
# The real vgshell IPC command judges qs output and emits its keyed
# multiline refusal. Its instance lock names this still-live suite.
stub "$stubs" qs 'if [ -e "$FIX/qs-reply" ]; then cat "$FIX/qs-reply"; exit 0; fi
if [ -e "$FIX/ipc-check-pending" ]; then
  [ -e "$FIX/ipc-persistent" ] || rm -- "$FIX/ipc-check-pending"
  echo "Target not found."
  exit 0
fi
echo "updates-target-reached" >>"$CALLS"
echo started'
stub "$stubs" sleep 'if [ "$1" = 0.2 ] && [ -e "$FIX/fast-sleep" ]; then exit 0; fi
exec "${0%/*}/../tools/sleep" "$@"'
stub "$stubs" pikaur ''
stub "$stubs" df 'a=99999999999; [ ! -e "$FIX/avail" ] || read -r a <"$FIX/avail"; printf "  Avail\n%s\n" "$a"'
stub "$stubs" hyprctl 'exit 1'
stub "$stubs" systemctl ''
# findmnt lists the mounted file system types in $FIX/fstypes, none when
# it is absent, and fails while $FIX/fail-findmnt exists.
stub "$stubs" findmnt '[ ! -e "$FIX/fail-findmnt" ] || exit 1; [ ! -e "$FIX/fstypes" ] || cat "$FIX/fstypes"'
# paru authorizes through sudo and fails with 7 while $FIX/fail-paru exists,
# and with 130, as a Ctrl-C ends it, while $FIX/interrupt-paru does; while
# $FIX/conflict-paru does it exits 1 after pacman's conflict question,
# answered no, with the package versions faint as pacman colours them.
stub "$stubs" paru 'if [ "$1" = -Qua ]; then
  if [ -s "$FIX/devel-error" ]; then cat "$FIX/devel-error" >&2; exit 1; fi
  [ -s "$FIX/devel-pending" ] || exit 1
  cat "$FIX/devel-pending"
  exit 0
fi
if [ -e "$FIX/devel-status" ]; then
  case "$1" in
    -Sua)
      case "$*" in
        *"--ignore vgshell-git"*) ;;
        *) [ ! -s "$FIX/devel-pending" ] || printf "build vgshell-git\n" >>"$CALLS" ;;
      esac ;;
    -S) printf "build vgshell-git\n" >>"$CALLS" ;;
  esac
fi
case "$*" in
  *"-Si --aur -- "*)
    [ -e "$FIX/aur-info" ] || exit 1
    cat "$FIX/aur-info"
    [ ! -e "$FIX/aur-info-error" ] || cat "$FIX/aur-info-error" >&2
    status=0; [ ! -e "$FIX/aur-info-status" ] || read -r status <"$FIX/aur-info-status"
    exit "$status" ;;
  *"-Si "*) exit 1 ;;
esac
[ ! -e "$FIX/transaction" ] || "$FIX/transaction" "${0##*/}" "$@" || exit "$?"
[ ! -e "$FIX/pkgver-paru" ] || { printf "==> ERROR: A failure occurred in pkgver().\n    Aborting...\n" >&2; exit 4; }
[ ! -e "$FIX/conflict-paru" ] || { printf "\033[1;34m::\033[0m quickshell-\033[2m0.3.1-1\033[0m and quickshell-git-\033[2mr120.g1a2b3c4-1\033[0m are in conflict. Remove quickshell-git? [y/N] error: unresolvable package conflicts detected\nerror: failed to prepare transaction (conflicting dependencies)\n" >&2; exit 1; }
[ ! -e "$FIX/interrupt-paru" ] || { sudo /usr/bin/true; exit 130; }
[ ! -e "$FIX/fail-paru" ] || { sudo /usr/bin/true; exit 7; }'
stub "$stubs" less ''
for tool in bash python3 env readlink dirname mkdir chmod mv rm cp date script flock sleep cat id sed tee diff ln stty mktemp stat tail head timeout grep awk setpriv ps; do
  found="$(command -v "$tool")" || { echo "test-updates-pipeline: status=not-measured missing=$tool"; exit 77; }
  ln -s -- "$(readlink -f -- "$found")" "$tools/$tool"
done
ln -s -- "$node_bin" "$tools/node"

replaced_binary "$tmp/Hyprland"
# shellcheck disable=SC2154 # replaced_binary sets it
hyprland_pid="$replaced_pid"

settings() { # AUR_COMMAND TRUST
  printf '{"intervalHours":6,"hideWhenCurrent":false,"aurCommand":"%s","snapshot":"auto","trustPluginUpdates":%s,"placement":"center"}\n' "$1" "$2" >"$fix/settings.json"
}
# What `vgshell pkg check --json --source SOURCE` answers: COUNT updates,
# or COUNT null with ERROR, a JSON string, for a check that failed.
check_json() { # SOURCE COUNT ERROR
  printf '[{"source":"%s","count":%s,"packages":[],"checkedAt":"x","error":%s}]\n' "$1" "$2" "$3" >"$fix/check-$1.json"
}
# The status `vgshell self status --json` prints: a STEP other than none, or
# a REASON, is behind.
self_json() { # METHOD PACKAGE_JSON STEP [REASON]
  local behind=true reason=null
  [[ -z ${4:-} ]] || reason="\"$4\""
  [[ $3 != none || -n ${4:-} ]] || behind=false
  printf '{"version":"0.1.0","method":"%s","package":%s,"current":"0.1.0.r1.gabc1234","latest":"b","behind":%s,"step":"%s","reason":%s,"error":null}\n' "$1" "$2" "$behind" "$3" "$reason" >"$fix/self.json"
}
# The fixture every row starts from: pacman with the AUR through paru,
# Flatpak and mise; a checkout one commit behind; one plugin and one theme
# behind; no snapshot tool, no orphan, no replaced Hyprland, no package
# upgraded, every answer yes.
reset_fix() {
  rm -rf -- "${fix:?}" "$state/vgshell"
  mkdir -p "$fix" "$tmp/home/.config/paru" "$rt/hypr/session"
  printf '%s\nwayland-test\n' "$$" >"$rt/hypr/session/hyprland.lock"
  printf "[options]\n" >"$tmp/home/.config/paru/paru.conf"
  printf 'linux 6.1-1\nmesa 24.1-1\nvgshell-git 0.1.0.r1-1\n' >"$fix/installed"
  settings "" false
  echo sudo >"$fix/elevator"
  printf '{"primary":{"id":"pacman","binary":"pacman"},"overlays":[{"id":"aur","binary":"paru"},{"id":"flatpak","binary":"flatpak"}],"sources":[{"id":"mise","binary":"mise"}]}\n' >"$fix/detect.json"
  self_json checkout null self
  printf '[{"id":"acme.one","behind":2,"head":"h","upstream":"u","error":null},{"id":"acme.two","behind":0,"head":"h","upstream":"h","error":null}]\n' >"$fix/plugins.json"
  printf '[{"id":"night","behind":1,"head":"h","upstream":"u","error":null}]\n' >"$fix/themes.json"
}

# The [Trigger] of CachyOS's reboot hook, cachyos-hooks'
# /usr/share/libalpm/hooks/cachyos-reboot-required.hook, under the RootDir
# the stand-in pacman-conf names.
reboot_hook() {
  mkdir -p "$fix/root/usr/share/libalpm/hooks"
  cat >"$fix/root/usr/share/libalpm/hooks/cachyos-reboot-required.hook" <<'HOOK'
[Trigger]
Operation = Upgrade
Type = Package
Target = amd-ucode
Target = intel-ucode
Target = btrfs-progs
Target = e2fsprogs
Target = xfsprogs
Target = cryptsetup
Target = linux
Target = linux-hardened
Target = linux-lts
Target = linux-zen
Target = linux-firmware
Target = linux-cachyos*
Target = linux-cacule*
Target = nvidia
Target = nvidia-dkms
Target = nvidia-*xx-dkms
Target = nvidia-*xx
Target = nvidia-*lts-dkms
Target = nvidia*-lts
Target = mesa
Target = systemd*
Target = wayland
Target = egl-wayland
Target = xf86-video-*
Target = xorg-server*
Target = xorg-fonts*
Target = mkinitcpio*
Target = booster*
Target = dracut*
Target = winesync-dkms
HOOK
}

# pipeline SCRIPT ARG...: the plugin copy $PLUGIN, else $plugin, runs
# tui/SCRIPT on a pseudo-terminal; its output in $tmp/out, the exit status
# in $status, and the calls, but for the free-space probes and
# the plan box, in $tmp/seq. PIPE_PATH puts a directory before the stubs.
# Bash EPOCHREALTIME in VGS-2628-measure-1794979707 on cachy measured a
# longest call of 20.361 s, including the missing-end-marker wait. 60 s
# leaves over 39 s of headroom for every case and mutation control.
PIPE_DEADLINE=60
pipeline() {
  local script_path="${PLUGIN:-$plugin}/tui/$1" case_name="${PIPE_CASE:-${FUNCNAME[1]:-main}}"
  shift
  : >"$calls"
  status=0
  # util-linux script sends TERM to the PTY child alone and waits 2 s
  # before its own KILL. Give it 3 s more to finish before timeout kills it.
  "${base_env[@]}" SHELL="$BASH" PATH="${PIPE_PATH:+$PIPE_PATH:}$stubs:$tools" VGS_TUI_LIB="$tree/bin/lib/tui.sh" VGS_PLUGIN_ID=vgs.updates VGS_PLUGIN_DIR="${PLUGIN:-$plugin}" \
    XDG_STATE_HOME="$state" XDG_RUNTIME_DIR="$rt" HYPRLAND_INSTANCE_SIGNATURE=session CALLS="$calls" FIX="$fix" TERMINAL_OUT="$tmp/out" \
    timeout --kill-after=5 "$PIPE_DEADLINE" script -qec "$(printf '%q ' "$tools/stty" cols "${PIPE_COLUMNS:-80}") && exec $(printf '%q ' "$BASH" "$script_path" "$@")" /dev/null <"$tmp/terminal-input" {terminal_input}>&- >"$tmp/out" 2>&1 || status=$?
  if [[ $status == 124 || $status == 137 ]]; then
    printf 'test-updates-pipeline: case=%s script=%s deadline=%s exit=%s\n' "$case_name" "${script_path##*/}" "$PIPE_DEADLINE" "$status" >&2
    exit 1
  fi
  local filtered=0
  grep -v -e '^df ' -e '^gum style' -e '^sleep ' -e '^pacman-conf --config ' -e '^yay --show ' -e '^vgshell pkg review'  -e '^$' -e $'^\e\\[22m' "$calls" |
    sed -E "s/ ${confirm_margins[*]}//" >"$tmp/seq" || filtered=$?
  # grep -v exits 1 when every call is filtered out, and above 1 when it failed.
  [[ $filtered -le 1 ]] || { echo "test-updates-pipeline: calls=unreadable exit=$filtered" >&2; exit 1; }
}
outcome_is() { # ENDED TITLE TEXT REMEDY
  "$node_bin" - "$outcome" "$@" <<'JS'
const assert = require("node:assert/strict"), fs = require("node:fs");
const [file,ended,title,text,remedy] = process.argv.slice(2), value = JSON.parse(fs.readFileSync(file,"utf8"));
assert.ok(Number.isSafeInteger(value.endedAt) && value.endedAt > 0, "outcome: run end time");
assert.deepEqual(value, {version:1, ended, title, text, remedy, endedAt:value.endedAt});
JS
}
seq_is() { [[ "$(cat "$tmp/seq")" == "$(printf '%s\n' "$@")" ]]; } # LINE...
seq_tail_is() { [[ "$(tail -n "$#" "$tmp/seq")" == "$(printf '%s\n' "$@")" ]]; } # LINE...
has_call() { grep -qxF -- "$1" "$tmp/seq"; }
no_call() { ! grep -q -- "^$1" "$tmp/seq"; } # PREFIX
# Whether no call starting with PREFIX comes before the first call
# starting with LINE, which is there.
none_before() { # PREFIX LINE
  local l
  grep -q -- "^$2" "$tmp/seq" || return 1
  while IFS= read -r l; do
    [[ $l != "$2"* ]] || return 0
    [[ $l != "$1"* ]] || return 1
  done <"$tmp/seq"
}
diag_has() { grep -qxF -- "$1" "$state/vgshell/updates/diagnostics.log" 2>/dev/null; }
out_has() { grep -qF -- "$1" "$tmp/out"; }
out_lacks() { ! grep -qF -- "$1" "$tmp/out"; }
# Text assertions read only the final result. row_failed_end separately
# checks the physical lines, widths, word boundaries and hanging indents.
result_has() {
  python3 - "$tmp/out" "$1" <<'PY'
import pathlib
import re
import sys

raw = pathlib.Path(sys.argv[1]).read_text()
assert "Update result" in raw, "end block missing"
raw_end = raw.rsplit("Update result", 1)[1].split("\n", 1)[1]
for line in raw_end.splitlines():
    plain = re.sub(r"\x1b\[[0-?]*[ -/]*[@-~]", "", line)
    if re.match(r"^ +[0-9]+ of [0-9]+ parts failed$", plain):
        break
    assert "\x1b" not in line, ("tool colour in result", line)
text = re.sub(r"\x1b\[[0-?]*[ -/]*[@-~]", "", raw)
assert "Update result\n" in text, "end block missing"
end = text.rsplit("Update result\n", 1)[1]
assert sys.argv[2] in " ".join(end.split()), (sys.argv[2], end)
PY
}
result_lacks() { ! result_has "$1" 2>/dev/null; }
# Whether the first call A comes before the last call B.
before() { # A B
  local lines i a="" b=""
  mapfile -t lines <"$tmp/seq"
  for i in "${!lines[@]}"; do
    [[ -z $a && ${lines[i]} == "$1" ]] && a="$i"
    [[ ${lines[i]} == "$2" ]] && b="$i"
  done
  [[ -n $a && -n $b && $a -lt $b ]]
}

# assert NAME CMD...: an ok or FAIL line unless QUIET=1; a failure adds to
# $red either way.
red=0
assert() {
  local name="$1"
  shift
  if "$@"; then [[ ${QUIET:-0} == 1 ]] || ok "$name"
  else red=$((red + 1)); [[ ${QUIET:-0} == 1 ]] || fail "$name"
  fi
}

# The whole run, in order: the reads, the AUR's and the system's update
# checks, the question, the sudo session, VGS, the system, Flatpak, mise,
# the orphans, the plugin and the theme, the session's end, the AUR and
# the drop after it. No snapshot tool is 127: no warning, and the run goes on.
full_seq=("vgshell plugin settings vgs.updates" "vgshell pkg detect --json" "vgshell pkg check --json --source aur" "vgshell self status --json"
  "pacman -Qql -- vgshell-quickshell"
  "vgshell pkg plan upgrade pacman" "vgshell pkg check --json --source pacman" "vgshell pkg plan upgrade flatpak" "vgshell pkg plan upgrade mise" "vgshell pkg plan upgrade aur"
  "vgshell plugin outdated --json" "vgshell theme outdated --json" "gum confirm -- Start the update?"
  "vgshell pkg owner $tree/VERSION" "sudo -k" "sudo /usr/bin/true" "pacman -Q" "vgshell self update"
  "vgshell pkg run upgrade --manager pacman" "vgshell pkg run upgrade --manager flatpak" "vgshell pkg run upgrade --manager mise"
  "pacman -Qtdq" "vgshell plugin update acme.one" "vgshell theme update night" "sudo -k"
  "vgshell pkg run upgrade --manager aur" "sudo -k" "pacman -Qql -- vgshell-quickshell" "pacman -Q" "vgshell ipc call vgs.updates invoke check run")
row_full() {
  reset_fix
  pipeline update.sh
  assert "a full run exits 0" test "$status" == 0
  assert "a full run takes every step in order, the AUR after the session ends" seq_is "${full_seq[@]}"
  assert "a plugin update gets no --yes by default" has_call "vgshell plugin update acme.one"
  assert "a finished run asks the service for one check" test "$(grep -cxF "vgshell ipc call vgs.updates invoke check run" "$tmp/seq")" == 1
  assert "a finished run records its end before its check" test -e "$fix/ended-at-check"
  assert "no snapshot tool warns nothing" out_lacks "snapshot=failed"
  assert "no snapshot tool keeps the update going quietly" out_lacks "Snapshot failed."
  assert "the log keeps the plan box" grep -qF "Update all" "$log"
  assert "a full run lists each source installed" result_has "System installed."
  assert "a full run lists each plugin installed" result_has "Plugin acme.one installed."
  assert "nothing core upgraded asks no reboot" no_call "gum confirm --affirmative=Restart"
  touch "$fix/decline-acme.one"
  pipeline update.sh
  assert "a declined plugin update leaves the exit 0" test "$status" == 0
  assert "a declined plugin update reads skipped" result_has "Plugin acme.one skipped. You declined it."
  assert "a declined plugin update leaves the theme update to run" has_call "vgshell theme update night"
  # With only AUR packages pending the system upgrade still runs first.
  reset_fix
  check_json pacman 0 null
  pipeline update.sh
  assert "an AUR-only update upgrades the system before the AUR" before "vgshell pkg run upgrade --manager pacman" "vgshell pkg run upgrade --manager aur"
}
row_qt_changed() {
  reset_fix
  printf '6.12.0\n' >"$fix/built-qt"
  printf '6.12.0\n' >"$fix/installed-qt"
  printf '6.12.1\n' >"$fix/qt-after-system"
  touch "$fix/owner" "$fix/owner-changes" "$fix/running"
  PIPE_COLUMNS=160 pipeline update-source.sh pacman -y
  assert "the system update plans to check Quickshell" out_has "Quickshell, the program VGS runs on: check after the updates"
  assert "a Qt mismatch rebuilds after the system update" before "vgshell pkg run upgrade --manager pacman" "vgshell pkg run engine-rebuild"
  assert "the engine is checked again after the rebuild" before "vgshell pkg run engine-rebuild" "quickshell --private-check-compat"
  assert "the rebuild settles before restart" before "vgshell pkg run engine-rebuild" "vgshell restart"
  assert "a verified rebuild has its own success result" result_has "Quickshell engine rebuilt."
  assert "a verified rebuild completes the update" test "$status" == 0
}
row_engine_rebuild() {
  local scenario cause
  for scenario in match retry fail skip stale probe-unread files-unread; do
    reset_fix
    check_json aur 0 null
    printf '6.12.0\n' >"$fix/built-qt"
    printf '6.12.1\n' >"$fix/installed-qt"
    touch "$fix/owner" "$fix/owner-changes" "$fix/running"
    reboot_hook
    printf 'linux 6.2-1\nmesa 24.1-1\nvgshell-git 0.1.0.r2-1\n' >"$fix/installed-after"
    echo 1 >"$fix/answer-reboot"
    case "$scenario" in
      match) printf '6.12.0\n' >"$fix/installed-qt" ;;
      retry) check_json pacman 0 null ;;
      fail)
        touch "$fix/engine-build-fails" "$fix/fail-mise"
        cause="error: engine compilation stopped." ;;
      skip)
        touch "$fix/engine-build-skipped"
        cause="You skipped the engine rebuild." ;;
      stale)
        touch "$fix/engine-build-stale"
        cause="Quickshell was built for Qt 6.12.0. The installed Qt version is 6.12.1." ;;
      probe-unread)
        touch "$fix/engine-probe-fails"
        check_json pacman 0 null
        cause="The Quickshell compatibility check failed." ;;
      files-unread)
        touch "$fix/engine-files-unread"
        cause="VGS could not read the installed Quickshell package from pacman." ;;
    esac
    PIPE_COLUMNS=160 pipeline update.sh
    case "$scenario" in
      match)
        assert "matching versions plan no rebuild" out_lacks "Quickshell, the program VGS runs on: rebuild"
        assert "matching versions run no rebuild" no_call "vgshell pkg run engine-rebuild"
        assert "matching versions allow the usual early VGS self update" before "vgshell self update" "vgshell pkg run upgrade --manager pacman"
        assert "matching versions allow normal restart" has_call "vgshell restart"
        assert "matching versions leave a successful update" test "$status" == 0 ;;
      retry)
        assert "an existing mismatch is in the plan" out_has "Quickshell, the program VGS runs on: rebuild if it no longer fits after the updates"
        assert "repair with no pending packages still upgrades the system first" before "vgshell pkg run upgrade --manager pacman" "vgshell pkg run engine-rebuild"
        assert "an existing mismatch waits for repair before VGS self update" before "vgshell pkg run engine-rebuild" "vgshell self update"
        assert "a repair with no pending packages can complete" test "$status" == 0 ;;
      *)
        case "$scenario" in
          probe-unread|files-unread) assert "$scenario starts no rebuild" no_call "vgshell pkg run engine-rebuild" ;;
          *) assert "$scenario tries a rebuild" has_call "vgshell pkg run engine-rebuild" ;;
        esac
        assert "$scenario fails the update" test "$status" == 1
        assert "$scenario names the cause in results" result_has "Quickshell, the program VGS runs on, needs attention. $cause"
        assert "$scenario reports the restart instruction in the window's outcome" outcome_is failed \
          "Quickshell engine needs attention" "$cause Run Update all and wait for it to succeed before you restart the shell." update-all
        assert "$scenario withholds the VGS self update that would restart the shell" no_call "vgshell self update"
        assert "$scenario keeps the shell running" no_call "vgshell restart"
        assert "$scenario withholds the reboot question" no_call "gum confirm --affirmative=Restart" ;;
    esac
    if [[ $scenario == fail ]]; then
      local pending
      pending="$(<"$outcome")"
      pipeline update-source.sh flatpak -y
      assert "an unrelated Flatpak update succeeds" test "$status" == 0
      assert "an unrelated successful run retains the failure outcome" test "$(<"$outcome")" == "$pending"
      rm -f -- "$fix/engine-build-fails" "$fix/fail-mise"
      check_json pacman 0 null
      pipeline update.sh -y
      assert "the pending repair succeeds on retry" test "$status" == 0
      assert "a verified engine allows a new outcome to replace the failure" outcome_is finished "" "" ""
    fi
    if [[ $scenario == probe-unread ]]; then
      assert "an unread compatibility check is in the plan with no pending system packages" out_has "Quickshell, the program VGS runs on: not checked yet"
      assert "an unread compatibility check does not add an empty system transaction" no_call "vgshell pkg run upgrade --manager pacman"
      assert "the check logs its loader error with credentials masked" diag_has "updates: engine-qt=unread reason=compat-query code=1 detail=error: Qt could not load https://…@example.invalid/qt"
      assert "the original fixture password stays out of diagnostics" test "$(grep -cF fixture-password "$state/vgshell/updates/diagnostics.log" || true)" == 0
    elif [[ $scenario == files-unread ]]; then
      assert "the check logs the package database error" diag_has "updates: engine-qt=unread reason=package-query code=1 detail=error: could not open the package database"
    fi
  done
  reset_fix
  printf '6.12.0\n' >"$fix/built-qt"
  printf '6.12.1\n' >"$fix/installed-qt"
  PIPE_COLUMNS=160 pipeline update-source.sh vgs -y
  assert "a VGS-only update reports incompatible Qt" test "$status" == 1
  assert "a VGS-only update with incompatible Qt does not restart via self update" no_call "vgshell self update"
  assert "a VGS-only update leaves the engine rebuild to Update all" no_call "vgshell pkg run engine-rebuild"
}
row_trusted() {
  reset_fix
  settings "" true
  pipeline update.sh
  assert "trustPluginUpdates passes --yes to the plugin update" has_call "vgshell plugin update --yes acme.one"
  assert "trustPluginUpdates passes --yes to the theme update" has_call "vgshell theme update --yes night"
}
row_snapshot() {
  reset_fix
  PIPE_PATH="$snapper_dir" pipeline update.sh
  assert "a snapper configuration takes a snapshot inside the session" before "sudo /usr/bin/true" "sudo snapper -c root create -c number -d VGS update"
  assert "the snapshot comes before VGS" before "sudo snapper -c root cleanup number" "vgshell self update"
  touch "$fix/fail-snapper"
  PIPE_PATH="$snapper_dir" pipeline update.sh
  assert "a failed snapshot warns" out_has "Snapshot failed. The rest of the update goes on."
  assert "a failed snapshot points to the log" out_has "Check the update log and your snapshot settings."
  assert "a failed snapshot does not stop the update" has_call "vgshell pkg run upgrade --manager pacman"
  assert "a failed snapshot leaves the exit 0" test "$status" == 0
  # With only Flatpak, mise, plugins and themes pending, no package is
  # replaced, so the run asks no password and takes no snapshot.
  reset_fix
  check_json pacman 0 null
  check_json aur 0 null
  PIPE_PATH="$snapper_dir" pipeline update.sh
  assert "a run with no package update exits 0" test "$status" == 0
  assert "a run with no package update asks no password" no_call "sudo /usr/bin/true"
  assert "a run with no package update takes no snapshot" no_call "sudo snapper"
  assert "a run with no package update runs no system step" no_call "vgshell pkg run upgrade --manager pacman"
  assert "a run with no package update runs no AUR step" no_call "vgshell pkg run upgrade --manager aur"
  assert "a run with no package update still updates Flatpak" has_call "vgshell pkg run upgrade --manager flatpak"
  assert "a run with no package update still updates mise" has_call "vgshell pkg run upgrade --manager mise"
  assert "a run with no package update still updates the plugin" has_call "vgshell plugin update acme.one"
  assert "a run with no package update still updates the theme" has_call "vgshell theme update night"
}
# A failed source records its cause and the run goes on with every later
# source; the result list follows the reboot question, and the run
# exits 1.
row_failure() {
  reset_fix
  reboot_hook
  touch "$fix/fail-mise"
  printf 'linux 6.2-1\nmesa 24.1-1\nvgshell-git 0.1.0.r1-1\n' >"$fix/installed-after"
  pipeline update.sh
  assert "a failed source ends the run with 1" test "$status" == 1
  assert "the plugin update runs after the failed source" before "vgshell pkg run upgrade --manager mise" "vgshell plugin update acme.one"
  assert "the AUR runs after the failed source" before "vgshell pkg run upgrade --manager mise" "vgshell pkg run upgrade --manager aur"
  assert "the result list names the failed source with its cause line" result_has "mise failed. error: failed to install crush."
  assert "an unknown cause gives a next step" result_has "mise failed. error: failed to install crush. Next: update again."
  assert "the result list names the later source installed" result_has "AUR installed."
  assert "the failure stays in the developer log" diag_has "updates: failed source=mise exit=9"
  assert "a failed source asks the service for one check" test "$(grep -cxF "vgshell ipc call vgs.updates invoke check run" "$tmp/seq")" == 1
  assert "a failed source is not a stopped run" out_lacks "The update stopped."
  assert "a failed source still asks to reboot after an upgraded kernel" has_call "gum confirm --affirmative=Restart --negative=Later --default=false -- The change to linux works only after a restart. Restart now?"
  assert "the outcome separates the first failure and its cause" outcome_is failed "mise failed" "error: failed to install crush. Next: update again." ""
  pipeline update-source.sh flatpak
  assert "the next run clears the previous failure" test ! -s "$state/vgshell/updates/diagnostics.log"
}
# A failed theme change and AUR build skip the VGS rebuild and leave one
# end block after the shell restart and reboot answer. These wording
# assertions are the issue's explicit acceptance, including its control.
row_failed_end() {
  local columns
  for columns in 60 80; do
    reset_fix
    reboot_hook
    self_json package '"vgshell-git"' rebuild
    printf '[{"id":"tokyo-night","behind":1,"head":"h","upstream":"u","error":null}]\n' >"$fix/themes.json"
    touch "$fix/busy-tokyo-night" "$fix/build-aur" "$fix/owner" "$fix/owner-changes" "$fix/running"
    printf 'linux 6.2-1\nmesa 24.1-1\nvgshell-git 0.1.0.r2-1\n' >"$fix/installed-after"
    echo 1 >"$fix/answer-reboot"
    PIPE_COLUMNS="$columns" pipeline update.sh
    assert "two failed parts keep the failure exit" test "$status" == 1
    assert "two failed parts recheck after the shell restart" none_before "vgshell ipc call vgs.updates invoke check run" "vgshell restart"
    assert "the final block wraps sentences and aligns every line at $columns columns" python3 - "$tmp/out" "$columns" <<'PY'
import pathlib
import re
import sys

text = re.sub(r"\x1b\[[0-?]*[ -/]*[@-~]", "", pathlib.Path(sys.argv[1]).read_text()).replace("\r", "")
columns = int(sys.argv[2])
indent = 3
start = text.rfind("Update result\n")
assert start >= 0, "end block missing"
assert text.index("Restarting VGS") < start
assert text.index("Restart later to use the updates.") < start
end = text[start:]
lines = end.splitlines()[1:]
for line in lines:
    assert len(line) <= columns - indent, (columns, len(line), line)
count = lines.index(" " * indent + "2 of 7 parts failed")
results = {}
part = None
for line in lines[:count]:
    match = re.match(r"^ {3}(\S.*?) (installed|skipped|failed)\.", line)
    if match:
        part = match[1]
        assert part not in results, (part, lines)
        results[part] = [line[indent:]]
    else:
        assert part is not None, line
        hanging = indent + len(part) + 1
        assert line.startswith(" " * hanging) and not line[hanging:].startswith(" "), (part, hanging, line)
        results[part].append(line[hanging:])
expected = {
    "System": "System installed.",
    "Flatpak": "Flatpak installed.",
    "mise": "mise installed.",
    "Plugin acme.one": "Plugin acme.one installed.",
    "Theme tokyo-night": "Theme tokyo-night failed. Another theme change is still running. Next: wait for it to finish, then update again from the Updates panel.",
    "VGS package": None,
    "AUR packages": "AUR packages failed. VGS could not build the package. Next: wait for its maintainer to fix the package, then update again.",
}
assert results.keys() == expected.keys(), results
for part, sentence in expected.items():
    if sentence is None:
        assert results[part][0].startswith("VGS package skipped."), results[part]
        continue
    assert " ".join(results[part]) == sentence, (part, results[part])
    if " failed. " in sentence:
        assert len(results[part]) > 1, (part, results[part])
summary = lines[count + 1:]
assert summary[0].startswith(" " * indent + "Failed parts: "), summary
hanging = indent + len("Failed parts: ")
for line in summary[1:]:
    assert line.startswith(" " * hanging) and not line[hanging:].startswith(" "), (hanging, line)
assert " ".join(line.strip() for line in summary) == "Failed parts: Theme tokyo-night, AUR packages", summary
assert "pkgver()" not in end and "theme lock" not in end and "Aborting" not in end, end
PY
  done
}
# The cause line VGS's own refusals leave, and a step the user said no to.
# A fetch the plugin update refuses names git's message; `vgshell pkg
# run`'s closing refusal leaves its manager's line; a line printed after a
# question answered yes shares its line and is the cause alone; a question
# left unanswered on stderr, as a no leaves pacman's, reads skipped. A
# refusal with only its key reads in words and logs the key, and pacman's
# lock, download and conflict errors read as VGS's sentences.
row_cause() {
  reset_fix
  touch "$fix/offline-acme.one"
  pipeline update.sh
  assert "an offline plugin update is listed with git's message" result_has "Plugin acme.one failed. fatal: unable to access https://example.org/acme.git/: Could not resolve host: example.org."
  assert "an offline plugin update ends the run with 1" test "$status" == 1
  reset_fix
  touch "$fix/rescan-flatpak"
  pipeline update.sh
  assert "pkg run's closing refusal leaves its manager's line as the cause" result_has "Flatpak failed. error: failed to commit transaction (conflicting files)."
  reset_fix
  touch "$fix/answered-flatpak"
  pipeline update.sh
  assert "a failure after a question answered yes is listed without the question" result_has "Flatpak failed. error: failed to commit transaction (conflicting files)."
  reset_fix
  touch "$fix/decline-pacman"
  pipeline update.sh
  assert "a system upgrade answered no reads skipped" result_has "System skipped. You declined it."
  assert "a system upgrade answered no leaves the exit 0" test "$status" == 0
  reset_fix
  touch "$fix/decline-rescan-pacman"
  pipeline update.sh
  assert "a question answered no before pkg run's closing refusal reads skipped" result_has "System skipped. You declined it."
  reset_fix
  touch "$fix/keyed-flatpak"
  pipeline update.sh
  assert "a refusal with only its key reads without the key" result_has "Flatpak failed, and VGS could not find the cause. Next: update again. mise installed."
  assert "a refusal with only its key puts the key in the developer log" diag_has "updates: unworded source=flatpak refusal=step=failed exit=1"
  assert "a refusal with only its key is a failed part" result_has "Failed parts: Flatpak"
  assert "an unworded failure stores its own title and next step" outcome_is failed "Flatpak failed" "VGS could not find the cause. Update again." ""
  # pacman's English errors read as VGS's sentences.
  local fixture sentence log_line
  while IFS='|' read -r fixture sentence log_line; do
    reset_fix
    if [[ $fixture == conflict-paru ]]; then self_json package '"vgshell-git"' rebuild; fi
    touch "$fix/$fixture"
    pipeline update.sh
    assert "$fixture ends the update with a failure" test "$status" == 1
    assert "$fixture reads as its sentence" result_has "$sentence"
    if [[ -n $log_line ]]; then
      assert "$fixture keeps its original evidence in the last log" grep -Fq -- "$log_line" "$log"
    fi
    if [[ $fixture == signature-* ]]; then
      assert "$fixture keeps the signing key out of the result" result_lacks "Fixture Signing Key"
    fi
  done <<'ROWS'
locked-pacman|System packages failed. Another package manager is running, or one that stopped left its lock behind. Next: update again when it has finished. If none is running, delete the lock file pacman names, then update again.
unreachable-pacman|System packages failed. The package servers could not be reached. Next: update again when the network works.
unfetched-pacman|System packages failed. The package servers could not be reached. Next: update again when the network works.
faulted-pacman|System packages failed. crush could not install because /usr/bin/crush already exists. Nothing was installed in this transaction. Next: fix the file conflict by hand.|crush: /usr/bin/crush exists in filesystem
signature-pacman|System packages failed. Pacman could not verify the signature for crush. Nothing was installed in this transaction. Next: update again later. If this happens again, fix the signature problem by hand.|crush: signature from "Fixture Signing Key <fixture@example.invalid>" is unknown trust
signature-generic-pacman|System packages failed. Pacman could not verify the signature for crush. Nothing was installed in this transaction. Next: update again later. If this happens again, fix the signature problem by hand.|crush: signature from "Fixture Signing Key <fixture@example.invalid>" is unknown trust
signature-stale-pacman|System packages failed. error: failed to commit transaction (invalid or corrupted package). Next: update again.
conflict-paru|VGS package failed. quickshell conflicts with quickshell-git, which is installed. Next:
ROWS
}
# A failed, declined or unread system upgrade skips each step that acts on
# the system it left, the AUR, the VGS package, a file source and the
# orphan removal, each with its result line; every other source still runs.
row_system_failed() {
  local fixture expected cause source
  while IFS='|' read -r fixture expected cause source; do
    reset_fix
    self_json package '"vgshell-git"' rebuild
    printf '{"primary":{"id":"pacman","binary":"pacman"},"overlays":[{"id":"aur","binary":"paru"},{"id":"verified-file","binary":"pacman"},{"id":"flatpak","binary":"flatpak"}],"sources":[{"id":"mise","binary":"mise"}]}\n' >"$fix/detect.json"
    if [[ $fixture == unread-pacman ]]; then check_json pacman null '"exit=1"'; else touch "$fix/$fixture"; fi
    if [[ -n $source ]]; then pipeline update-source.sh "$source"; else pipeline update.sh; fi
    assert "$fixture ends the run with $expected" test "$status" == "$expected"
    assert "$fixture runs no AUR step" no_call "vgshell pkg run upgrade --manager aur"
    assert "$fixture rebuilds no VGS package" no_call "vgshell pkg run reinstall --manager aur vgshell-git"
    assert "$fixture installs no verified package" no_call "vgshell pkg run upgrade --manager verified-file"
    assert "$fixture removes no orphan" no_call "pacman -Qtdq"
    assert "$fixture lists the AUR skipped with its cause" result_has "AUR skipped. $cause, and AUR packages build against it."
    if [[ -z $source ]]; then
      assert "$fixture lists the VGS package skipped with its cause" result_has "VGS package skipped. $cause, and AUR packages build against it."
      assert "$fixture lists the verified packages skipped with their cause" result_has "Verified packages skipped. $cause, and these packages install against it."
      assert "$fixture still installs a later source" result_has "mise installed."
      assert "$fixture still updates a plugin" result_has "Plugin acme.one installed."
    fi
    assert "$fixture lists the clean-up skipped with its cause" result_has "VGS removed no unused packages, because the system was not updated."
    if [[ $fixture == unread-pacman ]]; then
      assert "an unread system check says the VGS package is skipped in the plan" out_has "VGS: not updated this time, because the system packages cannot be updated first"
      assert "an unread system check stores its own title and next step" outcome_is failed "System packages could not update" "VGS could not check them for updates. Update again later." ""
    fi
  done <<'ROWS'
fail-pacman|1|The system upgrade failed
decline-pacman|0|You declined the system upgrade
unread-pacman|1|VGS could not check the system for updates
fail-pacman|1|The system upgrade failed|aur
ROWS
}
# The terminal shows pacman's question on its own line after its whole
# size summary, which it writes to stdout before the question on stderr,
# and the step keeps a terminal on stdin, stdout and stderr. The relay
# form runs the stand-in as sudo's use_pty runs pacman.
question_after_summary() {
  python3 - "$tmp/out" <<'PY'
import pathlib, re, sys
text = pathlib.Path(sys.argv[1]).read_bytes().decode("utf-8", "replace")
text = re.sub(r"\x1b\][^\x07\x1b]*(\x07|\x1b\\)", "", text)
text = re.sub(r"\x1b\[[0-?]*[ -/]*[@-~]", "", text)
lines = [re.sub(r"^.*\r", "", l.rstrip("\r")) for l in text.split("\n")]
summary = [i for i, l in enumerate(lines) if re.search(r"Total Download Size|Total Installed Size|Net Upgrade Size", l)]
question = [i for i, l in enumerate(lines) if "Proceed with installation?" in l]
assert len(summary) == 3 and len(question) == 1, (summary, question)
assert question[0] > max(summary), lines[min(summary + question):max(summary + question) + 1]
assert lines[question[0]].strip().startswith(":: Proceed with installation? [Y/n]"), lines[question[0]]
PY
}
row_order() {
  reset_fix
  touch "$fix/order-pacman"
  pipeline update-source.sh pacman
  assert "the question follows the size summary on its own line" question_after_summary
  assert "the step keeps a terminal on stdin, stdout and stderr" test "$(cat "$fix/terminals")" == 012
  assert "an unanswered question still reads declined" result_has "System skipped. You declined it."
  reset_fix
  touch "$fix/relay-pacman"
  pipeline update-source.sh pacman
  assert "through a relay like sudo's use_pty the question follows the summary" question_after_summary
  assert "through a relay the unanswered question reads declined" result_has "System skipped. You declined it."
}
# The terminal echoes the user's answer after the question; an answer of
# no, or Enter on a question whose default is no, reads declined.
answer() { # TEXT FIX_FILE: TEXT typed once the question shows
  local i=0
  : >"$tmp/out"
  (
    while (( i < 200 )) && ! grep -qE "Proceed with installation|Remove the old kernel" "$tmp/out"; do sleep 0.05; i=$((i + 1)); done
    printf '%s\r' "$1" >&"$terminal_input"
  ) &
  touch "$fix/$2"
  pipeline update-source.sh pacman
  wait "$!" || :
}
cause_file_has() { grep -qF -- "$1" "$state/vgshell/updates/.step-output"; } # TEXT
row_answer() {
  reset_fix
  answer n ask-pacman
  assert "a [Y/n] answered n reads declined" result_has "System skipped. You declined it."
  reset_fix
  answer '' ask-default-no-pacman
  assert "a [y/N] answered with Enter reads declined" result_has "System skipped. You declined it."
  reset_fix
  answer y ask-pacman
  assert "a [Y/n] answered y that fails reads failed" result_has "System packages failed."
}
# The cause is the error line, not stdout that follows it, and a cut the
# transcript cannot give is a stated cause with a keyed diagnostic.
row_cause_output() {
  reset_fix
  touch "$fix/faulted-mise"
  pipeline update.sh
  assert "an error line before stdout is the cause" result_has "mise failed. error: failed to commit transaction (conflicting files)."
  reset_fix
  touch "$fix/unprefixed-mise"
  pipeline update.sh
  assert "an unprefixed error line before the scan line is the cause" result_has "mise failed. mise ERROR Failed to install core:node@22.0.0."
  reset_fix
  touch "$fix/transcript-gone-mise"
  pipeline update.sh
  assert "a step whose output cannot be cut says so" result_has "mise failed. VGS could not read this step's output."
  assert "a cut that cannot run is keyed in the developer log" diag_has "updates: transcript=unread source=mise reason=absent"
  # The end mark goes to the file script(1) still writes, so the wait on
  # the new one ends at its ceiling.
  reset_fix
  touch "$fix/transcript-replaced-mise"
  pipeline update.sh
  assert "an end mark that never arrives says so" result_has "mise failed. VGS could not read this step's output."
  assert "an end mark that never arrives is keyed in the developer log" diag_has "updates: transcript=unread source=mise reason=late"
  assert "the run goes on after an end mark that never arrives" result_has "AUR result unknown."
  # A paru step that ended 0 with output VGS cannot read may have been
  # skipped at its review, so nothing after it counts on it.
  reset_fix
  self_json package '"vgshell-git"' rebuild
  touch "$fix/transcript-lost-aur"
  pipeline update.sh
  assert "a paru step whose output cannot be read reads unknown" result_has "AUR result unknown."
  assert "an unknown AUR result skips the VGS rebuild" no_call "vgshell pkg run reinstall --manager aur vgshell-git"
  assert "an unknown AUR result names why the VGS package was skipped" result_has "VGS package skipped. VGS could not read the AUR result."
}
# A read the reboot question needs that fails stays in the developer log.
# The owner sees the item's sentence once as a warning and once in the
# result list, where it is advisory rather than a failed package part.
row_reboot_unread() {
  local fault when command
  for command in pacman-conf findmnt; do
    reset_fix
    reboot_hook
    printf 'linux 6.2-1\nmesa 24.1-1\nvgshell-git 0.1.0.r1-1\n' >"$fix/installed-after"
    fault=$command
    [[ $command != pacman-conf ]] || fault=rootdir
    touch "$fix/fail-$fault"
    pipeline update.sh
    assert "a failed $command read stays in the developer log" diag_has "updates-facts: refused: reboot=unreadable operation=$command cause=1"
    assert "an unread reboot check warns once and adds one result" test "$(grep -cF "VGS could not check whether a restart is needed." "$tmp/out")" == 2
    assert "an unread reboot check stands in the result list" result_has "VGS could not check whether a restart is needed. Check your system’s update history before deciding."
    assert "an unread reboot check leaves the run successful" test "$status" == 0
  done
  for fault in fail-pacman-q fail-pacman-q-after; do
    reset_fix
    touch "$fix/$fault"
    when=before
    [[ $fault != fail-pacman-q-after ]] || when=after
    pipeline update.sh
    assert "the failed $when package list stays in diagnostics" diag_has "updates: installed=unread when=$when"
    assert "the failed $when package list warns once and adds one result" test "$(grep -cF "VGS could not check whether a restart is needed." "$tmp/out")" == 2
    assert "the failed $when package list has a non-failed result" result_has "VGS could not check whether a restart is needed."
    assert "the failed $when package list leaves the run successful" test "$status" == 0
  done
}
# A command that fails outside the sources ends the run: the ERR trap
# prints the result list so far and the recovery message. Before the first
# part the run has no outcome, and its TUI's end asks the check.
row_stopped() {
  reset_fix
  touch "$fix/fail-detect"
  pipeline update.sh
  assert "a failed read ends the run with its status" test "$status" == 5
  assert "a failed read before any part leaves the check to the TUI's end" no_call "vgshell ipc call vgs.updates invoke check"
  assert "a failed read names the log in its recovery message" out_has "The details are in"
  assert "the failure code stays in the developer log" grep -qsF "updates: failed exit=5" "$state/vgshell/updates/diagnostics.log"
  assert "a failed read runs no step" test "$(grep -c 'pkg run' "$tmp/seq")" == 0
  assert "a failed read before any part writes no outcome" test ! -e "$outcome"
  reset_fix
  settings "paru -Sua --devel" false
  touch "$fix/fail-consume"
  pipeline update.sh
  assert "a failed custom-command consent fails the package part" test "$status" == 1
  assert "the custom-command failure keeps the other results" out_has "Theme night installed."
  assert "the custom-command failure asks the service for one check" test "$(grep -cxF "vgshell ipc call vgs.updates invoke check run" "$tmp/seq")" == 1
  assert "the custom-command outcome names the failed part" outcome_is failed "AUR packages failed" "exit 3. Next: update again." ""
}
# A Ctrl-C in a source step ends the run with 130 and drops the credential.
row_interrupted() {
  reset_fix
  touch "$fix/interrupt-pacman"
  pipeline update.sh
  assert "an interrupted step ends the run with 130" test "$status" == 130
  assert "an interrupted step runs no later source" no_call "vgshell pkg run upgrade --manager flatpak"
  assert "an interrupted step drops the credential, then asks its one check" seq_tail_is "sudo -k" "vgshell ipc call vgs.updates invoke check run"
  assert "an interrupted step's outcome names the part it stopped in" outcome_is stopped "Update stopped during System packages" "Nothing after it ran." ""
  assert "an interrupted step's outcome is written before its check" test -e "$fix/outcome-at-check"
}
# A closed window (HUP, 129), a Ctrl-C (130) and a TERM from elsewhere,
# such as a shell restart (143), each end the run as stopped. The status
# cannot tell the user's stop from another's, so nothing names a stopper.
row_stop_endings() {
  local signal expected
  while read -r signal expected; do
    reset_fix
    if [[ $signal == INT ]]; then touch "$fix/interrupt-flatpak"; else echo "$signal" >"$fix/kill-run-flatpak"; fi
    pipeline update-source.sh flatpak
    assert "the $signal stop ends the run with $expected" test "$status" == "$expected"
    assert "the $signal stop's outcome names the part it stopped in" outcome_is stopped "Update stopped during Flatpak" "Nothing after it ran." ""
    assert "the $signal stop's terminal names no stopper" eval '! grep -qiF -- "you stopped" "$tmp/out"'
  done <<'ROWS'
HUP 129
INT 130
TERM 143
ROWS
}
row_reboot() {
  reset_fix
  printf '%s\nwayland-test\n' "$hyprland_pid" >"$rt/hypr/session/hyprland.lock"
  assert "the earlier Hyprland upgrade has the old deleted-executable condition" test "$(readlink -- "/proc/$hyprland_pid/exe")" == "$tmp/Hyprland (deleted)"
  pipeline update-source.sh plugins
  assert "plugins alone after the earlier Hyprland upgrade ask no reboot question" no_call "gum confirm --affirmative=Restart"
  assert "plugins alone change no package" no_call "vgshell pkg run"
  assert "plugins alone still update their pending plugin" has_call "vgshell plugin update acme.one"
  # One changed kernel and VGS package, with the owner's end choices.
  local choice expected args
  for choice in reboot later failed-reboot yes failed-restart no-desktop restart-unavailable interrupted failed-question interrupted-restart; do
    reset_fix
    reboot_hook
    touch "$fix/owner" "$fix/owner-changes" "$fix/running" "$fix/check-on-terminal"
    printf 'linux 6.2-1\nmesa 24.1-1\nvgshell-git 0.1.0.r2-1\n' >"$fix/installed-after"
    args=()
    expected=0
    case "$choice" in
      later) echo 1 >"$fix/answer-reboot" ;;
      failed-reboot) touch "$fix/fail-reboot" ;;
      yes) args=(-y) ;;
      failed-restart) echo 1 >"$fix/answer-reboot"; touch "$fix/fail-restart"; expected=1 ;;
      no-desktop) echo 1 >"$fix/answer-reboot"; touch "$fix/no-desktop" ;;
      restart-unavailable) echo 1 >"$fix/answer-reboot"; touch "$fix/restart-unavailable"; expected=1 ;;
      interrupted) echo 130 >"$fix/answer-reboot"; expected=130 ;;
      failed-question) echo 2 >"$fix/answer-reboot"; expected=2 ;;
      interrupted-restart) echo 130 >"$fix/answer-reboot"; touch "$fix/fail-restart"; expected=130 ;;
    esac
    pipeline update.sh "${args[@]}"
    assert "$choice retains the run's exit" test "$status" == "$expected"
    assert "$choice asks one recheck" test "$(grep -cxF "vgshell ipc call vgs.updates invoke check run" "$tmp/seq")" == 1
    if [[ $choice == yes ]]; then
      assert "-y prints the changed kernel reason" out_has "The change to linux works only after a restart."
      assert "-y asks no reboot question" no_call "gum confirm --affirmative=Restart"
    else
      assert "$choice records the run's end before the reboot question" test -e "$fix/ended-at-reboot"
      assert "$choice asks the reboot question before any shell restart" none_before "vgshell restart" "gum confirm --affirmative=Restart"
    fi
    case "$choice" in
      reboot|failed-reboot) assert "$choice runs reboot on the owner's press" has_call "vgshell power reboot" ;;
      *) assert "$choice takes no power action" no_call "vgshell power " ;;
    esac
    if [[ $choice == reboot ]]; then
      assert "a successful Reboot starts no shell restart" no_call "vgshell restart"
      assert "a successful Reboot leaves the recheck to the outcome writer" test -e "$fix/outcome-at-check"
    else
      assert "$choice is followed by the shell restart" has_call "vgshell restart"
      assert "$choice rechecks only after the shell restart" none_before "vgshell ipc call vgs.updates invoke check run" "vgshell restart"
      assert "$choice rechecks before the outcome writer" test ! -e "$fix/outcome-at-check"
    fi
    assert "$choice keeps one result list in the end order" python3 - "$tmp/out" "$choice" <<'PY'
import pathlib
import sys

text = pathlib.Path(sys.argv[1]).read_text()
assert text.count("Update result") == 1, "result list must appear once"
assert text.count("updates-test: recheck") == 1, "recheck must appear once"
result = text.index("Update result")
recheck = text.index("updates-test: recheck")
if sys.argv[2] == "reboot":
    assert result < recheck, "successful Reboot leaves recheck to EXIT"
else:
    assert recheck < result, "result list must follow recheck"
    assert text.index("Restarting VGS") < recheck, "recheck must follow restart"
PY
    if [[ $choice == failed-restart || $choice == interrupted-restart || $choice == restart-unavailable ]]; then
      assert "a restart failure after the recorded end is a failed result" result_has "VGS could not restart. Restart the computer when you are ready."
      assert "a restart failure replaces the finished outcome" outcome_is failed "VGS could not restart" "Restart the computer when you are ready." computer-restart
    elif [[ $choice == no-desktop ]]; then
      assert "an unreachable desktop leaves the update finished" outcome_is finished "" "VGS restarts when you log in again." shell-restart
      assert "an unreachable desktop adds a nonfailed result" result_has "VGS restarts when you log in again."
      assert "an unreachable desktop counts no failed part" out_lacks "parts failed"
    else
      assert "$choice keeps the finished run's outcome" outcome_is finished "" "" ""
    fi
  done
}
# The run's own upgrade list, pacman -Q before the first package step and
# after the last, judged by the CachyOS reboot hook's targets and its
# script's conditions.
row_reboot_core() {
  reset_fix
  reboot_hook
  printf 'linux 6.2-1\nlinux-headers 6.2-1\nmesa 24.1-1\nvgshell-git 0.1.0.r1-1\n' >"$fix/installed-after"
  pipeline update.sh
  assert "an upgraded kernel the hook names asks to reboot, naming it" has_call "gum confirm --affirmative=Restart --negative=Later --default=false -- The change to linux works only after a restart. Restart now?"
  assert "the installed packages are read before the first package step" before "pacman -Q" "vgshell pkg run upgrade --manager pacman"
  assert "the installed packages are read again after the last" before "vgshell pkg run upgrade --manager aur" "pacman -Q"
  assert "the hook is read under pacman's RootDir" has_call "pacman-conf RootDir"
  assert "a reboot asked after an upgraded kernel reboots on a yes, then rechecks at exit" seq_tail_is "vgshell power reboot" "vgshell ipc call vgs.updates invoke check run"
  reset_fix
  reboot_hook
  printf 'linux 6.1-1\nmesa 24.1-1\nvgshell-git 0.1.0.r1-1\nfirefox 130-1\n' >"$fix/installed"
  printf 'linux 6.1-1\nmesa 24.1-1\nvgshell-git 0.1.0.r1-1\nfirefox 131-1\nfoo 1-1\n' >"$fix/installed-after"
  pipeline update.sh
  assert "nothing the hook names upgraded asks no reboot" no_call "gum confirm --affirmative=Restart"
  # A new package the hook names is no upgrade, which its trigger lists.
  reset_fix
  reboot_hook
  printf 'linux 6.1-1\nlinux-lts 6.6-1\nmesa 24.1-1\nvgshell-git 0.1.0.r1-1\n' >"$fix/installed-after"
  pipeline update.sh
  assert "a new kernel package asks no reboot" no_call "gum confirm --affirmative=Restart"
  # A file system tool needs a reboot only while its file system is mounted.
  reset_fix
  reboot_hook
  printf 'linux 6.1-1\nmesa 24.1-1\nvgshell-git 0.1.0.r1-1\nbtrfs-progs 6.10-1\n' >"$fix/installed"
  printf 'linux 6.1-1\nmesa 24.1-1\nvgshell-git 0.1.0.r1-1\nbtrfs-progs 6.11-1\n' >"$fix/installed-after"
  printf 'ext4\ntmpfs\n' >"$fix/fstypes"
  pipeline update.sh
  assert "btrfs-progs with no btrfs mounted asks no reboot" no_call "gum confirm --affirmative=Restart"
  printf 'btrfs\ntmpfs\n' >"$fix/fstypes"
  rm -f -- "${fix:?}/installed-asked"
  pipeline update.sh
  assert "btrfs-progs with btrfs mounted asks to reboot" has_call "gum confirm --affirmative=Restart --negative=Later --default=false -- The change to btrfs-progs works only after a restart. Restart now?"
  # Without the hook no package needs a reboot.
  reset_fix
  printf 'linux 6.2-1\nmesa 24.1-1\nvgshell-git 0.1.0.r1-1\n' >"$fix/installed-after"
  pipeline update.sh
  assert "an upgraded kernel without the hook asks no reboot" no_call "gum confirm --affirmative=Restart"
  assert "a run without the hook ends successfully" test "$status" == 0
  # A hook bin/facts cannot read is logged, and the run still ends.
  reset_fix
  reboot_hook
  chmod 000 "$fix/root/usr/share/libalpm/hooks/cachyos-reboot-required.hook"
  printf 'linux 6.2-1\nmesa 24.1-1\nvgshell-git 0.1.0.r1-1\n' >"$fix/installed-after"
  pipeline update.sh
  assert "an unreadable hook is logged" diag_has "updates: reboot-packages=failed exit=1"
  assert "an unreadable hook leaves the run successful" test "$status" == 0
  assert "an unreadable hook asks no reboot" no_call "gum confirm --affirmative=Restart"
  assert "an unreadable facts judgement warns once and adds one result" test "$(grep -cF "VGS could not check whether a restart is needed." "$tmp/out")" == 2
  assert "an unreadable facts judgement stands in the result list" result_has "VGS could not check whether a restart is needed."
  assert "an unreadable facts judgement exposes no raw key" out_lacks "updates-facts: refused:"
}
row_orphans() {
  reset_fix
  printf 'foo\nbar\n' >"$fix/orphans"
  local answer
  for answer in yes no interrupt; do
    rm -f -- "$fix/decline-remove" "$fix/interrupt-remove"
    case "$answer" in
      no) touch "$fix/decline-remove" ;;
      interrupt) touch "$fix/interrupt-remove" ;;
    esac
    pipeline update.sh
    assert "$answer reaches removal through the package table" has_call "vgshell pkg run remove --manager pacman foo bar"
    assert "$answer removes within the first password session" python3 - "$tmp/seq" <<'PY'
import pathlib
import sys
calls = pathlib.Path(sys.argv[1]).read_text().splitlines()
system = calls.index("vgshell pkg run upgrade --manager pacman")
removal = calls.index("vgshell pkg run remove --manager pacman foo bar")
assert system < removal < calls.index("sudo -k", system), calls
assert calls.count("sudo /usr/bin/true") == 1, calls
PY
    assert "$answer asks no VGS removal question" no_call "gum confirm .*Remove"
    if [[ $answer == interrupt ]]; then
      assert "an interrupted removal ends the run with 130" test "$status" == 130
      assert "an interrupted removal starts no later plugin or AUR step" no_call "vgshell plugin update"
      assert "an interrupted removal starts no AUR step" no_call "vgshell pkg run upgrade --manager aur"
    else
      assert "$answer asks only pacman's removal question once" test "$(grep -cF ':: Do you want to remove these packages? [Y/n]' "$tmp/out")" == 1
      assert "$answer leaves the run successful" test "$status" == 0
      if [[ $answer == no ]]; then
        assert "a pacman no is declined, not a failed part" result_has "Unused packages skipped. You declined it."
      else
        assert "a pacman yes records removal, not installation" result_has "Unused packages removed."
      fi
    fi
  done
  rm -f -- "$fix/interrupt-remove"
  touch "$fix/fail-orphan-info"
  pipeline update.sh
  assert "an unreadable orphan list is a skipped part" result_has "Unused packages skipped. VGS could not check which packages are unused. Update again later."
  assert "an unreadable orphan list leaves the run successful" test "$status" == 0
  assert "the run's check follows an unreadable orphan list" before "vgshell pkg orphan-info foo bar" "vgshell ipc call vgs.updates invoke check run"
  assert "an unreadable build-tool read starts no removal" no_call "vgshell pkg run remove"
  assert "an unreadable build-tool read leaves the AUR step running" has_call "vgshell pkg run upgrade --manager aur"
  assert "an unreadable build-tool read finishes the outcome" "$node_bin" - "$outcome" <<'JS'
require("node:assert/strict").equal(JSON.parse(require("node:fs").readFileSync(process.argv[2], "utf8")).ended, "finished");
JS
  # The parts outside the sources: a failed removal and restart fail, and
  # an unreadable plugin list is skipped.
  rm -f -- "${fix:?}/fail-orphan-info" "${fix:?}/plugins.json"
  touch "$fix/fail-remove" "$fix/owner" "$fix/owner-changes" "$fix/running" "$fix/fail-restart"
  pipeline update.sh
  assert "an unreadable plugin list is a skipped part" result_has "Plugins skipped. VGS could not check them for updates. Update again later."
  assert "an unreadable plugin list shows as unchecked in the plan box" out_has "Plugins: could not check for updates"
  assert "a failed orphan removal is a failed part with its cause" result_has "Unused packages failed. Another package manager is running, or one that stopped left its lock behind."
  assert "a failed shell restart is a failed part" result_has "VGS could not restart. Restart the computer when you are ready."
  assert "failed removal and restart end the run with 1" test "$status" == 1
  reset_fix
  printf 'cli11\ncmake\nvulkan-headers\nttfx-codegen\nttfx-tests\nother\n' >"$fix/orphans"
  printf 'ttfx\n' >"$fix/foreign"
  printf 'Repository : aur\nName : ttfx\nDepends On : None\nMake Deps : ttfx-codegen>=1\nCheck Deps : ttfx-tests\n' >"$fix/aur-info"
  pipeline update-source.sh aur
  local name explanation
  while IFS='|' read -r name explanation; do
    assert "$name is kept with its declaration-backed explanation" out_has "$name ($explanation)"
  done <<'ROWS'
cli11|build tool for vgshell-quickshell
cmake|build tool for vgshell-quickshell
vulkan-headers|build tool for vgshell-quickshell
ttfx-codegen|build tool for ttfx
ttfx-tests|build tool for ttfx
ROWS
  assert "one line reports the kept build tools" out_has "Kept 5 build tool(s):"
  assert "complete metadata permits the unused label" out_has "other (unused dependency)"
  assert "declared make and check tools never reach removal" has_call "vgshell pkg run remove --manager pacman other"
  assert "an AUR-only run removes before the AUR build" before "vgshell pkg run remove --manager pacman other" "vgshell pkg run upgrade --manager aur"

  printf 'ttfx-codegen\nttfx-tests\n' >"$fix/orphans"
  pipeline update-source.sh aur
  assert "an all-tools list starts no removal" no_call "vgshell pkg run remove"

  printf 'ttfx-codegen\nttfx-tests\nother\n' >"$fix/orphans"
  printf 'error: connection failed\n' >"$fix/aur-info-error"
  printf '1\n' >"$fix/aur-info-status"
  pipeline update.sh
  assert "a failed helper query skips clean-up in the result list" result_has "Unused packages skipped. VGS could not check which packages are unused. Update again later."
  assert "a failed helper query records the whole-read cause" diag_has "updates: orphans=info-unread cause=query=paru cause=1"
  assert "a failed helper query starts no removal" no_call "vgshell pkg run remove"
  assert "a failed helper query leaves the run successful" test "$status" == 0
  assert "the run's check follows a failed helper query" before "vgshell pkg orphan-info ttfx-codegen ttfx-tests other" "vgshell ipc call vgs.updates invoke check run"

  # Home's paru 2.2.0 receipt: a missing foreign name exits 1 while the
  # other package's complete record remains on stdout (VGS-2373).
  printf 'ttfx-codegen\nttfx-tests\nother\n' >"$fix/orphans"
  printf 'ttfx\nunknown\n' >"$fix/foreign"
  printf "error: package 'unknown' was not found\n" >"$fix/aur-info-error"
  printf '1\n' >"$fix/aur-info-status"
  pipeline update-source.sh aur
  assert "a missing foreign package preserves the known make declaration" out_has "ttfx-codegen (build tool for ttfx)"
  assert "a missing foreign package preserves the known check declaration" out_has "ttfx-tests (build tool for ttfx)"
  assert "a partial read names its unread package" out_has "Build declarations could not be read for unknown."
  assert "a partial read makes no unused-dependency claim" out_lacks "unused dependency"
  assert "a partial read marks remaining build use unknown" out_has "other (build use unknown)"
  assert "a partial read removes only the remaining candidate" has_call "vgshell pkg run remove --manager pacman other"
  assert "foreign metadata uses one AUR-only collection query" test "$(grep -c -- ' -Si --aur -- ttfx unknown$' "$calls")" == 1
  cp -- "$fix/aur-info" "$fix/missing-foreign.stdout"
  cp -- "$fix/aur-info-error" "$fix/missing-foreign.stderr"
  cp -- "$fix/aur-info-status" "$fix/missing-foreign.exit"

  # These are variations of the same admission contract. Keep the raw
  # stdout/stderr/exit receipts beside each result for diagnosis.
  local fault exit_code diagnostic reply_status
  cp -- "$fix/aur-info" "$fix/aur-info-good"
  while IFS='|' read -r fault exit_code diagnostic; do
    cp -- "$fix/aur-info-good" "$fix/aur-info"
    if [[ $fault == unrelated-output ]]; then
      { printf 'unrelated output\n'; cat "$fix/aur-info-good"; } >"$fix/aur-info"
    fi
    printf '%s\n' "$exit_code" >"$fix/aur-info-status"
    printf '%s' "$diagnostic" >"$fix/aur-info-error"
    [[ -z $diagnostic ]] || printf '\n' >>"$fix/aur-info-error"
    cp -- "$fix/aur-info" "$fix/$fault.stdout"
    cp -- "$fix/aur-info-error" "$fix/$fault.stderr"
    cp -- "$fix/aur-info-status" "$fix/$fault.exit"
    reply_status=0
    "${base_env[@]}" PATH="$stubs:$tools" CALLS="$calls" FIX="$fix" "$tree/bin/vgshell" pkg orphan-info ttfx-codegen ttfx-tests \
      >"$fix/$fault.json" 2>"$fix/$fault.err" || reply_status=$?
    assert "$fault is reported without losing the orphan response" test "$reply_status" == 0
    assert "$fault grants no build declaration and names unread packages" "$node_bin" - "$fix/$fault.json" <<'JS'
const assert = require("node:assert/strict");
const info = JSON.parse(require("node:fs").readFileSync(process.argv[2], "utf8"));
assert.deepEqual(info.packages, [{ name: "ttfx-codegen", builds: [] }, { name: "ttfx-tests", builds: [] }]);
for (const name of ["ttfx", "unknown"])
  assert.ok(info.unavailable.some(note => note.startsWith(name + ":")), name);
JS
  done <<'ROWS'
unrelated-error|1|error: connection failed
unrequested-name|1|error: package 'unrequested' was not found
wrong-exit|2|error: package 'unknown' was not found
success-with-stderr|0|error: package 'unknown' was not found
empty-failure|1|
unrelated-output|0|
ROWS
  if [[ ${QUIET:-0} != 1 ]]; then
    "$node_bin" - "$fix" <<'JS'
const fs = require("node:fs"), dir = process.argv[2];
for (const file of fs.readdirSync(dir).filter(file => file.endsWith(".exit"))) {
  const prefix = dir + "/" + file.slice(0, -5);
  console.log("orphan-query-receipt: " + JSON.stringify({ case: file.slice(0, -5),
    status: Number(fs.readFileSync(prefix + ".exit", "utf8")),
    stdout: fs.readFileSync(prefix + ".stdout", "utf8"), stderr: fs.readFileSync(prefix + ".stderr", "utf8") }));
}
JS
  fi
}
row_yes() {
  reset_fix
  printf 'foo\n' >"$fix/orphans"
  pipeline update.sh -y
  assert "-y asks no start question" test "$(grep -c 'Start the update' "$tmp/seq")" == 0
  assert "-y reports that orphans stay" out_has "VGS kept the unused packages. You can remove them at the next system update."
  assert "-y starts no removal" no_call "vgshell pkg run remove"
  assert "-y still runs the system step" has_call "vgshell pkg run upgrade --manager pacman"
}
row_recheck_failure() {
  reset_fix
  touch "$fix/ipc-check-refuses"
  pipeline update-source.sh flatpak
  assert "a refused recheck leaves a successful run successful" test "$status" == 0
  assert "a refused recheck is kept in diagnostics" diag_has "updates: recheck=failed exit=8 reply=refused: ipc=check reason=test"
  assert "a refused recheck still reaches the final results" result_has "Flatpak installed."
}
# A package transaction replaces the command tree. The restarted core is
# ready before its Updates service, as ServiceGate permits. The first call
# observes the missing target; its completion releases the fixture's
# registration barrier, and the next call reaches the new service.
row_recheck_replaced_tree() {
  reset_fix
  settings "" false false
  self_json package '"vgshell-git"' rebuild
  touch "$fix/owner" "$fix/owner-changes" "$fix/running"
  ln -s -- "$repo/bin/vgshell" "$fix/real-ipc"
  printf '%s\n' "$$" >"$rt/vgshell.lock"
  local replacement="$tmp/tree-next" previous="$tmp/tree-previous"
  cp -R -- "$tree" "$replacement"
  {
    printf '#!%s\n' "$BASH"
    printf '[[ ! -e %q ]] || exit 0\n' "$fix/tree-replaced"
    printf 'mv -- %q %q\nmv -- %q %q\n' "$tree" "$previous" "$replacement" "$tree"
    printf ': >%q\n: >%q\n' "$fix/tree-replaced" "$fix/ipc-check-pending"
  } >"$fix/transaction"
  chmod +x "$fix/transaction"
  pipeline update.sh
  assert "the package transaction replaced the command tree" test -d "$previous"
  assert "the replacement run restarts the shell" has_call "vgshell restart"
  assert "the recheck reaches the replacement's Updates service" has_call "updates-target-reached"
  assert "a missing target during registration is not a failed recheck" test ! -s "$state/vgshell/updates/diagnostics.log"
  rm -rf -- "${tree:?}"
  mv -- "$previous" "$tree"
}

# The CLI distinguishes a missing service, an unavailable instance and a
# rejected request. Fake sleep advances only the startup wait, not a clock
# in the product; the persistent case must consume its existing ceiling.
row_recheck_cli() {
  local reply pending expected
  while IFS='|' read -r reply pending expected; do
    reset_fix
    ln -s -- "$repo/bin/vgshell" "$fix/real-ipc"
    printf '%s\n' "$$" >"$rt/vgshell.lock"
    touch "$fix/fast-sleep"
    [[ -z $reply ]] || printf '%s\n' "$reply" >"$fix/qs-reply"
    [[ $pending != persistent ]] || touch "$fix/ipc-check-pending" "$fix/ipc-persistent"
    pipeline update-source.sh flatpak
    assert "the recheck finishes its CLI response class" test "$status" == 0
    assert "the CLI class makes only its allowed calls" test "$(grep -c '^qs ipc ' "$calls")" == "$expected"
    assert "a refused CLI response retains a diagnostic" grep -q '^updates: recheck=failed exit=69 ' "$state/vgshell/updates/diagnostics.log"
  done <<'ROWS'
Function not found.||1
|persistent|301
ROWS
}
row_declined() {
  reset_fix
  echo 1 >"$fix/answer-start"
  pipeline update.sh
  assert "a declined start exits 0" test "$status" == 0
  assert "a declined start runs nothing" test "$(grep -c -e '^sudo' -e 'pkg run' "$tmp/seq")" == 0
}
row_busy() {
  reset_fix
  mkdir -p "$state/vgshell/updates"
  printf 'earlier run\n' >"$log"
  printf 'active run\n' >"$state/vgshell/updates/diagnostics.log"
  # This suite's own shell holds the lock, so closing its descriptor frees it.
  local held
  exec {held}>>"$rt/vgs-tui-updates.lock"
  flock -n "$held"
  pipeline update.sh
  exec {held}>&-
  assert "a second run is refused busy" test "$status" == 75
  assert "a busy run leaves the running run's log" test "$(cat "$log")" == "earlier run"
  assert "a busy run keeps the active diagnostics" diag_has "active run"
  assert "a busy run asks vgshell nothing" test ! -s "$tmp/seq"
}
# Allocation happens before the update owns the lock or replaces its log.
row_review_start_refused() {
  reset_fix
  mkdir -p "$state/vgshell/updates"
  printf 'previous update log\n' >"$fix/previous-log"
  printf '{"version":1,"ended":"failed","title":"Previous failure","text":"Previous outcome","remedy":"","endedAt":1234567}\n' >"$fix/previous-outcome"
  cp -- "$fix/previous-log" "$log"
  cp -- "$fix/previous-outcome" "$outcome"
  touch "$fix/refuse-review-run"
  local held
  exec {held}>>"$rt/vgs-tui-updates.lock"
  flock -n "$held"
  pipeline update.sh
  exec {held}>&-
  assert "a refused allocation exits before the held lock" test "$status" == 1
  assert "the allocation refusal shows only the start sentence" test "$(tr -d '\r' <"$tmp/out")" == "VGS could not start the update."
  assert "only the update's allocation is called" test "$(cat "$calls")" == "vgshell pkg review-run"
  assert "the allocation refusal writes its key to diagnostics" diag_has "updates: unworded source=review-run refusal=review=directory-unsafe"
  assert "the allocation refusal preserves the previous outcome" cmp -s -- "$fix/previous-outcome" "$outcome"
  assert "the allocation refusal preserves the previous log" cmp -s -- "$fix/previous-log" "$log"
}

# The ordinary table route lets paru ask for its own password. The distinct
# English sudo diagnostics map to one result, while a localized refusal
# keeps sudo's line. Each test leaves a VGS package eligible to rebuild.
row_aur_permissions() {
  local name raw sentence summary
  while IFS='|' read -r name raw; do
    reset_fix
    self_json package '"vgshell-git"' rebuild
    printf '%s\n' "$raw" >"$fix/aur-password-line"
    stub "$fix" transaction 'if [ "$1" = aur ]; then cat "$FIX/aur-password-line" >&2; exit 1; fi'
    pipeline update.sh
    summary=""
    if [[ $name == localized ]]; then
      sentence="$raw. Next: update again."
      summary="AUR packages failed. "
    else
      sentence="VGS could not get permission to install the AUR packages. Next: update again and enter your password."
      assert "$name keeps sudo's raw line out of the result" result_lacks "$raw"
      assert "$name shows the failure without a generic lead" result_lacks "AUR packages failed. $sentence"
    fi
    assert "$name reaches the ordinary AUR update" has_call "vgshell pkg run upgrade --manager aur"
    assert "$name ends the update with a failure" test "$status" == 1
    assert "$name shows the password failure and next step" result_has "$summary$sentence"
    assert "$name saves the same failure for the window" outcome_is failed "AUR packages failed" "$sentence" ""
    assert "$name reports the VGS rebuild as skipped" result_has "VGS package skipped. The AUR update failed."
    assert "$name starts no VGS rebuild" no_call "vgshell pkg run reinstall --manager aur vgshell-git"
  done <<'ROWS'
attempts|sudo: 3 incorrect password attempts
required|sudo: a password is required
localized|sudo: se necesita una contraseña
ROWS
}

# The package owner's typed refusal arrives before paru's closing error.
row_review_refused() {
  reset_fix
  local key="review=active-password-session"
  stub "$fix" transaction 'if [ "$1" = aur ]; then
    printf "vgshell: refused: review=active-password-session\nerror: file manager did not execute successfully\n" >&2
    exit 1
  fi'
  pipeline update.sh
  assert "a key-only review refusal fails the update" test "$status" == 1
  assert "a key-only review refusal shows the AUR review sentence" result_has "VGS could not start the AUR review."
  assert "the review result omits a generic failure sentence" result_lacks "AUR packages failed. VGS could not start the AUR review."
  assert "the review refusal stores one sentence for the window" outcome_is failed "AUR packages failed" "VGS could not start the AUR review." ""
  assert "the review refusal keeps its key out of the result" result_lacks "$key"
  assert "the review refusal keeps paru's wrapper error out of the result" result_lacks "file manager did not execute successfully"
  assert "the review refusal writes its key to diagnostics" diag_has "updates: unworded source=aur refusal=$key"
}

row_aur_command() {
  reset_fix
  settings "paru -Sua --devel" false
  pipeline update.sh
  assert "aurCommand replaces the table's AUR plan" test "$(grep -c 'plan upgrade aur' "$tmp/seq")" == 0
  assert "aurCommand runs after the session ends" before "vgshell theme update night" "paru -Sua --devel"
  # The owner's No to a custom command without a review is a decline.
  reset_fix
  settings "paru -Sua --devel" false
  touch "$fix/decline-consent"
  pipeline update.sh
  assert "a declined custom command runs no AUR command" no_call "paru -Sua --devel"
  assert "a declined custom command reads skipped" result_has "AUR skipped. You declined it."
}
# An AUR helper that caches a sudo credential and then fails still has it
# dropped, after it; with no line on stderr its cause is its status. One a
# Ctrl-C ends has it dropped as the run exits.
row_aur_failure() {
  reset_fix
  settings "paru -Sua --devel" false
  touch "$fix/fail-paru"
  pipeline update.sh
  assert "a failed AUR step ends the run with 1" test "$status" == 1
  assert "a failed AUR step with no stderr is listed with its status" result_has "AUR packages failed. exit 7."
  assert "the credential is dropped after the failed AUR step" before "paru -Sua --devel" "sudo -k"
  rm -f -- "${fix:?}/fail-paru"
  touch "$fix/interrupt-paru"
  pipeline update.sh
  assert "an interrupted AUR step ends the run with 130" test "$status" == 130
  assert "an interrupted AUR step drops the credential it cached" seq_tail_is "sudo -k" "vgshell ipc call vgs.updates invoke check run"
  # The package owner prints a review Skip's result line before paru's
  # second call, and its review outcome only from the final one
  # (bin/lib/pkg-review.js withReview). The skip stays a result line
  # whatever that call answers, and a failed call keeps its own cause. A
  # step the review skipped whole reads skipped, never installed.
  local ending
  for ending in failed installed whole; do
    reset_fix
    printf '%s\n' "$ending" >"$fix/review-ending"
    cat >"$fix/transaction" <<'SH'
#!/bin/sh
read -r ending <"$FIX/review-ending"
case "$1:$ending" in
  aur:failed|aur:installed)
    printf 'vgshell: package-result: bad skipped: the review flagged a planted download. dependent was skipped with it.\n' >&2
    [ "$ending" = installed ] || { printf 'error: failed to init transaction (unable to lock database)\n' >&2; exit 1; } ;;
  paru:whole) printf 'vgshell: package-review: vgshell-git skipped: the review flagged a planted download.\n' >&2 ;;
esac
SH
    chmod +x "$fix/transaction"
    if [[ $ending == whole ]]; then
      self_json package '"vgshell-git"' rebuild
      pipeline update-source.sh vgs
      assert "a VGS package the review skipped exits 0" test "$status" == 0
      assert "a VGS package the review skipped reads the review's result" result_has "vgshell-git skipped: the review flagged a planted download."
      assert "a VGS package the review skipped never reads installed" out_lacks "VGS package installed."
      continue
    fi
    pipeline update.sh
    assert "a review skip names its packages after a call that $ending" result_has "bad skipped: the review flagged a planted download. dependent was skipped with it."
    if [[ $ending == failed ]]; then
      assert "a failed call after a review skip keeps its own cause" result_has "AUR packages failed. Another package manager is running"
    else
      assert "a call after a review skip that succeeds reads installed" result_has "AUR installed."
    fi
    assert "the pipeline runs no run0 after a review skip" no_call run0
    assert "the pipeline runs no pkcheck after a review skip" no_call pkcheck
  done
}
# Paru's review refusal exits 1 at the question; yay's review refusal exits
# 1 after ErrUserAbort prints its cause. Neither may retry the declined
# engine as a dependency of a separate VGS rebuild, through either route.
row_aur_rebuild_stopped() {
  local route ending outcome expected rebuild cause aur_call recording
  while read -r route ending outcome expected rebuild cause; do
    reset_fix
    self_json package '"vgshell-git"' rebuild
    aur_call="vgshell pkg run upgrade --manager aur"
    if [[ $route == custom ]]; then settings "paru -Sua --devel" false; aur_call="paru -Sua --devel"; fi
    printf '%s\n' "$ending" >"$fix/review-ending"
    # Keep captured bytes, including reset controls and the colon-space,
    # not a reconstructed build error. Only the later queued-stage outcome
    # is supplied below, from Paru install.rs/exec.rs and sudo tgetpass.c.
    case "$ending" in
      recorded-2.1|sudo-eof|sudo-timeout|sudo-read) recording=paru-check-only.out ;;
      recorded-2.2) recording=paru-2.2-check-only.out ;;
      recorded-2.2-pass|recorded-2.2-cached-sudo) recording=paru-2.2-batch-install.out ;;
      recorded-2.2-cargo) recording=paru-2.2-check-only.out ;;
      recorded-2.2-source) recording=paru-2.2-source-missing.out ;;
      *) recording="" ;;
    esac
    [[ -z $recording ]] || cp -- "$repo/scripts/fixtures/pkg/check-failure/$recording" "$fix/build-recording"
    [[ $ending != recorded-2.2-cached-sudo ]] || cp -- "$repo/scripts/fixtures/pkg/check-failure/paru-check-pass.out" "$fix/cached-recording"
    cat >"$fix/transaction" <<'SH'
#!/bin/sh
case "$1" in
  aur|paru)
    read -r ending <"$FIX/review-ending"
    printf 'Aur (3) agent-browser-bin vgshell-quickshell vsys-git\n'
    case "$ending" in
      paru) printf ':: Proceed to review? [Y/n]: n\n' ;;
      yay) printf ':: Proceed with install? [Y/n] n\naborting due to user\n' ;;
      cancel) exit 130 ;;
      recorded-2.2-pass)
        # The package owner's retry question follows paru's summary; Stop
        # prints its key (bin/lib/pkg-retry.js afterFailure).
        cat "$FIX/build-recording"
        printf 'Package tests failed\nThe tests in vgs-fixture-check-only failed. This build was not installed.\nTry vgs-fixture-check-only again without tests?\nvgshell: build-failure=check-only answer=stop package=vgs-fixture-check-only\n' ;;
      recorded-2.2-cargo)
        # cargo test's own error line inside the failed check()'s output.
        awk '/==> ERROR:/ { print "error: test failed, to rerun pass `--lib`\r" } { print }' "$FIX/build-recording" ;;
      recorded-2.2-cached-sudo)
        # The recorded source-only return, for a third base, before the
        # batch install whose password request times out.
        awk '
          FNR == NR {
            if (/Making package:/) started=1
            if (started) {
              gsub(/vgs-fixture-check-pass/, "vgs-fixture-cached")
              cached=cached $0 "\n"
            }
            next
          }
          /loading packages/ { printf "%s", cached; installing=1; next }
          /error: packages failed to build:/ { print "sudo: timed out reading password\r"; print; next }
          !installing { print }
        ' "$FIX/cached-recording" "$FIX/build-recording" ;;
      recorded-*) cat "$FIX/build-recording" ;;
      sudo-*)
        sed '$d' "$FIX/build-recording"
        case "$ending" in
          sudo-eof) printf 'sudo: no password was provided\n' ;;
          sudo-timeout) printf 'sudo: timed out reading password\n' ;;
          sudo-read) printf 'sudo: unable to read password: Input/output error\n' ;;
        esac
        tail -n 1 "$FIX/build-recording"
        ;;
      *)
        package=ttfx
        case "$ending" in dependency) package=vgshell-quickshell ;; build-dependency) package=cmake ;; esac
        [ "$ending" != cleanup-no ] || printf ':: Remove make dependencies after install? [y/N] n\n'
        printf "==> Making package: %s 0.5.1-1 (Thu)\n==> Starting check()...\n==> ERROR: A failure occurred in check().\n    Aborting...\nerror: failed to build: %s-0.5.1-1\n" "$package" "$package"
        case "$ending" in
          install-no) printf ':: Proceed with installation? [Y/n] n\n' ;;
          conflict-no) printf ':: vgshell-quickshell-0.3.2-5 and quickshell-git-0.3.1-1 are in conflict. Remove quickshell-git? [y/N] n\nerror: failed to prepare transaction (conflicting dependencies)\n' ;;
          install-error) printf 'error: failed to commit transaction (conflicting files)\nErrors occurred, no packages were upgraded.\n' ;;
          dependency-error) printf 'error: failed to prepare transaction (could not satisfy dependencies)\n' ;;
          mixed) printf "error: failed to build: vgshell-quickshell-0.3.2-5\n" ;;
        esac
        builds="$package-0.5.1-1"
        [ "$ending" != mixed ] || builds="$builds  vgshell-quickshell-0.3.2-5"
        [ "$ending" = incomplete ] || printf "error: packages failed to build: %s\n" "$builds"
        case "$ending" in term) exit 143 ;; hup) exit 129 ;; esac ;;
    esac
    exit 1 ;;
esac
SH
    chmod +x "$fix/transaction"
    pipeline update.sh
    assert "$route $ending reports its original result" test "$status" == "$expected"
    if [[ $rebuild == yes ]]; then
      assert "$route $ending leaves VGS dependencies to the reviewed rebuild" has_call "vgshell pkg run reinstall --manager aur vgshell-git"
      if [[ $ending == recorded-2.2-source ]]; then
        # The sentence says what comes next, so no Next: repeats it.
        assert "$route $ending names the package whose source is gone" result_has "AUR packages failed. $cause"
        assert "$route $ending adds no second next step" result_lacks "the next update tries again. Next:"
      elif [[ $ending == recorded-2.2-pass ]]; then
        # Stop at the retry question: the next update offers it again.
        assert "$route $ending names the tests' failure and the retry as the next step" result_has "AUR packages failed. $cause Next: update again to retry it without tests."
      else
        assert "$route $ending reports package, cause and a pacman-valid next step" result_has "AUR packages failed. ${cause:-VGS could not build ttfx.} Next: wait for its maintainer to fix the package"
      fi
      assert "$route $ending never recommends self update" out_lacks "Next: vgshell self update"
    else
      assert "$route $ending does not re-offer the engine through VGS" no_call "vgshell pkg run reinstall --manager aur vgshell-git"
      if [[ $ending != cancel ]]; then
        assert "$route $ending records why the rebuild was skipped" diag_has "updates: skipped source=vgshell-git reason=aur-$outcome"
      fi
      if [[ -n $cause ]]; then
        assert "$route $ending retains the non-build cause before the aggregate" result_has "AUR packages failed. $cause"
      fi
      if [[ $ending == recorded-2.2-cached-sudo ]]; then
        assert "$route $ending does not blame the check-only base for the install failure" result_lacks "VGS could not build vgs-fixture-check-only."
        assert "$route $ending makes no installed claim after the password timeout" result_lacks "The other AUR packages installed."
      fi
    fi
    assert "$route $ending drops credentials after the AUR" before "$aur_call" "sudo -k"
  done <<'ROWS'
table paru declined 0 no
custom paru declined 0 no
table yay failed 1 no
custom yay failed 1 no
table cancel cancelled 130 no
custom cancel cancelled 130 no
table dependency failed 1 yes VGS could not build vgshell-quickshell.
custom dependency failed 1 yes VGS could not build vgshell-quickshell.
table build-dependency failed 1 yes VGS could not build cmake.
table mixed failed 1 yes VGS could not build ttfx vgshell-quickshell.
table recorded-2.1 failed 1 yes VGS could not build vgs-fixture-check-only.
table recorded-2.2 failed 1 yes VGS could not build vgs-fixture-check-only.
table recorded-2.2-pass failed 1 yes vgs-fixture-check-only failed its own tests. The other AUR packages installed.
table recorded-2.2-cached-sudo failed 1 no sudo: timed out reading password.
table recorded-2.2-cargo failed 1 yes VGS could not build vgs-fixture-check-only.
table recorded-2.2-source failed 1 yes vgs-fixture-source-missing failed: its source file could not be downloaded. Its maintainer must fix the package; the next update tries again.
custom unrelated failed 1 yes
table incomplete failed 1 no
table term failed 1 no
custom term failed 1 no
table hup failed 1 no
custom hup failed 1 no
table install-no failed 1 no
custom install-no failed 1 no
table conflict-no failed 1 no
custom conflict-no failed 1 no
table install-error failed 1 no error: failed to commit transaction (conflicting files).
custom install-error failed 1 no
table dependency-error failed 1 no error: failed to prepare transaction (could not satisfy dependencies).
custom dependency-error failed 1 no
table sudo-eof failed 1 no sudo: no password was provided.
custom sudo-timeout failed 1 no sudo: timed out reading password.
table sudo-read failed 1 no sudo: unable to read password: Input/output error.
table cleanup-no failed 1 yes
custom cleanup-no failed 1 yes
ROWS
}
row_build_progress() {
  reset_fix
  cat >"$fix/transaction" <<'SH'
#!/bin/sh
[ "$1" = aur ] || exit 0
t=""; for fd in 0 1 2; do [ -t "$fd" ] && t="$t$fd"; done
printf "%s\n" "$t" >"$FIX/terminals"
sed -n '/Starting build()/p' "$FIX/build-recording"
i=0
while [ "$i" -lt 600 ]; do printf 'compiler output %s\n' "$i"; i=$((i + 1)); done
printf 'Build question [Y/n]: '
read -r answer
if [ -e "$FIX/build-aborted" ]; then
  printf 'error: packages failed to build: ttfx-0.5.1-1\n'
  exit 4
fi
printf '==> Finished making: ttfx 0.5.1-1\n'
SH
  chmod +x "$fix/transaction"
  local ending answer_pid expected
  for ending in completed aborted; do
    expected=0
    if [[ $ending == aborted ]]; then
      touch "$fix/build-aborted"; expected=1
      cp -- "$repo/scripts/fixtures/pkg/check-failure/paru-2.2-check-only.out" "$fix/build-recording"
    else
      cp -- "$repo/scripts/fixtures/pkg/check-failure/paru-check-only.out" "$fix/build-recording"
    fi
    : >"$tmp/out"
    (
      local i=0
      while ((i < 200)) && ! grep -qF 'Build question [Y/n]:' "$tmp/out"; do sleep 0.05; i=$((i + 1)); done
      printf 'y\r' >&"$terminal_input"
    ) &
    answer_pid=$!
    pipeline update-source.sh aur
    wait "$answer_pid"
    assert "$ending build keeps its exit and an answerable prompt" test "$status" == "$expected"
    assert "$ending build retains stdin, stdout and stderr TTYs" test "$(cat "$fix/terminals")" == 012
    assert "$ending display names the retained full log" out_has "Building from source (build). Full log: $log"
    assert "$ending compiler output is not the display" out_lacks "compiler output"
    assert "$ending full log keeps every compiler line" test "$(grep -c '^compiler output ' "$log")" == 600
    assert "$ending full log keeps the last compiler line" grep -qF "compiler output 599" "$log"
    if [[ $ending == aborted ]]; then
      assert "the failed source restores its final result after the build stops" result_has "AUR packages failed."
    fi
  done
  assert "a lost display drains instead of breaking the recorder pipe" python3 - "$tree/bin/lib/tui.sh" "$BASH" <<'PY'
import os, subprocess, sys
master, slave = os.openpty()
os.close(master)
try:
    child = subprocess.Popen([sys.argv[2], "-c", 'source "$1"; _vgs_tui_build_display /fixture/full.log', "display", sys.argv[1]],
                             stdin=subprocess.PIPE, stdout=slave, stderr=subprocess.PIPE,
                             env={"PATH": "/usr/bin:/bin", "LC_ALL": "C"})
    _, error = child.communicate(b"==> Starting build()...\n" + b"compiler output\n" * 10000, timeout=10)
    assert child.returncode == 0, (child.returncode, error)
finally:
    os.close(slave)
PY
}
# packages.elevate names doas: sudo is installed but refuses, and the
# update runs through doas without a sudo session.
row_doas() {
  reset_fix
  echo doas >"$fix/elevator"
  touch "$fix/sudo-refuses"
  PIPE_PATH="$snapper_dir" pipeline update.sh
  assert "a doas update exits 0" test "$status" == 0
  assert "a doas update starts no sudo session" test "$(grep -c '^sudo /usr/bin/true' "$tmp/seq")" == 0
  assert "a doas update takes its snapshot through doas" has_call "doas snapper -c root create -c number -d VGS update"
  assert "a doas update plans the snapshot" out_has "Snapshot: made first, with snapper"
  assert "a doas update runs the system step" has_call "vgshell pkg run upgrade --manager pacman"
  # A refused sudo password skips what needs it; the rest runs.
  reset_fix
  touch "$fix/sudo-refuses"
  PIPE_PATH="$snapper_dir" pipeline update.sh
  assert "a refused password is the result's one line for the system" result_has "VGS could not get permission to change the system, so it skipped system packages and AUR packages. Next: update again and enter your password. VGS installed. Flatpak installed."
  assert "a refused password runs no system, AUR or snapshot step" test "$(grep -c -e 'pkg run upgrade --manager pacman' -e 'pkg run upgrade --manager aur' -e 'snapper -c' "$tmp/seq")" == 0
  assert "a refused password still runs Flatpak" has_call "vgshell pkg run upgrade --manager flatpak"
  assert "a permission refusal stores its own title and next step" outcome_is failed "System packages could not update" "VGS could not get permission to change the system, so it skipped system packages and AUR packages. Update again and enter your password." ""
}
# update-source.sh vgs on a vgshell-git behind: the rebuild replaces the
# package, so a snapshot comes first and the running shell restarts on the
# new version. The system upgrade precedes the rebuild.
row_vgs_only() {
  reset_fix
  self_json package '"vgshell-git"' rebuild
  check_json pacman 123 null
  touch "$fix/owner" "$fix/owner-changes" "$fix/running"
  PIPE_PATH="$snapper_dir" pipeline update-source.sh vgs
  assert "a VGS rebuild alone exits 0" test "$status" == 0
  assert "a VGS rebuild alone takes a snapshot before it" before "sudo snapper -c root create -c number -d VGS update" "vgshell pkg run reinstall --manager aur vgshell-git"
  assert "a VGS rebuild alone drops the credential after it" before "vgshell pkg run reinstall --manager aur vgshell-git" "sudo -k"
  assert "a VGS rebuild alone restarts the running shell" has_call "vgshell restart"
  assert "a VGS rebuild alone upgrades the system before the rebuild" before "vgshell pkg run upgrade --manager pacman" "vgshell pkg run reinstall --manager aur vgshell-git"
  assert "the VGS-only plan names the system upgrade" out_has "VGS: rebuild the VGS package after the system upgrade"
  assert "the VGS-only plan names no AUR upgrade" out_lacks "after AUR updates"
  # The terminal plan is the product's result before permission is asked.
  assert "the single VGS plan discloses the system count and partial-upgrade reason" "$node_bin" - "$tmp/out" <<'JS'
const assert=require("node:assert/strict"),fs=require("node:fs");
const text=fs.readFileSync(process.argv[2],"utf8").replace(/\x1b\[[0-?]*[ -/]*[@-~]/g,"").replace(/\s+/g," ");
assert.ok(text.includes("System: 123 updates. System packages come first, so that everything fits together."));
JS
}
# The new helper step runs through stand-ins only. A failed install skips
# the VGS rebuild with its cause, and the rest of the run goes on.
row_vgs_helper() {
  reset_fix
  self_json package '"vgshell-git"' install-helper
  printf '{"primary":{"id":"pacman","binary":"pacman"},"overlays":[],"sources":[]}\n' >"$fix/detect.json"
  pipeline update-source.sh vgs
  assert "helper success exits 0" test "$status" == 0
  assert "helper success upgrades the system before installing paru" before "vgshell pkg run upgrade --manager pacman" "vgshell pkg ensure-helper"
  assert "helper success installs paru before VGS" before "vgshell pkg ensure-helper" "vgshell pkg run reinstall --manager aur vgshell-git"
  touch "$fix/fail-pacman"
  pipeline update-source.sh vgs
  assert "a failed system upgrade installs no helper" no_call "vgshell pkg ensure-helper"
  assert "a failed system upgrade rebuilds no VGS package" no_call "vgshell pkg run reinstall --manager aur vgshell-git"
  assert "a failed system upgrade skips the VGS package with its cause" result_has "VGS package skipped. The system upgrade failed, and AUR packages build against it."
  rm -f -- "${fix:?}/fail-pacman"
  touch "$fix/fail-ensure-helper"
  pipeline update.sh
  assert "a failed helper install exits 1" test "$status" == 1
  assert "a failed helper install prevents the VGS rebuild" no_call "vgshell pkg run reinstall --manager aur vgshell-git"
  assert "a failed helper install skips the VGS package with its cause" result_has "VGS package skipped. Paru could not be installed."
  assert "the system step runs before a failed helper install" before "vgshell pkg run upgrade --manager pacman" "vgshell pkg ensure-helper"
  # The owner's Skip at paru's own review installs nothing and fails nothing.
  rm -f -- "${fix:?}/fail-ensure-helper"
  touch "$fix/skip-ensure-helper"
  pipeline update.sh
  assert "a paru skipped at its review prevents the VGS rebuild" no_call "vgshell pkg run reinstall --manager aur vgshell-git"
  assert "a paru skipped at its review reads the review's result" result_has "paru skipped: the review flagged a planted download."
  assert "a paru skipped at its review blocks the VGS package with its cause" result_has "VGS package skipped. You skipped paru at its review."
  assert "a paru skipped at its review is no failed part" out_lacks "Paru failed."
  reset_fix
  self_json package '"vgshell-git"' install-helper
  pipeline update-source.sh vgs
  assert "a helper found since status skips installation" no_call "vgshell pkg ensure-helper"
  assert "a helper found since status rebuilds VGS" has_call "vgshell pkg run reinstall --manager aur vgshell-git"
}
row_vgs_git() {
  reset_fix
  self_json package '"vgshell-git"' rebuild
  touch "$fix/owner" "$fix/owner-changes" "$fix/running"
  pipeline update.sh
  assert "a package tree runs no self update" test "$(grep -c 'self update' "$tmp/seq")" == 0
  assert "a behind vgshell-git is rebuilt after the AUR" before "vgshell pkg run upgrade --manager aur" "vgshell pkg run reinstall --manager aur vgshell-git"
  assert "the separate rebuild names the AUR only when it runs" out_has "VGS: rebuild the VGS package after AUR updates"
  assert "the credential is dropped after the rebuild" before "vgshell pkg run reinstall --manager aur vgshell-git" "sudo -k"
  assert "a replaced VGS package restarts the running shell" has_call "vgshell restart"
}
# Execute the status owner and its package checker over the same stub paru
# the AUR upgrade reaches. The public normalization/count is also production
# code. The controls below restore old decisions, not deleted calls. Each
# status the VGS row offers Update for is run alone first, as that Update
# runs it; devel_alone_builds keeps the last such run's build count.
row_vgs_parts() {
  reset_fix
  touch "$fix/check-run-arguments"
  printf '%s\n' '{"version":"0.1.0","method":"package","package":"vgshell-git","current":"1","latest":"1","behind":false,"step":"none","reason":null,"error":null,"parts":["vsys-git","other-part"]}' >"$fix/self.json"
  printf '%s\n' '[{"source":"aur","count":2,"packages":[{"name":"vsys-git","old":"1","new":"2"},{"name":"unrelated","old":"1","new":"2"}],"error":null}]' >"$fix/check-aur.json"
  pipeline update-source.sh vgs
  assert "VGS shows only its pending dependency" out_has "Packages VGS needs: vsys-git"
  assert "VGS updates the dependency through package review" has_call "vgshell pkg run reinstall --manager aur vsys-git"
  assert "VGS uses the system step first" before "vgshell pkg run upgrade --manager pacman" "vgshell pkg run reinstall --manager aur vsys-git"
  assert "VGS alone skips unrelated updates" no_call "vgshell pkg run upgrade --manager aur"
  pipeline update-source.sh aur
  assert "the package runner accepts all the AUR exclusions" test "$status" == 0
  assert "AUR alone leaves VGS and its dependencies out" has_call "vgshell pkg run upgrade --manager aur --ignore vgshell-git vsys-git other-part"
  pipeline update.sh
  assert "Update all includes the dependencies in the AUR step" has_call "vgshell pkg run upgrade --manager aur --ignore vgshell-git"
  assert "Update all builds each dependency once" no_call "vgshell pkg run reinstall --manager aur"
}
row_vgs_devel() {
  local pending aur expected count fact error source_status="${SELF_JUDGE:-$tree/bin/lib/self.js}"
  while IFS='|' read -r pending aur expected count fact; do
    reset_fix
    settings "$aur" false
    if [[ $aur == "yay -Sua" ]]; then
      printf '[options]\n' >"$fix/selected.conf"
      stub "$stubs" yay 'if [ "$1" = --show ] && [ "$2" = --currentconfig ]; then
        printf "{\"pacmanconf\":\"%s/selected.conf\"}\n" "$FIX"
      fi'
    fi
    touch "$fix/devel-status" "$fix/owner" "$fix/owner-changes" "$fix/running"
    : >"$fix/devel-pending"
    if [[ $pending == tracked ]]; then printf 'vgshell-git 0.1.0.r1.gabc1234-1 -> latest-commit\n' >"$fix/devel-pending"; fi
    if [[ $pending == single || $pending == multiline ]]; then
      # paru v2.2.0 devel.rs::ls_remote emits one timeout per repository.
      printf 'error: timed out looking for devel update: https://example.org/a.git\n' >"$fix/devel-error"
      if [[ $pending == multiline ]]; then printf 'error: timed out looking for devel update: https://example.org/b.git\n' >>"$fix/devel-error"; fi
    elif [[ $pending == rpc ]]; then
      printf 'error: request failed\nconnection refused\n' >"$fix/devel-error"
    fi
    "${base_env[@]}" PATH="$stubs:$tools" CALLS="$calls" FIX="$fix" "$node_bin" "$tree/bin/vgshell-pkg" check --json --source aur >"$fix/check-aur.json"
    error=-
    if [[ $fact == error ]]; then error=compare=failed; fi
    "${base_env[@]}" PATH="$stubs:$tools" CALLS="$calls" FIX="$fix" "$node_bin" "$source_status" report json \
      0.1.0 package vgshell-git 0.1.0.r1.gabc1234 pacman bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb "${fact:-true}" paru "$error" >"$fix/self.json"
    assert "$pending aur=${aur:-automatic} keeps the status/count contract" "${base_env[@]}" "$node_bin" - "$tree/bin/lib/qml-library.js" "${PLUGIN:-$plugin}/UpdatesLogic.js" "$tree/shell/Commons/PageReference.js" "$fix" "$count" "$expected" "$aur" <<'JS'
const fs = require("node:fs"), assert = require("node:assert/strict");
const [loader, source, page, fix, count, expected, aur] = process.argv.slice(2);
const { load } = require(loader);
const logic = load(source, { "qs.Commons 1.0": { PageReference: load(page) } });
const probe = name => ({status: 0, stdout: fs.readFileSync(fix + "/" + name, "utf8"), stderr: ""});
const sources = logic.normalizePkg(probe("check-aur.json"));
sources.push(logic.normalizeSelf(probe("self.json"), 0, sources));
const snapshot = {checkedAt: 0, sources, error: null};
assert.equal(logic.pendingCount(snapshot), Number(count));
const values = logic.publishValues(snapshot, false, 0, 1, null, aur);
assert.equal(values.pending, Number(count));
const status = JSON.parse(probe("self.json").stdout);
// The VGS row offers its own Update for every status that names a step.
assert.equal(logic.windowRows(values).find(row => row.source === "vgs").updatable, expected !== "unknown" && expected !== "current");
if (expected === "unknown") {
    assert.equal(status.behind, null);
    assert.equal(status.step, null);
    assert.equal(status.latest, null);
    if (snapshot.sources[0].error !== null) {
        assert.equal(status.error, "aur-check=exit=1 stderr=error: request failed\\u000aconnection refused");
    } else if (fs.existsSync(fix + "/devel-error")) {
        const unchecked = fs.readFileSync(fix + "/devel-error", "utf8").trim().split("\n").length;
        assert.equal(status.error, "aur-check=unchecked=" + unchecked);
    } else {
        assert.equal(status.error, "compare=failed");
        assert.equal(snapshot.sources.find(row => row.source === "aur").packages.some(pkg => pkg.name === "vgshell-git"), true);
    }
    assert.equal(snapshot.sources.find(row => row.source === "vgs").count, null);
} else if (expected === "current") {
    assert.equal(status.behind, false);
    assert.equal(status.step, "none");
    assert.equal(status.error, null);
    assert.equal(snapshot.sources.find(row => row.source === "aur").packages.some(pkg => pkg.name === "vgshell-git"), false);
} else {
    assert.equal(status.step, expected === "aur" ? "aur-upgrade" : "rebuild");
    assert.equal(status.error, null);
}
JS
    if [[ $expected != unknown && $expected != current ]]; then
      pipeline update-source.sh vgs
      devel_alone_builds="$(grep -c '^build vgshell-git$' "$calls" || :)"
      assert "$pending aur=${aur:-automatic} Update of VGS alone exits 0" test "$status" == 0
      assert "$pending aur=${aur:-automatic} Update of VGS alone builds VGS once" test "$devel_alone_builds" == 1
      assert "$pending aur=${aur:-automatic} Update of VGS alone runs the VGS rebuild" has_call "vgshell pkg run reinstall --manager aur vgshell-git"
      assert "$pending aur=${aur:-automatic} Update of VGS alone runs no AUR upgrade" no_call "vgshell pkg run upgrade --manager aur"
      rm -f -- "${fix:?}/owner-asked"
    fi
    PIPE_COLUMNS=200 pipeline update.sh
    assert "$pending aur=${aur:-automatic} exits 0" test "$status" == 0
    local builds=0
    if [[ $expected != current ]]; then builds=1; fi
    if [[ $expected == unknown && $pending != tracked ]]; then builds=0; fi
    if [[ $expected == current && $aur == "paru -Sua --devel" ]]; then builds=1; fi
    assert "$pending aur=${aur:-automatic} builds VGS $builds times" test "$(grep -c '^build vgshell-git$' "$calls" || :)" == "$builds"
    if [[ $expected == current ]]; then
      assert "a current VGS has no separate rebuild" no_call "vgshell pkg run reinstall --manager aur"
      if [[ $aur == "paru -Sua --devel" ]]; then
        assert "a non-table custom upgrade keeps its argv" has_call "paru -Sua --devel"
        assert "a non-table custom upgrade gets no added ignore" no_call "paru -Sua --devel --ignore"
      else
        assert "a current judge passes its exclusion to the package runner" has_call "vgshell pkg run upgrade --manager aur --ignore vgshell-git"
        assert "the AUR step forwards the exclusion" has_call "paru -Sua --ignore vgshell-git"
      fi
    elif [[ $expected == aur ]]; then
      assert "tracked devel update has no separate rebuild" no_call "vgshell pkg run reinstall --manager aur"
      assert "the tracked build plan gives the actual build version" out_has "VGS: the AUR updates install the new VGS package (0.1.0.r738.gbbbbbbb)."
      assert "the tracked build plan explains paru's version" out_has "paru may show an older number."
    elif [[ $expected == unknown ]]; then
      assert "$pending advisory failure skips the VGS rebuild" no_call "vgshell pkg run reinstall --manager aur"
      assert "$pending advisory failure is a skipped part without a protocol failure" result_has "VGS skipped. VGS could not check it for updates. Update again later."
      assert "$pending advisory failure retains its cause" diag_has "VGS: $(node -e 'console.log(JSON.parse(require("node:fs").readFileSync(process.argv[1])).error)' "$fix/self.json")"
      assert "$pending advisory failure still updates unrelated sources" has_call "vgshell pkg run upgrade --manager flatpak"
      assert "$pending advisory failure still updates plugins" has_call "vgshell plugin update acme.one"
    else
      assert "$pending aur=${aur:-automatic} retains the separate rebuild" has_call "vgshell pkg run reinstall --manager aur vgshell-git"
      if [[ $aur == "yay -Sua" ]]; then assert "configured yay retains its original argv" has_call "yay -Sua"; fi
    fi
    if [[ $expected != current ]]; then assert "$pending devel update restarts replaced VGS" has_call "vgshell restart"; fi
    if [[ $expected == aur ]]; then
      touch "$fix/fail-build-version"
      PIPE_COLUMNS=200 pipeline update.sh
      assert "an unread build version is disclosed in the plan" out_has "The build version could not be checked."
      assert "the build version probe does not prevent the AUR upgrade" has_call "vgshell pkg run upgrade --manager aur"
    fi
    if [[ $pending == tracked && ( $expected == current || $expected == unknown ) ]]; then
      pipeline update-source.sh aur
      assert "AUR alone reads the VGS judge" has_call "vgshell self status --json"
      assert "AUR alone runs no separate VGS rebuild" no_call "vgshell pkg run reinstall --manager aur"
      assert "AUR alone builds VGS $builds times" test "$(grep -c '^build vgshell-git$' "$calls" || :)" == "$builds"
      if [[ $expected == current && $aur != "paru -Sua --devel" ]]; then
        assert "AUR alone excludes a current VGS through the package runner" has_call "vgshell pkg run upgrade --manager aur --ignore vgshell-git"
      elif [[ $expected == unknown ]]; then
        assert "an unread judge adds no exclusion" no_call "vgshell pkg run upgrade --manager aur --ignore"
        assert "AUR alone adds no VGS result" result_lacks "VGS skipped."
      fi
    fi
    rm -f -- "${stubs:?}/yay"
  done <<'ROWS'
none||rebuild|1
tracked|paru -Sua|aur|1
tracked|yay -Sua|rebuild|2
single||unknown|0
multiline||unknown|0
rpc||unknown|0
tracked||current|0|false
tracked|paru -Sua|current|0|false
tracked|paru -Sua --devel|current|0|false
tracked||unknown|1|error
tracked||aur|1
ROWS
}
# The step the status names is what runs. A step of none, whatever its
# reason, and a status that could not check run no self update and no
# rebuild, though the AUR helper or an aurCommand is here. The plan box
# names what updates VGS: with no AUR helper, the aurCommand words update
# the release `vgshell` package and cannot rebuild `vgshell-git`. HELPER
# empty drops paru from `pkg detect`.
row_vgs_step() {
  local method package reason helper aur plan name
  while IFS='|' read -r method package reason helper aur plan; do
    reset_fix
    self_json "$method" "$package" none "$reason"
    [[ -n $helper ]] || printf '{"primary":{"id":"pacman","binary":"pacman"},"overlays":[],"sources":[]}\n' >"$fix/detect.json"
    settings "$aur" false
    name="step none ${reason:-current} on $method $package, helper ${helper:-none}, aurCommand ${aur:-none},"
    PIPE_COLUMNS=200 pipeline update-source.sh vgs
    assert "$name exits 0" test "$status" == 0
    assert "$name runs no self update" no_call "vgshell self update"
    assert "$name rebuilds nothing" no_call "vgshell pkg run reinstall --manager aur"
    assert "$name plans its reason" out_has "$plan"
  done <<'ROWS'
package|"vgshell-git"||paru||VGS: current
package|"vgshell"|no-aur-helper|||VGS: a new version is out, but this computer has no paru or yay to install it
package|"vgshell"|no-aur-helper||pikaur -Sua|VGS: your package manager updates it
package|"vgshell"|package-manager|paru||VGS: your package manager updates it
nix|null|nix|paru||VGS: your flake updates it
checkout|null||paru||VGS: current
ROWS
  reset_fix
  printf '{"version":"0.1.0","method":"package","package":"vgshell-git","current":"0.1.0.r1.gabc1234","latest":null,"behind":null,"step":null,"reason":null,"error":"compare=http status=404 url=x"}\n' >"$fix/self.json"
  pipeline update-source.sh vgs
  assert "a status that could not check exits 0" test "$status" == 0
  assert "a status that could not check rebuilds nothing" no_call "vgshell pkg run reinstall --manager aur"
  assert "a status that could not check keeps its error in the developer log" diag_has "VGS: compare=http status=404 url=x"
  reset_fix
  touch "$fix/fail-self-status"
  pipeline update.sh
  assert "an unreadable VGS status is a skipped part" result_has "VGS skipped. VGS could not check it for updates. Update again later. System installed."
  assert "an unreadable VGS status runs no VGS step" no_call "vgshell self update"
  assert "an unreadable VGS status leaves the run successful" test "$status" == 0
}
row_source() {
  reset_fix
  pipeline update-source.sh flatpak
  assert "one source runs its step alone" seq_is \
    "vgshell plugin settings vgs.updates" "vgshell pkg detect --json" "vgshell pkg plan upgrade flatpak" \
    "gum confirm -- Start the update?" "vgshell pkg run upgrade --manager flatpak" "vgshell ipc call vgs.updates invoke check run"
  pipeline update-source.sh aur
  assert "the AUR alone upgrades the system before the AUR" before "vgshell pkg run upgrade --manager pacman" "vgshell pkg run upgrade --manager aur"
  assert "the AUR alone drops the credential after it" before "vgshell pkg run upgrade --manager aur" "sudo -k"
  pipeline update-source.sh nope
  assert "an unknown source is refused" test "$status:$(head -n 1 "$tmp/out" | tr -d '\r')" == "2:This update request is invalid. Open Updates and try again."
  assert "an unknown source starts no update or authorization" seq_is \
    "vgshell plugin settings vgs.updates" "vgshell pkg detect --json"
  assert "an unknown source keeps its diagnostic in the developer log" grep -qxF \
    "updates: refused: source=nope reason=unknown" "$state/vgshell/updates/diagnostics.log"
  pipeline update-source.sh
  assert "a missing source is refused" test "$status" == 2
  assert "a missing source keeps its diagnostic in the developer log" diag_has "updates: refused: source=missing"
}
# A verified-file update the check shows runs in Update all and alone.
row_verified_file() {
  reset_fix
  printf '{"primary":{"id":"pacman","binary":"pacman"},"overlays":[{"id":"verified-file","binary":"pacman"}],"sources":[]}\n' >"$fix/detect.json"
  pipeline update.sh -y
  assert "Update all runs the verified-file upgrade" has_call "vgshell pkg run upgrade --manager verified-file"
  pipeline update-source.sh verified-file
  assert "the verified-file source exits 0" test "$status" == 0
  assert "the system upgrade precedes the verified-file upgrade" before "vgshell pkg run upgrade --manager pacman" "vgshell pkg run upgrade --manager verified-file"
  touch "$fix/unused-file-source"
  pipeline update.sh -y
  assert "Update all leaves out a verified-file source with nothing installed" no_call "vgshell pkg plan upgrade verified-file"
  assert "and runs no verified-file upgrade" no_call "vgshell pkg run upgrade --manager verified-file"
}
# A release-file update the check shows runs in Update all and alone, as a
# verified file's does, and Update all leaves it out while none of its
# packages is installed.
row_release_file() {
  reset_fix
  printf '{"primary":{"id":"apt","binary":"apt-get"},"overlays":[{"id":"deb-file","binary":"apt-get"}],"sources":[]}\n' >"$fix/detect.json"
  pipeline update.sh -y
  assert "Update all runs the deb-file upgrade" has_call "vgshell pkg run upgrade --manager deb-file"
  pipeline update-source.sh deb-file
  assert "the deb-file source exits 0" test "$status" == 0
  assert "the system upgrade precedes the deb-file upgrade" before "vgshell pkg run upgrade --manager apt" "vgshell pkg run upgrade --manager deb-file"
  printf '{"primary":{"id":"dnf","binary":"dnf5"},"overlays":[{"id":"rpm-file","binary":"dnf5"}],"sources":[]}\n' >"$fix/detect.json"
  PIPE_PATH="$snapper_dir" pipeline update-source.sh rpm-file
  assert "the rpm-file source exits 0" test "$status" == 0
  assert "the system upgrade precedes the rpm-file upgrade" before "vgshell pkg run upgrade --manager dnf" "vgshell pkg run upgrade --manager rpm-file"
  assert "it replaces packages, so a snapshot comes first" before "sudo snapper -c root create -c number -d VGS update" "vgshell pkg run upgrade --manager rpm-file"
  printf '{"primary":{"id":"apt","binary":"apt-get"},"overlays":[{"id":"deb-file","binary":"apt-get"}],"sources":[]}\n' >"$fix/detect.json"
  touch "$fix/unused-file-source"
  pipeline update.sh -y
  assert "Update all leaves out a release-file source with nothing installed" no_call "vgshell pkg plan upgrade deb-file"
  assert "and runs no deb-file upgrade" no_call "vgshell pkg run upgrade --manager deb-file"
}
# log_tui KEYS [ARG...]: tui/log.sh as `pipeline` runs a script, on a
# pseudo-terminal whose input stays open. With KEYS `yes` a key is typed
# every 0.2 s, since the closing prompt drops keys queued within 0.1 s of
# each other as terminal replies; with `no` none is, and a run still
# waiting after 2 s is ended by timeout, exiting 124.
log_tui() {
  local keys="$1" script_path="${PLUGIN:-$plugin}/tui/log.sh" filtered=0 ceiling=10
  shift
  [[ $keys == yes ]] || ceiling=2
  : >"$calls"
  set +e
  { if [[ $keys == yes ]]; then while printf x; do sleep 0.2; done; else sleep 3; fi; } |
    timeout "$ceiling" "${base_env[@]}" SHELL="$BASH" PATH="$stubs:$tools" VGS_TUI_LIB="$tree/bin/lib/tui.sh" VGS_PLUGIN_ID=vgs.updates VGS_PLUGIN_DIR="${PLUGIN:-$plugin}" \
      XDG_STATE_HOME="$state" XDG_RUNTIME_DIR="$rt" CALLS="$calls" FIX="$fix" \
      script -qec "$(printf '%q ' "$BASH" "$script_path" "$@")" /dev/null >"$tmp/out" 2>&1
  status=${PIPESTATUS[1]}
  set -e
  grep -v -e '^df ' -e '^gum style' -e '^pacman-conf --config ' -e '^yay --show ' -e '^vgshell pkg review'  -e '^$' -e $'^\e\\[22m' "$calls" |
    sed -E "s/ ${confirm_margins[*]}//" >"$tmp/seq" || filtered=$?
  [[ $filtered -le 1 ]] || { echo "test-updates-pipeline: calls=unreadable exit=$filtered" >&2; exit 1; }
}
# script(1) uses SHELL to interpret -c. Give it a different shell unless
# the launcher pins Bash; only the TUI fixture returns 42.
row_pty_shell() {
  local PLUGIN="$tmp/shell-probe" pipeline_status
  local -a base_env=("${base_env[@]}" "SHELL=$tmp/non-bash")
  mkdir -p "$PLUGIN/tui"
  printf '#!/bin/sh\nexit 43\n' >"$tmp/non-bash"
  chmod +x "$tmp/non-bash"
  printf 'exit 42\n' >"$PLUGIN/tui/log.sh"
  pipeline log.sh
  pipeline_status=$status
  log_tui yes
  assert "both PTY launchers run the TUI instead of the fixture shell" test "$pipeline_status:$status" = "42:42"
}
# The first line of the output, without the typed keys the terminal echoed
# before the script read any.
first_line() { head -n 1 "$tmp/out" | tr -d '\r' | sed -e 's/^x*//'; }
failed_prompt="The task failed. Press any key to close."
# tui/log.sh opens the log the pipeline wrote, at its end, and refuses
# before any run wrote one and without less. Its presentation is plain, so
# a refusal holds the window on the closing prompt until a key: with no key
# typed the run is still waiting at the ceiling.
row_log() {
  reset_fix
  log_tui yes
  assert "the log TUI before any run is refused" test "$status:$(first_line)" == "1:No update has run yet. There is no log to show."
  assert "the log TUI's refusal ends on the Failed prompt" out_has "$failed_prompt"
  assert "the log TUI before any run opens no pager" test ! -s "$tmp/seq"
  log_tui no
  assert "the log TUI holds its refusal until a key" test "$status:$(first_line)" == "124:No update has run yet. There is no log to show."
  assert "the held refusal shows the Failed prompt" out_has "$failed_prompt"
  pipeline update.sh
  mv -- "$stubs/less" "$tmp/less.off"
  log_tui no
  mv -- "$tmp/less.off" "$stubs/less"
  assert "the log TUI without less holds its refusal until a key" test "$status:$(first_line)" == "124:To read the log here, install the program less."
  assert "the held pager refusal shows the Failed prompt" out_has "$failed_prompt"
  log_tui yes
  assert "the log TUI opens the log the pipeline wrote, at its end" seq_is "less -R +G -- $log"
  assert "the log TUI exits with the pager's status" test "$status" == 0
  assert "the log TUI leaves the window to the pager with no prompt" out_lacks "Press any key"
  log_tui yes extra
  assert "the log TUI refuses an argument" test "$status:$(first_line)" == "2:This update request is invalid. Open Updates and try again."
  local auto="$state/vgshell/updates/auto"
  mkdir -p -- "$auto/7-1"
  printf 'Auto update\n' >"$auto/7-1/update.log"
  printf '%s\n' '{"run":"7-1","endedAt":1000,"status":"finished","cause":"","incomplete":false,"log":"7-1/update.log","packages":[{"name":"foreign","source":"aur","pending":true,"result":"unchanged","reason":"aur","cause":"Use Update all to review and install this AUR package."}],"unchanged":1}' >"$auto/outcome.json"
  log_tui yes auto 7-1
  assert "See log opens the bound Auto update log after an attended run" seq_is "less -R +G -- $auto/7-1/update.log"
  log_tui yes auto ../other
  assert "See log rejects an argument outside the run id" test "$status" == 2
  log_tui yes auto 7-2
  assert "a missing log never opens another run's log" test ! -s "$tmp/seq"
  assert "the outcome reader keeps its log and reports a partial result after interruption" "${base_env[@]}" "$node_bin" - "${PLUGIN:-$plugin}/bin/facts" "$tree/bin/lib/qml-library.js" "$auto" <<'JS'
const [facts, loader, dir] = process.argv.slice(2);
const assert = require("node:assert/strict");
const read = (run) => JSON.parse(require("node:child_process").execFileSync(process.execPath, [facts, loader, "auto-outcome", dir, run, ""], { encoding: "utf8" }));
const finished = read("7-1");
assert.deepEqual([finished.status, finished.logRun, finished.unchanged], ["finished", "7-1", 1]);
assert.deepEqual(finished.packages.map(row => row.name), ["foreign"]);
assert.deepEqual([read("7-2").status, read("7-2").logRun], ["incomplete", null]);
require("node:fs").writeFileSync(dir + "/outcome.json", "{");
assert.deepEqual([read("7-1").status, read("7-1").logRun], ["incomplete", "7-1"]);
JS
}

# Read the pipeline's argv at the package-owner boundary, without config
# filters. Helper configuration resolution belongs to the package owner's
# existing rows; Updates must inject none except a table custom command's
# own explicit path, which customMode strips while recognizing its words.
row_helper_configs() {
  local mode
  for mode in automatic custom-table custom-words rebuild; do
    reset_fix
    # Inspect the run while its package step is active, before cleanup can
    # hide a generated hook folder or configuration.
    cat >"$fix/transaction" <<'SH'
#!/bin/sh
run="$(cat "$FIX/current-run")" || exit 1
[ ! -e "$run/hooks" ] || exit 17
for file in "$run"/*.conf; do [ ! -e "$file" ] || exit 18; done
SH
    chmod +x "$fix/transaction"
    case "$mode" in
      custom-table) settings "paru -Sua --config=$fix/explicit.conf" false ;;
      custom-words) settings "paru -Sua --devel --config=$fix/explicit.conf" false ;;
      rebuild) self_json package '"vgshell-git"' rebuild ;;
    esac
    pipeline update.sh
    assert "$mode finishes with no run-owned hook directory or config" test "$status" == 0
    assert "$mode leaves the system configuration to pacman" has_call "vgshell pkg run upgrade --manager pacman"
    case "$mode" in
      custom-table)
        assert "table custom words keep their explicit config in the reviewed run" has_call "vgshell pkg run upgrade --manager aur --config $fix/explicit.conf" ;;
      custom-words)
        assert "non-table custom words run with their own config unchanged" has_call "paru -Sua --devel --config=$fix/explicit.conf" ;;
      *)
        assert "$mode leaves AUR configuration to the helper" has_call "vgshell pkg run upgrade --manager aur"
        if [[ $mode == rebuild ]]; then
          assert "the VGS rebuild keeps the helper's own configuration" has_call "vgshell pkg run reinstall --manager aur vgshell-git"
        fi ;;
    esac
  done
}

# Two stand-ins record at once, as the sudo keepalive's `sleep` and `pacman -Q`
# do. The first runs under sh -x, whose PS4 runs hold before each command: hold
# stops it at its first command after it wrote to the calls file, if it has,
# and lets it go once the second has run to its end. A record made of separate
# appends is left split by the second's line; a whole line is already written.
row_record_whole() {
  local dir="$tmp/record-whole" polls=0
  rm -rf -- "$dir"
  mkdir -p "$dir/bin"
  stub "$dir/bin" pacman ''
  stub "$dir/bin" sleep ''
  cat >"$dir/hold" <<'SH'
#!/bin/sh
{ [ -s "$CALLS" ] && [ ! -e "$HOLD.held" ]; } || exit 0
: >"$HOLD.held"
read -r _ <"$HOLD.go"
SH
  chmod +x "$dir/hold"
  mkfifo "$dir/hold.go"
  : >"$dir/calls"
  CALLS="$dir/calls" HOLD="$dir/hold" PS4='$("$HOLD")' sh -x "$dir/bin/pacman" -Q 2>/dev/null &
  local first=$!
  while kill -0 "$first" 2>/dev/null && [[ ! -e $dir/hold.held ]] && ((polls < 500)); do sleep 0.01; polls=$((polls + 1)); done
  CALLS="$dir/calls" sh "$dir/bin/sleep" 60
  [[ ! -e $dir/hold.held ]] || echo >"$dir/hold.go"
  wait "$first" || :
  assert "two stand-ins recording at once leave two whole lines" test "$(sort "$dir/calls")" == $'pacman -Q\nsleep 60'
}
# A focused investigation or control runs only its named row. The normal
# manifest entry still executes every row and every mutation below.
if [[ $# -gt 0 ]]; then
  [[ $# == 2 && $1 == --case ]] || exit 2
  case "$2" in
    row_aur_permissions|row_aur_rebuild_stopped|row_build_progress|row_cause|row_orphans|row_failed_end|row_qt_changed|row_review_refused|row_review_start_refused|row_stop_endings|row_vgs_devel) "$2" ;;
    *) exit 2 ;;
  esac
  rows_done test-updates-pipeline
  exit
fi
row_outcome_migration() {
  reset_fix
  mkdir -p "${outcome%/*}"
  local facts="${PLUGIN:-$plugin}/bin/facts"
  # The actual reader must persist the conversion, preserve the original
  # file time as run end, and never accept the old shape directly.
  assert "the outcome reader migrates each old ending in place" "${base_env[@]}" "$node_bin" - "$facts" "$tree/bin/lib/qml-library.js" "$outcome" <<'JS'
const assert=require("node:assert/strict"),fs=require("node:fs"),cp=require("node:child_process");
const [facts,loader,file]=process.argv.slice(2);
for(const [ended,text,title,body,remedy] of [
 ["finished","","","",""],
 ["failed","VGS could not restart. Restart the computer when you are ready.","VGS could not restart","Restart the computer when you are ready.","computer-restart"],
 ["failed","AUR packages failed. A URL can include a full stop.","Update failed","AUR packages failed. A URL can include a full stop.",""],
 ["stopped","You stopped the update during System packages. Nothing after it ran.","Update stopped","You stopped the update during System packages. Nothing after it ran.",""]
]){
 fs.writeFileSync(file,JSON.stringify({ended,text}));fs.utimesSync(file,1234567,1234567);
 const answer=cp.spawnSync(process.execPath,[facts,loader,"outcome",file],{env:{PATH:"/usr/bin:/bin",VGS_TEST_RUN:"1"},encoding:"utf8",timeout:10000});
 assert.equal(answer.status,0,answer.stderr);
 const want={version:1,ended,title,text:body,remedy,endedAt:1234567000};
 assert.deepEqual(JSON.parse(answer.stdout),want);
 assert.deepEqual(JSON.parse(fs.readFileSync(file,"utf8")),want,"outcome migration persisted");
}
fs.writeFileSync(file,JSON.stringify({version:99,ended:"finished",text:""}));
const future=cp.spawnSync(process.execPath,[facts,loader,"outcome",file],{env:{PATH:"/usr/bin:/bin",VGS_TEST_RUN:"1"},encoding:"utf8",timeout:10000});
assert.notEqual(future.status,0,"future outcome refused");
assert.equal(JSON.parse(fs.readFileSync(file,"utf8")).version,99,"future outcome preserved");
JS
}
row_outcome_migration
# The two outcomes no part's own failure words: a command that fails inside
# a part with no cause of its own, which the error trap records, and a run
# killed by a signal the pipeline does not trap, which only the outer EXIT
# writer sees. Both name the part and say to update again.
row_uncaused_outcomes() {
  reset_fix
  settings "paru -Sua --devel" false
  touch "$fix/fail-custom-mode"
  pipeline update.sh
  assert "a fault inside a part ends the run with its status" test "$status" == 4
  assert "a fault inside a part stores the part's title and the generic next step" outcome_is failed "AUR packages failed" "VGS could not find the cause. Update again." ""
  reset_fix
  touch "$fix/kill-run-flatpak"
  pipeline update-source.sh flatpak
  assert "a killed run ends with the signal's status" test "$status" == 138
  assert "a killed run stores the part it died in and the generic next step" outcome_is failed "Flatpak failed" "VGS could not find the cause. Update again." ""
}
row_uncaused_outcomes
row_vgs_parts
row_pty_shell; row_record_whole
row_full; row_qt_changed; row_engine_rebuild; row_trusted; row_snapshot; row_failure; row_failed_end; row_cause; row_system_failed; row_order; row_answer; row_cause_output; row_stopped; row_interrupted; row_stop_endings; row_reboot; row_reboot_core; row_reboot_unread; row_orphans; row_yes
row_declined; row_busy; row_review_start_refused; row_aur_command; row_aur_failure; row_aur_permissions; row_review_refused; row_aur_rebuild_stopped; row_build_progress; row_doas; row_vgs_only; row_vgs_helper; row_vgs_git; row_vgs_devel; row_vgs_step; row_source; row_verified_file; row_release_file; row_recheck_failure; row_recheck_replaced_tree; row_recheck_cli; row_helper_configs; row_log

# Controls: each runs one row against a plugin copy whose FILE, relative
# to the plugin and tui/pipeline.sh unless named, drops one rule, quietly,
# and that row must turn red.
control() { # NAME NEEDLE REPLACEMENT ROW [FILE]
  local copy_dir="$tmp/plugin-$1" file="${5:-tui/pipeline.sh}" PIPE_CASE="$1/$4"
  cp -R -- "$plugin" "$copy_dir"
  copy_with "$1" "$plugin/$file" "$2" "$3"
  cp -- "$copy" "$copy_dir/$file"
  red=0
  PLUGIN="$copy_dir" QUIET=1 "$4"
  check "the $1 mutant fails $4" test "$red" -gt 0
}
case_group_empty() {
  awk -v pgid="$1" '$1 == pgid { print "test-updates-pipeline: hung-group-member=" $0; found = 1 }
    END { exit found }'
}
dead_case_group() {
  local pgid groups occupied=0
  read -r pgid _ <"$fix/hung-case-process" || return 1
  [[ $pgid =~ ^[1-9][0-9]*$ ]] || return 1
  case_group_empty "$pgid" <"$fix/hung-case-process" >/dev/null || occupied=$?
  [[ $occupied == 1 ]] || { echo "test-updates-pipeline: hung-group=did-not-reject-occupied exit=$occupied" >&2; return 1; }
  groups="$("$tools/ps" -e -o pgid= -o pid= -o stat=)" || return 1
  case_group_empty "$pgid" <<<"$groups"
}
# A hung mutant must end the suite, rather than count as a killed mutant.
deadline_status=0
hung_case='ps -o pgid= -o pid= -o stat= -p "$$" >"$FIX/hung-case-process" || exit 1
exec sleep infinity'
( control hung-pipeline 'updates_main all "$@"' "$hung_case" row_full tui/update.sh ) >"$tmp/deadline-control" 2>&1 || deadline_status=$?
check "a hung pipeline fails at the default deadline" test "$deadline_status" == 1
check "the hung control reaches its wait" grep -qxF 'sleep infinity' "$calls"
check "the deadline failure names the case and its control" grep -qxF \
  "test-updates-pipeline: case=hung-pipeline/row_full script=update.sh deadline=$PIPE_DEADLINE exit=124" "$tmp/deadline-control"
check "the hung case leaves no process in its PTY group when timeout returns" dead_case_group
control current-vgs-built '    aur_ignore=(--ignore vgshell-git)' '    aur_ignore=()' row_vgs_devel
control missing-engine-rebuild '          _updates_source engine-rebuild "Quickshell engine" "$_updates_vgshell" pkg run engine-rebuild' '          :' row_qt_changed
control current-vgs-pending 'if (row.package === "vgshell-git" && row.behind === false && pkg.name === row.package) return false;' 'if (false) return false;' row_vgs_devel UpdatesLogic.js
# The record helper this suite wrote before VGS-2001: the name, each argument
# and the newline as separate appends. The row must fail on it.
record_whole="$record"
record='printf "%s" "${0##*/}" >>"$CALLS"; for a; do printf " %s" "$a" >>"$CALLS"; done; echo >>"$CALLS"'
red=0
QUIET=1 row_record_whole
record="$record_whole"
check "the separate-appends record mutant fails row_record_whole" test "$red" -gt 0
copy_with devel-double-build "$tree/bin/lib/self.js" 'if (helper === "paru" && aurDevelUpdate(pkg, aurResult))' 'if (helper === "paru" && aurDevelUpdate(pkg, aurResult) && false)'
devel_control="$tmp/devel-control"
cp -R -- "$tree" "$devel_control"
cp -- "$copy" "$devel_control/bin/lib/self.js"
red=0
SELF_JUDGE="$devel_control/bin/lib/self.js" QUIET=1 row_vgs_devel
check "the old devel rebuild decision fails the single-build row" test "$red" -gt 0
check "the old devel rebuild decision reaches two builds" test "$(grep -c '^build vgshell-git$' "$calls")" == 2
copy_with devel-no-update "$tree/bin/lib/self.js" 'return { step: "aur-upgrade", reason: null };' 'return { step: "none", reason: "package-manager" };'
cp -- "$copy" "$devel_control/bin/lib/self.js"
red=0
SELF_JUDGE="$devel_control/bin/lib/self.js" QUIET=1 row_vgs_devel
check "the old step none fails the VGS row's own Update" test "$red" -gt 0
check "the old step none builds nothing when VGS updates alone" test "$devel_alone_builds" == 0
copy_with devel-command-ignored "$tree/bin/lib/self.js" 'if (words.length > 0 && require("./pkg-review.js").customMode(words) !== "table") return false;' 'if (false && words.length > 0 && require("./pkg-review.js").customMode(words) !== "table") return false;'
cp -- "$copy" "$devel_control/bin/lib/self.js"
red=0
SELF_JUDGE="$devel_control/bin/lib/self.js" QUIET=1 row_vgs_devel
check "the detected-helper-only mutant fails the configured yay row" test "$red" -gt 0
copy_with devel-raw-error "$tree/bin/lib/self.js" 'status.error.replace(/[\u0000-\u001f\u007f]/g,' 'status.error.replace(/a^/g,'
cp -- "$copy" "$devel_control/bin/lib/self.js"
red=0
SELF_JUDGE="$devel_control/bin/lib/self.js" QUIET=1 row_vgs_devel
check "the raw diagnostic mutant fails status/facts/pipeline consumption" test "$red" -gt 0
control helper-install-skipped '_updates_source paru Paru _updates_run _updates_install_helper' ':' row_vgs_helper
missing_tree="$tmp/missing-page-reference"
mkdir -p "$missing_tree/bin/lib"
cp -- "$tree/bin/lib/qml-library.js" "$missing_tree/bin/lib/"
status=0
"${base_env[@]}" "$plugin/bin/facts" "$missing_tree/bin/lib/qml-library.js" self \
  <"$fix/self.json" >"$tmp/facts.out" 2>"$tmp/out" || status=$?
check "facts refuses a missing page-reference module" test "$status" == 2
check "facts names the missing module file" out_has "qml-library: refused: unreadable path=$missing_tree/shell/Commons/PageReference.js error=ENOENT"
control aur-before-revoke 'if [[ $session == 1 ]]; then vgs_tui_sudo_session end; fi' \
  'if [[ $session == 1 ]]; then "$_updates_vgshell" pkg run upgrade --manager aur; vgs_tui_sudo_session end; fi' row_full
control passes-yes '_updates_yes_flag=()' '_updates_yes_flag=(--yes)' row_full
control aur-unguarded $'      vgs_tui_sudo_session guard\n      guarded=1' $'      :\n      guarded=1' row_aur_failure
control session-ignores-elevator 'if [[ $replaces == 1 && $elevator == sudo ]]; then session=1; fi' 'if [[ $replaces == 1 ]] && command -v sudo >/dev/null; then session=1; fi' row_doas
control session-without-package-step 'if [[ $replaces == 1 && $elevator == sudo ]]; then session=1; fi' 'if [[ $elevator == sudo ]]; then session=1; fi' row_snapshot
control system-step-when-current '          else plan+=("$label: current")' '          else kept+=("$id"); plan+=("$label: current")' row_snapshot
control aur-without-system-step 'var systemFirst = aur || files.length' 'var systemFirst = files.length' row_full UpdatesLogic.js
control snapshot-ignores-elevator '_updates_snapshot "$snapshot_tool" "$elevator" || status=$?' '_updates_snapshot "$snapshot_tool" sudo || status=$?' row_doas
control rebuild-by-package 'var rebuild = step === "rebuild" || step === "install-helper";' 'var rebuild = input.packageName === "vgshell-git";' row_vgs_step UpdatesLogic.js
control release-aur-command-unread '&& input.aurAvailable)' '&& false)' row_vgs_step UpdatesLogic.js
control no-recovery "trap '_updates_failed \$?' ERR" ':' row_stopped
control no-reboot-question '_updates_reboot "${_updates_core[@]}" || reboot_status=$?' ':' row_reboot
control reboot-from-earlier-upgrade '_updates_reboot "${_updates_core[@]}" || reboot_status=$?' '_updates_reboot Hyprland || reboot_status=$?' row_reboot
control reboot-still-restarts '        _updates_rebooted=1' '        :' row_reboot
control no-desktop-is-failure 'if [[ $restart_status == 69 && $restart_first ==' 'if [[ $restart_status == 1 && $restart_first ==' row_reboot
control outcome-migration-not-persisted 'if (previous?.migrated) writeOutcomeFile(source, previous.current);' '' row_outcome_migration bin/facts
control trap-outcome-wordless '"${_updates_failed_text:-VGS could not find the cause. Update again.}"' '"${_updates_failed_text:-}"' row_uncaused_outcomes
control killed-outcome-wordless 'ended=failed title="$part failed" text="VGS could not find the cause. Update again."' 'ended=failed title="$part failed" text=""' row_uncaused_outcomes
control system-plan-silent 'system_plan="System: $_updates_pending_count $update_word. $system_text"' 'system_plan="System: install available updates"' row_vgs_only
control vgs-plan-names-unused-aur 'var after = aur ? "after AUR updates" : "after the system upgrade";' 'var after = "after AUR updates";' row_vgs_only UpdatesLogic.js
control vgs-plan-omits-build-version 'input.buildVersion ? " (" + input.buildVersion + ")."' 'input.buildVersion ? "."' row_vgs_devel UpdatesLogic.js
control custom-config-lost 'custom_config_args=(--config "$custom_config")' 'custom_config_args=()' row_helper_configs
control later-powers '    1) echo "Restart later to use the updates." ;;' '    1) "$_updates_vgshell" power reboot ;;' row_reboot
control no-success-recheck '  _updates_recheck' '  :' row_reboot
control recheck-before-service 'local reply status polls=0' 'local reply status polls=300' row_recheck_replaced_tree
control no-failure-recheck '[[ -f $dir/checked ]] || _updates_recheck' ':' row_interrupted
control source-stops-run '  "$@" || status=$?' '  "$@"' row_failure
# The step's stderr split from stdout through a pipe, as before VGS-1839.
control stderr-split '  "$@" || status=$?' '  { "$@"; } 2> >(exec tee -a -- "$_updates_cause_file" >&2) || status=$?' row_order
control key-at-line-start '(^|[[:space:]])(vgshell|vgs-tui):' '(^)(vgshell|vgs-tui):' row_full
control refusal-cause-held '    _updates_cause="$after"' '    _updates_cause="$held"' row_cause
control rescan-cause-after 'own="${tail:-$held}" _updates_cause="${held_fault:-${held:-$after}}"' 'own="${tail:-$held}" _updates_cause="$after"' row_cause
control cause-ignores-error-line 'own="$last" _updates_cause="${fault:-$last}"' 'own="$last" _updates_cause="$last"' row_cause_output
control scan-line-read '      if [[ $line =~ $_updates_scan_line ]]; then' '      if false; then' row_answer
control scan-line-cause '      if [[ $line =~ $_updates_scan_line ]]; then' '      if false; then' row_cause_output
control answer-unread '$rest =~ $_updates_answer && $rest != *[Yy]*' '-z ${rest//[[:space:]]/}' row_answer
control question-tail-ignored 'own="${tail:-$held}"' 'own="$held"' row_cause
control question-unread 'if [[ $own =~' 'if false && [[ $own =~' row_cause
control answered-question-kept '[[ $rest =~ $_updates_answer ]] || line="$rest"' ':' row_cause
control aur-after-failed-system 'if [[ -n $aur_blocked ]]; then' 'if false; then' row_system_failed
control builds-after-failed-system '            failed) system_blocked="the system upgrade failed" ;;' '            failed) ;;' row_system_failed
control builds-after-declined-system '            declined) system_blocked="you declined the system upgrade" ;;' '            declined) ;;' row_system_failed
control builds-after-unread-system '          system_blocked="VGS could not check the system for updates" system_unread=1' '          system_unread=1' row_system_failed
control rebuild-after-aur-refusal 'if [[ $rebuild_run == 1 && $_updates_outcome != installed ]]' 'if false' row_aur_rebuild_stopped
control rebuild-after-complete-build-failure '[[ $_updates_outcome == failed && $_updates_exit -lt 128 && $_updates_refused == 0 && $_updates_build_complete == 1 && ${#_updates_failed_builds[@]} -gt 0 ]]' 'false' row_aur_rebuild_stopped
control build-tools-offered 'const candidates = info.packages.filter(row => !row.builds.length);' 'const candidates = info.packages;' row_orphans
control orphans-after-session '      _updates_orphans' '      vgs_tui_sudo_session end; _updates_orphans' row_orphans
control orphan-removal-unjudged '_updates_source orphans "Unused packages" "$_updates_vgshell" pkg run remove --manager pacman "${orphans[@]}"' \
  '"$_updates_vgshell" pkg run remove --manager pacman "${orphans[@]}"' row_orphans
# Restore output() at the exact helper query that used to lose every
# record on exit 1. Exercise the same production owner through the fixture
# vgshell, with shipped recipe declarations available in its copied tree.
copy_with orphan-partial-loss "$repo/bin/lib/pkg-review.js" \
  'const answer = query([found.binary, "--config", config, "-Si", "--aur", "--", ...foreign]);' \
  'const answer = { status: 0, stderr: "", stdout: output([found.binary, "--config", config, "-Si", "--aur", "--", ...foreign]) };'
orphan_control="$tmp/orphan-control"
cp -R -- "$tree" "$orphan_control"
cp -- "$copy" "$orphan_control/bin/lib/pkg-review.js"
mkdir -p "$orphan_control/packaging"
cp -R -- "$repo/packaging/arch" "$orphan_control/packaging/"
cp -- "$tree/bin/review-owner" "$tmp/orphan-review-owner"
printf '%s\n' "$orphan_control/bin/vgshell-pkg" >"$tree/bin/review-owner"
red=0
QUIET=1 row_orphans
cp -- "$tmp/orphan-review-owner" "$tree/bin/review-owner"
check "the old partial-output loss fails the foreign metadata row" test "$red" -gt 0
check "the old loss skips clean-up on the lost partial read" result_has "Unused packages skipped. VGS could not check which packages are unused. Update again later."
check "the old loss drops the known package's build declaration" out_lacks "ttfx-codegen (build tool for ttfx)"
copy_with orphan-query-not-aur-only "$tree/bin/lib/pkg-review.js" \
  '"-Si", "--aur", "--", ...foreign' '"-Si", "--", ...foreign'
cp -- "$copy" "$orphan_control/bin/lib/pkg-review.js"
printf '%s\n' "$orphan_control/bin/vgshell-pkg" >"$tree/bin/review-owner"
red=0
QUIET=1 row_orphans
cp -- "$tmp/orphan-review-owner" "$tree/bin/review-owner"
check "the non-AUR-only query mutant fails row_orphans" test "$red" -gt 0
check "the non-AUR-only mutant still queries the foreign targets" grep -q -- ' -Si -- ttfx unknown$' "$calls"
control raw-build-output 'vgs_tui_log --build-progress "$_updates_log"' 'vgs_tui_log' row_build_progress
control generic-build-failure '_updates_cause="VGS could not build ${_updates_failed_builds[*]:-the package}."' '_updates_cause="VGS could not build a package."' row_aur_rebuild_stopped
control source-missing-unnamed '        if [[ ${#unfetched[@]} -gt 0 ]]; then' '        if false; then' row_aur_rebuild_stopped
control retry-question-as-own ' last="$paru_summary" after="$paru_summary"' '' row_aur_rebuild_stopped
control test-error-as-fault '    elif [[ $block == 0 ]] && [[ $line =~ $_updates_error_line ||' '    elif [[ $line =~ $_updates_error_line ||' row_aur_rebuild_stopped
control cached-block-sticky '    elif [[ $line =~ ^::\  || $line =~ ^($_updates_package-[^[:space:]-]+-[^[:space:]-]+):\ parsing\ pkg\ list\.\.\.$ ]]; then block=0' '' row_aur_rebuild_stopped
control stop-cause-unnamed '_updates_cause="$tested failed its own tests." _updates_next="update again to retry it without tests."' ':' row_aur_rebuild_stopped
control others-installed-unsaid '[[ $others == 0 ]] || _updates_cause+=" The other AUR packages installed."' ':' row_aur_rebuild_stopped
control reboot-read-silent '  vgs_tui_warn "$message"' '  :' row_reboot_unread
control reboot-read-result-missing '  _updates_results+=("$message")' '  :' row_reboot_unread
control cause-keeps-escapes 'require(loader).load(judge).transcriptLines(fs.readFileSync(file,"utf8"))' 'fs.readFileSync(file,"utf8").split("\n")' row_cause
control failure-exits-0 '  [[ $ended == finished ]] || exit 1' '  :' row_failure
control no-failure-next-step ' Next: $_updates_next' '' row_failed_end
control result-unwrapped '  _vgs_tui_lines lines "$width" "$text"' '  lines=("$text")' row_failed_end
control result-without-hanging-indent '    printf -v prefix '"'"'%*s'"'"' "${#prefix}" '"'"''"'"'' '    prefix=""' row_failed_end
control failed-summary-at-left '  _updates_result "$width" '"'"'Failed parts: '"'"' "$failed_parts"' '  printf '"'"'Failed parts: %s\n'"'"' "$failed_parts"' row_failed_end
control interrupt-goes-on 'if [[ $status -eq 130 ]]; then' 'if false; then' row_interrupted
control declined-fails $'  if [[ $_updates_declined == 1 ]]; then\n    _updates_outcome=declined' \
  $'  if false; then\n    _updates_outcome=declined' row_full
control reboot-ignores-upgrades 'if [[ $# -gt 0 ]]; then' 'if false; then' row_reboot_core
control reboot-ignores-hook 'const hook = read(path.join(root, "usr/share/libalpm/hooks/cachyos-reboot-required.hook"), true);' 'const hook = null;' row_reboot_core bin/facts
control reboot-ignores-targets '&& targetsMatch(trigger.targets, change.name);' ';' row_reboot_core UpdatesLogic.js
control reboot-ignores-mounts 'const mounted = probe("findmnt", ["-rno", "FSTYPE"]).split("\n");' 'const mounted = [];' row_reboot_core bin/facts
control reboot-facts-stops-run '_updates_facts reboot 2>&1)" || status=$?' '_updates_facts reboot 2>&1)"' row_reboot_core
control reboot-new-as-upgrade 'then changes+=("install $name")' 'then changes+=("upgrade $name")' row_reboot_core
control log-clobbers 'vgs_tui_log --build-progress "$_updates_log" "$UPDATES_LOG_PART"' 'vgs_tui_log --build-progress "$_updates_log" "$_updates_log"' row_busy
control unasked-start 'vgs_tui_confirm "Start the update?" || status=$?' 'true || status=$?' row_declined
control log-elsewhere 'printf '"'"'%s\n'"'"' "$(updates_state_dir)/update.log"' 'printf '"'"'%s\n'"'"' "$(updates_state_dir)/other.log"' row_log
control log-absent-opens '[[ -f $log ]] || _updates_refuse 1' '[[ -n $log ]] || _updates_refuse 1' row_log tui/log.sh
control log-closes-unread "trap 'status=\$?; [[ \$status == 0 ]] || vgs_tui_close_prompt \"\$status\"' EXIT" ':' row_log tui/log.sh
control verified-file-left-out 'for arg in verified-file deb-file rpm-file flatpak mise; do' 'for arg in deb-file rpm-file flatpak mise; do' row_verified_file
control release-file-left-out 'for arg in verified-file deb-file rpm-file flatpak mise; do' 'for arg in verified-file flatpak mise; do' row_release_file
control release-file-unknown '      verified-file|deb-file|rpm-file|flatpak|mise) _updates_in' '      verified-file|flatpak|mise) _updates_in' row_release_file
control release-file-unused-kept 'hasOwn(SOURCES, id) && /-file$/.test(id)' 'id === "verified-file"' row_release_file UpdatesLogic.js
control verified-file-unused-kept '        [[ $status != 1 ]] || continue' '        :' row_verified_file
control verified-file-unknown '      verified-file|deb-file|rpm-file|flatpak|mise) _updates_in' '      deb-file|rpm-file|flatpak|mise) _updates_in' row_verified_file
control unknown-source-unchecked '_updates_refuse 2 "source=$only reason=unknown"' \
  ': 2 "source=$only reason=unknown"' row_source

# The pipeline keeps its other command stand-ins. Theme updates run the real
# command and judge over local git sources. Before each update, a holder
# releases the lock only after /proc/locks reports the blocked update.
(
  pipeline_stubs="$stubs"
  pipeline_command="$tree/bin/vgshell"
  tmp="$tmp/real-themes"; mkdir -p "$tmp"
  ln -s -- "${tmp%/*}/terminal-input" "$tmp/terminal-input"
  theme_tree
  for tool in env python3 setsid setpriv timeout sleep; do
    tool_bin="$(command -v "$tool")" || exit 77
    ln -s -- "$tool_bin" "$theme_path/$tool"
  done
  mv -- "$tree/bin/vgshell" "$tree/bin/vgshell.real"
  cp -- "$pipeline_command" "$tree/bin/vgshell"
  cp -- "${pipeline_command%/*}/review-owner" "$tree/bin/review-owner"
  stubs="$pipeline_stubs"
  state="$tmp/state"; log="$state/vgshell/updates/update.log"
  cfg="$tmp/config"; mkdir -p "$cfg/vgshell"
  run_real() {
    "${base_env[@]}" PATH="$theme_path" XDG_CONFIG_HOME="$cfg" XDG_STATE_HOME="$state" "$tree/bin/vgshell.real" "$@"
  }
  for name in amberbyte tokyo-night vengeance; do
    theme_source "$name" "$(doc "$name")"
    run_real theme add "$tmp/tsrc/$name.git" >/dev/null
    theme_commit "$name" theme.json "$(doc "$name" '{ "palette": { "accent": "#123456" } }')"
  done
  cp -R -- "$cfg" "$tmp/old-config"
  tree_control update-no-wait bin/vgshell.real '  theme_lock_change "theme=$name" -w "$theme_lock_wait_s"' '  theme_lock_change "theme=$name" -n'
  mutant_command="${THEME_BIN%/*}/vgshell.real"
  for command in "$tree/bin/vgshell.real" "$mutant_command"; do
    rm -rf -- "${cfg:?}"; cp -R -- "$tmp/old-config" "$cfg"
    reset_fix
    settings "" true
    run_real theme outdated --json >"$fix/themes.json"
    python3 -c 'import json,sys
rows = {r["id"]: r for r in json.load(open(sys.argv[1]))}
for name in ("amberbyte", "tokyo-night", "vengeance"):
    assert name in rows and rows[name]["error"] is None and rows[name]["behind"] > 0, rows.get(name)
' "$fix/themes.json"
    {
      printf '#!/usr/bin/env bash\nset -euo pipefail\n'
      printf 'PATH=%q\ntmp=%q\n' "$base_path" "$tmp/lock-holder"
      printf 'mkdir -p "$tmp"\nfail() { echo "$*" >&2; exit 1; }\n'
      declare -f theme_lock_holder
      printf 'theme_lock_holder exclusive %q\n' "$cfg/vgshell/theme.lock"
      printf 'status=0\n'
      printf '%q ' "${base_env[@]}" PATH="$theme_path" XDG_CONFIG_HOME="$cfg" XDG_STATE_HOME="$state" "$command"
      printf '"$@" || status=$?\n'
      printf ': >"$tmp/release"\nwait "$holder"\nexit "$status"\n'
    } >"$fix/theme-update"
    chmod +x "$fix/theme-update"
    pipeline update.sh -y
    if [[ $command == "$tree/bin/vgshell.real" ]]; then
      check "the pipeline updates three themes behind the apply lock" test "$status" == 0
      for name in amberbyte tokyo-night vengeance; do
        check "the pipeline installs $name's new commit" test "$(head_of "$cfg/vgshell/themes/$name")" == "$(head_of "$tmp/tsrc/$name")"
      done
    else
      check "the planted busy refusal fails the three-theme pipeline" test "$status" == 1
      for name in amberbyte tokyo-night vengeance; do
        check "the refusal leaves $name at its old commit" test "$(head_of "$cfg/vgshell/themes/$name")" != "$(head_of "$tmp/tsrc/$name")"
        check "the control reaches $name's busy lock refusal" diag_has "updates: failed source=theme:$name exit=75"
      done
    fi
  done
  rows_done test-updates-pipeline-themes
)

rows_done test-updates-pipeline
