#!/usr/bin/env bash
# hyprpm owns binaries and elevation; the core alone writes configuration.
set -euo pipefail
finish() { printf 'layer-glass: category=%s\n' "$1"; [[ $# == 1 ]] || printf '%s\n' "$2" >&2; exit "${3:-1}"; }
[[ $# == 1 && $1 =~ ^(prepare|rebuild|enable|disable)$ ]] || finish invalid-request 'Open Appearance → Glass and try again.' 2
[[ -n ${VGS_TUI_LIB:-} ]] || finish presenter-missing 'Open this setup from Appearance → Glass.' 2
root=${VGS_TUI_LIB%/bin/lib/tui.sh}
[[ $root != "$VGS_TUI_LIB" ]] || finish presenter-missing 'Open this setup from Appearance → Glass.' 2
# shellcheck source=/dev/null
source "$VGS_TUI_LIB"
verb=$1
for tool in hyprpm hyprctl python3 node; do
  command -v "$tool" >/dev/null || finish missing-tool "VGS needs $tool for Lens effect. To install $tool, turn on Lens effect again in Appearance → Glass."
done
if [[ $verb == prepare || $verb == rebuild ]]; then
  for tool in cpio cmake pkg-config g++ gcc git; do
    command -v "$tool" >/dev/null || finish missing-tool "VGS needs $tool for Lens effect. To install $tool, turn on Lens effect again in Appearance → Glass."
  done
fi

# The public inventory grammar and enable/disable reconciliation are from
# https://github.com/hyprwm/Hyprland/blob/v0.57.1/hyprpm/src/core/PluginManager.cpp
# listAllPlugins / ensurePluginsLoadState. The latter touches every managed
# plugin, so unrelated enabled and loaded sets must already agree.
snapshot() {
  local manager loaded parsed
  manager=$(hyprpm list) || finish manager-unread 'VGS could not read the list of your Hyprland plugins. Choose Check again in Appearance → Glass.'
  loaded=$(hyprctl -j plugin list) || finish compositor-unread 'VGS could not see which Hyprland plugins are running. Choose Check again in Appearance → Glass.'
  loaded=$(node - "$root" "$loaded" <<'JS'
const path = require("path");
const root = process.argv[2];
const state = require(path.join(root, "bin/lib/qml-library.js")).load(path.join(root, "shell/Core/HyprlandState.js"));
const read = state.layerGlassRead("plugins", process.argv[3], "");
if (!read.ok) process.exit(1);
process.stdout.write(JSON.stringify(read.value.map(row => row.name)));
JS
  ) || finish compositor-format 'VGS could not see which Hyprland plugins are running. Choose Check again in Appearance → Glass.'
  parsed=$(python3 - "$manager" "$loaded" <<'PY'
import json, re, sys
try:
    lines = re.sub(r'\x1b\[[0-9;]*m', '', sys.argv[1]).splitlines()
    entries, pending, repository, repositories = {}, None, None, []
    if lines and lines[0] == "→ The hyprpm state store doesn't exist. Creating now...":
        lines = lines[1:]
    for line in lines:
        if not line:
            continue
        match = re.fullmatch(r'→ Repository (.+) \(by .+\):', line)
        if match:
            if pending is not None:
                raise ValueError('incomplete-entry')
            repository = match[1]
            repositories.append(repository)
        elif re.fullmatch(r'  │ Plugin [^\s]+', line) and repository is not None and pending is None:
            pending = line.removeprefix('  │ Plugin ')
            if pending in entries:
                raise ValueError('duplicate-manager-name')
        elif pending is not None and line in ('  └─ enabled: true', '  └─ enabled: false', '  └─ enabled: Plugin failed to build'):
            entries[pending] = {'  └─ enabled: true': 'enabled', '  └─ enabled: false': 'disabled', '  └─ enabled: Plugin failed to build': 'failed'}[line]
            if pending == 'hyprglass' and repository != 'HyprGlass':
                raise ValueError('foreign-repository')
            pending = None
        else:
            raise ValueError('manager-format')
    if pending is not None:
        raise ValueError('incomplete-entry')
    loaded = json.loads(sys.argv[2])
    names = set(loaded)
    if len(names) != len(loaded):
        raise ValueError('duplicate-loaded-name')
    unrelated_loaded = names - {'hyprglass'}
    unrelated_enabled = {n for n, state in entries.items() if state == 'enabled'} - {'hyprglass'}
    if unrelated_loaded != unrelated_enabled:
        raise ValueError('unrelated-plugin-conflict')
    if 'hyprglass' in names and entries.get('hyprglass') not in ('enabled', 'disabled', 'failed'):
        raise ValueError('unmanaged-plugin')
    unrelated = any(n != 'HyprGlass' for n in repositories) or any(n != 'hyprglass' for n in entries)
    print(entries.get('hyprglass', 'absent'), 'loaded' if 'hyprglass' in names else 'unloaded', 'other' if unrelated else 'only')
except (ValueError, TypeError) as error:
    print('layer-glass: category=' + str(error), file=sys.stderr)
    sys.exit(1)
PY
  ) || finish preflight-refused 'VGS stopped before changing anything, because your Hyprland plugins are in a state it does not know. The lines above say more.'
  read -r managed observed inventory <<<"$parsed"
}
mutate() {
  local status=0
  snapshot
  # update has no repository argument (hyprpm v0.57.1 main.cpp). Never
  # rebuild, update or load another repository as part of this request.
  [[ $1 != update || $inventory == only ]] || finish unrelated-rebuild 'VGS stopped, because this would also rebuild your other Hyprland plugins. Nothing was changed.'
  [[ $1 != enable || $observed == loaded ]] || finish not-loaded 'The setup did not finish. Turn on Lens effect again in Appearance → Glass.'
  vgs_tui_commands "hyprpm $*"
  hyprpm "$@" || status=$?
  [[ $status != 130 ]] || finish interrupted 'The setup was stopped before the end. Choose Check again in Appearance → Glass.' 130
  [[ $status == 0 ]] || finish manager-failed 'This step failed. The lines above say why.'
  snapshot
}
snapshot
vgs_tui_header 'Lens effect'
if [[ $verb == disable ]]; then
  printf '%s\n' 'This turns off hyprglass, the Hyprland plugin behind Lens effect. If you also use hyprglass outside VGS, that stops too. The plugin stays installed.'
elif [[ $verb == enable ]]; then
  [[ $managed != absent && $observed == loaded ]] || finish not-loaded 'The setup did not finish. Turn on Lens effect again in Appearance → Glass.'
  printf '%s\n' 'If you turn Lens effect off later, hyprglass also stops outside VGS.'
else
  printf '%s\n' 'Lens effect uses hyprglass, a plugin for Hyprland. If you turn Lens effect off later, hyprglass also stops outside VGS.'
fi
if [[ $verb == rebuild || ( $verb == prepare && ( $managed == absent || $managed == failed ) ) ]]; then
  [[ $inventory == only ]] || finish unrelated-rebuild 'VGS stopped, because this would also rebuild your other Hyprland plugins. Nothing was changed.'
  printf '%s\n' 'VGS downloads hyprglass from github.com/hyprnux/hyprglass and builds it for your version of Hyprland. It is not made by VGS, and it runs inside Hyprland.'
fi
case $verb in
  prepare) question='Turn on Lens effect?' ;;
  enable) question='Finish turning on Lens effect?' ;;
  rebuild) question='Rebuild Lens effect?' ;;
  disable) question='Turn off Lens effect?' ;;
esac
answer=0
vgs_tui_confirm "$question" --default=false || answer=$?
case $answer in
  0) ;;
  1) finish canceled 'Nothing was changed.' 10 ;;
  130) finish interrupted 'The setup was stopped before the end. Choose Check again in Appearance → Glass.' 130 ;;
  *) finish consent-unavailable 'VGS could not read your answer. Nothing was changed.' ;;
esac
if [[ $verb == disable ]]; then
  if [[ $managed != absent ]]; then mutate disable hyprglass; fi
  [[ $observed == unloaded ]] || finish residual-load 'Lens effect is still running. Turn it off again in Appearance → Glass.'
elif [[ $verb == enable ]]; then
  # Enabling reconciles every managed plugin. Only register a target the
  # core already loaded and configured; reconciliation then skips its load.
  [[ $managed != absent && $observed == loaded ]] || finish not-loaded 'The setup did not finish. Turn on Lens effect again in Appearance → Glass.'
  if [[ $managed != enabled ]]; then mutate enable hyprglass; fi
  [[ $observed == loaded && $managed == enabled ]] || finish not-enabled 'VGS could not check that Lens effect is on. Choose Check again in Appearance → Glass.'
elif [[ $verb == rebuild || $managed == absent || $managed == failed ]]; then
  # update reconciles enabled entries, including a failed build's hidden
  # enabled flag. Disable every existing target before either update path.
  if [[ $managed != absent ]]; then
    mutate disable hyprglass
  fi
  [[ $observed == unloaded ]] || finish residual-load 'Lens effect is still running. Turn it off again in Appearance → Glass.'
  if [[ $verb == rebuild ]]; then mutate update --force; else mutate update; fi
  if [[ $managed == absent ]]; then mutate add https://github.com/hyprnux/hyprglass; fi
  [[ $managed != failed && $managed != absent ]] || finish build-failed 'Lens effect could not be built. The lines above say why.'
  [[ $managed == disabled && $observed == unloaded ]] || finish unexpected-load 'The setup did not finish. Choose Check again in Appearance → Glass.'
fi
finish manager-complete 'VGS finishes the rest by itself.' 0
