# Sourced by scripts/sandbox-shots.sh.

scene_automation-failure_ships() { ships_plugin vgs.automations vgs.notifications; }

# A failed run of the tree's own engine over the stand-ins, then notices
# from fixed run records. Replay the tree's notify-send arguments through
# the sandbox's server so the archived and current cards use their own text.
scene_automation-failure() { # MODE
  local stub="$sandbox/shots-automation-failure-$1" engine="$repo/shell/plugins/vgs.automations/bin/automations"
  local notif_found at id notice example
  notif_found="$(plugin_enabled vgs.notifications)" || notif_found=unread
  [[ $notif_found == True || $notif_found == False ]] || fail "vgs.notifications' enablement is unreadable before the failure scene: $notif_found"
  automations_stand_ins "$stub"
  failure_engine() { "${shell_env[@]}" PATH="$shell_start_path" "$engine" --tree "$repo" "$@"; }
  failure_notice() { # notify-send argv as JSON on stdin
    py_reply 'import json,sys
argv = json.load(sys.stdin)
at = argv.index("--")
opts, text = argv[:at], argv[at + 1:]
app = next(a.split("=", 1)[1] for a in opts if a.startswith("--app-name="))
urgency = {"low": 0, "normal": 1, "critical": 2}[next(a.split("=", 1)[1] for a in opts if a.startswith("--urgency="))]
hints = ["\"urgency\": <byte %d>" % urgency]
for a in opts:
    if a.startswith("--hint=string:"):
        name, value = a[len("--hint=string:"):].split(":", 1)
        hints.append("%s: <%s>" % (json.dumps(name), json.dumps(value, ensure_ascii=False)))
print(json.dumps([app, text[0], text[1], "{" + ", ".join(hints) + "}"]))'
  }
  failure_last_notice() {
    [[ -f $stub/notify-send.calls ]] || { echo absent; return; }
    tail -n 1 -- "$stub/notify-send.calls" | failure_notice
  }
  failure_summary() { failure_last_notice | py_reply 'import json,sys; t=sys.stdin.read().strip(); print(json.loads(t)[1] if t.startswith("[") else t)'; }
  failure_send() { # NOTICE: keep the multiline body in one gdbus argument
    local -a args=()
    mapfile -t args < <(py_reply 'import json,sys
app, summary, body, hints = json.load(sys.stdin)
print(*(json.dumps(s, ensure_ascii=False) for s in (app, summary, body)), hints, sep="\n")' <<<"$1")
    [[ ${#args[@]} -eq 4 ]] || return 1
    notify "${args[0]}" "${args[1]}" "${args[2]}" '[]' "${args[3]}"
  }
  failure_close() {
    "${shell_env[@]}" gdbus call --session --dest org.freedesktop.Notifications --object-path /org/freedesktop/Notifications \
      --method org.freedesktop.Notifications.CloseNotification "$1" >/dev/null
  }
  failure_fixture() { # CASE
    "${shell_env[@]}" TZ=UTC "$node_bin" - "$repo" "$1" "$stub/run.log" <<'JS'
const path = require("node:path");
const [repo, example, transcript] = process.argv.slice(2);
const { load } = require(path.join(repo, "bin/lib/qml-library.js"));
const Duration = load(path.join(repo, "shell/Commons/Duration.js"));
const logic = load(path.join(repo, "shell/plugins/vgs.automations/AutomationsLogic.js"), { "qs.Commons 1.0": { Duration } });
const since = Date.UTC(2026, 0, 5, 7);
const startedAt = Date.UTC(2026, 0, 5, 9);
const durationMs = 4000;
const record = { transcript, startedAt, durationMs, endedAt: startedAt + durationMs, signal: null };
const streak = { notice: null, failures: 2, since, alertedAt: since + durationMs };
const cases = {
    // Notify every run lets a same-day failure end its start notice.
    "repeat-failure": [true, { ...record, outcome: "failed", snippet: "Fetching origin\nrefused: Local edits block the update." }, streak],
    recovery: [false, { ...record, outcome: "succeeded", snippet: "Fetching origin\nUpdated 3 files." }, streak],
    success: [true, { ...record, outcome: "succeeded", snippet: "" }, null]
};
const [notifyEveryRun, ended, before] = cases[example];
const notice = logic.notificationFor("end", { name: "Pull dotfiles", notifyEveryRun }, ended, before);
if (notice === null) throw new Error("No automation notification for " + example);
console.log(JSON.stringify(logic.notifySendArgs(notice, null)));
JS
  }
  failure_pills() {
    ipc smoke "$1" vgs.notifications CardSlot summary,actions | py_reply 'import json,sys
rows = json.load(sys.stdin)
print(json.dumps(next(([a["label"] for a in v["actions"]] for _, _, v in rows if v["summary"] == sys.argv[1]), None)))' "Pull dotfiles failed"
  }
  local local_net=''
  grep -qF 'requiresNetwork' "$repo/shell/plugins/vgs.automations/AutomationsLogic.js" && local_net='"requiresNetwork":false,'
  local definition='{"name":"Pull dotfiles","command":"echo Fetching origin; echo \"refused: local edits on paths the update changes: docs/hosts/px13.md\" >&2; exit 1",'"$local_net"'"notifyEveryRun":false,"schedule":{"frequency":"daily","interval":1,"times":["07:00"],"start":"2026-01-05","end":{"type":"never"}}}'
  failure_engine add --definition "$definition" >/dev/null || fail "the failing automation could not be added"
  expect "enabling vgs.notifications for the failure scene is allowed" ok ipc shell setPluginEnabled vgs.notifications true
  expect_poll "vgs.notifications is built for the failure scene" True record_exists vgs.notifications
  expect "failure notifications are not silenced" off notes silence off
  failure_engine run-now pull-dotfiles >/dev/null || fail "the failing automation's run did not start"
  expect_poll "the failed run sent its notification" "Pull dotfiles failed" failure_summary
  notice="$(failure_last_notice)" || fail "the failed run's notification is unreadable"
  id="$(failure_send "$notice")" || fail "sending the failed run's notification failed"
  expect_poll "the failed run's toast is on screen" 1 on_screen
  at="$(card_centre "Pull dotfiles failed")" || at=""
  if [[ -n $at ]]; then
    # shellcheck disable=SC2086
    hover $at || fail "the hover over the failed run's toast failed"
    expect_poll "the failed run's toast reports the pointer" True card_hovered "Pull dotfiles failed"
    printf 'sandbox-shots: automation-failure mode=%s toast-actions=%s\n' "$1" "$(failure_pills layerItems)"
    take_posed "automation-failure-$1-toast"
  else
    fail "the failed run's toast has no card"
  fi
  park_pointer
  expect "the inbox opens on the failed run" ok notes inbox
  expect_poll "the panel is the inbox" '"inbox"' ipc smoke readInstance service vgs.notifications panelMode
  take "automation-failure-$1-inbox"
  type_keys -k Right || fail "moving to the failed run's first action failed"
  # The arrow key draws the focus ring on the action, which this shot shows.
  take_posed "automation-failure-$1-inbox-action"
  expect "the inbox closes after the failure scene" ok notes close
  failure_close "$id" || fail "closing the failed run's notification failed"
  expect_poll "the failed run's toast leaves" 0 on_screen
  for example in repeat-failure recovery success; do
    notice="$(failure_fixture "$example" | failure_notice)" || { fail "the $example notification is unreadable"; break; }
    id="$(failure_send "$notice")" || { fail "sending the $example notification failed"; break; }
    expect_poll "the $example toast is on screen" 1 on_screen
    take "automation-failure-$1-$example"
    failure_close "$id" || { fail "closing the $example notification failed"; break; }
    expect_poll "the $example toast leaves" 0 on_screen
  done
  expect "the failure scene's history clears" ok notes clear-history
  failure_engine remove pull-dotfiles >/dev/null || fail "the failing automation was not removed"
  if [[ $notif_found == False ]]; then
    expect "disabling vgs.notifications after the failure scene is allowed" ok ipc shell setPluginEnabled vgs.notifications false
    expect_poll "vgs.notifications is gone after the failure scene" False record_exists vgs.notifications
  fi
  automations_stand_ins_restore "$stub"
}
