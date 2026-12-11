# Sourced by scripts/sandbox-shots.sh.

scene_jarvis-homes_ships() { ships_plugin vgs.jarvis vgs.launcher; }
scene_jarvis-homes_plan() { need_setup launcher; }
scene_jarvis-homes_prelaunch() { scene_launcher_prelaunch; }
scene_jarvis-homes_start() { scene_launcher_start; }

# The launcher's categories at one Jarvis home and at two, then the
# entry's rows at two, each cropped to the launcher's card. The daemon
# runs with the sandbox HOME, which holds two homes Setup set up, and its
# remembered homes start as one folder that is gone, as the owner's
# computer held. A tree that offers only folders that exist, and the entry
# only when there is a choice, draws no entry at one home; an older tree
# draws it with the gone folder among its rows. The entry's label is the
# tree's own.
scene_jarvis-homes() { # MODE
  local config="$home/.config/vgshell/shell.json" state="$home/.local/state/vgshell/jarvis"
  local one="$home/Assistant" two="$home/Work/Assistant" saved="$sandbox/jarvis-homes-$1" label stage folder
  label="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["menu"]["homes"]["label"])' "$repo/shell/plugins/vgs.jarvis/manifest.json")" ||
    { fail "the tree's Jarvis home entry label is unreadable"; return 1; }
  cp -- "$config" "$saved-config.json"
  rm -f -- "$saved-homes.json"
  [[ ! -e $state/homes.json ]] || cp -- "$state/homes.json" "$saved-homes.json"
  rm -rf -- "${one:?}" "${home:?}/Work" "${home:?}/Old"
  for folder in "$one" "$two"; do
    "$node_bin" -e 'require(process.argv[1]).jarvisHome(process.argv[2], process.argv[3], { lock: false })' \
      "$repo/scripts/fixtures/jarvis/home.js" "$folder" "$repo" || { fail "the Jarvis home fixture $folder is not made"; return 1; }
  done
  mkdir -p -- "$state"
  python3 -c 'import json,sys; print(json.dumps({"homes": [sys.argv[1]]}))' "$home/Old/Assistant" >"$state/homes.json" ||
    { fail "the remembered Jarvis homes are not written"; return 1; }
  jarvis_home_lease_on || fail "the Jarvis daemon's sandbox HOME lease is not written"
  jarvis_home_setting "$config" "~/Assistant"
  expect "enabling vgs.jarvis is allowed" ok ipc shell setPluginEnabled vgs.jarvis true
  expect_poll "the Jarvis daemon answers hello" ready jarvis_started
  for _ in $(seq 1 25); do [[ $(notice_shown) != null ]] && break; sleep 0.2; done
  close_notices
  for stage in one two; do
    if [[ $stage == two ]]; then
      jarvis_home_setting "$config" "~/Work/Assistant"
      expect_poll "the daemon offers the second home" True jarvis_homes_offered "~/Work/Assistant"
    else
      expect_poll "the daemon offers the first home" True jarvis_homes_offered "~/Assistant"
    fi
    expect "the launcher summons at $stage home(s)" ok ipc vgs.launcher invoke summon '{}'
    expect_poll "the launcher holds the keyboard at $stage home(s)" true ipc smoke activeFocusIn overlay vgs.launcher
    type_keys -M ctrl -k b -m ctrl || fail "showing the launcher's categories failed"
    expect_poll "the launcher lists its categories at $stage home(s)" True launcher_listed
    take "jarvis-homes-$1-$stage"
    record_item "jarvis-homes-$1-$stage" "$(launcher_card_box)"
    expect "the launcher closes at $stage home(s)" ok ipc shell hide overlay vgs.launcher
    expect_poll "the launcher is gone at $stage home(s)" 0 layer_count "$(material_ns vgs:overlay)"
  done
  expect "the launcher searches for the Jarvis home entry" ok ipc shell summon overlay vgs.launcher '{"query":"jarvis home"}'
  expect_poll "the launcher holds the keyboard for the entry" true ipc smoke activeFocusIn overlay vgs.launcher
  expect_poll "the search finds the entry" True jarvis_homes_listed menu "$label"
  jarvis_homes_pick menu "$label" || fail "opening the Jarvis home entry failed"
  expect_poll "the entry lists the second home" True jarvis_homes_listed plugin "~/Work/Assistant"
  take "jarvis-homes-$1-two-rows"
  record_item "jarvis-homes-$1-two-rows" "$(launcher_card_box)"
  expect "the launcher closes after the entry" ok ipc shell hide overlay vgs.launcher
  expect_poll "the launcher is gone after the entry" 0 layer_count "$(material_ns vgs:overlay)"
  expect "disabling vgs.jarvis is allowed" ok ipc shell setPluginEnabled vgs.jarvis false
  expect_poll "vgs.jarvis is gone" absent ipc smoke jarvisProcess
  user_config_restore "$saved-config.json"
  expect "the configuration from before the scene is delivered" ok ipc shell reloadConfig
  jarvis_home_lease_off
  if [[ -e $saved-homes.json ]]; then cp -- "$saved-homes.json" "$state/homes.json"; else rm -f -- "$state/homes.json"; fi
  rm -rf -- "${one:?}" "${home:?}/Work"
}

# Whether the Home folder choices offer FOLDER, which every homes message
# the daemon sends after it remembers the folder carries.
jarvis_homes_offered() { # FOLDER
  ipc smoke jarvisProcess | py_reply 'import json,sys; print(any(c["value"] == sys.argv[1] for c in json.load(sys.stdin)["status"].get("homes") or []))' "$1"
}
jarvis_homes_listed() { # KIND LABEL
  launcher_rows | python3 -c 'import json,sys; t=sys.stdin.read(); print(t.startswith("[") and any(r[0] == sys.argv[1] and r[1] == sys.argv[2] for r in json.loads(t)))' "$1" "$2"
}
# Down to the row KIND LABEL, then Return on it.
jarvis_homes_pick() { # KIND LABEL
  local index n keys=()
  index="$(launcher_rows | python3 -c 'import json,sys; r=[i for i, x in enumerate(json.load(sys.stdin)) if x[0] == sys.argv[1] and x[1] == sys.argv[2]]; print(r[0] if r else "none")' "$1" "$2")" || return 1
  [[ $index =~ ^[0-9]+$ ]] || return 1
  for ((n = 0; n < index; n++)); do keys+=(-k Down); done
  if ((index > 0)); then type_keys "${keys[@]}" || return 1; fi
  type_keys -k Return
}
