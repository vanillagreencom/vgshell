#!/usr/bin/env bash
# The package owner's same-terminal review and retry questions. Only
# submitted choice values reach stdout; cancellation propagates without
# becoming consent.
set -euo pipefail
# shellcheck source=SCRIPTDIR/tui.sh
source "$(dirname -- "$(readlink -f -- "${BASH_SOURCE[0]}")")/tui.sh"

# gum 2.0.2's fixed-grey key help misses the dark-theme readability floor.
# Like vgs_tui_confirm, put themed key help in the prompt it erases.
vgs_pkg_review_help() { # TEXT
    printf '\033[22m%s%s\033[0m' "$(vgs_tui_sgr "${GUM_PAGER_HELP_FOREGROUND:-}" 39)" "$1"
}
vgs_pkg_review_choose() {
    local header=$1
    shift
    vgs_tui_choose --no-show-help --header "$header"$'\n\n'"$(vgs_pkg_review_help '↑↓ choose • Enter confirm • Esc cancel')" "$@"
}

# A command block under its heading, each word shell-quoted only where the
# shell would read it otherwise.
vgs_pkg_review_command() { # HEADING WORD...
    local shown
    vgs_tui_step "$1" >&2
    shift
    printf -v shown '%q ' "$@"
    vgs_tui_commands "${shown% }" >&2
}

kind="${1:-}"
shift
case "$kind" in
  settings-open)
    # A desktop caller opens the page, including from its own terminal.
    # The runner judges transport errors; this caller requires the page's ok.
    # shellcheck source=SCRIPTDIR/ipc-reply.sh
    source "$(dirname -- "$(readlink -f -- "${BASH_SOURCE[0]}")")/ipc-reply.sh"
    reply="$("$1" ipc call shell summon window vgs.system '{"pane":"vgs.packages"}')" || exit $?
    vgs_ipc_last_line_into "$reply"
    vgs_ipc_strip_into "$vgs_ipc_last_line"
    if [[ $vgs_ipc_stripped != ok ]]; then
      printf 'vgshell: refused: review-settings=open-unconfirmed\nVGS could not open the Packages page. Close any open question, then try again.\n' >&2
      exit 1
    fi
    ;;
  settings-ipc)
    # Raw vgshell ipc preserves qs log lines. Use its existing reply owner
    # before a persisted write can be reported as confirmed.
    # shellcheck source=SCRIPTDIR/ipc-reply.sh
    source "$(dirname -- "$(readlink -f -- "${BASH_SOURCE[0]}")")/ipc-reply.sh"
    status=0
    reply="$("$1" ipc call config packageReviewWrite "$2")" || status=$?
    vgs_ipc_last_line_into "$reply"
    vgs_ipc_strip_into "$vgs_ipc_last_line"
    printf '%s\n' "$vgs_ipc_stripped"
    exit "$status" ;;
  settings)
    # shellcheck source=SCRIPTDIR/pkg-review-settings.sh
    source "$(dirname -- "$(readlink -f -- "${BASH_SOURCE[0]}")")/pkg-review-settings.sh"
    vgs_pkg_review_settings "$1" ;;
  # Review questions retain the caller's plan and log above their blocks.
  offer) # SELECTED PACKAGES
    vgs_tui_step 'Check AUR packages' >&2
    vgs_tui_text "${2:-Package source information is unavailable.}" >&2
    vgs_pkg_review_choose 'Should an AI check them first?' --selected "$1" -- Review 'Install without review' ;;
  result)
    vgs_tui_step 'Result of the check' >&2
    vgs_tui_text "$1" >&2 ;;
  # The result opens a block of its own: it may follow the agent's output.
  unavailable)
    vgs_tui_step 'Result of the check' >&2
    vgs_tui_text "$1" >&2
    vgs_pkg_review_choose 'Install the AUR packages without a review?' --selected No -- No Yes ;;
  # A review program's own warnings and errors, or a save that failed.
  messages) # HEADING LINES
    vgs_tui_step "$1" >&2
    vgs_tui_warn "$2" >&2 ;;
  agent-failed) # WHY NO_AGENT SIGN_IN_NOTE SELECTED [OFFER...]
    vgs_tui_step 'Result of the check' >&2
    vgs_tui_warn "$1" >&2
    [[ -z $2 ]] || vgs_tui_warn "$2" >&2
    [[ -z $3 ]] || vgs_tui_text "$3" >&2
    selected="$4"
    shift 4
    vgs_pkg_review_choose 'Check AUR packages' --selected "$selected" -- "$@" 'Install without review' 'Skip AUR packages' ;;
  # A sign-in can show a code the user pastes, so no log may keep it.
  unrecorded) # COMMAND...
    vgs_tui_unrecorded "$@" ;;
  # A job of its own, in the terminal's foreground, so a Ctrl-C ends the
  # sign-in alone: paru shares this script's group and ends the AUR step on
  # one (src/exec.rs command_status, v2.2.0). It ends with this script.
  sign-in) # HEADING COMMAND...
    vgs_tui_step "$1" >&2
    shift
    set -m
    setpriv --pdeathsig TERM -- "$@" ;;
  save-account) # ACCOUNT
    vgs_pkg_review_choose "Use $1 next time too?" --selected No -- No Yes ;;
  flagged) # NAMES CONCERNS
    vgs_tui_step 'Result of the check' >&2
    vgs_tui_warn "$2" >&2
    vgs_pkg_review_choose 'Install the packages with warnings?' --selected "Skip $1" -- "Skip $1" 'Install anyway' 'Install no AUR packages' ;;
  # A build whose own tests alone failed (PackageReview.classifyInstallFailure):
  # the one retry without them, which the helper also applies to every
  # dependency it builds, or Stop.
  retry) # PACKAGE
    vgs_tui_step 'Package tests failed' >&2
    vgs_tui_warn "The tests in $1 failed. This build was not installed." >&2
    vgs_tui_text 'The second try skips the tests of this package and of other packages that it must build. A package that fails its tests can be broken. The downloaded files are still checked.' >&2
    vgs_pkg_review_choose "Try $1 again without tests?" --selected Stop -- 'Try again without tests' Stop ;;
  show) vgs_pkg_review_command "$@" ;;
  *) exit 2 ;;
esac
