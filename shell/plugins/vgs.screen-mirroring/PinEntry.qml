import QtQuick
import qs.Commons
import qs.Ui
import "MirroringLogic.js" as Logic

// Each cell accepts a digit directly from the keyboard. A button gives it
// a focus ring and pointer target without a text editor's copy or paste.
// The combined code exists only in the call to the service's stdin owner.
Row {
    id: root
    spacing: Theme.stack.inline
    readonly property Item first: cells.count > 0 ? cells.itemAt(0) : null
    function clear() {
        for (let i = 0; i < cells.count; ++i) cells.itemAt(i).text = "";
    }
    function edit(index, event) {
        event.accepted = true;
        const cell = cells.itemAt(index);
        if (event.key === Qt.Key_Backspace) {
            if (cell.text === "" && index > 0) index--;
            cells.itemAt(index).text = "";
        } else if (event.key === Qt.Key_Left || event.key === Qt.Key_Right) {
            index = Math.max(0, Math.min(cells.count - 1, index + (event.key === Qt.Key_Left ? -1 : 1)));
        } else if (/^[0-9]$/.test(event.text)) {
            cell.text = event.text;
            let pin = "";
            for (let i = 0; i < cells.count; ++i) pin += cells.itemAt(i).text;
            if (pin.length === cells.count) {
                clear();
                Logic.submitPin(pin);
                return;
            }
            for (let i = 0; i < cells.count; ++i) {
                const next = (index + i + 1) % cells.count;
                if (cells.itemAt(next).text === "") {
                    index = next;
                    break;
                }
            }
        } else {
            event.accepted = false;
            return;
        }
        cells.itemAt(index).forceActiveFocus(Qt.TabFocusReason);
    }

    Repeater {
        id: cells
        model: 4
        Button {
            required property int index
            width: Theme.size.control.lg
            size: "lg"
            variant: "secondary"
            centerContent: true
            Accessible.name: "Code digit " + (index + 1)
            onClicked: forceActiveFocus(Qt.MouseFocusReason)
            Keys.priority: Keys.BeforeItem
            Keys.onPressed: event => root.edit(index, event)
        }
    }
}
