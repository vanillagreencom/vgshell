import QtQml

// Stands in for Quickshell's HyprlandFocusGrab: a test reads the windows of
// each commit in `commits` and ends the grab with `cleared()`. A window whose
// `surface` reads false is left out of the commit, as Quickshell adds no
// window before it has a surface (0.3.1 focus_grab/grab.cpp addWindow). The
// nested sandbox proves the compositor's side.
QtObject {
    property bool active: false
    property var windows: []
    property var commits: []
    signal cleared()
    function commit() { if (active) commits = commits.concat([windows.filter(window => window.surface !== false)]); }
    onActiveChanged: commit()
    onWindowsChanged: commit()
}
