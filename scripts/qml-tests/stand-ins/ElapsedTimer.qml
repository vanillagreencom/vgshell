import QtQml

// Unit clock boundary for SessionLock and the power menu. The nested
// rows exercise timing with Quickshell's real monotonic clock.
QtObject {
    property double started: 0
    function restart() { const previous = elapsedMs(); started = Date.now(); return previous / 1000; }
    function elapsedMs() { return Date.now() - started; }
    function elapsedNs() { return elapsedMs() * 1e6; }
}
