#!/usr/bin/env node
// The colour picker's arithmetic under the same loader as QML: hue,
// saturation and value to the `#rrggbb` code a colour setting stores, the
// code back, and the codes a user types into the hex field.
"use strict";
const path = require("path");
const assert = require("node:assert/strict");
const { load } = require("../bin/lib/qml-library.js");
const logic = load(path.join(__dirname, "../shell/Ui/controls/ColorLogic.js"));
const plain = value => JSON.parse(JSON.stringify(value));
const near = (got, want, label) => assert.ok(Math.abs(got - want) < 0.005, label + ": got " + got + ", want " + want);

// Each row: hue, saturation, value and the code they make, the primaries,
// secondaries, greys and one ordinary colour; hsv() reads each code back.
for (const [h, s, v, code] of [
    [0, 1, 1, "#ff0000"],
    [1 / 6, 1, 1, "#ffff00"],
    [2 / 6, 1, 1, "#00ff00"],
    [3 / 6, 1, 1, "#00ffff"],
    [4 / 6, 1, 1, "#0000ff"],
    [5 / 6, 1, 1, "#ff00ff"],
    [0, 0, 1, "#ffffff"],
    [0, 0, 0.5, "#808080"],
    [0, 0, 0, "#000000"],
    // #3b82f6 is 59, 130 and 246: blue leads by 187 over red.
    [(4 - 71 / 187) / 6, 187 / 246, 246 / 255, "#3b82f6"]
]) {
    assert.equal(logic.code(h, s, v), code, "code of " + [h, s, v].join(","));
    const back = logic.hsv(code, 0, 0);
    near(back.h, h, code + " hue");
    near(back.s, s, code + " saturation");
    near(back.v, v, code + " value");
}
// A hue of 1 is red again, and values outside 0 to 1 are held at the edge.
assert.equal(logic.code(1, 1, 1), "#ff0000");
assert.equal(logic.code(-0.5, 2, 2), "#ff0000");
// A grey keeps the picker's hue, and black its hue and saturation, so the
// marker stays where the user left it.
assert.deepEqual(plain(logic.hsv("#808080", 0.4, 0.7)), { h: 0.4, s: 0, v: 128 / 255 });
assert.deepEqual(plain(logic.hsv("#000000", 0.4, 0.7)), { h: 0.4, s: 0.7, v: 0 });
// Only a stored code reads; typed forms go through parse() first.
for (const text of ["#ABCDEF", "abcdef", "#abc", "red", "", null, undefined, 3]) assert.equal(logic.hsv(text, 0, 0), null, "hsv of " + JSON.stringify(text));

// What the hex field accepts, one row per typed form, "" for a refusal.
for (const [typed, want] of [
    ["#3b82f6", "#3b82f6"],
    ["3b82f6", "#3b82f6"],
    ["#3B82F6", "#3b82f6"],
    ["  #3b82f6 ", "#3b82f6"],
    ["#38f", "#3388ff"],
    ["38F", "#3388ff"],
    ["", ""],
    ["#", ""],
    ["#3b82f", ""],
    ["#3b82f6aa", ""],
    ["#ggg", ""],
    ["red", ""],
    ["# 3b82f6", ""]
]) assert.equal(logic.parse(typed), want, "parse " + JSON.stringify(typed));
console.log("color-logic: passed");
