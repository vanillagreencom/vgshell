# Sourced by scripts/sandbox-shots.sh.

scene_tailscale-section_ships() { ships_plugin vgs.tailscale; }

# The Tailscale System Settings section, in the actual holder window:
# the v2 design's top, inline exit countries, network devices, sign-out
# question, peer DNS menu and end, signed out and service off, plus its
# missing-tool setup.
# Each capture records the published state, visible sections, focus and
# window scroll position in tailscale-section-states.tsv.
tailscale_section_named() { ipc smoke readMatchingDescendant window vgs.tailscale "$1" objectName "$2" "$3"; }

tailscale_section_take() { # MODE NAME CAPTION [posed]
  local values sections focus scroll
  # As take does, an unreadable state skips the shot and records it failed.
  values="$(ipc smoke statusValues vgs.tailscale)" \
    && sections="$(ipc smoke itemValues window vgs.tailscale Section 'title,visible')" \
    && focus="$(ipc smoke activeFocusItem window vgs.tailscale)" \
    && scroll="$(ipc smoke viewHolding window vgs.system "$tailscale_poll_label")" \
    || { fail "shot tailscale-section-$1-$2 not taken: its state is unreadable"; return; }
  printf '%s\t%s\t%s\tstate=%s sections=%s focus=%s scroll=%s\n' "$1" "tailscale-section-$1-$2.png" "$3" "$values" "$sections" "$focus" "$scroll" >>"$SHOT_DIR/tailscale-section-states.tsv" \
    || { fail "shot tailscale-section-$1-$2 not taken: its tailscale-section-states.tsv line was not written"; return; }
  if [[ ${4:-} == posed ]]; then take_posed "tailscale-section-$1-$2"; else take "tailscale-section-$1-$2"; fi
}

# The shots of scene_tailscale-section, over its stand-in and its DIR of
# markers. A failed step stops them as one stops tailscale_shot_views.
tailscale_section_shots() { # MODE DIR
  local mode="$1" dir="$2"
  expect "the section window summons" ok ipc shell summon window vgs.system '{"pane":"vgs.tailscale"}'
  expect_poll "the section mounts the design tailnet" '["running", 2]' tailscale_shot_read
  tailscale_section_take "$mode" top "System Settings › Tailscale · Top"

  park_pointer
  click_in "window:System Settings" window vgs.tailscale IconButton "Sign out" || fail "the section's Sign out click failed"
  expect_poll "the section sign-out question opens" true tailscale_section_named Dialog tailscale-sign-out-prompt visible
  expect_poll "the question opens on Cancel" '["Button","Cancel"]' ipc smoke activeFocusItem window vgs.tailscale
  park_pointer
  tailscale_section_take "$mode" sign-out-confirm "System Settings › Tailscale · Sign-out confirmation" posed
  type_keys -k Return || fail "Cancel on the section question failed"
  expect_poll "Cancel closes the section question" false tailscale_section_named Dialog tailscale-sign-out-prompt visible

  local exit_y
  exit_y="$(ipc smoke revealScopedText window vgs.system Section "Exit node" TextField "")" || { fail "the section exit-node field is unreadable"; return; }
  [[ $exit_y =~ ^[0-9.]+$ ]] || { fail "the section exit-node field did not scroll: $exit_y"; return; }
  tailscale_section_take "$mode" exit-node "System Settings › Tailscale · Exit node overview"
  if tree_has shell/plugins/vgs.tailscale/ExitNodes.qml 'property bool inlineCountries'; then
    expect "Sweden scrolls into the section" shown tailscale_section_reveal "$disclosure_row" Sweden
    click_item "window:System Settings" window vgs.tailscale "$disclosure_row" Sweden || fail "Sweden's exit Disclosure click failed"
  else
    expect "Sweden scrolls into the earlier section" shown tailscale_section_reveal DeviceRow Sweden
    click_item "window:System Settings" window vgs.tailscale DeviceRow Sweden || fail "Sweden's exit country click failed"
  fi
  tailscale_section_take "$mode" country-cities "System Settings › Tailscale · Sweden expanded"
  # Network devices: pixel is the one device no exit node list repeats, so
  # revealing it scrolls the section's own rows into view.
  expect "the network devices scroll into the section" shown tailscale_section_reveal DeviceRow pixel
  park_pointer
  tailscale_section_take "$mode" network-devices "System Settings › Tailscale · Network devices"
  if ! tree_has shell/plugins/vgs.tailscale/ExitNodes.qml 'property bool inlineCountries'; then
    expect "the earlier section reveals its country Back control" shown tailscale_section_reveal IconButton Back
    click_in "window:System Settings" window vgs.tailscale IconButton Back || fail "the earlier section's Back click failed"
  fi
  expect "the section scrolls to its last setting" scrolled tailscale_shot_end
  tailscale_section_take "$mode" end "System Settings › Tailscale · End"
  if tree_has shell/plugins/vgs.tailscale/TailscaleBody.qml 'Copy DNS name'; then
    expect "gateway scrolls into the section" shown tailscale_section_reveal DeviceRow gateway
    click_item "window:System Settings" window vgs.tailscale DeviceRow gateway || fail "the section's gateway row click failed"
    expect "the menu shot keeps Bar icon in view" scrolled tailscale_shot_end
    type_keys -M shift -k F10 -m shift || fail "the section's gateway menu key failed"
    park_pointer
    tailscale_section_take "$mode" peer-menu "System Settings › Tailscale · Gateway Copy DNS name menu" posed
    type_keys -k Escape || fail "closing the gateway menu failed"
  fi

  if [[ -f $dir/original-helper ]]; then tailscale_second_shots window "$mode" "$dir"; fi

  device_reply tailscale 1 "" status --json
  expect "the section reads a failed request" ok ipc vgs.tailscale invoke refresh ""
  expect_poll "the section shows the retry action" '"Try again"' tailscale_section_named Callout tailscale-problem linkText
  tailscale_section_top >/dev/null
  tailscale_section_take "$mode" no-answer "System Settings › Tailscale · Try again"

  device_reply tailscale 0 "$(<"$(tailscale_fixture logged-out.json)")" status --json
  device_reply tailscale 0 "$(<"$(tailscale_fixture accounts-signed-out.json)")" switch --list --json
  expect "the section reads signed out" ok ipc vgs.tailscale invoke refresh ""
  expect_poll "the section publishes signed out" '["signed-out", "Signed out"]' tailscale_flyout_published
  tailscale_section_top >/dev/null
  tailscale_section_take "$mode" signed-out "System Settings › Tailscale · Signed out"

  : >"$dir/service-off"
  device_reply systemctl 3 "" is-active --quiet tailscaled.service
  tree_rescan "the section shots probe the stopped service"
  expect "the section reads service off" ok ipc vgs.tailscale invoke refresh ""
  expect_poll "the section publishes service off" '["service-off", "The Tailscale service is off."]' tailscale_flyout_published
  expect_poll "the section offers Enable" enable tailscale_flyout_setup
  tailscale_section_top >/dev/null
  tailscale_section_take "$mode" service-off "System Settings › Tailscale · Service off"

}

tailscale_section_top() { ipc smoke scrollTo window vgs.system 0; }

tailscale_section_reveal() { # TYPE TEXT
  ipc smoke revealText window vgs.system "$1" "$2" | py_reply 'import sys; value=sys.stdin.read().strip(); print("shown" if value.replace(".", "", 1).isdigit() else value)'
}

scene_tailscale-section() { # MODE
  local mode="$1" dir="$sandbox/tailscale-section-shot" link="$devices_system_root/usr/bin/tailscale"
  devices_ready tailscale-section-shot || return 0
  device_reply tailscale 0 '1.104.1' --version
  mkdir -p -- "$dir"
  rm -f -- "${dir:?}/service-off"
  {
    printf '#!/usr/bin/env bash\nsaved=%q text=%q marker=%q\n' "$(sentinel_saved "$shim/tailscale")" "$(tailscale_fixture service-off.txt)" "$dir/service-off"
    cat <<'TSSECTION'
if [[ "$*" == "status --json" && -e $marker ]]; then
  "$saved" "$@" >/dev/null 2>&1 || true
  cat -- "$text" >&2
  exit 1
fi
exec "$saved" "$@"
TSSECTION
  } | sentinel_stand_over "$shim/tailscale"
  device_reply tailscale 0 "$(<"$(tailscale_fixture sheet.json)")" status --json
  device_reply tailscale 0 "$(<"$(tailscale_fixture accounts.json)")" switch --list --json
  device_reply tailscale 0 "$(<"$(tailscale_fixture suggest.txt)")" exit-node suggest
  device_reply tailscale 0 "$(id -un)" get operator
  device_reply systemctl 0 "" is-active --quiet tailscaled.service
  device_reply systemctl 0 loaded show --property=LoadState --value tailscaled.service
  device_reply systemctl 0 $'LoadState=not-found\nActiveState=inactive' --user show \
    --property=LoadState,ActiveState,InvocationID,ControlGroup,ExecStart,PartOf,Transient,Triggers vgs-tailscale-second.service
  if [[ $repo == "$sandbox/repo" && -f $repo/shell/plugins/vgs.tailscale/bin/second-network ]]; then
    tailscale_second_fixture "$dir" || { fail "the second network fixture could not be installed"; return; }
  fi
  shots_baseline_safety expect "the section shots resolve system steps in the fakes' tree" prefixed devices_system_tree
  ln -sfn -- "$shim/tailscale" "$link"
  expect "Tailscale enables for its section shots" ok ipc shell setPluginEnabled vgs.tailscale true
  expect "System enables for the Tailscale section shots" ok ipc shell setPluginEnabled vgs.system true
  tree_rescan "the section shots read the design tailnet"
  expect_poll "the section shots read the running tailnet" '["running", "Connected through Stockholm, Sweden"]' tailscale_flyout_published
  tailscale_section_shots "$mode" "$dir"
  rm -f -- "${dir:?}/service-off" "${link:?}"
  sentinel_restore "$shim/tailscale"
  mv -- "$shim/tailscale" "$dir/hidden-tailscale"
  if [[ $(shell_resolves tailscale) != none ]]; then
    fail "the missing Tailscale scene found a command outside its stand-in"
  else
    ok "the missing Tailscale scene resolves no host command"
    tree_rescan "the section shots find Tailscale missing"
    expect_poll "the section publishes missing" '["missing", "Tailscale is not installed."]' tailscale_flyout_published
    tailscale_section_top >/dev/null
    tailscale_section_take "$mode" missing "System Settings › Tailscale · Not installed"
  fi
  mv -- "$dir/hidden-tailscale" "$shim/tailscale"
  expect "System closes after the section shots" ok ipc shell hide window vgs.system
  tailscale_shot_finish
  if [[ -f $dir/original-helper ]]; then tailscale_second_restore "$dir"; fi
  device_reply_clear systemctl
  tree_rescan "the section shots release their system-step fixtures"
}
