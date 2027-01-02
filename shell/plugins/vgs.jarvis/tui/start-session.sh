#!/usr/bin/env bash
# The Jarvis in the terminal row's Start and Try again: asks the service, which asks the
# Jarvis package in the home folder to start the session. The package
# starts Jarvis with the app and account its session record names. A home
# with no record has none, so this screen asks once which signed-in app
# Jarvis runs in, and the package then records it. The presentation is
# plain, so a failure holds the window on the library's own close prompt.
set -Eeuo pipefail
source "$VGS_TUI_LIB"
trap 'status=$?; [[ $status == 0 || $status == 130 ]] || vgs_tui_close_prompt "$status"' EXIT
off() { vgs_tui_error "Jarvis is not running. Turn on Enabled on the Jarvis page."; exit 1; }
record="$(vgshell ipc call vgs.jarvis invoke session-record '')" || off
account=""
if [[ $record == none ]]; then
  apps="$(vgshell ipc call vgs.jarvis invoke session-apps '')" || off
  # null: the account check has not answered or failed.
  [[ $apps != null ]] || {
    vgs_tui_error "Jarvis could not read your apps. Check AI apps and models on this computer on the Jarvis page, then try again."
    exit 1
  }
  # Each app as "LABEL<TAB>VALUE"; the list shows the labels.
  mapfile -t rows < <(node -e '
for (const app of JSON.parse(process.argv[1])) process.stdout.write(app.label.replace(/[\t\n]/g, " ") + "\t" + app.value + "\n");
' "$apps")
  (( ${#rows[@]} > 0 )) || {
    vgs_tui_error "No signed-in app can run Jarvis. Sign in to an app under AI apps and models on this computer on the Jarvis page, then try again."
    exit 1
  }
  labels=()
  for row in "${rows[@]}"; do labels+=("${row%%$'\t'*}"); done
  vgs_tui_header "Start Jarvis" "Choose the app it runs in. It keeps this choice."
  chosen="$(vgs_tui_choose --header "Which app should Jarvis run in?" "${labels[@]}")" || exit 130
  for row in "${rows[@]}"; do [[ ${row%%$'\t'*} == "$chosen" ]] && account="${row#*$'\t'}" && break; done
  [[ -n $account ]] || exit 130
fi
answer="$(vgshell ipc call vgs.jarvis invoke start-session "$account")" || off
case "$answer" in
  ok) ;;
  "refused: role=satellite") vgs_tui_error "This computer sends work to the main computer and starts no Jarvis session."; exit 1 ;;
  "refused: role=unknown") vgs_tui_error "Jarvis does not know yet which computer is the main one. Check Main computer on the Jarvis page, then try again."; exit 1 ;;
  *) off ;;
esac
