import QtQml

// Stands in for Quickshell's HyprlandFocusGrab: a test reads the windows of
// each commit in `commits` and ends the grab with `cleared()`. The nested
// sandbox proves the compositor's side.
QtObject {
    property bool active: false
    property var windows: []
    property var commits: []
    signal cleared()
    function commit() { if (active) commits = commits.concat([windows]); }
    onActiveChanged: commit()
    onWindowsChanged: commit()
}
