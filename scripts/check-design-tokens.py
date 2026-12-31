#!/usr/bin/env python3
"""Enforce the design token rules docs/architecture/design-system.md states.

Token rule, on every QML and JS file under shell/, the vgs-plugin skill
templates and the smoke fixtures:
  token-unknown      a `Theme.<path>` names no token, no group and no
                     read-only property or function Theme.qml declares; the
                     paths come from Tokens.js through bin/lib/qml-library.js,
                     never from a second list
  group-unpublished  a top-level group of Tokens.js has no read-only property
                     in Theme.qml, so no file could read its tokens
  window-room        no screen width or height less a window gutter;
                     OverlayState.room owns every output bound
  glass-unknown      a `Theme.glass.<path>` names no path of shell/Commons/
                     Glass.js, the shared glass look Theme publishes as
                     `glass`
  appearance-refused shell/Commons/Glass.js throws as it loads, or
                     ThemeLogic.acceptAppearance refuses its TOKENS and LIGHT
                     in dark or in light mode against the shell's defaults
Literal rules, on shipped QML (shell/Ui, shell/Hosts, shell/plugins) and the
skill templates; shell/Commons and shell/Core draw nothing, and a fixture's
fixed geometry is what a placement row measures:
  literal-color      a hex colour string, a named colour other than "transparent"
                     assigned to a colour property, or a Qt.rgba, Qt.hsla,
                     Qt.hsva, Qt.lighter, Qt.darker or Qt.tint call
  literal-font       a literal assigned to font.family, font.pixelSize,
                     font.pointSize, font.weight, font.bold or font.letterSpacing,
                     dotted or inside a font group
  literal-radius     a radius that reads no token: any value other than one
                     naming `Theme.` or one plain property path such as
                     `parent.radius`, since a corner shape is a visual choice,
                     never layout arithmetic
  literal-metric     one non-zero numeric literal assigned to a width, height,
                     implicit size, spacing, padding, margin, border.width or
                     strokeWidth
  literal-opacity    a numeric literal other than 0 and 1 assigned to opacity
  literal-duration   a numeric literal assigned to a duration
  glass-bypass       a `Theme.<group>.background` read where <group> is a
                     surface's look some shipped file hands GlassSurface as
                     `standard`, such as `popover`: a surface that draws its
                     own background stays solid under the user's `glass: on`.
                     The groups come from the shipped QML of shell/Ui,
                     shell/Hosts and shell/plugins, never a second list, and
                     a walk that finds none is unreadable. Not judged: a
                     surface level, `Theme.surface.level.<level>.background`,
                     which an application window draws as its colour while
                     Hyprland's window glass is off
  icon-button-background
                     a qs.Ui `IconButton` that binds its `background`, in qs.Ui
                     too: the shared control, IconButton.qml, shows an icon
                     button's hover, press and checked states on its glyph
                     alone, and a replaced background is how a surface draws a
                     fill or a border on an icon toggle
                     (docs/architecture/design-system.md § Tokens). A
                     qualified `X.IconButton` is the shared control; an
                     unqualified one beside an IconButton.qml other than
                     shell/Ui/controls/IconButton.qml, such as a plugin's own,
                     is that file's type and is not judged
  link-underline     a link's own underline, in any of these forms on one
                     code line: a `font.underline:` binding, a
                     `font.underline =` assignment on any object, an
                     `underline:` inside a `font { }` group or a `Qt.font(`
                     call, and, in any case, a `<u>` tag or a CSS
                     `text-decoration: underline`. Qt draws each at the
                     font's underline position, which a descender meets.
                     A link's underline is LinkText's, RowAction's,
                     ImageText's `underlined` or TextUnderline's: one clear
                     device row under the descenders, at rest and on hover
                     for a link inside running text and on hover alone for
                     a link that stands on its own
                     (docs/architecture/design-system.md § Copy). A `font`
                     group spread over lines is not read; review holds it
  link-unshared      a text link drawn by Qt's own anchor, in any of these
                     forms: an `<a` tag with `href` in a string, in any
                     case, an `onLinkActivated:` or `onLinkHovered:`
                     handler, a `function onLinkActivated` or `function
                     onLinkHovered` handler of a Connections, and a
                     `linkActivated.connect` or `linkHovered.connect` call,
                     which such an anchor needs; a link is a LinkText or a
                     RowAction. Only shell/Ui/feedback/LinkText.qml may
                     contain anchor markup for its private hit-test twin
  header-toggle      a Checkbox, Switch, Radio or ToggleButton, at any
                     depth, inside a `titleContent` binding: a Pane draws
                     every title-row switch from its `switches`, as label
                     then switch, so no header pairs a control of its own
                     beside them (docs/architecture/design-system.md
                     § Components). A plugin's wrapper type that holds such
                     a control is review's. Each run first judges a planted
                     copy of the Network header before VGS-2866, a Hotspot
                     Checkbox beside the Wi-Fi switch; a rule that finds no
                     toggle there is `header-toggle-control`, a finding
A value that is more than one literal, such as `2 * inset`, is layout and
passes. Comments are blanked and strings kept, through scripts/qml_source.py.
Rhythm rule, on the settings surfaces: the file each plugin's manifest names
as its `pane` entry point, read through PluginLogic.validateManifest, the
plugin Settings page host shell/plugins/vgs.settings/PluginPage.qml, and
every type of the plugin's own, a QML file beside one of these, that one of
them composes, transitively:
  settings-gap       a gap binding, a spacing, a padding or a margin, that
                     reads a `Theme.space` step, holds a non-zero literal or
                     reads a token inside arithmetic or a choice. A gap is 0,
                     one token path outside `Theme.space`, such as
                     `Theme.stack.page` or `Theme.field.gap`, or one Theme
                     function call, such as `Theme.subTextRoom(...)`, so a
                     page takes every gap from the shared rhythm
                     (docs/architecture/design-system.md § Settings pages).
                     A value of other properties alone, such as
                     `line.spacing` or a measured `-actions.overhang`, hands
                     on what its own binding sets and passes; a literal set
                     on a property under another name is review's. A value
                     spread over lines is read on its first line. The scan
                     needs the host and, in the repository, one pane, or it
                     is unreadable; a third-party plugin directory's pane
                     is judged as a notice
  settings-input-width
                     a boxed input inside FormRow, Field or a subclass
                     binds its own width, implicitWidth, Layout width or
                     horizontal anchors. FormRow owns the allocation;
                     local subclasses and wrappers are followed through
                     the same settings surface closure. A bounded input's
                     inner controls belong to its layout, and an input
                     outside a row, such as a panel's tile group or a
                     standalone search, keeps the width its layout gives it
  settings-row-layout
                     a settings row puts a Badge in its control slot, wraps
                     settings in a Card or binds the old GroupList frame
                     or side padding. Tags belong by the label and settings
                     dividers span the content width
Appearance rules, on a plugin whose manifest declares `appearance` (each
directory under shell/plugins, or each directory given): a file of it that
binds `Theme.appearance(`, or reads a `look.<path>` its owner hands it, draws
with the plugin's own table, `look`, instead of Theme, and its other files
read Theme as any plugin does (a look binds per surface:
docs/decisions/D119-plugin-look-binds-per-surface.md), so
  appearance-refused the declared file throws as it loads, or
                     ThemeLogic.acceptAppearance refuses its TOKENS and LIGHT
                     in dark or in light mode against the shell's defaults;
                     the manifest is read through PluginLogic.validateManifest,
                     and a manifest it refuses or a file bin/lib/qml-library.js
                     refuses (absent, no pragma) is unreadable
  look-unknown       a `look.<path>` in a file that binds the look names no
                     path of that table
  theme-read         a `Theme.<path>` other than `Theme.appearance` or
                     `Theme.glassFor`, which says whether the surface takes
                     glass, in a file that binds the look, since every other
                     member carries the global look
  type-floor         a `length` under the table's `text` group, a font size,
                     resolves in either mode below the smallest size of the
                     shell's own text roles but `keyName`, which only the
                     shared hint's cap draws: the chrome floor a plugin that
                     owns its look meets too (docs/architecture/design-system.md
                     § Appearance); read from Tokens.js, never a second number
The declared file is exempt from the literal rules, since the judge types
each of its values; every other file of the plugin stays under them, with a
radius that names `look.` reading a token in a file that binds the look.

Usage: check-design-tokens.py [--repo DIR] [PLUGIN_DIR...]
With no plugin directories, the repository's own trees are checked. With them,
each directory is checked alone: token-unknown is a finding and a literal rule
prints a `notice` line, since a plugin author may choose a literal.

Every finding is one line: `<rule> <file>:<line> <detail>`. Exit 0 when clean,
1 on any finding, 2 when the token table cannot be read or any directory or
source file cannot be read, printed as
`check-design-tokens: unreadable: <path>: <strerror>`. A tree the walk found no
source file in is unreadable too: an empty walk certifies nothing.
"""
import argparse
import json
import os
import re
import subprocess
import sys

# A check writes nothing into the tree it reads, so the shared module leaves
# no bytecode cache beside it.
sys.dont_write_bytecode = True
from qml_source import Unreadable, source_lines, source_texts, blank_comments
from qml_controls import base_type, blocks

# node runs under this environment and nothing inherited beyond it.
NODE_ENV = {"PATH": os.environ.get("PATH", ""), "LC_ALL": "C"}
# The table and the judge, loaded the way every offline reader loads a
# shell library; the judge lists the groups, the tokens and the leaves.
# The shared glass look is judged as a plugin's own look is, in both modes
# and in Clear.
TOKEN_PATHS = (
    "const { load } = require(process.argv[1]);"
    "const table = load(process.argv[2]).TOKENS;"
    "const judge = load(process.argv[3]);"
    "const out = { paths: judge.paths(table), leaves: judge.leaves(table).map(l => l.path), glass: { refusals: [], paths: [], leaves: [] } };"
    "let glass = null; try { glass = load(process.argv[4]); } catch (e) { out.glass.refusals.push('unloadable: ' + e.message); }"
    "if (glass !== null) {"
    "  const shell = judge.defaults(table).values;"
    "  for (const mode of ['dark', 'light']) {"
    "    const result = judge.acceptAppearance(glass.TOKENS, glass.LIGHT, Object.assign({}, shell, { scheme: { mode: mode } }));"
    "    if (!result.ok) out.glass.refusals.push('mode=' + mode + ' ' + judge.refusalLine(result).replace(/^theme: refused: /, ''));"
    "  }"
    "  const clear = judge.acceptAppearance(glass.TOKENS, glass.LIGHT, shell, { style: 'clear', clear: glass.CLEAR });"
    "  if (!clear.ok) out.glass.refusals.push('style=clear ' + judge.refusalLine(clear).replace(/^theme: refused: /, ''));"
    "  if (out.glass.refusals.length === 0) { out.glass.paths = judge.paths(glass.TOKENS); out.glass.leaves = judge.leaves(glass.TOKENS).map(l => l.path); }"
    "}"
    "process.stdout.write(JSON.stringify(out));"
)
# The member of Theme that publishes Glass.js, whose paths its own table
# names.
GLASS_MEMBER = "glass"

# A plugin's appearance: its manifest judged by the one manifest judge and,
# when it declares `appearance`, the table in that file judged in both modes,
# and in Clear when it holds Clear overrides, against the shell's defaults,
# with every path the table holds.
APPEARANCE = (
    "const fs = require('fs'); const path = require('path');"
    "const { load } = require(process.argv[1]);"
    "const plugins = load(process.argv[2]); const judge = load(process.argv[3]);"
    "const shell = judge.defaults(load(process.argv[4]).TOKENS).values;"
    "const dir = process.argv[5];"
    "const out = { error: null, appearance: null, pane: null, refusals: [], paths: [], small: [] };"
    # keyName draws only inside the shared hint's cap (Kbd.qml), never in a
    # plugin-owned look, so it sets no floor for one.
    # calendarWeekday is the owner-requested 10px calendar header, not a look's floor.
    # pathChip is Local Sync's owner-requested 11px path chip (Slack 1793993418), not a look's floor.
    "const floor = Math.min.apply(null, Object.keys(shell.text).filter(role => role !== 'keyName' && role !== 'calendarWeekday' && role !== 'pathChip').map(role => shell.text[role].size));"
    "let raw; try { raw = JSON.parse(fs.readFileSync(path.join(dir, 'manifest.json'), 'utf8')); } catch (e) { out.error = e.message; }"
    "const judged = out.error === null ? plugins.validateManifest(raw, dir) : null;"
    "if (judged !== null && !judged.ok) out.error = 'manifest: ' + judged.error;"
    "if (judged !== null && judged.ok && judged.manifest.entryPoints.pane !== undefined) out.pane = judged.manifest.entryPoints.pane;"
    "if (judged !== null && judged.ok && judged.manifest.appearance !== undefined) {"
    "  out.appearance = judged.manifest.appearance;"
    "  let look = null; try { look = load(path.join(dir, out.appearance)); } catch (e) { out.refusals.push('unloadable: ' + e.message); }"
    "  if (look !== null) {"
    "    const variants = [['dark', undefined], ['light', undefined]].concat(look.CLEAR === undefined ? [] : [['clear', { style: 'clear', clear: look.CLEAR }]]);"
    "    for (const [mode, glass] of variants) {"
    "      const theme = Object.assign({}, shell, { scheme: { mode: glass === undefined ? mode : 'dark' } });"
    "      const result = judge.acceptAppearance(look.TOKENS, look.LIGHT, theme, glass);"
    "      if (!result.ok) { out.refusals.push('mode=' + mode + ' ' + judge.refusalLine(result).replace(/^theme: refused: /, '')); continue; }"
    "      for (const l of judge.leaves(look.TOKENS).filter(l => l.path.startsWith('text.') && l.leaf.type === 'length')) {"
    "        const size = l.path.split('.').reduce((node, key) => node[key], result.values);"
    "        if (size < floor) out.small.push(l.path + '=' + size + ' mode=' + mode + ' floor=' + floor);"
    "      }"
    "    }"
    "    if (out.refusals.length === 0) out.paths = judge.paths(look.TOKENS);"
    "  }"
    "}"
    "process.stdout.write(JSON.stringify(out));"
)

# Window.qml and Console.qml used these private full-screen bounds, which
# ignore the bar. OverlayState.room owns the work-area and gutter deduction.
SCREEN_GUTTER = re.compile(r"\bscreen\s*\.\s*(?:width|height)\s*-\s*(?:2\s*\*\s*)?(?:Theme\s*\.\s*size|look)\s*\.\s*window\s*\.\s*gutter\b")

# A `background` binding in a block's own text, its children's taken out.
BACKGROUND_BINDING = re.compile(r"(?:^|[;\n])\s*background\s*:")
ICON_BUTTON = "IconButton"
TITLE_CONTENT = re.compile(r"(?<![\w.])titleContent\s*:\s*")
HEADER_TOGGLES = frozenset(("Checkbox", "Switch", "Radio", "ToggleButton"))
# The Network flyout's header before VGS-2866, the must-fail control of
# header-toggle.
HEADER_TOGGLE_CONTROL = """Pane {
    title: "Network"
    titleContent: Checkbox {
        objectName: "network-hotspot-toggle"
        x: parent.width - layout.switchRoom - width - Theme.stack.inline
        anchors.verticalCenter: parent.verticalCenter
        text: "Hotspot"
        checked: body.hotspotActive
    }
}
"""
THEME_REFERENCE = re.compile(r"(?<![\w.$])Theme\.((?:[A-Za-z_]\w*)(?:\.[A-Za-z_]\w*)*)")
LOOK_REFERENCE = re.compile(r"(?<![\w$])look\.((?:[A-Za-z_]\w*)(?:\.[A-Za-z_]\w*)*)")
# The members of Theme a file that binds a plugin's own look reads.
APPEARANCE_MEMBERS = ("appearance", "glassFor")
THEME_MEMBER = re.compile(r"^\s*readonly property \w+ (\w+)\s*:", re.MULTILINE)
THEME_FUNCTION = re.compile(r"^\s*function (\w+)\s*\(", re.MULTILINE)
THEME_FIRST_MEMBER = re.compile(r"^\s*readonly property ", re.MULTILINE)

NUMBER = r"-?\d+(?:\.\d+)?"
LITERAL = r"\"[^\"]*\"|'[^']*'|" + NUMBER + r"|true|false|Font\.\w+"
# A property assignment: an optionally dotted name, a colon, and the value up
# to the end of that statement.
ASSIGNMENT = r"(?<![\w.])((?:[A-Za-z_]\w*\.)*(?:{names}))\s*:\s*([^;{{}}]*)"
FONT_NAMES = "family|pixelSize|pointSize|weight|bold|letterSpacing"
METRIC_NAMES = r"\w*(?:[wW]idth|[hH]eight|[pP]adding|[mM]argins?)|spacing|rowSpacing|columnSpacing"

HEX_COLOR = re.compile(r"[\"']#[0-9a-fA-F]{3,8}[\"']")
COLOR_CALL = re.compile(r"\bQt\.(rgba|hsla|hsva|lighter|darker|tint)\s*\(")
COLOR_ASSIGNMENT = re.compile(ASSIGNMENT.format(names=r"\w*[cC]olor"))
FONT_ASSIGNMENT = re.compile(ASSIGNMENT.format(names=FONT_NAMES))
RADIUS_ASSIGNMENT = re.compile(ASSIGNMENT.format(names="radius"))
METRIC_ASSIGNMENT = re.compile(ASSIGNMENT.format(names=METRIC_NAMES))
OPACITY_ASSIGNMENT = re.compile(ASSIGNMENT.format(names="opacity"))
DURATION_ASSIGNMENT = re.compile(ASSIGNMENT.format(names="duration"))
IS_NUMBER = re.compile(r"^" + NUMBER + r"$")
# A surface's look handed to GlassSurface, and a read of a group's
# background.
STANDARD_GROUP = re.compile(r"(?<![\w.])standard\s*:\s*Theme\.([A-Za-z_]\w*)\b(?!\s*\.)")
GROUP_BACKGROUND = re.compile(r"(?<![\w.$])Theme\.([A-Za-z_]\w*)\.background\b")
IS_PROPERTY_PATH = re.compile(r"^[A-Za-z_]\w*(?:\.[A-Za-z_]\w*)*$")
# A link's own underline, and a link Qt's anchor draws, on one code line.
OWN_UNDERLINE = re.compile(r"(?<![\w.])font\s*\.\s*underline\s*:|\bfont\s*\.\s*underline\s*=(?!=)|\bfont\s*\{[^}]*\bunderline\s*:|\bQt\.font\s*\([^)]*\bunderline\s*:|<u[\s>]|text-decoration\s*:\s*underline", re.IGNORECASE)
QT_ANCHOR = re.compile(r"<a\s[^>]*href|(?<![\w.])onLink(?:Activated|Hovered)\s*:|\bfunction\s+onLink(?:Activated|Hovered)\b|\blink(?:Activated|Hovered)\s*\.\s*connect\b", re.IGNORECASE)
IS_LITERAL = re.compile(r"^(?:" + LITERAL + r")$")
# The plugin Settings page host, under the plugins tree.
SETTINGS_PAGE_HOST = os.path.join("vgs.settings", "PluginPage.qml")
# These shared row and boxed-input APIs are the composition contract;
# plugin-owned subclasses are resolved from the discovered source files.
SETTINGS_ROW_TYPES = frozenset(("FormRow", "Field", "BindField"))
SETTINGS_INPUT_TYPES = frozenset(("TextField", "PasswordField", "TextArea", "Select", "ResultsFilter", "ShortcutField", "Slider", "SavedSlider", "LevelSlider", "PathField", "DateField", "TimeField", "TimeChipList", "WeekdayChipGroup", "TileGroup", "SegmentedControl"))
INPUT_WIDTH_BINDING = re.compile(r"(?:^|[;\n])\s*(width|implicitWidth|Layout\.(?:minimumWidth|maximumWidth|preferredWidth|fillWidth)|anchors\.(?:fill|left|right|horizontalCenter))\s*:")
INPUT_WIDTH_GROUP = re.compile(r"(?:^|[;\n])\s*(minimumWidth|maximumWidth|preferredWidth|fillWidth|fill|left|right|horizontalCenter)\s*:")
# A gap binding at the start of a statement, a property declaration's
# included, so the colon of a `? :` choice is never read as one.
GAP_BINDING = re.compile(r"(?:^|[;{])\s*(?:(?:readonly|required|default)\s+)*(?:property\s+[\w<>.]+\s+)?((?:[A-Za-z_]\w*\.)*(?:spacing|rowSpacing|columnSpacing|\w*[pP]adding|\w*[mM]argins?))\s*:\s*([^;{}]*)")
GAP_TOKEN = re.compile(r"^Theme\.(?!space\.)[A-Za-z_]\w*(?:\.[A-Za-z_]\w*)+$")
THEME_CALL = re.compile(r"^Theme\.[a-z]\w*\(")
NUMBER_TOKEN = re.compile(r"(?<![\w.])\d+(?:\.\d+)?")
QUOTED = re.compile(r"^[\"']([^\"']*)[\"']$")


def font_property(name):
    """True for a dotted font property and for a bare font-group name."""
    return name.startswith("font.") or "." not in name


def literal_findings(line, tokens=("Theme.",)):
    """Every literal-rule finding on one code line, as (rule, detail).
    `tokens` are the prefixes a radius may name to read a token."""
    out = []
    for m in HEX_COLOR.finditer(line):
        out.append(("literal-color", m.group(0)))
    for m in COLOR_CALL.finditer(line):
        out.append(("literal-color", "Qt." + m.group(1)))
    for m in COLOR_ASSIGNMENT.finditer(line):
        quoted = QUOTED.match(m.group(2).strip())
        if quoted and quoted.group(1) != "transparent" and not HEX_COLOR.match(m.group(2).strip()):
            out.append(("literal-color", m.group(1) + ": " + m.group(2).strip()))
    for m in FONT_ASSIGNMENT.finditer(line):
        if font_property(m.group(1)) and IS_LITERAL.match(m.group(2).strip()):
            out.append(("literal-font", m.group(1) + ": " + m.group(2).strip()))
    for m in RADIUS_ASSIGNMENT.finditer(line):
        value = m.group(2).strip()
        if not any(prefix in value for prefix in tokens) and not IS_PROPERTY_PATH.match(value):
            out.append(("literal-radius", m.group(1) + ": " + value))
    for m in METRIC_ASSIGNMENT.finditer(line):
        value = m.group(2).strip()
        if IS_NUMBER.match(value) and float(value) != 0:
            out.append(("literal-metric", m.group(1) + ": " + value))
    for m in OPACITY_ASSIGNMENT.finditer(line):
        value = m.group(2).strip()
        if IS_NUMBER.match(value) and float(value) not in (0, 1):
            out.append(("literal-opacity", m.group(1) + ": " + value))
    for m in DURATION_ASSIGNMENT.finditer(line):
        if IS_NUMBER.match(m.group(2).strip()):
            out.append(("literal-duration", m.group(1) + ": " + m.group(2).strip()))
    for m in OWN_UNDERLINE.finditer(line):
        out.append(("link-underline", m.group(0)))
    for m in QT_ANCHOR.finditer(line):
        out.append(("link-unshared", m.group(0)))
    return out


def one_call(value):
    """True when `value` is one call whose parenthesis closes at its end."""
    depth = 0
    for i, ch in enumerate(value):
        if ch == "(":
            depth += 1
        elif ch == ")":
            depth -= 1
            if depth == 0:
                return i == len(value) - 1
    return False


def gap_finding(value):
    """Whether a settings surface's gap value leaves the shared rhythm."""
    if value == "0" or GAP_TOKEN.match(value):
        return False
    if "Theme.space." in value:
        return True
    if THEME_CALL.match(value) and one_call(value):
        return False
    return "Theme." in value or any(float(n) != 0 for n in NUMBER_TOKEN.findall(value))


def settings_surfaces(root, looks, host):
    """Every settings surface under the plugin tree `root`: each plugin's
    pane, the page host when `host` is set, and each type of the plugin's
    own they compose."""
    todo = [look.pane for look in looks.values() if look.plugin and look.pane is not None]
    if host is not None:
        if not os.path.isfile(host):
            raise Unreadable(host, "the Settings page host is missing; the settings surface scan is broken")
        if not todo:
            raise Unreadable(root, "no plugin names a pane; the settings surface scan is broken")
        todo.append(host)
    surfaces = {}
    while todo:
        path = todo.pop()
        if path in surfaces:
            continue
        try:
            with open(path, encoding="utf-8") as fh:
                text = fh.read()
        except OSError as exc:
            raise Unreadable(path, exc.strerror) from exc
        code = blank_comments(text, literals=False)
        parsed = blocks(code)
        surfaces[path] = (parsed, code)
        for block in parsed:
            if block.type is not None and "." not in block.type:
                own = os.path.join(os.path.dirname(path), block.type + ".qml")
                if os.path.isfile(own):
                    todo.append(own)
    return surfaces


def settings_row_layout(surfaces):
    """Check the settings surface closure for page-owned row decoration."""
    for path, (parsed, _code) in surfaces.items():
        for block in parsed:
            kind = base_type(block.type, None)
            if kind == "GroupList":
                for match in re.finditer(r"(?:^|[;\n])\s*(boxed|padsRows|sidePadding|frame)\s*:", block.own_text()):
                    yield path, block.own_lines[match.start(1)], match.group(1)
            if kind in SETTINGS_ROW_TYPES and any(child.type == "Badge" for child in block.children):
                yield path, block.line, "use the row's tag"
            if kind == "Card" and any(child.type in SETTINGS_ROW_TYPES or child.type == "SettingField" for child in block.children):
                yield path, block.line, "use a settings GroupList"


def settings_input_widths(surfaces):
    """Page-owned sizing of row-contained boxed inputs, including local
    subclasses and inputs a local wrapper composes. Inner controls of a
    boxed composite are its own layout, not another settings allocation."""
    roots = {path: next((block for block in parsed if block.type is not None), None)
             for path, (parsed, _code) in surfaces.items()}
    anchor_groups = {path: {code.count("\n", 0, match.end()) + 1
                            for match in re.finditer(r"\banchors\s*\{", code)}
                     for path, (_parsed, code) in surfaces.items()}

    def own_type(path, name):
        if name is None or "." in name:
            return None
        own = os.path.join(os.path.dirname(path), name + ".qml")
        return own if own in roots else None

    def kind(path, name, seen=frozenset()):
        own = own_type(path, name)
        if own is not None and own not in seen and roots[own] is not None:
            return kind(own, roots[own].type, seen | {own})
        return base_type(name, None)

    found = set()
    visited = set()

    def visit_file(path, in_row):
        state = (path, in_row)
        if state in visited or roots[path] is None:
            return
        visited.add(state)
        visit(path, roots[path], in_row)

    def visit(path, block, in_row):
        control = kind(path, block.type)
        boxed = control in SETTINGS_INPUT_TYPES
        if in_row and boxed:
            for match in INPUT_WIDTH_BINDING.finditer(block.own_text()):
                found.add((path, block.own_lines[match.start(1)], match.group(1)))
            for group in block.children:
                # Grouped attached properties use the shared block parser,
                # whose object types deliberately omit lowercase groups.
                if group.type == "Layout" or (group.type is None and group.line in anchor_groups[path]):
                    for match in INPUT_WIDTH_GROUP.finditer(group.own_text()):
                        found.add((path, group.own_lines[match.start(1)], match.group(1)))
        own = own_type(path, block.type)
        if own is not None:
            visit_file(own, in_row)
        child_row = control in SETTINGS_ROW_TYPES or (in_row and not boxed)
        for child in block.children:
            visit(path, child, child_row)

    for path in surfaces:
        visit_file(path, False)
    return sorted(found)


def standard_groups(repo):
    """Every token group a shipped file hands GlassSurface as its
    `standard` look."""
    shell = os.path.join(repo, "shell")
    groups = set()
    for tree in ("Ui", "Hosts", "plugins"):
        for _path, _number, line in source_lines(os.path.join(shell, tree)):
            groups.update(STANDARD_GROUP.findall(line))
    if not groups:
        raise Unreadable(shell, "no file hands GlassSurface a standard look; the surface scan is broken")
    return groups


def unknown_prefix(dotted, paths, leaves):
    """The shortest prefix of `dotted` that names no path, or None once a
    prefix names a leaf, whose value's own properties are not judged."""
    parts = dotted.split(".")
    for i in range(1, len(parts) + 1):
        prefix = ".".join(parts[:i])
        if prefix in leaves:
            return None
        if prefix not in paths:
            return prefix
    return None


class Look:
    """A plugin's appearance: the declared file and its table's paths, or
    None for a plugin that declares none."""

    def __init__(self, repo, plugin, require_manifest):
        commons = os.path.join(repo, "shell", "Commons")
        command = ["node", "-e", APPEARANCE, os.path.join(repo, "bin", "lib", "qml-library.js"), os.path.join(repo, "shell", "Core", "PluginLogic.js"),
                   os.path.join(commons, "ThemeLogic.js"), os.path.join(commons, "Tokens.js"), plugin]
        try:
            run = subprocess.run(command, capture_output=True, text=True, check=False, env=NODE_ENV)
        except OSError as exc:
            raise Unreadable("appearance", exc.strerror) from exc
        if run.returncode != 0:
            raise Unreadable(plugin, "appearance judge exited " + str(run.returncode) + ": " + run.stderr.strip())
        answer = json.loads(run.stdout)
        manifest = os.path.join(plugin, "manifest.json")
        if answer["error"] is not None:
            if not os.path.exists(manifest):
                self.plugin = require_manifest
                self.file = None
                self.pane = None
                return
            raise Unreadable(manifest, answer["error"])
        self.plugin = True
        self.file = None if answer["appearance"] is None else os.path.join(plugin, answer["appearance"])
        self.pane = None if answer["pane"] is None else os.path.join(plugin, answer["pane"])
        self.refusals = answer["refusals"]
        self.small = answer["small"]
        self.paths = set(answer["paths"])
        self.leaves = {p for p in self.paths if not any(other.startswith(p + ".") for other in self.paths)}


class Table:
    """The token paths a `Theme.<path>` may name."""

    def __init__(self, repo):
        commons = os.path.join(repo, "shell", "Commons")
        self.glass_file = os.path.join(commons, "Glass.js")
        command = ["node", "-e", TOKEN_PATHS, os.path.join(repo, "bin", "lib", "qml-library.js"), os.path.join(commons, "Tokens.js"), os.path.join(commons, "ThemeLogic.js"), self.glass_file]
        try:
            run = subprocess.run(command, capture_output=True, text=True, check=False, env=NODE_ENV)
        except OSError as exc:
            raise Unreadable("token-table", exc.strerror) from exc
        if run.returncode != 0:
            raise Unreadable("token-table", "node exited " + str(run.returncode) + ": " + run.stderr.strip())
        listed = json.loads(run.stdout)
        self.paths = set(listed["paths"])
        self.leaves = set(listed["leaves"])
        if not self.leaves:
            raise Unreadable("token-table", "the judge listed no token; the table walk is broken")
        self.glass_refusals = listed["glass"]["refusals"]
        self.glass_paths = set(listed["glass"]["paths"])
        self.glass_leaves = set(listed["glass"]["leaves"])
        if not self.glass_refusals and not self.glass_leaves:
            raise Unreadable(self.glass_file, "the judge listed no glass token; the table walk is broken")
        self.theme = os.path.join(commons, "Theme.qml")
        try:
            with open(self.theme, encoding="utf-8") as fh:
                text = fh.read()
        except OSError as exc:
            raise Unreadable(self.theme, exc.strerror) from exc
        self.members = set(THEME_MEMBER.findall(text)) | set(THEME_FUNCTION.findall(text))
        first = THEME_FIRST_MEMBER.search(text)
        if first is None:
            raise Unreadable(self.theme, "no read-only property declared; the member scan is broken")
        self.members_line = text.count("\n", 0, first.start()) + 1
        self.unpublished = sorted(group for group in self.paths if "." not in group and group not in self.members)

    def unknown(self, dotted):
        """The rule and the shortest prefix of `dotted` that names nothing,
        or None. `glass` takes the paths of Glass.js; another member
        Theme.qml declares that is no group, such as `name`, takes any path
        under it."""
        parts = dotted.split(".")
        if parts[0] == GLASS_MEMBER and len(parts) > 1 and not self.glass_refusals:
            unknown = unknown_prefix(".".join(parts[1:]), self.glass_paths, self.glass_leaves)
            return None if unknown is None else ("glass-unknown", GLASS_MEMBER + "." + unknown)
        if parts[0] in self.members and parts[0] not in self.paths:
            return None
        unknown = unknown_prefix(dotted, self.paths, self.leaves)
        return None if unknown is None else ("token-unknown", unknown)


def plugin_looks(repo, root, plugins):
    """The appearance of every plugin under `root`, keyed by its directory.
    `plugins` is "children" when each directory under `root` is a plugin,
    "self" when `root` is one, and None for a tree the rules skip."""
    if plugins is None:
        return {}
    if plugins == "self":
        dirs = [root]
        require_manifest = True
    else:
        try:
            names = sorted(os.listdir(root))
        except OSError as exc:
            raise Unreadable(root, exc.strerror) from exc
        dirs = [os.path.join(root, name) for name in names if os.path.isdir(os.path.join(root, name))]
        require_manifest = False
    return {d: Look(repo, d, require_manifest) for d in dirs}


def manifestless_plugin_dir(looks, path):
    """The manifestless plugin directory `path` sits in, or None."""
    for directory, look in looks.items():
        if not look.plugin and path.startswith(directory + os.sep):
            return directory
    return None


# A file that binds its plugin's look, as `Theme.appearance(TOKENS, LIGHT)`.
# It and a file that reads a path of a look its owner hands it, as
# `menu.look.flyout.padding`, draw with the look; the plugin's other files
# draw with Theme.
LOOK_BINDING = re.compile(r"\bTheme\s*\.\s*appearance\s*\(")


def look_of(looks, path):
    """The appearance of the plugin `path` sits in, or None."""
    for directory, look in looks.items():
        if path.startswith(directory + os.sep) and look.file is not None:
            return look
    return None


def icon_button_backgrounds(path, text, shared):
    """The lines of every qs.Ui IconButton in `text` that binds `background`.
    `shared` is the shared control's file; an unqualified IconButton beside
    any other IconButton.qml is that file's type."""
    sibling = os.path.join(os.path.dirname(path), ICON_BUTTON + ".qml")
    local = os.path.isfile(sibling) and os.path.realpath(sibling) != os.path.realpath(shared)
    lines = []
    for block in blocks(blank_comments(text, literals=False)):
        if base_type(block.type, None) != ICON_BUTTON:
            continue
        if local and "." not in block.type:
            continue
        if BACKGROUND_BINDING.search(block.own_text()):
            lines.append(block.line)
    return lines


def closing(code, at):
    """The index just past the bracket or brace that closes the one at `at`."""
    pair = {"[": "]", "{": "}"}[code[at]]
    depth = 0
    for i in range(at, len(code)):
        if code[i] == code[at]:
            depth += 1
        elif code[i] == pair:
            depth -= 1
            if depth == 0:
                return i + 1
    return len(code)


def header_toggles(text):
    """The lines of every toggle control inside a `titleContent` binding."""
    code = blank_comments(text, literals=False)
    spans = []
    for m in TITLE_CONTENT.finditer(code):
        start = m.end()
        if start < len(code) and code[start] == "[":
            spans.append((start, closing(code, start)))
            continue
        brace = code.find("{", start)
        if brace != -1 and "\n" not in code[start:brace].strip():
            spans.append((start, closing(code, brace)))
    return [block.line for block in blocks(code)
            if base_type(block.type, None) in HEADER_TOGGLES and any(start <= block.open_at < end for start, end in spans)]


def check_tree(root, table, literal, looks, surfaces, settings, findings, notices, shared_icon_button, shared_link_text):
    """Check every source file under `root`; answer the file count.
    `settings` are the settings surfaces among them; `shared_icon_button` is
    qs.Ui's IconButton.qml."""
    files = set()
    binders = set()
    for path, text in source_texts(root):
        if manifestless_plugin_dir(looks, path) is not None:
            continue
        code = blank_comments(text)
        if LOOK_BINDING.search(code) or LOOK_REFERENCE.search(code):
            binders.add(path)
        for match in SCREEN_GUTTER.finditer(code):
            number = code.count("\n", 0, match.start()) + 1
            findings.append(f"window-room {path}:{number} screen-gutter")
        if literal is not None and path.endswith(".qml"):
            for number in icon_button_backgrounds(path, text, shared_icon_button):
                (findings if literal == "finding" else notices).append(f"icon-button-background {path}:{number} {ICON_BUTTON}.background")
            for number in header_toggles(text):
                (findings if literal == "finding" else notices).append(f"header-toggle {path}:{number} titleContent")
    for look in looks.values():
        if look.file is not None:
            for refusal in look.refusals:
                findings.append(f"appearance-refused {look.file}:1 {refusal}")
            for small in look.small:
                (findings if literal != "notice" else notices).append(f"type-floor {look.file}:1 {small}")
    for path, number, line in source_lines(root):
        if manifestless_plugin_dir(looks, path) is not None:
            continue
        files.add(path)
        plugin_look = look_of(looks, path)
        look = plugin_look if path in binders else None
        for m in THEME_REFERENCE.finditer(line):
            unknown = table.unknown(m.group(1))
            if unknown is not None:
                findings.append(f"{unknown[0]} {path}:{number} Theme.{unknown[1]}")
            elif look is not None and m.group(1).split(".")[0] not in APPEARANCE_MEMBERS:
                findings.append(f"theme-read {path}:{number} Theme.{m.group(1)}")
        if look is not None and not look.refusals:
            for m in LOOK_REFERENCE.finditer(line):
                unknown = unknown_prefix(m.group(1), look.paths, look.leaves)
                if unknown is not None:
                    findings.append(f"look-unknown {path}:{number} look.{unknown}")
        if literal is None or (plugin_look is not None and path == plugin_look.file):
            continue
        for m in GROUP_BACKGROUND.finditer(line):
            if m.group(1) in surfaces:
                (findings if literal == "finding" else notices).append(f"glass-bypass {path}:{number} Theme.{m.group(1)}.background")
        for rule, detail in literal_findings(line, ("Theme.",) if look is None else ("Theme.", "look.")):
            # LinkText parses anchors and hit-tests its invisible twin.
            # It strips the anchors from the document it draws.
            if path == shared_link_text and rule == "link-unshared" and detail.lower().startswith("<a"):
                continue
            (findings if literal == "finding" else notices).append(f"{rule} {path}:{number} {detail}")
        if path in settings:
            for m in GAP_BINDING.finditer(line):
                if gap_finding(m.group(2).strip()):
                    (findings if literal == "finding" else notices).append(f"settings-gap {path}:{number} {m.group(1)}: {m.group(2).strip()}")
    if not files:
        raise Unreadable(root, "no source file found")
    return len(files)


def main(argv):
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--repo", default=os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
    parser.add_argument("plugin_dirs", nargs="*")
    args = parser.parse_args(argv[1:])
    repo = os.path.abspath(args.repo)
    shell = os.path.join(repo, "shell")
    shared_link_text = os.path.join(shell, "Ui", "feedback", "LinkText.qml")
    templates = os.path.join(repo, ".agents", "skills", "vgs-plugin", "templates")
    fixtures = os.path.join(repo, "scripts", "smoke", "fixtures", "plugins")
    # root -> how a literal rule is reported there (a finding, a notice, or
    # not judged) and where its plugins are, for the appearance rules.
    if args.plugin_dirs:
        trees = [(os.path.abspath(d), "notice", "self") for d in args.plugin_dirs]
    else:
        trees = [(os.path.join(shell, "Ui"), "finding", None), (os.path.join(shell, "Hosts"), "finding", None), (os.path.join(shell, "plugins"), "finding", "children"),
                 (templates, "finding", None), (os.path.join(shell, "Commons"), None, None), (os.path.join(shell, "Core"), None, None), (fixtures, None, None)]
    findings = []
    notices = []
    files = 0
    if not header_toggles(HEADER_TOGGLE_CONTROL):
        findings.append(f"header-toggle-control {os.path.abspath(__file__)}:1 the planted Network header passed")
    try:
        table = Table(repo)
        surfaces = standard_groups(repo)
        for group in table.unpublished:
            findings.append(f"group-unpublished {table.theme}:{table.members_line} {group}")
        for refusal in table.glass_refusals:
            findings.append(f"appearance-refused {table.glass_file}:1 {refusal}")
        for root, literal, plugins in trees:
            looks = plugin_looks(repo, root, plugins)
            settings = set() if plugins is None else settings_surfaces(root, looks, os.path.join(root, SETTINGS_PAGE_HOST) if plugins == "children" else None)
            if plugins is not None:
                for path, number, reason in settings_row_layout(settings):
                    (findings if literal == "finding" else notices).append(f"settings-row-layout {path}:{number} {reason}")
                for path, number, property_name in settings_input_widths(settings):
                    (findings if literal == "finding" else notices).append(f"settings-input-width {path}:{number} {property_name}")
            files += check_tree(root, table, literal, looks, surfaces, settings, findings, notices,
                                os.path.join(shell, "Ui", "controls", ICON_BUTTON + ".qml"), shared_link_text)
    except Unreadable as exc:
        print(f"check-design-tokens: unreadable: {exc.path}: {exc.strerror}")
        return 2
    for line in notices:
        print("notice " + line)
    for line in findings:
        print(line)
    if findings:
        print(f"check-design-tokens: findings={len(findings)}")
        return 1
    print(f"check-design-tokens: ok files={files}")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
