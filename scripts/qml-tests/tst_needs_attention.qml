import QtQuick
import QtTest
import qs.Commons
import qs.Core
import qs.Ui
import qs.Unit

// NeedsAttention over the rows of SetupState.setupProblems: its rows in
// order, the one filled button, which `filled` turns off for a surface that
// has its own, the tag of a failed row, a spinner for a checked row and the
// greyed action of a waiting one, a press handed to the host with its row,
// a refusal in the row's message place, and the row a link names. A label
// that needs two lines and actions that need more than half the row keep
// inside the row, at a page's width and at a flyout's.
Item {
    id: root
    width: 900
    height: 900
    readonly property var on: ({ enabled: true, startState: "running", failureExplanation: "" })
    readonly property var manifest: ({ requirements: [], tui: { fix: { requires: [] } }, status: {
        home: { type: "state", label: "Home folder", setup: true, hint: "Install it from the [Tools page](page:acme.tools)", actions: { setup: { label: "Set up", tui: "fix" }, clone: { label: "Use the folder of another computer", tui: "fix" } }, aside: { label: "Set up local voice", tui: "fix" } },
        model: { type: "state", label: "AI model", setup: true, action: { label: "Sign in", tui: "fix" } },
        voice: { type: "state", label: "Voice", setup: true, action: { label: "Set up voice", tui: "fix" } },
        reach: { type: "state", label: "Main computer", setup: true }
    } })
    readonly property var values: ({
        home: { tone: "danger", text: "The folder is gone", action: "clone", aside: true },
        model: { tone: "warning", text: "Jarvis cannot answer without one", action: true },
        voice: { tone: "warning", text: "Not ready", hint: "Choose a model first", available: false }
    })
    property var problems: SetupState.setupProblems(PluginLogic.statusRows(manifest, values), [], on)
    property var replies: ({})

    Column {
        width: parent.width
        Label { text: "Above" }
        NeedsAttention {
            id: group
            width: 560
            problems: root.problems
            replyOf: (problem, button) => root.replies[problem.key + " " + button.key] || ""
        }
    }
    NeedsAttention { id: narrow; y: 520; width: 360; problems: root.problems; filled: false }
    NeedsAttention { id: empty; y: 480; width: 560 }
    SignalSpy { id: presses; target: group; signalName: "pressed" }
    SignalSpy { id: pages; target: group; signalName: "pageActivated" }

    UnitCase {
        name: "needsAttention"
        when: windowShown

        function init() { root.replies = {}; presses.clear(); pages.clear(); group.referencedKey = ""; }
        function descendants(item) {
            const found = [item];
            for (let i = 0; i < found.length; i++) for (const child of found[i].children || []) found.push(child);
            return found;
        }
        function rows(of) { return descendants(of).filter(item => item instanceof Field && item.visible); }
        function buttons(of) { return descendants(of).filter(item => item instanceof Button && item.visible); }

        function test_rows_stand_failed_then_open_then_waiting() {
            compare(rows(group).map(row => semanticLabelText(row)), ["Home folder", "AI model", "Voice", "Main computer"]);
            compare(rows(group).map(row => descendants(row).filter(item => item instanceof Badge && item.visible).map(chip => chip.text)), [["Failed"], [], [], []]);
            compare(rows(group).map(row => descendants(row).some(item => item instanceof Spinner && item.visible)), [false, false, false, true], "only the row VGS checks spins");
            compare([empty.visible, empty.leading], [false, ""], "it draws nothing while nothing needs the user");
        }

        function test_the_first_action_alone_is_filled() {
            compare(buttons(group).map(button => [button.text, button.variant, button.enabled]), [["Use the folder of another computer", "primary", true], ["Set up local voice", "secondary", true],
                ["Sign in", "secondary", true], ["Set up voice", "secondary", false]]);
            verify(buttons(narrow).every(button => button.variant === "secondary"), "a surface with its own main action keeps it the one filled button");
        }

        function test_a_press_names_its_row_and_action() {
            const checking = descendants(rows(group)[3]).find(item => item instanceof Spinner && item.visible);
            mouseClick(checking);
            compare(presses.count, 0);
            verify(!checking.children.some(child => child instanceof Tooltip), "the checking row adds no press handler");
            mouseClick(buttons(rows(group)[1])[0]);
            compare(presses.count, 1);
            compare([presses.signalArguments[0][0].key, presses.signalArguments[0][1].kind, presses.signalArguments[0][1].label], ["model", "status", "Sign in"]);
            mouseClick(buttons(rows(group)[2])[0]);
            compare(presses.count, 1, "a greyed action takes no press");
        }

        function test_a_refusal_reads_in_its_rows_message() {
            const row = rows(group)[1];
            compare(row.error, "");
            root.replies = { ["model " + root.problems[1].buttons[0].key]: "Try again." };
            compare([row.error, rows(group)[0].error], ["Try again.", ""]);
        }

        function test_a_link_in_a_reason_asks_for_its_page() {
            const link = displayedTextItems(rows(group)[0]).find(item => item instanceof LinkText && item.references.links.length > 0);
            verify(link !== undefined, "the reason draws its link");
            link.clicked();
            compare(Array.from(pages.signalArguments[0]), ["acme.tools", ""]);
        }

        function test_a_link_marks_one_label() {
            compare(semanticLabelText(group.rowOf("voice")), "Voice");
            compare(group.rowOf("gone"), null);
            const marked = () => descendants(group).filter(item => item instanceof InfoButton && item.referenced).map(item => item.text);
            group.referencedKey = "voice";
            compare(marked(), ["Voice"]);
            group.referencedKey = SetupState.ATTENTION_KEY;
            compare(marked(), [SetupState.ATTENTION_TITLE]);
        }

        // No label, tag or button leaves its row, and none covers another.
        function test_every_part_stays_inside_its_row_data() { return [{ tag: "a page", at: group }, { tag: "a flyout", at: narrow }]; }
        function test_every_part_stays_inside_its_row(data) {
            verify(renderedFrame(root));
            for (const row of rows(data.at)) {
                const parts = descendants(row).filter(item => item.visible && (item instanceof Button || item instanceof Badge || item instanceof Spinner || item instanceof InfoButton));
                const tag = parts.find(item => item instanceof Badge);
                if (tag !== undefined) {
                    const label = parts.find(item => item instanceof InfoButton);
                    const at = tag.mapToItem(label, 0, 0);
                    compare(at.x, Math.min(label.implicitWidth, label.width) + Theme.stack.inline);
                    compare(at.y, -label.topForCapCenter(tag.height));
                }
                const boxes = parts.map(item => { const at = item.mapToItem(row, 0, 0); return { text: String(item.text), x: at.x, y: at.y, right: at.x + item.width, bottom: at.y + item.height }; });
                for (const box of boxes) verify(box.x >= -0.5 && box.right <= row.width + 0.5 && box.bottom <= row.height + 0.5, JSON.stringify(box) + " in " + row.width + "x" + row.height);
                boxes.forEach((a, i) => boxes.slice(i + 1).forEach(b => verify(a.right <= b.x + 0.5 || b.right <= a.x + 0.5 || a.bottom <= b.y + 0.5 || b.bottom <= a.y + 0.5, JSON.stringify(a) + " covers " + JSON.stringify(b))));
            }
        }
    }
}
