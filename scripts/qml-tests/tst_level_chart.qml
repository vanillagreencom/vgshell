import QtQuick
import QtTest
import qs.Commons
import qs.Ui
import qs.Unit

// LevelChart: a column's height follows its level, a missing reading draws
// none, a zero still shows, and the chart names the column under the
// pointer or the one the arrow keys chose, the last of the two to move,
// with the current column marked by its track as well as its colour.
Item {
    id: root
    width: 400
    height: 200

    LevelChart {
        id: chart
        x: 20
        y: 20
        width: 236
        values: [100, 50, null, 0]
    }
    Button { id: after; y: 120; text: "Next" }

    UnitCase {
        name: "levelChart"
        when: windowShown

        function init() {
            UnitTheme.reset();
            after.forceActiveFocus(Qt.OtherFocusReason);
            mouseMove(root, 390, 190);
            tryCompare(chart, "currentIndex", -1);
        }
        function column(index) { return chart.contentItem.children[index]; }
        function track(index) { return column(index).children[0]; }
        function fill(index) { return column(index).children[1]; }
        function point(index) { mouseMove(chart, column(index).x + column(index).width / 2, chart.height / 2); }

        function test_columns_follow_their_levels() {
            verify(renderedFrame(chart));
            const room = column(0).height;
            compare([0, 1, 3].map(index => fill(index).height), [room, Math.round(room / 2), Theme.border.thin]);
            compare([0, 1, 2, 3].map(index => fill(index).visible), [true, true, false, true]);
            for (let i = 1; i < 4; i++) compare(column(i).x - column(i - 1).x - column(i - 1).width, Theme.levelChart.gap);
            compare(column(3).x + column(3).width, chart.width);
            compare(fill(0).color, Qt.color(Theme.progress.neutral));
            chart.values = [];
            compare(chart.currentIndex, -1);
            chart.values = [100, 50, null, 0];
        }
        function test_the_pointer_names_its_column() {
            for (const index of [1, 2, 3]) {
                point(index);
                tryCompare(chart, "currentIndex", index);
                compare([0, 1, 2, 3].filter(i => track(i).visible), [index], "one column is marked, an empty one too");
                compare(fill(index).color, Qt.color(Theme.progress.fill));
            }
            mouseMove(root, 390, 190);
            tryCompare(chart, "currentIndex", -1);
            compare(fill(1).color, Qt.color(Theme.progress.neutral));
        }
        function test_the_keys_move_from_the_last_column() {
            keyClick(Qt.Key_Backtab);
            compare(chart.activeFocus, true, "the chart is one Tab stop");
            verify(chart.background.children[0].visible, "a key's focus draws the ring");
            compare(chart.currentIndex, 3);
            keyClick(Qt.Key_Right);
            compare(chart.currentIndex, 3);
            keyClick(Qt.Key_Left);
            compare(chart.currentIndex, 2);
            keyClick(Qt.Key_Home);
            compare(chart.currentIndex, 0);
            point(2);
            tryCompare(chart, "currentIndex", 2);
            keyClick(Qt.Key_Right);
            compare(chart.currentIndex, 1, "a key takes over from a resting pointer");
            point(3);
            tryCompare(chart, "currentIndex", 3);
            keyClick(Qt.Key_Tab);
            compare(after.activeFocus, true);
        }
    }
}
