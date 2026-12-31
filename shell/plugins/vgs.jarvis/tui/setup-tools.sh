# shellcheck shell=bash
# What Jarvis's setup windows share. A window sources tui.sh first and sets
# `log`, the log its failures name.

# Installs COMMAND, an optional requirement of the manifest, and ends the
# window when it cannot. Its package for this system comes from the core's
# requirement judge, and the core's package runner installs it and rescans, as
# the requirement notice does. KEY starts each keyed log line.
install_tool() { # COMMAND KEY
  local command="$1" key="$2" lib="$VGS_TUI_LIB" tree rows package manager name
  tree="${lib%/bin/lib/tui.sh}"
  [[ $tree != "$lib" && -n ${VGS_PLUGIN_ID:-} ]] ||
    vgs_tui_refuse "$log" 2 "$key=tui=missing" \
      "Open this setup from Jarvis in Plugins or the launcher." || exit
  rows="$(vgs_tui_logged "$log" "$tree/bin/vgshell" plugin requirements --json "$VGS_PLUGIN_ID")" ||
    vgs_tui_refuse "$log" 1 "$key=requirements-unreadable" \
      "VGS could not read the Jarvis requirements." "Close this window and try again." || exit
  package="$(vgs_tui_logged "$log" node -e '
const [rows, command, key] = process.argv.slice(1);
const row = JSON.parse(rows).find(entry => entry.name === command);
if (row === undefined) { process.stderr.write(key + "=undeclared command=" + command + "\n"); process.exit(1); }
process.stdout.write(row.package === null ? "" : row.package.manager + " " + row.package.name);
' "$rows" "$command" "$key")" || { vgs_tui_failed "$log" "VGS could not find $command for this system."; exit 1; }
  [[ -n $package ]] || vgs_tui_refuse "$log" 1 "$key=no-package command=$command" \
    "VGS has no $command package for this system." || exit
  read -r manager name <<<"$package"
  "$tree/bin/vgshell" pkg run install --manager "$manager" "$name" ||
    vgs_tui_refuse "$log" 1 "$key=install-failed command=$command" \
      "$command is not installed." "Read the messages above, then try again." || exit
  command -v "$command" >/dev/null ||
    vgs_tui_refuse "$log" 1 "$key=still-missing command=$command" \
      "$command is installed, but this terminal cannot find it." "Close this window and try again." || exit
  vgs_tui_step "$command installed"
}

# Puts the lines setup-local answers to ARG... in the array `answer`. A refusal
# goes to the log and the screen, and ends the window with its status. The
# verbs that answer write to stderr only when they refuse.
setup_answer() { # ARG...
  local said status=0
  said="$(python3 -I "$VGS_PLUGIN_DIR/setup-local" "$@" 2>&1)" || status=$?
  if ((status == 0)); then
    mapfile -t answer <<<"$said"
    return
  fi
  vgs_tui_split "$log" jarvis-setup printf '%s\n' "$said"
  vgs_tui_failed "$log"
  exit "$status"
}
