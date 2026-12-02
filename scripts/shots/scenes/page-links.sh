# Sourced by scripts/sandbox-shots.sh.

scene_page-links_ships() { [[ $manager_scene == settings ]] && tree_has shell/Ui/feedback/LinkText.qml '(page:'; }

scene_page-links_setup() {
      # The panel fixture draws one FormRow message holding a page
      # reference to the probe fixture; its handler opens the page only in
      # a tree whose FormRow forwards the reference.
      for fixture in acme.probe acme.surfaces; do
        mkdir -p "$home/.config/vgshell/plugins/$fixture"
        cp -R -- "$fixtures/$fixture/." "$home/.config/vgshell/plugins/$fixture/"
      done
      python3 - "$home/.config/vgshell/plugins/acme.surfaces/Summoned.qml" "$page_links_text" "$page_links_forward" <<'PYEDIT'
import pathlib, sys
path = pathlib.Path(sys.argv[1])
text = path.read_text()
marker = "    Item {\n        id: container\n"
assert text.count(marker) == 1, "the menu anchor container must occur once"
handler = "        onWarningPageActivated: (page, tab) => root.shell.surfaces.openPage(page, tab)\n" if sys.argv[3] == "true" else ""
row = "    FormRow {\n        id: pageLinkRow\n        width: parent.width\n        labelColumn: false\n        warning: " + repr(sys.argv[2]).replace("'", '"') + "\n        warningTone: \"muted\"\n" + handler + "    }\n"
surface = "    Surface { anchors.fill: parent; z: -1 }\n"
path.write_text(text.replace(marker, surface + row + "    SectionHeader { y: pageLinkRow.height + Theme.stack.section; width: parent.width; text: \"Probe\" }\n" + marker, 1))
PYEDIT
      tree_rescan "the page link fixtures are scanned"
      for id in acme.probe acme.surfaces vgs.settings; do
        expect_poll "$id is listed for the page link" True plugin_known "$id"
        expect "enabling $id for the page link is allowed" ok ipc shell setPluginEnabled "$id" true
        expect_poll "$id is built for the page link" True record_exists "$id"
      done
}

scene_page-links_init() {
  page_links_text='[Probe page](page:acme.probe) holds the probe.'
  page_links_forward=false
  tree_has shell/Ui/controls/FormRow.qml 'signal warningPageActivated' && page_links_forward=true
  return 0
}

scene_page-links() { # MODE
  local box layer x y
  expect "the page link panel opens" ok ipc shell summon panel acme.surfaces '{}'
  expect_poll "the page link panel is mapped" 1 layer_count vgs:panel
  summon_drawn panel acme.surfaces || { fail "the page link panel never drew"; return; }
  park_pointer
  take "page-links-$1-panel"
  if "$page_links_forward"; then
    box="$(ipc smoke windowGeometry panel acme.surfaces LinkText "$page_links_text")" || box=unread
    [[ $box == \[* ]] || { fail "the page link line is unreadable: $box"; return; }
    layer="$(surface_box vgs:panel)" || { fail "the page link panel's box is unreadable"; return; }
    read -r x y < <(python3 -c 'import json,sys; b=json.loads(sys.argv[1]); l=json.loads(sys.argv[2]); print(int(l[0] + b[0] + 8), int(l[1] + b[1] + b[3] / 2))' "$box" "$layer")
    hover "$x" "$y" || fail "the pointer did not reach the page link"
    expect_poll "the pointer on the page link reaches its words" true ipc smoke readMatchingDescendant panel acme.surfaces LinkText text "$page_links_text" hoveredLink
    click "$x" "$y" || fail "the click on the page link failed"
    expect_poll "the page link opens the probe fixture's page" '"acme.probe"' settings_page
    park_pointer
    take "page-links-$1-opened"
    settings_close
  fi
  ipc shell hide panel acme.surfaces >/dev/null || true
  expect_poll "the page link panel is gone" 0 layer_count vgs:panel
}
