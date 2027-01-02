# Sourced by scripts/sandbox-shots.sh.

scene_jarvis-speech-only_ships() { ships_plugin vgs.jarvis; }

# The jarvis-speech-only scene: Chat over the scripted daemon fixture under
# a voice that takes speech only, with the pointer on the locked message
# box, its reason shown, then at rest. Jarvis's AI model is an Anthropic
# key with a saved model and effort, whose fixed model list
# (AccountProviders.js) the console reads with no key and no network, so
# the model and effort row stands under the notice as a signed-in user's
# does. The row follows the sign-in, whatever the voice.
scene_jarvis-speech-only() { # MODE
  local backend="$repo/shell/plugins/vgs.jarvis/backend/jarvisd.js"
  local engine="$repo/shell/plugins/vgs.jarvis/backend/ChainedEngine.js"
  local before_backend="$sandbox/jarvis-speech-only-$1-jarvisd-before.js"
  local before_engine="$sandbox/jarvis-speech-only-$1-engine-before.js"
  local before_config="$sandbox/jarvis-speech-only-$1-config-before.json"
  local state="$home/.local/state/vgshell/jarvis" before_keys="$sandbox/jarvis-speech-only-$1-keys-before.json"
  local gates="$sandbox/jarvis-speech-only-$1-gates" rect x y brain
  cp -- "$backend" "$before_backend"
  cp -- "$engine" "$before_engine"
  cp -- "$home/.config/vgshell/shell.json" "$before_config"
  rm -f -- "${before_keys:?}"
  mkdir -p -- "$gates" "$state" "$sandbox/jarvis-speech-only-no-path"
  [[ ! -e $state/keys.json ]] || cp -- "$state/keys.json" "$before_keys"
  # A saved key reference holds metadata only (Secrets.js reference); the
  # sandbox keyring holds no key under it.
  python3 - "$state/keys.json" <<'PY' || fail "the Anthropic key reference is not written"
import json,os,sys
held=json.load(open(sys.argv[1])) if os.path.exists(sys.argv[1]) else []
origin="https://api.anthropic.com"
held.append({"provider":"anthropic","account":"Sandbox","origin":origin,
             "attributes":{"service":"vgs-jarvis","provider":"anthropic","account":"Sandbox","origin":origin}})
open(sys.argv[1],"w").write(json.dumps(held)+"\n")
PY
  brain="$(env -i PATH="$sandbox/jarvis-speech-only-no-path" HOME="$home" XDG_STATE_HOME="$home/.local/state" XDG_CONFIG_HOME="$home/.config" \
    XDG_DATA_HOME="$home/.local/share" "$node_bin" "$repo/shell/plugins/vgs.jarvis/backend/accounts.js" --tree "$repo" list |
    py_reply 'import json,sys; print(next(a["id"] for a in json.load(sys.stdin) if a["provider"]=="anthropic" and a["source"]["kind"]=="keyring"))')" ||
    fail "the account helper lists no id for the Anthropic key"
  jarvis_setup_requirements
  jarvis_asks_fixture "$checkout"
  # The key with a saved model and effort, as a user who chose them has:
  # the console shows that choice alone until its list read answers, and
  # the list's choices after (AccountProviders.modelChoice).
  python3 - "$home/.config/vgshell/shell.json" "$brain" <<'PY' || fail "the Jarvis AI model settings are not written"
import json,sys
value=json.load(open(sys.argv[1]))
row=next((r for r in value.setdefault("plugins",[]) if r["id"]=="vgs.jarvis"),None)
if row is None:
    row={"id":"vgs.jarvis"}; value["plugins"].append(row)
row.update({"brain": sys.argv[2], "model": "claude-opus-5-5", "effort": "high"})
open(sys.argv[1],"w").write(json.dumps(value))
PY
  expect "the Jarvis AI model settings are delivered" ok ipc shell reloadConfig
  "$node_bin" "$checkout/scripts/fixtures/jarvis/scripted.js" "$backend" "$gates" --duplex
  tree_rescan "the Jarvis speech-only daemon is scanned"
  expect "enabling vgs.jarvis for the speech-only images is allowed" ok ipc shell setPluginEnabled vgs.jarvis true
  expect_poll "the Jarvis speech-only daemon answers hello" ready jarvis_started
  expect "the Jarvis console summons" ok ipc shell summon window vgs.jarvis '{}'
  expect_poll "the Jarvis console maps" 1 window_count Jarvis
  expect_poll "Chat shows a voice that takes speech only" true ipc smoke readInstance window vgs.jarvis speechOnly
  # The package answers as the main, so Chat shows no forwarding warning,
  # and the console has read the key's models and their efforts.
  jarvis_speech_only_values() {
    ipc smoke readInstance window vgs.jarvis values | py_reply 'import json,sys
v=json.load(sys.stdin)
print(json.dumps([(v.get("mainReach") or {}).get("kind"), len(v.get("models") or []) > 0, len(v.get("efforts") or []) > 0]))'
  }
  expect_poll "Chat reads the main Jarvis and offers the key's models and efforts" '["main", true, true]' jarvis_speech_only_values
  # The locked area reads no hover of its own, so the pointer goes to its
  # centre and the reason's own reading settles it.
  rect="$(ipc smoke windowGeometry window vgs.jarvis TextArea "")" || rect=unreadable
  if [[ $rect == \[* ]] && read -r x y < <(at_centre window:Jarvis "$rect"); then
    hover "$x" "$y" || fail "the pointer did not reach the message box"
    local reason="This voice only hears."
    ! tree_has shell/plugins/vgs.jarvis/Console.qml "Typing is off for this voice." || reason="Typing is off for this voice."
    expect_poll "the locked message box shows its reason" true ipc smoke readMatchingDescendant window vgs.jarvis Tooltip text "$reason" opened
    take_posed "jarvis-speech-only-$1-reason"
  else
    fail "the message box has no box: $rect"
  fi
  take "jarvis-speech-only-$1-rest"
  expect "the Jarvis console hides after its speech-only images" ok ipc shell hide window vgs.jarvis
  expect "disabling vgs.jarvis after its speech-only images is allowed" ok ipc shell setPluginEnabled vgs.jarvis false
  expect_poll "vgs.jarvis is gone after its speech-only images" absent ipc smoke jarvisProcess
  jarvis_asks_restore
  user_config_restore "$before_config"
  expect "the speech-only capture restores the selected Home and AI model" ok ipc shell reloadConfig
  if [[ -e $before_keys ]]; then cp -- "$before_keys" "$state/keys.json"; else rm -f -- "${state:?}/keys.json"; fi
  jarvis_restore_requirements
  jarvis_scripted_restore "$before_backend" "$before_engine"
  tree_rescan "the stock Jarvis files are scanned after the speech-only images"
  jarvis_notice_close
}
