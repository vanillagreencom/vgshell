# Sourced by the Launcher smoke row and loading capture. Launcher.qml
# starts reading the user menu after its directory command returns. Hold
# that exact sandbox command so a cold open can be read before the menu is
# available, then let the real command and the real menu read finish.

launcher_menu_hold() {
  local mkdir_bin hold_dir lock_fd
  [[ -z ${launcher_menu_hold_fd:-} ]] || return 1
  mkdir_bin="$(type -P mkdir)" || return 1
  hold_dir="$(mktemp -d -- "$sandbox/launcher-menu.XXXXXX")" || return 1
  {
    printf '#!/usr/bin/env bash\n'
    printf 'if [[ $# == 3 && $1 == -p && $2 == -- && $3 == %q ]]; then\n' "$home/.config/vgshell/launcher"
    printf '  : >%q || exit 1\n' "$hold_dir/entered"
    # The deadline lets the stand-in exit if the driver drops its hold
    # without cleanup. Release does not depend on time.
    printf '  exec flock -w 60 %q %q "$@"\nfi\nexec %q "$@"\n' "$hold_dir/lock" "$mkdir_bin" "$mkdir_bin"
  } >"$hold_dir/mkdir" || return 1
  chmod 755 "$hold_dir/mkdir" || return 1
  exec {lock_fd}>"$hold_dir/lock" || return 1
  if ! flock -n "$lock_fd" || ! ln -T -- "$hold_dir/mkdir" "$shim/mkdir"; then
    exec {lock_fd}>&-
    return 1
  fi
  launcher_menu_hold_dir="$hold_dir"
  launcher_menu_hold_fd="$lock_fd"
}

launcher_menu_hold_state() {
  if [[ -z ${launcher_menu_hold_fd:-} ]]; then
    echo released
  elif [[ -f $launcher_menu_hold_dir/entered ]]; then
    echo held
  else
    echo waiting
  fi
}

launcher_menu_release() {
  local status=0
  [[ -n ${launcher_menu_hold_fd:-} ]] || return 0
  if [[ "$shim/mkdir" -ef "$launcher_menu_hold_dir/mkdir" ]]; then
    rm -- "$shim/mkdir" || status=1
  else
    status=1
  fi
  flock -u "$launcher_menu_hold_fd" || status=1
  exec {launcher_menu_hold_fd}>&-
  unset launcher_menu_hold_fd launcher_menu_hold_dir
  return "$status"
}
