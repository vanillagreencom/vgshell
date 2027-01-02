# Sourced by scripts/sandbox-shots.sh.

# The overlay's one box, OverlayCard.qml, is what the sheet draws.
scene_jarvis-copy_ships() {
  [[ $manager_scene == settings ]] && ships_plugin vgs.jarvis vgs.settings &&
    [[ -f $tree/shell/plugins/vgs.jarvis/OverlayCard.qml ]]
}

# The copy test: every kind of Jarvis box with the owner's text cases, several
# boxes a picture, then the largest real boxes beside the orb and its
# buttons, then the Jarvis settings page's Skydive and Orb position rows. The
# state's name on hover and the question's running-out line are
# jarvis-pill's; the dark mode's sheet also draws a question with 6 seconds
# left, its count beside the title (jarvis-copy-dark-time-left).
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
  # A focused retake uses --pages jarvis-copy-first with this scene alone.
  local first_only=false
  if [[ ${page_ids[*]} == jarvis-copy-first && ${scenes[*]} == jarvis-copy ]]; then first_only=true; fi
  local long_path="/home/sam/Documents/Projects/2026/Quarterly-Reports/Final-Drafts/Reviewed-by-Finance/Expense-Reconciliation-Q4-Version-17-final.xlsx"
  local long_answer="You have three things today, and the afternoon is the busy part. The design review is at ten in the large room on the third floor, and Priya asked you to bring the printed mock-ups. Lunch with Sam is at noon at the Italian place on Market Street; he wants to talk about the hiring plan for next quarter. The dentist is at half past four, so you should leave the office by four. After that the evening is free, except for the reminder to call your mother about the trip in March."
  # The second theme of each mode, drawn with the larger text size.
  local alt_theme=gruvbox screen_task=false question="What is on my calendar today?"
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
  # screenTaskName form. A case's grant is the conversation binding a
  # forward for the whole conversation asks for, in Satellite.js's form.
  # ChainedEngine.releaseQuestion words a release. A fault draws its one
  # step only where the step links a page (WidgetView.faultStep). A state's
  # name shows at motion scale 0 (WidgetView.overlayCard's `still`).
  python3 - "$cases" "$long_path" "$long_answer" "$mode" <<'PYCASES' || fail "the copy cases are not written"
import json, sys
out, long_path, long_answer, mode = sys.argv[1:]
# A tool's own argument can be named id, so these two go by place.
def tool(label, id, /, **args): return {"label": label, "kind": "question", "call": {"id": id, "args": args}}
def delete(label, path): return tool(label, "files.delete", path=path)
def screen_question(label, name, task):
    return {"label": label, "kind": "screen-question", "call": {"id": "screen.task", "args": {"task": task, "name": name}}}
def release(label, sources, providers, answer=False):
    return {"label": label, "kind": "question", "tool": "release", "sources": sources, "providers": providers, "answer": answer}
def answer(label, text): return {"label": label, "kind": "answer", "text": text}
def heard(label, text): return {"label": label, "kind": "heard", "text": text}
def screen(label, name, place=None):
    case = {"label": label, "kind": "screen", "name": name}
    if place: case["markPlace"] = place
    return case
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
        {"label": "Main Jarvis", "kind": "question", "tool": "question", "verb": "Yes",
         "text": "Pay North Street Water $46.20 for the December bill?"},
        state("motion off: state name", "Working"),
        release("one line: question", ["clipboard"], ["openai"]),
        release("Jarvis answer: question", ["agent"], ["claude", "openai"], True),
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
        release("very long: question", ["clipboard", "file", "screen", "web", "command", "agent"], ["openai", "elevenlabs"]),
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
    ("asks", [
        tool("close the window in use", "windows.close", window="active"),
        tool("close by class", "windows.close", window="class:org.gnome.Calculator"),
        tool("replace a note", "memory.replace", id="facts/office-hours.md", text="The office opens at nine.", hash="0" * 64),
        tool("request to Jarvis in the terminal", "fleet.request", text="Ask the agent on the website to check the links on the start page."),
        tool("click", "input.click", x=640, y=360, button="left"),
        tool("scroll without a place", "input.scroll", direction="down", steps=3),
    ]),
    ("asks-long", [
        tool("replace a note: long text", "memory.replace", id="projects/website-relaunch/decisions-of-the-december-review.md",
             text="\n".join("- Point " + str(n) + ": the page keeps its name." for n in range(1, 61)), hash="0" * 64),
    ]),
    ("asks-forward", [
        dict(tool("send the whole conversation's requests", "fleet.forward", text="What did the team finish this week?", scope="session"),
             grant={"id": "vgs-voice:3f0c1a52-7d4e-4b8a-9c61-2e5f8a7b9d10", "main": "studio:/home/sam/Jarvis"}),
    ]),
    # Skydive's mark at each place its look offers (Appearance.js
    # `mark.place`), for the owner to choose from.
    ("mark", [
        screen("mark on the border: short", "Reply to Dana and send it", "border"),
        screen("mark before the name: short", "Reply to Dana and send it", "name"),
        screen("mark on the border: longest", "Reconcile every expense report since January", "border"),
        screen("mark before the name: longest", "Reconcile every expense report since January", "name"),
    ]),
]
# The question with its seconds left, the dark mode's alone.
if mode == "dark":
    pages.append(("time-left", [dict(delete("time left: question", "/home/sam/Documents/old-notes.txt"), holdLeft=6)]))
json.dump([{"page": name, "cases": rows} for name, rows in pages], open(out, "w"), ensure_ascii=False)
PYCASES
  # Each tool question's text, verb, details and destructive flag from the
  # product's router and catalog, so the card reads what Jarvis would ask,
  # and its Always allow line from Policy under the profile that asks for
  # each of them. Policy answers no line for a path here, whose check needs
  # the real disk.
  "$node_bin" - "$cases" "$plugin/backend" <<'JSROUTER' || fail "the router does not word the copy questions"
const fs = require("node:fs"), path = require("node:path");
const [file, backend] = process.argv.slice(2);
const router = path.join(backend, "ToolRouter.js");
const owner = require("node:vm").runInNewContext(fs.readFileSync(router, "utf8") + "\n({sentence})",
    { require: require("node:module").createRequire(router), module: { exports: {} }, Buffer });
require(path.join(backend, "Core.js")).use(path.resolve(backend, "../../../.."));
const Tools = require(path.join(backend, "Tools.js"));
const Policy = require(path.join(backend, "Policy.js"));
const { releaseQuestion } = require(path.join(backend, "ChainedEngine.js"));
const pages = JSON.parse(fs.readFileSync(file, "utf8"));
for (const page of pages) for (const c of page.cases) {
    if (c.tool === "release") {
        const [brain, ...speech] = c.providers.map(provider => ({ provider, kind: "network", origin: "https://example.invalid" }));
        c.text = releaseQuestion({ brain, speech }, c.sources, c.answer);
    }
    if (c.call === undefined) continue;
    const refined = Tools.refine(c.call);
    if (refined.kind !== "call") throw new Error("jarvis-copy: " + c.label + " refused=" + refined.reason);
    const { text, verb, details } = owner.sentence(refined.call, undefined, c.grant);
    const { line } = Policy.decide(refined.call, { profile: "cautious", locked: false, taint: { kind: "clean" }, forwardMode: "on",
        input: { target: { kind: "application", id: "firefox", window: "0x1" } } });
    Object.assign(c, { tool: c.call.id, text, verb, details, allow: line, destructive: Tools.TABLE[c.call.id].effect === "destructive" });
    delete c.call;
}
fs.writeFileSync(file, JSON.stringify(pages));
JSROUTER
  pages="$(python3 -c 'import json,sys; print(" ".join(p["page"] for p in json.load(open(sys.argv[1]))))' "$cases")" ||
    { fail "the copy pages are unreadable"; return 1; }
  if [[ $first_only == true ]]; then pages=first; fi

  # The sheet: a layer of the Jarvis namespace over the output, which lays
  # one page's OverlayCard copies out in rows, each under its case's name,
  # with the look and content values the overlay hands its box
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
    // The look with a case's own mark place, where the case names one; a
    // tree whose look has no place draws its own mark.
    function lookFor(c) {
        if (!c.markPlace || look === null || look.mark.place === undefined) return look;
        return Object.assign({}, look, { mark: Object.assign({}, look.mark, { place: c.markPlace }) });
    }
    // Whether the page's boxes reach past the layer, so a size that cannot
    // hold a page fails rather than pictures a part of it.
    readonly property bool overflows: grid.childrenRect.height > grid.height || grid.childrenRect.width > grid.width
    // itemAt alone does not notify the binding when the delegate appears.
    readonly property var questionBox: settled && boxes.count > 0 ? boxes.itemAt(0).questionBox : null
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
        // tool's verb; a file's Always allow names the file, another tool's
        // is Policy's line.
        const release = c.tool === "release";
        return { kind: "held", purpose: c.tool === "question" ? "question" : release ? "release" : "action",
            gen: 1, op: 1, digest: "", id: "copy-" + c.label, tool: c.tool,
            text: c.text, verb: release ? "Confirm" : c.verb, details: c.details || "", destructive: c.destructive === true,
            grantable: c.tool === "files.delete" || c.allow !== undefined,
            label: c.tool === "files.delete" ? c.text.split("\n")[0].replace(/\?$/, "") : c.allow || "",
            always: false, pressNeeded: false, shownAt: 0, played: true };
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
                readonly property var questionBox: [grid.x + x + box.x, grid.y + y + box.y, box.width, box.height]
                readonly property bool done: modelData.kind !== "answer" || box.wordsSettled
                spacing: Theme.space.sm
                Label {
                    role: "hint"
                    text: cell.modelData.label
                }
                OverlayCard {
                    id: box
                    look: sheet.lookFor(cell.modelData)
                    content: sheet.contentOf(cell.modelData)
                    hold: sheet.holdOf(cell.modelData)
                    holdLeft: cell.modelData.holdLeft || 0
                    maxWidth: sheet.promptWidth
                    lineMaxWidth: sheet.lineWidth
                    room: sheet.height / 2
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

  # The box fades in with its lines over the look's lines.fade (150 ms), and the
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
      if [[ $page == first ]]; then
        reply="$(ipc smoke popupRead "$sheet" questionBox)" || { fail "the question box is unreadable"; return 1; }
        # The sheet starts below the bar's reserved area. The crop uses output coordinates.
        reply="$(python3 -c 'import json,sys
x,y,w,h=json.loads(sys.argv[1])
print(json.dumps([x,y+int(sys.argv[2]),w,h]))' "$reply" "$bar_reserved")" ||
          { fail "the question box has no output coordinates"; return 1; }
        record_item "jarvis-copy-$mode-$page$1" "$reply"
      fi
      take "jarvis-copy-$mode-$page$1"
    done
    expect "the copy sheet closes" ok ipc smoke popupDrop "$sheet"
  }

  # The real boxes beside the orb and its buttons: the largest held
  # question, the scripted request's long path; the screen task's line
  # beside the orb, while a task runs; and the longest muted answer.
  # The state's name on hover and the question's last seconds are
  # jarvis-pill's.
  jcopy_gaps() { # SUFFIX
    jarvis_capture_say "$question"
    jarvis_capture_hold
    jcopy_settle
    take "jarvis-copy-$mode-gaps-largest$1"
    jarvis_capture_stop
    if [[ $screen_task == true ]]; then
      jarvis_capture_say "$question"
      : >"$gates/hold-tool"
      jarvis_capture_hold
      jarvis_capture_confirm
      expect "the Jarvis status provider is held for Skydive's task" held ipc smoke holdStatus service vgs.jarvis
      expect "Skydive's task publishes" ok ipc smoke heldStatusSet screenTask '{"name":"Reconcile every expense report since January","phase":"working","sharedWith":"OpenAI"}'
      jcopy_settle
      take "jarvis-copy-$mode-gaps-screen$1"
      expect "Skydive's task clears" ok ipc smoke heldStatusSet screenTask null
      jarvis_capture_release
      jarvis_capture_stop
    fi
    jarvis_capture_voice on
    jarvis_capture_say "$question"
    jarvis_capture_answer
    expect_poll "the muted reply's words are drawn" settled jarvis_capture_words
    take "jarvis-copy-$mode-gaps-answer$1"
    jarvis_capture_stop
    jarvis_capture_voice off
  }

  # The Jarvis page's Settings tab with its Safety group's Skydive row and
  # its Appearance group's Orb position row: one picture from the upper row's
  # group heading (96 px above its label) when the lower row and its line
  # (160 px under its label) fit the scroll area's height, else one each.
  jcopy_settings() { # SUFFIX
    local skydive place area plan orb="Orb place"
    ! tree_has shell/plugins/vgs.jarvis/manifest.json '"label": "Orb position"' || orb="Orb position"
    expect "the Settings window opens for the Jarvis page" ok ipc shell summon "$settings_kind" vgs.settings '{}'
    expect_poll "the Settings window maps for the Jarvis page" 1 settings_count
    expect "the window opens the Jarvis page" ok ipc smoke invokeInstance "$settings_kind" vgs.settings openPlugin vgs.jarvis
    expect_poll "the Jarvis page is shown" '"vgs.jarvis"' settings_page
    settings_tab_click Settings || fail "the click on the Settings tab failed"
    expect_poll "the Jarvis page shows Settings" Settings settings_tab_text
    if skydive="$(jarvis_anchor DisplayedText Skydive)" && place="$(jarvis_anchor DisplayedText "$orb")" &&
      area="$(settings_scroll)" && [[ $area == \{* ]]; then
      plan="$(python3 -c 'import json,sys
skydive, place, height = int(sys.argv[1]), int(sys.argv[2]), json.loads(sys.argv[3])["height"]
upper = "Skydive" if skydive <= place else sys.argv[4]
print(("one " + upper) if abs(place - skydive) + 96 + 160 <= height else "two")' "$skydive" "$place" "$area" "$orb")" || plan=unreadable
    else
      plan="unreadable: Skydive=${skydive:-} $orb=${place:-} area=${area:-}"
    fi
    case $plan in
      "one Skydive") jarvis_label_shot "jarvis-copy-$mode-settings$1" Skydive 96 ;;
      "one $orb") jarvis_label_shot "jarvis-copy-$mode-settings$1" "$orb" 96 ;;
      two)
        jarvis_label_shot "jarvis-copy-$mode-settings-skydive$1" Skydive 96
        jarvis_label_shot "jarvis-copy-$mode-settings-place$1" "$orb" 96 ;;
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
    if [[ $first_only == true ]]; then break; fi
    if ! jcopy_gaps "$suffix"; then fail "the real boxes$suffix were not captured whole"; fi
    if [[ $suffix != -alt-glass ]]; then
      if ! jcopy_settings "$suffix"; then fail "the settings page$suffix was not captured"; fi
    fi
  done

  expect "Jarvis disables after copy images" ok ipc shell setPluginEnabled vgs.jarvis false
  expect_poll "the copy daemon is gone" absent ipc smoke jarvisProcess
  jarvis_asks_restore
  jarvis_scripted_restore "$saved/daemon" "$saved/engine"
  rm -f -- "${sheet_file:?}"
  user_config_restore "$saved/config"
  expect "the copy capture restores its configuration" ok ipc shell reloadConfig
  cp -- "$saved/theme" "$theme_file.tmp"
  mv -T -- "$theme_file.tmp" "$theme_file"
  expect_poll "the mode's theme returns" "$theme_name" ipc smoke themeName
  tree_rescan "the Jarvis copy sources are restored"
  jarvis_restore_requirements
}
