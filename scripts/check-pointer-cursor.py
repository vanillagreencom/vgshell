#!/usr/bin/env python3
"""Enforce the pointer rules docs/architecture/design-system.md § Pointer states,
and where a list's ListCursor sits and who draws a list's hover (§ Motion).

Every element of shipped QML that takes a click shows the pointing hand
through `PointerCursor` from qs.Ui, the one owner of the hand. Each view
disables mouse dragging and declares its touchpad scroll handler, no list
row draws a hover of its own, and no list lays out the plate under its
pointer as a row:
  cursor-missing   an element that takes a click declares no PointerCursor
                   among its direct children. A TapHandler holds no
                   children, so it takes one among its parent's. The
                   elements that take a click are a MouseArea, unless it
                   sets `acceptedButtons: Qt.NoButton`, a TapHandler, and a
                   control extending one of TEMPLATE_CONTROLS, named through
                   the alias an `import QtQuick.Templates as <alias>` line
                   binds. A HoverHandler takes no click. The line
                   `// pointer-cursor-exempt: <reason>` in the comment block
                   directly above the element exempts it; a marker with no
                   reason exempts nothing.
  cursor-literal   `Qt.PointingHandCursor` in any file but the
                   repository's own shell/Ui/foundation/PointerCursor.qml,
                   matched by resolved path, so a file of that name under
                   any other tree, a plugin's included, is no owner.
  mouse-drag       an element of DRAG_VIEWS, Flickable and the views built
                   on it, that does not set `acceptedButtons: Qt.NoButton`
                   among its own properties, so a mouse press and drag
                   scrolls it. ScrollArea in qs.Ui sets it once for every
                   use. No marker exempts it.
  touchpad-scroll an element of DRAG_VIEWS that has no direct TouchpadScroll
                   child with `view` bound to the view's own `id`. Qualified
                   component names count too. A noninteractive view directly
                   inside ScrollArea uses the area's handler. No marker exempts it.
  row-hover        a colour binding that reads `hovered` or `containsMouse`
                   in a list row, a block of LIST_ROWS or any block inside
                   one: the row draws a hover of its own, where the list's
                   ListCursor draws the one hover under the row the pointer
                   is on and the row reads `lit` for its colours. Qualified
                   component names count too. No marker exempts it.
  cursor-positioner a ListCursor declared as a direct child of a positioner
                   or layout of POSITIONERS, or of a qs.Ui component that
                   lays out what it holds, such as Pane or Section, which
                   qml_controls.qs_ui_positioners reads from the
                   repository's shell/Ui: the positioner lays the shown
                   plate out as a row and moves every row after it. Declare
                   the cursor beside it, in the item that holds it. A
                   cursor that binds its own `parent` is placed there and
                   passes. Qualified component names count too. No marker
                   exempts it.
The rules read code with comments blanked, through scripts/qml_source.py;
the structure is read with string contents blanked too, so a brace inside a
string opens no block.

Usage: check-pointer-cursor.py [DIR...]
With no directory, the repository's shell/ and the vgs-plugin skill
templates, which a plugin author copies. `vgs-plugin check` passes one
plugin directory.

Every finding is one line: `<rule> <file>:<line> <detail>`. A touchpad-scroll
detail names the view type and has `id=<id>` and
`required="TouchpadScroll { view: <id> }"` fields; the control suite reads
these fields. A view without an id uses `<missing>` and `<view-id>`.
The pass is
`check-pointer-cursor: ok files=<n> clickable=<n> exempt=<n> views=<n> cursors=<n> rows=<n>`,
`views` counting the elements of DRAG_VIEWS read, `cursors` the ListCursor
elements and `rows` the elements of LIST_ROWS. Exit 0 when clean, 1 on
any finding, 2 when a directory or file cannot be read, printed as
`check-pointer-cursor: unreadable: <path>: <strerror>`, and so does a qs.Ui
file the positioner reading cannot open. A tree the walk
found no QML file in is unreadable too: an empty walk certifies nothing.
"""
import os
import re
import sys

# A check writes nothing into the tree it reads, so the shared module leaves
# no bytecode cache beside it.
sys.dont_write_bytecode = True
from qml_source import Unreadable, blank_comments, source_texts
from qml_controls import NO_BUTTON, POSITIONERS, base_type, blocks, marker, qs_ui_positioners, takes_click, template_alias

REPO = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
DEFAULT_ROOTS = (os.path.join(REPO, "shell"), os.path.join(REPO, ".agents", "skills", "vgs-plugin", "templates"))
OWNER = os.path.realpath(os.path.join(REPO, "shell", "Ui", "foundation", "PointerCursor.qml"))
COMPONENT = "PointerCursor"
# Flickable and the Qt Quick views built on it, each of which drags its
# content with the left mouse button unless told otherwise.
DRAG_VIEWS = frozenset(("Flickable", "ListView", "GridView", "TableView", "TreeView", "HorizontalHeaderView", "VerticalHeaderView"))
OWN_PARENT = re.compile(r"(?:^|[;\n])\s*parent\s*:")
# The rows of a list: the template's delegate and the qs.Ui rows, whose
# list draws its hover through its ListCursor.
LIST_ROWS = frozenset(("ItemDelegate", "ListItem", "ContentRow", "NavigationRow", "MenuItem", "Disclosure"))
COLOUR_BINDING = re.compile(r"(?:^|[;\n])\s*((?:[A-Za-z_]\w*\.)?color\s*:[^;\n]*)")
HOVER_STATE = re.compile(r"\b(?:hovered|containsMouse)\b")

LITERAL = re.compile(r"\bQt\.PointingHandCursor\b")
EXEMPT = re.compile(r"^\s*//\s*pointer-cursor-exempt:\s*\S")
VIEW_ID = re.compile(r"(?:^|[;\n])\s*id\s*:\s*([A-Za-z_]\w*)\s*(?=;|\n|$)")
SCROLL_VIEW = re.compile(r"(?:^|[;\n])\s*view\s*:\s*([A-Za-z_]\w*)\s*(?=;|\n|$)")
NONINTERACTIVE = re.compile(r"(?:^|[;\n])\s*interactive\s*:\s*false\s*(?=;|\n|$)")


def declares_cursor(block):
    return any(child.type == COMPONENT for child in block.children)


def subtree(block):
    out = [block]
    for at in out:
        out.extend(at.children)
    return out


def hover_colours(row):
    """The lines in `row` and the blocks inside it that bind a colour to
    the pointer's hover."""
    lines = set()
    for block in subtree(row):
        own = block.own_text()
        for match in COLOUR_BINDING.finditer(own):
            if HOVER_STATE.search(match.group(1)):
                lines.add(block.own_lines[match.start(1)])
    return lines


def check_tree(root, findings, counts, positioners):
    files = 0
    for path, text in source_texts(root):
        code = blank_comments(text)
        if os.path.realpath(path) != OWNER:
            for number, code_line in enumerate(code.split("\n"), 1):
                if LITERAL.search(code_line):
                    findings.append(f"cursor-literal {path}:{number} {code_line.strip()}")
        if not path.endswith(".qml"):
            continue
        files += 1
        alias = template_alias(code)
        raw_lines = text.split("\n")
        hover_lines = set()
        for block in blocks(blank_comments(text, literals=False)):
            if block.type is None:
                continue
            if base_type(block.type, None) in DRAG_VIEWS:
                counts["views"] += 1
                own = block.own_text()
                if NO_BUTTON.search(own) is None:
                    findings.append(f"mouse-drag {path}:{block.line} {block.type}: it does not set acceptedButtons: Qt.NoButton")
                # The parent owns the gesture. A view whose interactivity
                # can change still needs its own handler.
                if base_type(block.parent.type, None) == "ScrollArea" and NONINTERACTIVE.search(own):
                    continue
                view_id = VIEW_ID.search(own)
                name = view_id.group(1) if view_id else None
                if name is None or not any(
                    base_type(child.type, None) == "TouchpadScroll"
                    and (binding := SCROLL_VIEW.search(child.own_text())) is not None
                    and binding.group(1) == name
                    for child in block.children
                ):
                    findings.append(f'touchpad-scroll {path}:{block.line} {block.type} id={name or "<missing>"} required="TouchpadScroll {{ view: {name or "<view-id>"} }}"')
            if base_type(block.type, None) in LIST_ROWS:
                counts["rows"] += 1
                for line in sorted(hover_colours(block) - hover_lines):
                    hover_lines.add(line)
                    findings.append(f"row-hover {path}:{line} {block.type}: the row colours itself by the pointer's hover; the list's ListCursor draws the one hover and the row reads lit")
            if base_type(block.type, None) == "ListCursor":
                counts["cursors"] += 1
                holder = block.parent.type if block.parent is not None else None
                if base_type(holder, None) in positioners and OWN_PARENT.search(block.own_text()) is None:
                    findings.append(f"cursor-positioner {path}:{block.line} ListCursor: its parent {holder} lays the plate out as a row; declare it beside the {holder}")
            if not takes_click(block, alias):
                continue
            counts["clickable"] += 1
            holder = block.parent if block.type == "TapHandler" else block
            if declares_cursor(holder):
                continue
            if marker(raw_lines, block.line, EXEMPT):
                counts["exempt"] += 1
                continue
            where = "its parent declares" if block.type == "TapHandler" else "it declares"
            findings.append(f"cursor-missing {path}:{block.line} {block.type}: {where} no {COMPONENT} and carries no exemption")
    if files == 0:
        raise Unreadable(root, "no QML file found")
    counts["files"] += files


def main(argv):
    roots = argv[1:] or list(DEFAULT_ROOTS)
    findings = []
    counts = {"files": 0, "clickable": 0, "exempt": 0, "views": 0, "cursors": 0, "rows": 0}
    try:
        try:
            positioners = POSITIONERS | qs_ui_positioners(REPO)
        except OSError as exc:
            raise Unreadable(exc.filename or os.path.join(REPO, "shell", "Ui"), exc.strerror or str(exc))
        for root in roots:
            check_tree(os.path.abspath(root), findings, counts, positioners)
    except Unreadable as exc:
        print(f"check-pointer-cursor: unreadable: {exc.path}: {exc.strerror}")
        return 2
    for line in findings:
        print(line)
    if findings:
        print(f"check-pointer-cursor: findings={len(findings)}")
        return 1
    print(f"check-pointer-cursor: ok files={counts['files']} clickable={counts['clickable']} exempt={counts['exempt']} views={counts['views']} cursors={counts['cursors']} rows={counts['rows']}")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
