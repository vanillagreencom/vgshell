# Sourced by scripts/sandbox-shots.sh.

# The Jarvis page of the entry-lists scenes (entry-lists.sh, whose helpers
# take its frames): the page at its top, Backup models at two widths and, on
# a tree whose lists open their entries, with one open, then Providers and
# keys, Always allowed and Writing style. The fixtures are the jarvis-setup scene's.
# The page is longer than any window here, and its frames alternate between
# its two ends, so no two that follow each other are the same picture.

scene_entry-lists-jarvis_ships() { scene_ships entry-lists && scene_ships jarvis-setup && ships_plugin vgs.notifications; }

scene_entry-lists-jarvis_plan() {
  scene_use entry-lists jarvis-setup
  need_setup entry-lists-jarvis
}

# The label the page draws for the first Backup model.
entry_lists_backup_name() {
  ipc smoke readInstance "$settings_kind" vgs.settings plugins | py_reply 'import json,sys
row = next(r for r in json.load(sys.stdin) if r["id"] == "vgs.jarvis")
value = row["settings"]["fallbacks"][0]["brain"]
print(next(c["label"] for c in row["settingChoices"]["fallbacks"][0]["brain"] if c["value"] == value))'
}

# `answered` once the Jarvis service has published for this opening of its
# page: it asks the daemon to judge the home again, whose answer writes the
# Writing style over the planted marker, and reads the sign-ins and the chosen
# one's models, whose end can write the settings and with them Providers
# and keys and Always allowed.
entry_lists_jarvis_answered() {
  local values listed probe
  values="$(ipc smoke statusValues vgs.jarvis)" || return
  listed="$(ipc smoke readDescendant service vgs.jarvis Accounts listed)" || return
  probe="$(ipc smoke readDescendant service vgs.jarvis Accounts completion)" || return
  python3 -c 'import json,sys
values, listed, probe = (json.loads(v) for v in sys.argv[1:])
waits = [name for name, on in (("replies", any(row["id"] == "scene-marker" for row in values.get("replyChoices") or [])),
    ("models", listed["kind"] == "reading"), ("sign-ins", probe["kind"] == "starting")) if on]
print("answered" if not waits else "waits=" + ",".join(waits))' "$values" "$listed" "$probe"
}

# Opens the Jarvis page and waits for that answer.
entry_lists_jarvis_open() {
  entry_lists_publish vgs.jarvis replyChoices '[{"id":"scene-marker","label":"Marker"}]'
  entry_lists_page vgs.jarvis
  shots_baseline_safety expect_poll "the Jarvis service has published for its opened page" answered entry_lists_jarvis_answered
}

# The first Backup model opened, on a tree whose lists open their entries.
entry_lists_open_shot() { # NAME
  local name
  [[ -f $tree/shell/Ui/layout/EntryList.qml ]] || return 0
  name="$(entry_lists_backup_name)" && [[ -n $name ]] || { fail "the first Backup model has no name"; return; }
  entry_lists_page vgs.jarvis
  shots_baseline_safety expect_poll "vgs.jarvis draws Backup models before one opens" settled entry_lists_settled "Backup models"
  settings_press --type "$disclosure_row" "$name" Section "Backup models" || { fail "the click on the first Backup model failed"; return; }
  expect_poll "the first Backup model is open" true ipc smoke readMatchingDescendant "$settings_kind" vgs.settings Disclosure text "$name" expanded
  jarvis_anchor_shot "$1" SectionHeader "Backup models" 44
}

scene_entry-lists-jarvis() { # MODE
  local open=()
  [[ ! -f $tree/shell/Ui/layout/EntryList.qml ]] || open=(narrow-jarvis-backups-open wide-jarvis-backups-open)
  entry_lists_run "$1" entry_lists_jarvis narrow-jarvis-backups wide-jarvis-top wide-jarvis-keys wide-jarvis-backups wide-jarvis-allowed wide-jarvis-replies "${open[@]}"
}
entry_lists_jarvis() { # MODE
  local ids=(vgs.notifications vgs.jarvis) shots="entry-lists-$1" accounts="$sandbox/entry-lists-$1-accounts"
  jarvis_backup_choice_accounts plant "$accounts"
  jarvis_setup_requirements || fail "the Jarvis requirement stand-ins are not written"
  if entry_lists_begin "$1" "${ids[@]}"; then
    expect_poll "the Jarvis daemon answers before its list shots" ready jarvis_started
    # Jarvis offers its AI models through the Settings window's own rows.
    entry_lists_window "Backup models"
    expect_poll "Jarvis offers two AI models for the Backup models" True jarvis_brain_choices_ready
    jarvis_backups plant
    settings_close

    narrow_begin
    entry_lists_window narrow
    entry_lists_jarvis_open
    entry_lists_shot "$shots-narrow-jarvis-backups" vgs.jarvis "Backup models" fallbacks 2
    entry_lists_open_shot "$shots-narrow-jarvis-backups-open"
    settings_close
    narrow_end

    # The first opening of the page can save the chosen sign-in's model, and
    # so publish its lists again; this second one finds the model saved, so
    # nothing publishes over what the scene writes after it.
    if entry_lists_wide_window; then
      entry_lists_window wide
      entry_lists_jarvis_open
      shots_baseline_safety expect "the stand-in key list publishes" ok jarvis_plant_key_list
      entry_lists_publish vgs.jarvis alwaysAllow '[{"id":"stand-in-lights","label":"Turn the desk light on or off","actions":["remove"]},{"id":"stand-in-music","label":"Start or stop the music","actions":["remove"]}]'
      entry_lists_publish vgs.jarvis replyChoices '[{"id":"technical","label":"Technical","state":{"tone":"info","text":"Off"},"actions":["on"]},{"id":"style","label":"Style","state":{"tone":"info","text":"Friendly"},"actions":["concise","fun"]}]'
      entry_lists_top "$shots-wide-jarvis-top" vgs.jarvis
      entry_lists_shot "$shots-wide-jarvis-keys" vgs.jarvis "$(jarvis_status_label providerKeys)" providerKeys 4
      entry_lists_shot "$shots-wide-jarvis-backups" vgs.jarvis "Backup models" fallbacks 2
      entry_lists_shot "$shots-wide-jarvis-allowed" vgs.jarvis "Always allowed" alwaysAllow 2
      entry_lists_open_shot "$shots-wide-jarvis-backups-open"
      entry_lists_shot "$shots-wide-jarvis-replies" vgs.jarvis "$(jarvis_status_label replyChoices)" replyChoices 2
      settings_close
    fi
    entry_lists_finish "$1" "${ids[@]}"
    [[ ${entry_lists_found[vgs.jarvis]} != False ]] || expect_poll "the Jarvis daemon is gone after its list shots" absent ipc smoke jarvisProcess
  fi
  jarvis_backup_choice_accounts restore "$accounts"
  jarvis_restore_requirements
}
