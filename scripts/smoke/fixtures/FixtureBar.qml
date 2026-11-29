import QtQuick
import qs.Commons
import qs.Ui

// The fixed-member rows use a bar that advertises one catalogue entry.
// The host and the shared widget frame own placement, drag and Hide.
Item {
    id: fixture

    property var shell: null
    property var screen: null
    property var widgetLayout: ({ left: [], center: [], right: [] })

    readonly property color foreground: Theme.bar.foreground
    readonly property color background: Theme.bar.background
    readonly property string fontFamily: Theme.text.bar.family
    readonly property int barSize: Theme.bar.height

    readonly property string fixedName: "fixed-item"
    readonly property var builtinLabels: ({ [fixedName]: "Fixed item" })
    readonly property var builtinNames: Object.keys(builtinLabels)

    readonly property Item leftSection: left
    readonly property Item centerSection: center
    readonly property Item rightSection: right

    BarSection {
        id: left
        anchors { left: parent.left; leftMargin: Theme.bar.padding }
    }
    BarSection {
        id: center
        anchors.horizontalCenter: parent.horizontalCenter
    }
    BarSection {
        id: right
        anchors { right: parent.right; rightMargin: Theme.bar.padding }
    }

    component BarSection: Item {
        readonly property real spacing: Theme.bar.gap
        anchors { top: parent.top; bottom: parent.bottom }
    }

    // Loader.active owns the wrapper's lifetime. Moving the entry among
    // sections keeps active true while the core moves its visual parent.
    // https://doc.qt.io/qt-6/qml-qtquick-loader.html#active-prop
    Loader {
        active: {
            if (fixture.shell === null) return false;
            const id = fixture.shell.manifest.id + "/" + fixture.fixedName;
            return ["left", "center", "right"].some(section =>
                fixture.widgetLayout[section].some(entry => entry.id === id));
        }
        sourceComponent: BarWidget {
            id: wrapper

            property var release: null

            bar: fixture
            Accessible.name: content.label
            implicitWidth: content.implicitWidth
            implicitHeight: content.implicitHeight

            FixedItem {
                id: content
                anchors.fill: parent
                label: fixture.builtinLabels[fixture.fixedName]
            }

            Component.onCompleted: release = fixture.shell.builtins.register(fixture.fixedName, wrapper)
            Component.onDestruction: if (release !== null) release()
        }
    }
}
