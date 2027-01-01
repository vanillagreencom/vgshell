# Sourced by scripts/sandbox-shots.sh.

# Every list of repeated entries that the user fills, with two made-up
# entries in it, on its own page, in three scenes so that none holds the
# nested slot for long: this one, which owns what they share, takes the
# lists of a plugin's settings; entry-lists-jarvis Jarvis's page; and
# entry-lists-published the lists a plugin publishes, AI Usage's page and the
# keyboard's list in System Settings. The Settings window is as wide as the
# output lets a 2000 pixel token be. Backup models, Trusted networks, with one
# field an entry, and Computers, with ten, also show in one on an output 480
# pixels wide. The settings lists read a planted shell.json; the published
# lists read values the scene writes through each plugin's own status
# provider, so no account, mailbox, drive or network is read for them. Every
# name is invented; the web apps' addresses are the loopback discard port,
# where nothing listens. Each frame is named entry-lists-MODE-WIDTH-LIST in
# all three.

scene_entry-lists_ships() { [[ $manager_scene == settings && $has_tab_pages == true ]] && ships_plugin vgs.capture vgs.vpn vgs.tray vgs.remote-desktop vgs.scratchpads vgs.webapps; }

scene_entry-lists_plan() { need_setup entry-lists; }

# The settings of every list, written over the tree's own item defaults.
entry_lists_plant() {
  user_config_write python3 - "$home/.config/vgshell/shell.json" "$repo/shell/plugins" <<'PYLISTS'
import json, sys
path, plugins = sys.argv[1:]
config = json.load(open(path))
rows = config.setdefault("plugins", [])

def row(id):
    found = next((r for r in rows if r.get("id") == id), None)
    if found is None:
        found = {"id": id}
        rows.append(found)
    return found

def entries(id, key, items):
    spec = json.load(open("%s/%s/manifest.json" % (plugins, id)))["schema"][key]
    row(id)[key] = [dict(spec["defaults"], name=str(n + 1), **item) for n, item in enumerate(items)]

entries("vgs.ai-usage", "hidden", [{"account": "stand-in-studio"}, {"account": "stand-in-archive"}])
entries("vgs.capture", "audioSources", [{"source": "stand-in-desk"}, {"source": "stand-in-lapel"}])
entries("vgs.vpn", "trustedNetworks", [{"network": "0f3e2d1c-4b5a-4968-8776-5a4b3c2d1e0f"}, {"network": "7a1b2c3d-4e5f-4a6b-8c7d-9e0f1a2b3c4d"}])
entries("vgs.remote-desktop", "profiles", [{"host": "studio"}, {"host": "workshop", "screen": "private", "window": "fullscreen"}])
row("vgs.remote-desktop")["seeded"] = True
entries("vgs.scratchpads", "pads", [{}, {"command": "xdg-terminal-exec --app-id=org.vgs.pad.2", "class": "org.vgs.pad.2", "position": "bottom", "entry": "bottom"}])
entries("vgs.webapps", "apps", [{"url": "http://127.0.0.1:9/mail", "title": "Mail"}, {"url": "http://127.0.0.1:9/notes", "title": "Notes"}])
entries("vgs.tray", "pinned", [{"item": "stand-in-sync"}, {"item": "stand-in-chat"}])
entries("vgs.tray", "hidden", [{"item": "stand-in-updater"}, {"item": "stand-in-printer"}])
row("vgs.notifications")["slackPhotos"] = True
row("vgs.keyboard").update(layouts="us,de", variants=",nodeadkeys")
json.dump(config, sys.stdout)
PYLISTS
  expect "the planted entry lists reload" ok ipc shell reloadConfig
  expect_poll "the planted entry lists settle" true ipc smoke configSettled
}

# entry_lists_publish ID KEY JSON: JSON under status KEY of plugin ID.
entry_lists_publish() {
  shots_baseline_safety expect "the $1 status provider is held for $2" held ipc smoke holdStatus service "$1"
  shots_baseline_safety expect "the made-up $1 $2 publish" ok held_status_set "$2" "$3"
}

# How many entries the manager's row of plugin ID holds under KEY, a list
# setting or a published list, once each chosen value has its label;
# `labels` or the report until then.
entry_lists_count() { # ID KEY
  ipc smoke readInstance "$settings_kind" vgs.settings plugins | py_reply 'import json,sys
id, key = sys.argv[1:]
row = next((r for r in json.load(sys.stdin) if r["id"] == id), None)
if row is None:
    print("absent")
elif key in row["schema"]:
    items, choices = row["settings"][key], row["settingChoices"].get(key, [])
    named = all(any(c["value"] == item[field] and c.get("missing") is not True for c in model)
                for item, models in zip(items, choices) for field, model in models.items())
    print(len(items) if named and len(choices) == len(items) else "labels")
else:
    entry = next((s for s in row["status"] if s["key"] == key), None)
    print("absent" if entry is None else len(entry["value"]) if entry["report"] == "reported" else entry["report"])' "$1" "$2"
}

# `settled` once the section headed TITLE is built and neither it nor the
# page's height moves between two reads: the page builds its sections one
# after another, so a later one moves none above it but can still clamp a
# scroll to the page's end.
entry_lists_settled() { # TITLE
  local first second
  first="$(ipc smoke sectionSpan "$settings_kind" vgs.settings "$1") $(settings_scroll)" || return
  sleep 0.3
  second="$(ipc smoke sectionSpan "$settings_kind" vgs.settings "$1") $(settings_scroll)" || return
  if [[ $first == \[* && $first == "$second" ]]; then echo settled; else echo "moves=$first"; fi
}

# Opens page ID, unless it is the one shown: a service can publish again at
# each opening of its page, as Jarvis's does.
entry_lists_page() { # ID
  [[ $(settings_page) != "\"$1\"" ]] || return 0
  expect "Settings opens the $1 page for its lists" ok ipc smoke invokeInstance "$settings_kind" vgs.settings openPlugin "$1"
  expect_poll "the $1 page is shown for its lists" "\"$1\"" settings_page
}

# The page ID at its top.
entry_lists_top() { # NAME ID
  entry_lists_page "$2"
  ipc smoke scrollTo "$settings_kind" vgs.settings 0 >/dev/null || fail "the $2 page did not scroll to its top"
  take "$1"
}

# entry_lists_shot NAME ID TITLE [KEY COUNT]: page ID with its section
# TITLE at the top, and a second frame, NAME-end, with the section's end in
# view where it does not fit the first.
entry_lists_shot() {
  local span end
  entry_lists_page "$2"
  if [[ $# -eq 5 ]]; then shots_baseline_safety expect_poll "$2 holds its $3" "$5" entry_lists_count "$2" "$4"; fi
  shots_baseline_safety expect_poll "$2 draws $3" settled entry_lists_settled "$3"
  # The title stands clear of the fade under the pinned tabs.
  jarvis_anchor_shot "$1" SectionHeader "$3" 44
  # A service that published again under the frame would leave it without
  # the made-up entries.
  if [[ $# -eq 5 ]]; then shots_baseline_safety expect "$2 held its $3 through the frame" "$5" entry_lists_count "$2" "$4"; fi
  span="$(ipc smoke sectionSpan "$settings_kind" vgs.settings "$3")" && [[ $span == \[* ]] || { fail "the $2 section $3 is unreadable: ${span:-unread}"; return; }
  end="$(python3 -c 'import json,sys
top, bottom, y, height = json.loads(sys.argv[1])
print(int(bottom - height + 12) if bottom > y + height + 1 else "fits")' "$span")" || { fail "the $2 section $3 has no span: $span"; return; }
  [[ $end != fits ]] || return 0
  ipc smoke scrollTo "$settings_kind" vgs.settings "$end" >/dev/null || fail "the scroll to the end of $3 failed"
  take "$1-end"
}

entry_lists_wide_window() {
  python3 - "$theme_file" <<'PYWIDE' || { fail "the wide window token is not written"; return 1; }
import json, os, sys
path = sys.argv[1]
doc = json.load(open(path))
doc.setdefault("tokens", {}).setdefault("size", {}).setdefault("window", {}).update({"width": 2000, "heightShare": 0.8})
with open(path + ".tmp", "w") as out:
    json.dump(doc, out)
os.replace(path + ".tmp", path)
PYWIDE
  expect_poll "the wide window token is published" 2000 ipc smoke themeValue size.window.width
}

# entry_lists_run MODE BODY FRAME...: BODY, one scene's steps, then a failure
# unless it reached entry_lists_finish and took each FRAME, WIDTH-LIST of its
# name. A scene whose device fakes are not measured ran no step and says
# so itself. The runner owns expansion errors that stop the scene loop.
entry_lists_state=""
entry_lists_run() {
  local mode="$1" body="$2" frame
  shift 2
  entry_lists_state=started
  printf 'entry-lists: scene=%s mode=%s state=started\n' "$body" "$mode"
  "$body" "$mode"
  printf 'entry-lists: scene=%s mode=%s state=%s\n' "$body" "$mode" "$entry_lists_state"
  [[ $entry_lists_state != unmeasured ]] || return 0
  [[ $entry_lists_state == finished ]] || fail "$body stopped before its end"
  for frame; do
    grep -q "^entry-lists-$mode-$frame"$'\t' "$SHOT_DIR/shots.tsv" || fail "$body took no frame entry-lists-$mode-$frame"
  done
}

# entry_lists_begin MODE ID...: the user file with every list planted and each
# ID on; entry_lists_finish MODE ID... puts back what the first found. The
# scene files are sourced inside a function, so the array is declared global.
declare -gA entry_lists_found=()
entry_lists_begin() {
  local mode="$1" id
  shift
  devices_ready entry-lists || { entry_lists_state=unmeasured; return 1; }
  for id; do
    entry_lists_found[$id]="$(plugin_enabled "$id")" || { fail "$id's enablement is unreadable before its list shots"; return 1; }
  done
  cp -p -- "$home/.config/vgshell/shell.json" "$sandbox/entry-lists-$mode-shell.json" || { fail "the user file could not be kept before the list shots"; return 1; }
  automations_stand_ins "$sandbox/entry-lists-$mode-systemd"
  tree_rescan "the stand-ins for the entry lists are scanned"
  entry_lists_plant || fail "the planted entry lists are not written"
  for id; do
    expect "enabling $id for its list shots is allowed" ok ipc shell setPluginEnabled "$id" true
    [[ $id == vgs.system ]] || expect_poll "$id is built for its list shots" True record_exists "$id"
  done
  close_notices
  # A plugin with nothing set up can send a toast, which would cover a page.
  expect "no toast covers the list shots" on notes silence on
}
entry_lists_finish() {
  local mode="$1" id
  shift
  set_mode "$mode"
  expect "toasts show again after the list shots" off notes silence off
  for id; do
    [[ ${entry_lists_found[$id]} != False ]] || expect "$id turns off after its list shots" ok ipc shell setPluginEnabled "$id" false
  done
  user_config_restore "$sandbox/entry-lists-$mode-shell.json" || fail "the user file from before the list shots could not be put back"
  expect "the user file from before the list shots reloads" ok ipc shell reloadConfig
  expect_poll "the settings settle after the list shots" true ipc smoke configSettled
  automations_stand_ins_restore "$sandbox/entry-lists-$mode-systemd"
  entry_lists_state=finished
}
entry_lists_window() { # LABEL
  expect "the Settings window opens for the $1 lists" ok ipc shell summon "$settings_kind" vgs.settings '{}'
  expect_poll "the Settings window maps for the $1 lists" 1 settings_count
}

entry_lists_networks() { # PREFIX
  entry_lists_publish vgs.vpn networkChoices '[{"value":"0f3e2d1c-4b5a-4968-8776-5a4b3c2d1e0f","label":"Fixture Wi-Fi"},{"value":"7a1b2c3d-4e5f-4a6b-8c7d-9e0f1a2b3c4d","label":"Hotel Wi-Fi"}]'
  entry_lists_shot "$1-vpn-trusted" vgs.vpn "Trusted networks" trustedNetworks 2
}
entry_lists_computers() { # PREFIX
  entry_lists_publish vgs.remote-desktop hosts '[{"value":"studio","label":"studio"},{"value":"workshop","label":"workshop"}]'
  entry_lists_shot "$1-remote-desktop-computers" vgs.remote-desktop Computers profiles 2
}

# A page that fits its window whole is one picture wherever it is scrolled,
# and a frame that equals the one before it is refused as stale (shot.sh), so
# two frames of one such page have another page's frame between them.
scene_entry-lists() { # MODE
  entry_lists_run "$1" entry_lists_settings narrow-vpn-trusted narrow-remote-desktop-computers \
    wide-tray-pinned wide-capture-audio wide-tray-hidden wide-vpn-trusted wide-remote-desktop-computers wide-scratchpads-pads wide-webapps-apps
}
entry_lists_settings() { # MODE
  local ids=(vgs.capture vgs.vpn vgs.tray vgs.remote-desktop vgs.scratchpads vgs.webapps vgs.notifications) shots="entry-lists-$1"
  # The Web Apps service writes a launcher entry for each app and opens
  # none; no host browser entry stays in its reach.
  webapps_shadows_plant || { fail "the host browser entries could not be shadowed"; webapps_shadows_remove; return; }
  entry_lists_begin "$1" "${ids[@]}" || { webapps_shadows_remove; return 0; }

  narrow_begin
  entry_lists_window narrow
  entry_lists_networks "$shots-narrow"
  entry_lists_computers "$shots-narrow"
  settings_close
  narrow_end

  if entry_lists_wide_window; then
    local pinned="Always shown" hidden="Never shown" sources="More sound sources"
    ! tree_has shell/plugins/vgs.tray/manifest.json '"label": "Pinned icons"' || pinned="Pinned icons" hidden="Hidden icons"
    ! tree_has shell/plugins/vgs.capture/manifest.json '"label": "Extra audio sources"' || sources="Extra audio sources"
    entry_lists_window wide
    entry_lists_publish vgs.tray items '[{"value":"stand-in-sync","label":"Folder sync"},{"value":"stand-in-chat","label":"Chat"},{"value":"stand-in-updater","label":"Updater"},{"value":"stand-in-printer","label":"Printer"}]'
    entry_lists_shot "$shots-wide-tray-pinned" vgs.tray "$pinned" pinned 2
    entry_lists_publish vgs.capture audioSources '[{"value":"stand-in-desk","label":"Desk microphone"},{"value":"stand-in-lapel","label":"Lapel microphone"}]'
    entry_lists_shot "$shots-wide-capture-audio" vgs.capture "$sources" audioSources 2
    entry_lists_shot "$shots-wide-tray-hidden" vgs.tray "$hidden" hidden 2
    entry_lists_networks "$shots-wide"
    entry_lists_computers "$shots-wide"
    entry_lists_shot "$shots-wide-scratchpads-pads" vgs.scratchpads Pads pads 2
    entry_lists_shot "$shots-wide-webapps-apps" vgs.webapps "Web apps" apps 2
    settings_close
  fi

  entry_lists_finish "$1" "${ids[@]}"
  webapps_shadows_remove
}
