import QtQuick
import QtQuick.Shapes
import qs.Commons

// An indeterminate wait drawn as a quarter arc over a faint ring.
// A zero duration leaves the arc still for reduced motion.
Item {
    id: root

    property int size: Theme.spinner.size
    property color color: Theme.spinner.color
    property color trackColor: Theme.spinner.track
    property real strokeWidth: Theme.spinner.stroke
    property int duration: Theme.spinner.duration
    property bool running: visible
    property string description: ""

    Accessible.role: Accessible.ProgressBar
    Accessible.name: description
    Accessible.ignored: description === ""

    implicitWidth: size
    implicitHeight: size

    Shape {
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer

        ShapePath {
            strokeColor: root.trackColor
            fillColor: "transparent"
            strokeWidth: root.strokeWidth
            PathAngleArc {
                centerX: root.size / 2
                centerY: root.size / 2
                radiusX: (root.size - root.strokeWidth) / 2
                radiusY: radiusX
                sweepAngle: 360
            }
        }
        ShapePath {
            strokeColor: root.color
            fillColor: "transparent"
            strokeWidth: root.strokeWidth
            capStyle: ShapePath.RoundCap
            PathAngleArc {
                centerX: root.size / 2
                centerY: root.size / 2
                radiusX: (root.size - root.strokeWidth) / 2
                radiusY: radiusX
                sweepAngle: 90
            }
        }

        RotationAnimation on rotation {
            from: 0
            to: 360
            duration: root.duration
            loops: Animation.Infinite
            running: root.running && root.duration > 0
            // Qt 6.12 QQuickAbstractAnimation::setPaused requires a running animation.
            paused: {
                if (!running) return false;
                for (let viewport = root.parent; viewport !== null; viewport = viewport.parent) {
                    if (viewport.pauseClippedSpinners === true)
                        return !viewport.contentClipIntersects(root);
                }
                return false;
            }
        }
    }
}
