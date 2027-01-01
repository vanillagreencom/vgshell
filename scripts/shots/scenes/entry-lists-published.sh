# Sourced by scripts/sandbox-shots.sh.

# The entry-lists scenes' lists that a plugin publishes, and the keyboard's
# (entry-lists.sh, whose helpers take their frames): folder pairs, muted
# programs, Slack workspaces and Keyboard layouts; and AI Usage's page at its
# top, with its hidden accounts and with that list empty.

scene_entry-lists-published_ships() { scene_ships entry-lists && ships_plugin vgs.ai-usage vgs.google-drive vgs.agent-debug vgs.notifications vgs.keyboard vgs.system; }

scene_entry-lists-published_plan() {
  scene_use entry-lists
  need_setup entry-lists-published
}

entry_lists_catalog() { ipc smoke statusValues vgs.keyboard | py_reply 'import json,sys; print(json.load(sys.stdin).get("catalog", {}).get("state", "absent"))'; }

scene_entry-lists-published() { # MODE
  entry_lists_run "$1" entry_lists_published wide-ai-usage-top wide-google-drive-pairs wide-ai-usage-hidden wide-agent-debug-muted wide-ai-usage-hidden-empty wide-notifications-slack wide-keyboard-sources
}
entry_lists_published() { # MODE
  local ids=(vgs.ai-usage vgs.google-drive vgs.agent-debug vgs.notifications vgs.keyboard vgs.system) shots="entry-lists-$1"
  entry_lists_begin "$1" "${ids[@]}" || return 0
  if entry_lists_wide_window; then
    entry_lists_window wide
    entry_lists_publish vgs.ai-usage accounts '[{"value":"stand-in-studio","label":"Studio"},{"value":"stand-in-archive","label":"Archive"},{"value":"stand-in-travel","label":"Travel"}]'
    entry_lists_top "$shots-wide-ai-usage-top" vgs.ai-usage
    entry_lists_publish vgs.google-drive pairs '[{"id":"stand-in-recipes","label":"Recipes","secondary":"My Drive/Recipes ⇄ ~/Recipes","state":{"tone":"ok","text":"Up to date"},"actions":["remove"]},{"id":"stand-in-photos","label":"Photos","secondary":"My Drive/Photos ⇄ ~/Pictures/Photos","state":{"tone":"warning","text":"Needs setup"},"actions":["initialize","remove"]}]'
    entry_lists_shot "$shots-wide-google-drive-pairs" vgs.google-drive "Folder pairs" pairs 2
    entry_lists_shot "$shots-wide-ai-usage-hidden" vgs.ai-usage "Hidden accounts" hidden 2
    entry_lists_publish vgs.agent-debug muted '[{"id":"sketchpad","label":"sketchpad","actions":["unmute"]},{"id":"wallclock","label":"wallclock","actions":["unmute"]}]'
    entry_lists_shot "$shots-wide-agent-debug-muted" vgs.agent-debug "Muted programs" muted 2
    usage_shot_hidden '[]'
    entry_lists_shot "$shots-wide-ai-usage-hidden-empty" vgs.ai-usage "Hidden accounts" hidden 0
    entry_lists_publish vgs.notifications slackTokens '[{"label":"Northwind","value":"present","secret":"slack:STANDIN1"},{"label":"Fabrikam","value":"absent","secret":"slack:STANDIN2"}]'
    entry_lists_shot "$shots-wide-notifications-slack" vgs.notifications Slack slackTokens 2
    settings_close

    expect "System Settings opens Keyboard for its list" ok ipc shell summon window vgs.system '{"pane":"vgs.keyboard"}'
    expect_poll "System Settings mounts Keyboard for its list" '["vgs.keyboard"]' window_panes
    expect_poll "the Keyboard catalog is ready for its list" ready entry_lists_catalog
    expect "System Settings clears visual focus over Keyboard" focused ipc smoke invokeInstance window vgs.system focusInstance ""
    take "$shots-wide-keyboard-sources"
    expect "System Settings closes after Keyboard" ok ipc shell hide window vgs.system
    expect_poll "System Settings is gone after Keyboard" hidden system_shown
  fi
  entry_lists_finish "$1" "${ids[@]}"
}
