#!/usr/bin/env bash
# The Main computer row's Change: which computer runs Jarvis, as the Jarvis
# package in the Home folder keeps it (its session command's main-host
# verb, session.py main_host). VGS keeps no copy of it. The screen shows
# the package's value (--get), offers This computer or another computer's
# name, asks once before it clears a main, and reads the value back. Cancel
# writes nothing. A folder with no Jarvis package holds no value: the Home
# folder step's Set up copies a main's home and sets its name instead.
# Every refusal prints its keyed line, `jarvis: main-host=<key> ...`, and
# adds one to the Jarvis setup log; the screen ends with a plain sentence.
set -euo pipefail
source "$VGS_TUI_LIB"
log="${XDG_STATE_HOME:-$HOME/.local/state}/vgshell/jarvis/setup.log"
lib="$VGS_TUI_LIB"
tree="${lib%/bin/lib/tui.sh}"
[[ $tree != "$lib" && -n ${VGS_PLUGIN_ID:-} && -n ${VGS_PLUGIN_DIR:-} ]] ||
  vgs_tui_refuse "$log" 2 "jarvis: main-host=tui=missing" \
    "Open Change from the Main computer step on the Jarvis page in Settings." || exit
settings="$(vgs_tui_logged "$log" "$tree/bin/vgshell" plugin settings "$VGS_PLUGIN_ID")" ||
  vgs_tui_refuse "$log" 1 "jarvis: main-host=settings-unreadable" \
    "VGS could not read the Jarvis settings." "Close this window and try again." || exit
home="$(vgs_tui_logged "$log" node -e '
const value = JSON.parse(process.argv[1]).home;
if (typeof value !== "string") { process.stderr.write("jarvis: main-host=setting key=home\n"); process.exit(1); }
process.stdout.write(value);
' "$settings")" ||
  vgs_tui_refuse "$log" 1 "jarvis: main-host=settings-unreadable" \
    "VGS could not read the Jarvis settings." "Close this window and try again." || exit
backend="$VGS_PLUGIN_DIR/backend/fleet-setup.js"

vgs_tui_header "Choose the main computer" "Jarvis works on one computer." \
  "Your other computers send their requests there."
# Home.js judges the setting and finds the home's session command.
folder="$(vgs_tui_logged "$log" node "$backend" --tree "$tree" folder "$home")" &&
  session="$(vgs_tui_logged "$log" node "$backend" --tree "$tree" session "$home")" ||
  vgs_tui_refuse "$log" 1 "jarvis: main-host=no-home" \
    "This computer keeps the name of the main computer in its home folder, and there is none here yet." \
    "Use Set up on the Home folder step: it asks whether Jarvis runs on another computer and copies that computer's home folder." || exit

# The package's value: "" for Jarvis main, else NAME:/path of the main's home.
stored() {
  local text
  text="$(vgs_tui_logged "$log" "$session" main-host --home "$folder" --get)" || return 1
  vgs_tui_logged "$log" node -e '
let value;
try { value = JSON.parse(process.argv[1]).JARVIS_MAIN_HOST; } catch {}
if (typeof value !== "string") { process.stderr.write("jarvis: main-host=unparsed\n"); process.exit(1); }
process.stdout.write(value);
' "$text"
}
current="$(stored)" ||
  vgs_tui_refuse "$log" 1 "jarvis: main-host=unread" \
    "The Jarvis package in your home folder did not say which computer runs Jarvis." \
    "Repair the home on the Home folder step, then try again." || exit
name="${current%%:*}"
if [[ -z $current ]]; then
  vgs_tui_text "This is the main computer."
else
  vgs_tui_text "This computer sends its requests to $name."
fi

here="This is the main computer"
other="Jarvis runs on another computer"
choice="$(vgs_tui_choose --header "Which computer runs Jarvis?" "$here" "$other")" || exit 130
if [[ $choice == "$here" ]]; then
  if [[ -z $current ]]; then
    vgs_tui_success "Nothing was changed: this is the main computer already."
    exit 0
  fi
  vgs_tui_confirm "Make this the main computer? It then sends no more requests to $name. Nothing changes on $name." --affirmative "Make main" --negative "Cancel" || exit 130
  wanted=""
  write=(--clear)
else
  wanted="$(vgs_tui_input --header "The name of the computer, a colon, and the path of the home folder there" \
    --placeholder "for example jarvis:$folder" --value "$current")" || exit 130
  [[ -n $wanted ]] || exit 130
  if [[ $wanted == "$current" ]]; then
    vgs_tui_success "Nothing was changed: $name is the main computer already."
    exit 0
  fi
  write=(--set "$wanted")
fi

# The package judges the value before it writes (session.py main_host) and
# stores nothing it refuses. Its own lines show here and go to the setup
# log.
if ! reason="$("$session" main-host --home "$folder" "${write[@]}" 2>&1 >/dev/null)"; then
  if [[ -n $reason ]]; then
    printf '%s\n' "$reason" >&2
    printf '%s\n' "$reason" >>"$log" || :
  fi
  if [[ ${write[0]} == --set ]]; then
    vgs_tui_failed "$log" "The Jarvis package did not keep that choice. Its reason is above." \
      "Enter the computer's name, a colon and the full path of its home folder, such as jarvis:/home/you/Jarvis."
  else
    vgs_tui_failed "$log" "The Jarvis package did not make this the main computer. Its reason is above." \
      "Repair the home on the Home folder step, then try again."
  fi
  exit 1
fi
kept="$(stored)" ||
  vgs_tui_refuse "$log" 1 "jarvis: main-host=read-back-unread" \
    "The Jarvis package took the choice, but VGS could not read it back." "Open Change again to see what the package holds." || exit
[[ $kept == "$wanted" ]] ||
  vgs_tui_refuse "$log" 1 "jarvis: main-host=unkept" \
    "The Jarvis package did not keep that choice." "Close this window and try again." || exit
if [[ -z $wanted ]]; then
  vgs_tui_success "This is the main computer now."
else
  vgs_tui_success "${wanted%%:*} is the main computer now. Requests go there."
fi
