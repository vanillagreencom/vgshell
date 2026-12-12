.pragma library

// The core status writer alone judges the aggregate quota. The answered
// record and the ask pages are optional: retaining them must never prevent
// the conversation or device state from growing within its own existing
// bounds. They yield in this order, the answered record before the Needs
// you page, and an optional key refused for size yields itself.
var OPTIONAL = ["ownerAsksAnswered", "ownerAsks"];

function write(status, key, value) {
    var refused = "refused: status=" + key + " reason=size";
    var reply = status.set(key, value);
    for (var i = 0; i < OPTIONAL.length && reply === refused; i++) {
        if (OPTIONAL[i] === key) return status.set(key, null);
        var held = (status.values || {})[OPTIONAL[i]];
        if (held === undefined || held === null) continue;
        var released = status.set(OPTIONAL[i], null);
        if (released !== "ok") return released;
        reply = status.set(key, value);
    }
    return reply;
}
