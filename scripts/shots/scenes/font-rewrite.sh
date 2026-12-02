# Sourced by scripts/sandbox-shots.sh.
# Font rewrite copies JetBrains Mono over the private Inter font.
# tree's InterVariable.ttf as pacman does, unlinked then written, and
# captures the restart notice that raises, then a panel window first drawn
# after it whose display-role Label reads "Readable after the update".
# Run one scene and one mode per invocation for a fresh shell.

scene_font-rewrite_ships() { scene_ships restart-owed && [[ -f $tree/shell/assets/fonts/InterVariable.ttf && -f $tree/shell/assets/fonts/JetBrainsMono-Variable.ttf ]]; }

# A window's render thread opens the font files again at its first frame
# (the VGS-2359 cause note in scripts/smoke/rows/core-drift.sh), so a
# shell that loads the bundled files draws a window first shown after the
# rewrite with the start's glyph numbers in the new font's shapes. The
# panel is built before the rewrite, since restart debt holds first
# builds; each summon after a hide draws a new window. The panel draws
# its label on the shared Surface, as a shipped panel does, so each theme's
# text shows on its own fill.
scene_font-rewrite() { # MODE
  local fonts="$repo/shell/assets/fonts" saved="$sandbox/font-rewrite-InterVariable.ttf"
  local panel="$home/.config/vgshell/plugins/acme.font-rewrite"
  if [[ ${#mode_list[@]} -ne 1 || ${#scenes[@]} -ne 1 ]]; then
    fail "font-rewrite needs one theme and one scene per capture world"
    return 1
  fi
  close_notices
  mkdir -p -- "$panel"
  printf '{ "schemaVersion": 1, "id": "acme.font-rewrite", "name": "Font rewrite", "version": "0.1.0", "author": "acme", "description": "capture fixture whose panel draws display text",\n  "kinds": ["panel"], "entryPoints": { "panel": "Panel.qml" }, "capabilities": [] }\n' >"$panel/manifest.json"
  printf 'import QtQuick\nimport qs.Ui\nItem {\n    property var shell: null\n    implicitWidth: 720\n    implicitHeight: 160\n    function open(payloadJson) {}\n    function close() {}\n    Surface { anchors.fill: parent }\n    Label {\n        anchors.centerIn: parent\n        role: "display"\n        text: "Readable after the update"\n    }\n}\n' >"$panel/Panel.qml"
  tree_rescan "the font-rewrite panel fixture is scanned"
  expect_poll "the font-rewrite panel fixture is listed" True plugin_known acme.font-rewrite
  expect "enabling the font-rewrite panel fixture is allowed" ok ipc shell setPluginEnabled acme.font-rewrite true
  expect "the font-rewrite panel builds before the rewrite" ok ipc shell summon panel acme.font-rewrite '{}'
  expect_poll "the font-rewrite panel maps before the rewrite" 1 layer_count vgs:panel
  expect "the font-rewrite panel hides before the rewrite" ok ipc shell hide panel acme.font-rewrite
  expect_poll "the font-rewrite panel leaves no surface before the rewrite" 0 layer_count vgs:panel
  shots_baseline_safety expect_poll "the font-rewrite capture's source watcher is armed" armed restart_shot_armed
  expect "the font-rewrite capture starts without restart debt" false restart_shot_owed
  cp -p -- "$fonts/InterVariable.ttf" "$saved"
  rm -- "${fonts:?}/InterVariable.ttf"
  cat -- "$fonts/JetBrainsMono-Variable.ttf" >"$fonts/InterVariable.ttf"
  expect_poll "the source watcher owes the restart notice for the rewritten font" true restart_shot_owed
  expect_poll "the restart notice after the rewrite maps its real surface" 1 layer_count vgs:notice
  expect_poll "the restart notice after the rewrite holds the keyboard before capture" true ipc smoke noticeFocused
  ipc smoke noticeDrawn >"$SHOT_DIR/font-rewrite-$1-notice-state.json"
  take "font-rewrite-$1-notice"
  type_keys -k Escape || fail "sending Escape to the restart notice after the rewrite failed"
  expect_poll "Escape dismisses the restart notice after the rewrite" 0 layer_count vgs:notice
  expect "the font-rewrite panel summons a new window after the rewrite" ok ipc shell summon panel acme.font-rewrite '{}'
  expect_poll "the font-rewrite panel maps after the rewrite" 1 layer_count vgs:panel
  take "font-rewrite-$1-panel"
  expect "the font-rewrite panel hides after the rewrite" ok ipc shell hide panel acme.font-rewrite
  cp -p -- "$saved" "$fonts/InterVariable.ttf"
  cmp -- "$saved" "$fonts/InterVariable.ttf" || fail "the font-rewrite capture's font bytes were not restored"
  expect "disabling the font-rewrite panel fixture is allowed" ok ipc shell setPluginEnabled acme.font-rewrite false
  rm -rf -- "${panel:?}"
}
