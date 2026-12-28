import QtQuick
import QtTest
import qs.Commons
import qs.Ui
import qs.Unit
import "../../shell/plugins/vgs.clock" as Clock

// The unit runner lends a fixed local Time. The sandbox separately drives
// the real service, including its confirmation and refusal paths.
Item {
    id: root
    width: 600
    height: 600
    property var scope: ({ status: { values: { confirmedZone: "UTC" } } })
    Clock.Widget {
        id: widget
        shell: root.scope
        settings: ({ clockFormat: "yyyy-MM-dd HH:mm" })
    }
    Clock.Calendar {
        id: calendar
        shell: root.scope
        width: implicitWidth
        height: implicitHeight
    }

    UnitCase {
        name: "clock"
        when: windowShown

        function test_month_rollover_and_browsing() {
            UnitTheme.reset();
            Time.now = new Date(2026, 11, 31, 23, 59);
            calendar.open("{}");
            const button = widget.children.find(item => item instanceof BarItem);
            verify(button !== undefined);
            compare(button.text, "2026-12-31 23:59");
            compare([calendar.shownYear, calendar.shownMonth, calendar.todayDay], [2026, 11, 31]);
            Time.now = new Date(2027, 0, 1, 0, 1);
            compare(button.text, "2027-01-01 00:01");
            compare([calendar.shownYear, calendar.shownMonth, calendar.todayDay], [2027, 0, 1]);
            calendar.showMonth(-1);
            root.scope = { status: { values: { confirmedZone: "Pacific/Kiritimati" } } };
            compare([widget.zone, calendar.zone], ["Pacific/Kiritimati", "Pacific/Kiritimati"]);
            compare([calendar.shownYear, calendar.shownMonth], [2026, 11]);
            calendar.open("{}");
            compare([calendar.shownYear, calendar.shownMonth], [2027, 0]);
        }
    }
}
