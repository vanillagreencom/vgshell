# Sourced by scripts/sandbox-shots.sh.

# The overlay's one box, OverlayCard.qml, is what the sheet draws.
scene_jarvis-copy_ships() {
  [[ $manager_scene == settings ]] && ships_plugin vgs.jarvis vgs.settings &&
    [[ -f $tree/shell/plugins/vgs.jarvis/OverlayCard.qml ]]
}

# The copy test: every kind of Jarvis box with the owner's text cases, several
# boxes a picture, then the smallest and the largest real box beside the orb
# and its buttons, then the Jarvis settings page's Appearance group.
#
# The sheet is a disposable layer the smoke probe builds (popupLoad) as a
# child of the Jarvis service, from a QML file written beside the plugin's
# own files so OverlayCard and the look resolve as the overlay's do. It
# draws one page of cases at a time; each page is one picture,
# jarvis-copy-MODE-PAGE. The real boxes come from the scripted daemon that
# jarvis-states uses.
#
# Each mode draws three passes: today's settings (no suffix); `-alt`, a
# second theme with glass off, square corners, motion off and a larger
# text size together; and `-alt-glass`, the same with glass on, since glass
# off hides how the second theme draws on glass. The settings page is taken
# in the first two passes. Every setting is restored at the end.
scene_jarvis-copy() { # MODE
  local plugin="$repo/shell/plugins/vgs.jarvis" saved="$sandbox/jarvis-copy-$1"
  local gates="$sandbox/jarvis-copy-$1-gates" sheet_file="$repo/shell/plugins/vgs.jarvis/JarvisCopySheet.qml"
  local cases="$sandbox/jarvis-copy-$1-cases.json" sheet=jarvis-copy-sheet mode="$1" theme_name pages suffix
  local long_path="/home/sam/Documents/Projects/2026/Quarterly-Reports/Final-Drafts/Reviewed-by-Finance/Expense-Reconciliation-Q4-Version-17-final.xlsx"
  local long_answer="You have three things today, and the afternoon is the busy part. The design review is at ten in the large room on the third floor, and Priya asked you to bring the printed mock-ups. Lunch with Sam is at noon at the Italian place on Market Street; he wants to talk about the hiring plan for next quarter. The dentist is at half past four, so you should leave the office by four. After that the evening is free, except for the reminder to call your mother about the trip in March."
  # The second theme of each mode, drawn with the larger text size.
  local alt_theme=gruvbox screen_task=false
  [[ $1 != light ]] || alt_theme=catppuccin-latte
  # PluginStatus refuses an undeclared key.
  tree_has shell/plugins/vgs.jarvis/manifest.json '"screenTask"' && screen_task=true

  mkdir -- "$saved"
  cp -- "$plugin/backend/jarvisd.js" "$saved/daemon"
  cp -- "$plugin/backend/ChainedEngine.js" "$saved/engine"
  cp -- "$home/.config/vgshell/shell.json" "$saved/config"
  cp -- "$theme_file" "$saved/theme"
  theme_name="$(ipc smoke themeName)" || fail "the mode's theme name is unreadable"

  # The cases, one list a page. A tool's question is the product's own: the
  # node step below asks ToolRouter.sentence for its text, its answer's verb
  # and its details (a screen task's way and words under More), as
  # scripted.js does, after Tools.refine accepts the call. A screen task's
  # name is a request ("Fill in the expense form") in Tools.js's
  # screenTaskName form. A release question has no callable owner
  # (ChainedEngine's releaseLabel is inside the engine), so its text is
  # written in that owner's form: "Send <sources> to <recipients>?". A
  # fault draws its one step only where the step links a page
  # (WidgetView.faultStep). A state's name shows at motion scale 0
  # (WidgetView.overlayCard's `still`).
  python3 - "$cases" "$long_path" "$long_answer" <<'PYCASES' || fail "the copy cases are not written"
import json, sys
out, long_path, long_answer = sys.argv[1:]
def tool(label, id, **args): return {"label": label, "kind": "question", "call": {"id": id, "args": args}}
def delete(label, path): return tool(label, "files.delete", path=path)
def screen_question(label, name, task):
    return {"label": label, "kind": "screen-question", "call": {"id": "screen.task", "args": {"task": task, "name": name}}}
def release(label, text): return {"label": label, "kind": "question", "tool": "release", "text": text}
def answer(label, text): return {"label": label, "kind": "answer", "text": text}
def heard(label, text): return {"label": label, "kind": "heard", "text": text}
def screen(label, name): return {"label": label, "kind": "screen", "name": name}
def fault(label, step):
    assert "](page:" in step, step
    return {"label": label, "kind": "fault", "text": step}
# Only a pass with motion off takes it, as only then does the product draw it.
def state(label, name): return {"label": label, "kind": "state", "name": name, "still": True}
app = "Microsoft Visual Studio Code - Insiders Edition"
german = "Datenschutzgrundverordnungskonformitätsprüfung"
two = "The design review moved to ten in the large room, and Priya asked you to bring the printed mock-ups."
three = two + " Lunch with Sam is still at noon at the Italian place, and he wants to talk about the hiring plan."
settings = "[Settings > Jarvis](page:vgs.jarvis/Settings)"
pages = [
    ("first", [
        state("motion off: state name", "Working"),
        release("one line: question", "Send clipboard text to OpenAI?"),
        delete("short: file question", "/home/sam/notes.txt"),
        screen_question("short: screen task", "Reply to Dana and send it", "Reply to Dana's mail about the invoice and send it."),
        answer("one word: answer", "Yes."),
        heard("one word: his words", "Hello."),
        screen("short: screen task line", "Reply to Dana and send it"),
        fault("one step: fault", "Check " + settings + "."),
    ]),
    ("normal", [
        state("motion off: state name, Listening", "Listening"),
        delete("normal: question", "/home/sam/Documents/old-notes.txt"),
        screen_question("normal: screen task", "Fill in the expense form", "Fill in this week's expense form in the open browser tab with the taxi receipt from Monday."),
        answer("normal: answer", "You have three things today. The design review is at ten, lunch with Sam is at noon, and the dentist is at half past four."),
        heard("normal: his words", "What is on my calendar today?"),
        screen("normal: screen task line", "Fill in the expense form"),
        fault("normal: fault", "Choose another microphone in [Settings > Sound](page:vgs.sound/Settings)."),
    ]),
    ("very-long", [
        release("very long: question", "Send clipboard text and file text and screen content and web page text and command output and agent output to OpenAI and ElevenLabs?"),
        screen_question("very long: screen task", "Reconcile every expense report since January",
                        "Open the finance portal, match each receipt in the shared folder to its line in every expense report since January, mark the ones with no receipt, and leave them as drafts for me."),
        answer("very long: answer", long_answer),
        heard("very long: his words", "Can you look at my calendar for today and tell me what is on it, and also whether I have time to go to the gym before the dentist, and if not, move the gym to tomorrow morning before work?"),
        screen("longest screen task line", "Reconcile every expense report since January"),
        fault("very long: fault", "Jarvis could not reach the speech service because the connection closed before it answered. Check your network and the voice provider in " + settings + ", then press Talk to try again."),
    ]),
    ("long-path", [
        delete("long path: question", long_path),
        screen_question("long path: screen task", "Attach Expense-Reconciliation-Q4-Version-17-final.xlsx", "Attach " + long_path + " to the reply to Dana."),
        answer("long path: answer", "I saved the spreadsheet to " + long_path + "."),
        heard("long path: his words", "Open " + long_path),
        screen("long path: screen task line", "Attach Expense-Reconciliation-Q4-Version-17-final.xlsx"),
        fault("long path: fault", "Jarvis could not read " + long_path + ". Choose another file in " + settings + "."),
    ]),
    ("long-app", [
        screen_question("long app name: screen task", "Reply in Microsoft Visual Studio Code", "Reply to the review comment in " + app + "."),
        answer("long app name: answer", "I opened " + app + " on your second display."),
        heard("long app name: his words", "Open " + app),
        screen("long app name: screen task line", "Reply in Microsoft Visual Studio Code"),
        fault("long app name: fault", app + " stopped answering. Check " + settings + "."),
    ]),
    ("lines", [
        answer("two lines: answer", two),
        answer("three lines: answer", three),
        heard("two lines: his words", two),
        heard("three lines: his words", three),
        delete("two lines: question", "/home/sam/Documents/old-notes.txt"),
        delete("three lines: question", "/home/sam/Documents/Meetings/Archive/2025/Quarterly-Planning/Notes-from-the-offsite.txt"),
    ]),
    ("german", [
        delete("German words: question", "/home/sam/Dokumente/" + german + ".pdf"),
        screen_question("German words: screen task", "Kraftfahrzeughaftpflichtversicherung kündigen", "Die Kraftfahrzeughaftpflichtversicherung im geöffneten Browserfenster zum Monatsende kündigen."),
        answer("German words: answer", "Die " + german + " für die Rechtsschutzversicherungsgesellschaften ist abgeschlossen, und der Donaudampfschifffahrtsgesellschaftskapitän hat zugestimmt."),
        heard("German words: his words", "Wann ist die " + german + " fällig?"),
        screen("German words: screen task line", "Kraftfahrzeughaftpflichtversicherung kündigen"),
        fault("German words: fault", "Spracherkennungsdienstverbindungsfehler: bitte " + settings + " prüfen."),
    ]),
]
json.dump([{"page": name, "cases": rows} for name, rows in pages], open(out, "w"), ensure_ascii=False)
PYCASES
  # Each tool question's text, verb, details and destructive flag from the
  # product's router and catalog, so the card reads what Jarvis would ask.
  "$node_bin" - "$cases" "$plugin/backend" <<'JSROUTER' || fail "the router does not word the copy questions"
const fs = require("node:fs"), path = require("node:path");
const [file, backend] = process.argv.slice(2);
const router = path.join(backend, "ToolRouter.js");
const owner = require("node:vm").runInNewContext(fs.readFileSync(router, "utf8") + "\n({sentence})",
    { require: require("node:module").createRequire(router), module: { exports: {} }, Buffer });
const Tools = require(path.join(backend, "Tools.js"));
const pages = JSON.parse(fs.readFileSync(file, "utf8"));
for (const page of pages) for (const c of page.cases) {
    if (c.call === undefined) continue;
    const refined = Tools.refine(c.call);
    if (refined.kind !== "call") throw new Error("jarvis-copy: " + c.label + " refused=" + refined.reason);
    const { text, verb, details } = owner.sentence(refined.call, undefined);
    Object.assign(c, { tool: c.call.id, text, verb, details, destructive: Tools.TABLE[c.call.id].effect === "destructive" });
    delete c.call;
}
fs.writeFileSync(file, JSON.stringify(pages));
JSROUTER
  pages="$(python3 -c 'import json,sys; print(" ".join(p["page"] for p in json.load(open(sys.argv[1]))))' "$cases")" ||
    { fail "the copy pages are unreadable"; return 1; }

  # The sheet: a layer of the Jarvis namespace over the output, which lays
  # one page's OverlayCard copies out in rows, each under its case's name,
  # with the look, keys and content values the overlay hands its box
  # (Bubble.qml's OverlayCard): contentOf builds WidgetView.overlayCard's
  # value and holdOf Session's held approval for a case.
  cat >"$sheet_file" <<'QMLSHEET'
import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.Commons
import qs.Ui
import "Appearance.js" as Appearance
import "WidgetView.js" as View

PanelWindow {
    id: sheet
    property var service: null
    property string page: ""
    property var cases: []
    readonly property var look: Theme.appearance(Appearance.TOKENS, Appearance.LIGHT, { surface: "jarvis", clear: Appearance.CLEAR })
    // The overlay's text widths for this window, as Bubble.qml's `overlay`
    // derives them from its layer: the card's column (promptWidth) and a
    // screen task's line (lineWidth), the layer's width inside its margin
    // and the card's padding, never narrower than the column.
    readonly property real overlayWidth: Math.min(look.layout.width, Math.max(0, width - 2 * look.layout.margin))
    readonly property real promptWidth: Math.min(look.layout.prompt, Math.max(0, overlayWidth - 2 * look.plate.card.paddingX))
    readonly property real lineWidth: Math.max(promptWidth, width - 2 * look.layout.margin - 2 * look.plate.card.paddingX)
    readonly property var keys: View.spelledKeys(service === null ? null : service.effectiveKeys, ShortcutLabels.shortcutText)
    // Whether the page's boxes reach past the layer, so a size that cannot
    // hold a page fails rather than pictures a part of it.
    readonly property bool overflows: grid.childrenRect.height > grid.height || grid.childrenRect.width > grid.width
    // Whether every box is built and every answer's words have come.
    readonly property bool settled: {
        if (boxes.count !== cases.length) return false;
        for (let i = 0; i < boxes.count; i++) {
            const cell = boxes.itemAt(i);
            if (cell === null || !cell.done) return false;
        }
        return true;
    }
    // A whole-output layer under the Jarvis layer's namespace and keyboard
    // rule, as LayerHost.qml maps it, so the compositor treats the sheet as
    // it treats the overlay (Quickshell 0.3.1 PanelWindow:
    // https://quickshell.org/docs/v0.3.1/types/Quickshell/PanelWindow/).
    anchors { top: true; bottom: true; left: true; right: true }
    color: "transparent"
    WlrLayershell.namespace: "vgs:layer"
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    function show(json) {
        const value = JSON.parse(json);
        cases = value.cases;
        page = value.page;
    }
    function contentOf(c) {
        const card = (kind, status, mark, body, text) => ({ kind: kind, status: status, mark: mark, body: { kind: body, text: text }, key: "1", settled: false });
        switch (c.kind) {
        case "question": case "screen-question": return card("hold", "", "", "question", "");
        case "fault": return card("fault", "", "", "action", c.text);
        case "screen": return card("screen", c.name, "OpenAI", "none", "");
        case "answer": return card("state", "", "", "answer", c.text);
        case "heard": return card("state", "", "", "heard", c.text);
        case "state": return card("state", c.name, "", "none", "");
        }
        throw new Error("jarvis-copy: case kind " + c.kind);
    }
    function holdOf(c) {
        if (c.kind !== "question" && c.kind !== "screen-question") return null;
        // Session's held record: a release answers Confirm, an action its
        // tool's verb; a file's Always allow names the file.
        const release = c.tool === "release";
        return { kind: "held", purpose: release ? "release" : "action", gen: 1, op: 1, digest: "", id: "copy-" + c.label, tool: c.tool,
            text: c.text, verb: release ? "Confirm" : c.verb, details: c.details || "", destructive: c.destructive === true,
            grantable: c.tool === "files.delete", label: c.tool === "files.delete" ? c.text.split("\n")[0].replace(/\?$/, "") : "",
            always: false, pressNeeded: false };
    }
    Label {
        id: heading
        x: Theme.space.xl
        y: Theme.space.lg
        role: "bodyStrong"
        text: "Jarvis copy: " + sheet.page
    }
    Flow {
        id: grid
        x: Theme.space.xl
        y: heading.y + heading.height + Theme.space.lg
        width: sheet.width - 2 * Theme.space.xl
        height: sheet.height - y - Theme.space.lg
        spacing: Theme.space.xl
        Repeater {
            id: boxes
            model: sheet.cases
            delegate: Column {
                id: cell
                required property var modelData
                readonly property bool done: modelData.kind !== "answer" || box.wordsSettled
                spacing: Theme.space.sm
                Label {
                    role: "hint"
                    text: cell.modelData.label
                }
                OverlayCard {
                    id: box
                    look: sheet.look
                    content: sheet.contentOf(cell.modelData)
                    hold: sheet.holdOf(cell.modelData)
                    maxWidth: sheet.promptWidth
                    lineMaxWidth: sheet.lineWidth
                    room: sheet.height / 2
                    cancelKey: sheet.keys.deny || sheet.keys.stop || ""
                    confirmKey: sheet.keys.confirm || ""
                    stopKey: sheet.keys.stop || ""
                    // The box fades its lines in, and reveals an answer, as it
                    // opens and as the words come, as in the overlay.
                    Component.onCompleted: {
                        open = true;
                        if (cell.modelData.kind === "answer") answerText = cell.modelData.text;
                    }
                }
            }
        }
    }
}
QMLSHEET

  jcopy_state() { # phase|approvalDrawn|REGION
    ipc smoke jarvisProcess | py_reply 'import json,sys
d=json.load(sys.stdin)["status"].get("detail")
if d is None: print("pending")
elif sys.argv[1]=="phase": print(d["phase"])
elif sys.argv[1]=="approvalDrawn":
    a=d["state"]["approval"]
    print("drawn" if a["kind"]=="held" and a["shownAt"] is not None else "pending")
else: print(d["state"][sys.argv[1]]["kind"])' "$1"
  }
  jcopy_words() {
    ipc smoke layerItems vgs.jarvis Words settled,visible | py_reply 'import json,sys
rows=[r[2] for r in json.load(sys.stdin) if r[2]["visible"]]
print("none" if not rows else "settled" if all(r["settled"] for r in rows) else "progressing")'
  }
  jcopy_voice() { # on|off: Jarvis's voice mute
    if [[ $(jcopy_state voiceMute) != "$1" ]]; then
      expect "Jarvis's voice mute turns $1" ok ipc vgs.jarvis invoke voice-mute ''
    fi
    expect_poll "Jarvis's voice mute reads $1" "$1" jcopy_state voiceMute
  }
  jcopy_say() {
    expect "the typed turn starts" ok ipc vgs.jarvis invoke say "What is on my calendar today?"
    expect_poll "the typed turn thinks" thinking jcopy_state phase
  }
  jcopy_stop() {
    expect "Jarvis stops the posed turn" ok ipc vgs.jarvis invoke stop ''
    expect_poll "Jarvis's posed turn ends" none jcopy_state turn
    expect_poll "Jarvis's posed playback ends" idle jcopy_state playback
    expect_poll "Jarvis's posed request ends" none jcopy_state approval
  }
  # The box's lines fade in over the look's lines.fade (150 ms), and the
  # overlay settles a new state for about a third of a second before it
  # draws it; a picture waits past both.
  jcopy_settle() { sleep 1; }

  # One pass's sheet pages.
  jcopy_sheet() { # SUFFIX
    local page reply still=moving
    # Both alternative passes run with motion off, so only they take the
    # motion-off cases.
    [[ -z $1 ]] || still=still
    reply="$(ipc smoke popupLoad "$sheet" "$sheet_file" service vgs.jarvis '{"service":"@instance"}')" || reply=unreadable
    [[ $reply == ok ]] || { fail "the copy sheet does not build: $reply"; return 1; }
    for page in $pages; do
      reply="$(python3 -c 'import json,sys
page = next(p for p in json.load(open(sys.argv[1])) if p["page"] == sys.argv[2])
page["cases"] = [c for c in page["cases"] if sys.argv[3] == "still" or not c.get("still")]
print(json.dumps(page, ensure_ascii=False))' "$cases" "$page" "$still")" ||
        { fail "the $page cases are unreadable"; continue; }
      expect "the sheet shows the $page cases" ok ipc smoke popupCallWith "$sheet" show "$reply"
      expect_poll "the sheet draws the $page page" "\"$page\"" ipc smoke popupRead "$sheet" page
      expect_poll "the $page boxes are built with their words" true ipc smoke popupRead "$sheet" settled
      jcopy_settle
      expect "the $page page fits the output" false ipc smoke popupRead "$sheet" overflows
      take "jarvis-copy-$mode-$page$1"
    done
    expect "the copy sheet closes" ok ipc smoke popupDrop "$sheet"
  }

  # The held request's seconds left as the card counts them, `none` with
  # none counted.
  jcopy_hold_left() {
    ipc smoke layerItems vgs.jarvis Bubble holdLeft | py_reply 'import json,sys
rows=[r[2]["holdLeft"] for r in json.load(sys.stdin) if r[2]["holdLeft"] > 0]
print(rows[0] if len(rows)==1 else "none" if not rows else "cards=%d" % len(rows))'
  }
  # `held` while a request holds and the card counts 1 to 10 seconds
  # left, else what holds instead.
  jcopy_hold_state() {
    local approval left
    approval="$(jcopy_state approval)" || return 1
    left="$(jcopy_hold_left)" || return 1
    if [[ $approval == held && $left =~ ^[0-9]+$ && $left -ge 1 && $left -le 10 ]]; then printf 'held\n'
    else printf 'approval=%s left=%s\n' "$approval" "$left"; fi
  }
  # NAME, the held question in its last seconds, taken while it still
  # holds. The card counts Session.APPROVAL_TIMEOUT_MS (60 s) from the
  # request's arrival on its own clock (Bubble.countHold) and Session's
  # deadline is the same fixed interval: no daemon message moves either,
  # and a new request restarts both. A changing frame never settles, so the
  # take runs with a 1 s settle (shot.sh keeps the last new capture once
  # SHOT_SETTLE_S passes) from 7 seconds left, and the request is read
  # again after it, still held with 1 to 10 seconds left.
  jcopy_timeout_take() { # NAME
    local left
    left="$(jcopy_hold_left)" || left=unreadable
    if [[ $left =~ ^[0-9]+$ ]] && ((left > 8)); then sleep "$((left - 8))"; fi
    expect_poll "the held question has 7 seconds left" 7 jcopy_hold_left
    SHOT_SETTLE_S=1 take "$1"
    expect "the question still holds in its last seconds after its picture" held jcopy_hold_state
  }
  # The orb's centre, `X Y`, or `none`.
  jcopy_orb_point() {
    local box
    box="$(control_box vgs:layer vgs.jarvis ParticleOrb active true)" || return 1
    centre_of "$box"
  }
  jcopy_hold() {
    : >"$gates/approve-action"
    expect_poll "the scripted request is held" held jcopy_state approval
    expect_poll "the held-request frame is acknowledged" drawn jcopy_state approvalDrawn
  }
  # The real boxes beside the orb and its buttons: the smallest, the state
  # name the pointer on the orb shows with Stop and More; the largest held
  # question, the scripted request's long path; the screen task's line
  # beside the small orb, while a task runs; and the longest muted answer.
  jcopy_gaps() { # SUFFIX
    local point x y hold
    jcopy_say
    point="$(jcopy_orb_point)" || point=none
    if [[ $point == none ]]; then
      fail "the orb has no place for the smallest box"
    else
      read -r x y <<<"$point"
      if ! { hover "$((x - 1))" "$y" && hover "$x" "$y"; }; then fail "the pointer does not reach the orb"; fi
      jcopy_settle
      take_posed "jarvis-copy-$mode-gaps-smallest$1"
      park_pointer
    fi
    jcopy_stop
    jcopy_say
    jcopy_hold
    jcopy_settle
    take "jarvis-copy-$mode-gaps-largest$1"
    # The same question in its last seconds, its count and accent line drawn.
    if tree_has shell/plugins/vgs.jarvis/Bubble.qml "property int holdLeft"; then
      jcopy_timeout_take "jarvis-copy-$mode-gaps-timeout$1"
    fi
    jcopy_stop
    if [[ $screen_task == true ]]; then
      jcopy_say
      : >"$gates/hold-tool"
      jcopy_hold
      hold="$(ipc smoke jarvisProcess | py_reply 'import json,sys
a=json.load(sys.stdin)["status"]["detail"]["state"]["approval"]
print(json.dumps({"args": [{"gen": a["gen"], "id": a["id"], "digest": a["digest"]}, "button"]}))')" || hold=""
      # Session refuses an answer within APPROVAL_DRAW_MS (700 ms) of the
      # presented frame that drew the request; this is the call the card's
      # answer button makes.
      sleep 1
      expect "the card's answer allows the held request" "" ipc smoke invokeInstanceArgs service vgs.jarvis confirmApproval "$hold"
      expect_poll "the allowed task runs" acting jcopy_state phase
      expect "the Jarvis status provider is held for Skydive's task" held ipc smoke holdStatus service vgs.jarvis
      expect "Skydive's task publishes" ok ipc smoke heldStatusSet screenTask '{"name":"Reconcile every expense report since January","phase":"working","sharedWith":"OpenAI"}'
      jcopy_settle
      take "jarvis-copy-$mode-gaps-screen$1"
      expect "Skydive's task clears" ok ipc smoke heldStatusSet screenTask null
      rm -f -- "${gates:?}/hold-tool"
      : >"$gates/tool"
      expect_poll "the task ends" none jcopy_state action
      jcopy_stop
    fi
    jcopy_voice on
    jcopy_say
    : >"$gates/brain"
    expect_poll "the scripted reply speaks" speaking jcopy_state phase
    expect_poll "the muted reply's words are drawn" settled jcopy_words
    take "jarvis-copy-$mode-gaps-answer$1"
    jcopy_stop
    jcopy_voice off
  }

  # The question with 5 seconds left in the one combination no pass holds:
  # today's theme and rounded corners with glass off. One setting, one
  # picture, then the configuration as it was.
  jcopy_timeout_glass_off() {
    local before
    before="$(ipc smoke themeValue appearanceState.values.glassEnabled)" || { fail "the glass choice is unreadable"; return 1; }
    cp -- "$home/.config/vgshell/shell.json" "$saved/config-glass"
    user_config_write python3 - "$home/.config/vgshell/shell.json" <<'PYGLASSOFF' || { fail "glass off is not written"; return 1; }
import json, sys
value = json.load(open(sys.argv[1]))
value.setdefault("appearance", {})["glassEnabled"] = False
print(json.dumps(value))
PYGLASSOFF
    expect "glass off reloads" ok ipc shell reloadConfig
    expect_poll "glass is off" false ipc smoke themeValue appearanceState.values.glassEnabled
    jcopy_say
    jcopy_hold
    jcopy_timeout_take "jarvis-copy-$mode-gaps-timeout-glass-off"
    jcopy_stop
    user_config_restore "$saved/config-glass"
    expect "the glass choice reloads" ok ipc shell reloadConfig
    expect_poll "the glass choice returns" "$before" ipc smoke themeValue appearanceState.values.glassEnabled
  }

  # The Jarvis page's Settings tab with its Safety group's Skydive row and
  # its Appearance group's Orb place row: one picture from the upper row's
  # group heading (96 px above its label) when the lower row and its line
  # (160 px under its label) fit the scroll area's height, else one each.
  jcopy_settings() { # SUFFIX
    local skydive place area plan
    expect "the Settings window opens for the Jarvis page" ok ipc shell summon "$settings_kind" vgs.settings '{}'
    expect_poll "the Settings window maps for the Jarvis page" 1 settings_count
    expect "the window opens the Jarvis page" ok ipc smoke invokeInstance "$settings_kind" vgs.settings openPlugin vgs.jarvis
    expect_poll "the Jarvis page is shown" '"vgs.jarvis"' settings_page
    settings_tab_click Settings || fail "the click on the Settings tab failed"
    expect_poll "the Jarvis page shows Settings" Settings settings_tab_text
    if skydive="$(jarvis_anchor DisplayedText Skydive)" && place="$(jarvis_anchor DisplayedText "Orb place")" &&
      area="$(settings_scroll)" && [[ $area == \{* ]]; then
      plan="$(python3 -c 'import json,sys
skydive, place, height = int(sys.argv[1]), int(sys.argv[2]), json.loads(sys.argv[3])["height"]
upper = "Skydive" if skydive <= place else "Orb place"
print(("one " + upper) if abs(place - skydive) + 96 + 160 <= height else "two")' "$skydive" "$place" "$area")" || plan=unreadable
    else
      plan="unreadable: Skydive=${skydive:-} Orb place=${place:-} area=${area:-}"
    fi
    case $plan in
      "one Skydive") jarvis_label_shot "jarvis-copy-$mode-settings$1" Skydive 96 ;;
      "one Orb place") jarvis_label_shot "jarvis-copy-$mode-settings$1" "Orb place" 96 ;;
      two)
        jarvis_label_shot "jarvis-copy-$mode-settings-skydive$1" Skydive 96
        jarvis_label_shot "jarvis-copy-$mode-settings-place$1" "Orb place" 96 ;;
      *) fail "the Jarvis settings rows are unreadable: $plan" ;;
    esac
    settings_close
  }

  # The alternative settings: the second theme with a larger text size
  # (the theme's font.size, 15 by default, to 20), and in shell.json glass
  # off or on, square cards and controls, and motion off.
  jcopy_alt() { # on|off: glass
    python3 - "$repo/themes/catalog/$alt_theme/theme.json" "$theme_file" <<'PYTHEME' || { fail "the second theme is not written"; return 1; }
import json, os, sys
source, path = sys.argv[1:]
theme = json.load(open(source))
theme.setdefault("tokens", {}).setdefault("font", {})["size"] = 20
with open(path + ".tmp", "w") as out:
    json.dump(theme, out)
os.replace(path + ".tmp", path)
PYTHEME
    expect_poll "the second theme ($alt_theme) is published" "$alt_theme" ipc smoke themeName
    expect_poll "the second theme draws the larger text" 20 ipc smoke themeValue font.size
    user_config_write python3 - "$home/.config/vgshell/shell.json" "$1" <<'PYALT' || { fail "the alternative settings are not written"; return 1; }
import json, sys
value = json.load(open(sys.argv[1]))
appearance = value.setdefault("appearance", {})
appearance.update({"cardShape": "square", "controlRadius": 0, "motion": False})
if sys.argv[2] == "on": appearance.pop("glassEnabled", None)
else: appearance["glassEnabled"] = False
print(json.dumps(value))
PYALT
    expect "the alternative settings reload" ok ipc shell reloadConfig
    expect_poll "the cards draw square" '"square"' ipc smoke themeValue cardShape
    expect_poll "motion is off" 0 ipc smoke themeValue motion.scale
    if [[ $1 == off ]]; then
      expect_poll "glass is off" false ipc smoke themeValue appearanceState.values.glassEnabled
    fi
  }

  jarvis_setup_requirements
  jarvis_asks_fixture "$checkout"
  # Hold keeps each posed turn open until the scene's Stop.
  user_config_write python3 - "$home/.config/vgshell/shell.json" "$plugin/manifest.json" <<'PYHOLD'
import json,sys
from pathlib import Path
value = json.loads(Path(sys.argv[1]).read_text())
manifest = json.loads(Path(sys.argv[2]).read_text())
row = next(r for r in value["plugins"] if r["id"] == "vgs.jarvis")
if "holdToTalk" in manifest["settings"]: row["holdToTalk"] = True
else: row["mode"] = "hold"
print(json.dumps(value))
PYHOLD
  expect "the copy capture selects its Hold setting" ok ipc shell reloadConfig
  "$node_bin" "$checkout/scripts/fixtures/jarvis/scripted.js" "$plugin/backend/jarvisd.js" "$gates" --mapped-indicator
  "$node_bin" "$checkout/scripts/fixtures/jarvis/scripted.js" --held-approvals "$plugin/backend/jarvisd.js"
  # The sandbox's copy of the held request names the long path, the
  # largest question the fixture can ask. Its Always allow line names the
  # file alone: Session.validate refuses a held label over 60 characters,
  # and the daemon then ends on its own state.
  python3 - "$plugin/backend/scripted-fixture.js" "$long_path" <<'PYPATH' || fail "the long path is not written"
import json,sys
path, long_path = sys.argv[1:]
text = open(path).read()
for old, new in (('"/home/fixture/draft.txt"', json.dumps(long_path)),
                 ('label: "Delete " + call.args.path', 'label: "Delete " + path.basename(call.args.path)')):
    assert text.count(old) == 1, old
    text = text.replace(old, new)
open(path, "w").write(text)
PYPATH
  tree_rescan "the Jarvis copy fixtures and sheet are scanned"
  expect "Jarvis enables for copy images" ok ipc shell setPluginEnabled vgs.jarvis true
  expect "Jarvis is placed for copy images" ok ipc shell setPluginPlaced vgs.jarvis true
  expect_poll "the Jarvis copy daemon answers" ready jarvis_started
  # The scripted brain answers with these words (scripted.js reply-text);
  # the daemon makes the gate folder as it starts.
  printf '%s\n' "$long_answer" >"$gates/reply-text"
  close_notices
  jarvis_asks_ready
  jarvis_asks_control --seed 0
  expect "the empty asks fixture refreshes" ok jarvis_asks_refresh
  expect_poll "the empty asks publication is ready" '[0, 0]' jarvis_asks_read counts

  for suffix in "" -alt -alt-glass; do
    case $suffix in
      -alt) jcopy_alt off || continue ;;
      -alt-glass) jcopy_alt on || continue ;;
    esac
    if ! jcopy_sheet "$suffix"; then fail "the copy sheet$suffix was not captured whole"; fi
    if ! jcopy_gaps "$suffix"; then fail "the real boxes$suffix were not captured whole"; fi
    if [[ -z $suffix ]] && tree_has shell/plugins/vgs.jarvis/Bubble.qml "property int holdLeft"; then
      if ! jcopy_timeout_glass_off; then fail "the rounded question with glass off was not captured whole"; fi
    fi
    if [[ $suffix != -alt-glass ]]; then
      if ! jcopy_settings "$suffix"; then fail "the settings page$suffix was not captured"; fi
    fi
  done

  expect "Jarvis disables after copy images" ok ipc shell setPluginEnabled vgs.jarvis false
  expect_poll "the copy daemon is gone" absent ipc smoke jarvisProcess
  jarvis_asks_restore
  cp -- "$saved/daemon" "$plugin/backend/jarvisd.js"
  cp -- "$saved/engine" "$plugin/backend/ChainedEngine.js"
  rm -f -- "$plugin/backend/scripted-fixture.js" "$sheet_file" "$home/.local/state/vgshell/jarvis/voice-mute.json"
  user_config_restore "$saved/config"
  expect "the copy capture restores its configuration" ok ipc shell reloadConfig
  cp -- "$saved/theme" "$theme_file.tmp"
  mv -T -- "$theme_file.tmp" "$theme_file"
  expect_poll "the mode's theme returns" "$theme_name" ipc smoke themeName
  tree_rescan "the Jarvis copy sources are restored"
  jarvis_restore_requirements
}
