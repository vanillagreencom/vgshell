import QtQuick
import QtTest
import qs.Commons
import qs.Ui
import qs.Unit
import "../../shell/plugins/vgs.automations" as Automations

Item {
    id: root
    width: 580
    height: 320

    ListCursor { id: plate }

    Component {
        id: automationRow
        Automations.AutomationRow { cursorItem: plate }
    }

    Component {
        id: historyRow
        Automations.HistoryRow { cursorItem: plate }
    }

    UnitCase {
        name: "automationRowHierarchy"
        when: windowShown

        function init() {
            compare(UnitTheme.override({ motion: { scale: 0 } }), "ok");
            mouseMove(root, root.width - 1, root.height - 1);
        }
        function cleanupTestCase() { UnitTheme.reset(); }

        function labelOf(row, text) {
            const label = displayedTextItems(row).find(item => displayedText(item) === text);
            verify(label !== undefined, "the row draws " + text);
            return displayedTextRenderer(label);
        }

        function compareInk(label, color) {
            compare(String(label.color), String(Qt.color(color)));
        }

        function test_metadata_keeps_its_ink_on_the_plate_data() {
            return [
                { tag: "success", history: false, waiting: false, outcome: "succeeded", tone: "success" },
                { tag: "warning", history: false, waiting: true, outcome: "succeeded", tone: "warning" },
                { tag: "error", history: false, waiting: false, outcome: "failed", tone: "danger" },
                { tag: "history", history: true, waiting: false, outcome: "succeeded", tone: "success" }
            ];
        }

        function test_metadata_keeps_its_ink_on_the_plate(data) {
            const run = { name: "Check backup", outcome: data.outcome, tone: data.tone, icon: "check",
                startedAt: 1792300000000, durationMs: 1200, transcript: "/runs/backup.log" };
            const row = createTemporaryObject(data.history ? historyRow : automationRow, root, {
                row: data.history ? run : { name: run.name, enabled: true, summary: "Every hour", lastRun: run,
                    nextRun: run.startedAt + 3600000, pending: data.waiting ? { dueAt: run.startedAt } : null }
            });
            verify(row !== null);
            verify(renderedFrame(row));
            const title = labelOf(row, row.text);
            const secondary = labelOf(row, row.secondary);
            const status = data.history ? null : labelOf(row, row.status);
            const detail = data.history ? null : labelOf(row, row.detail);
            const statusInk = data.tone === "success" ? Theme.text.itemHint.color : Theme.color[data.tone];

            compareInk(title, Theme.color.text);
            verify(title.font.pixelSize > secondary.font.pixelSize && title.font.weight > secondary.font.weight);
            compareInk(secondary, Theme.color.textMuted);
            if (status !== null) {
                compareInk(status, statusInk);
                compareInk(detail, Theme.text.itemHint.color);
                verify(secondary.mapToItem(row, 0, 0).y < status.mapToItem(row, 0, 0).y);
                verify(status.mapToItem(row, 0, 0).y < detail.mapToItem(row, 0, 0).y);
            }

            // ListCursor takes a hover after the pointer has moved.
            mouseMove(row, row.width / 3, row.height / 2);
            mouseMove(row, row.width / 3 + 1, row.height / 2);
            tryVerify(() => plate.placed === row && plate.shown);
            verify(renderedFrame(row));
            compareInk(title, Theme.listItem.selectedForeground);
            compareInk(secondary, Theme.color.textMuted);
            if (status !== null) {
                compareInk(status, statusInk);
                compareInk(detail, Theme.text.itemHint.color);
            }
        }
    }
}
