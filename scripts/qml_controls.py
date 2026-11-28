"""Shared QML object parsing and control sets for static checks."""

import os
import re

TEMPLATE_CONTROLS = frozenset((
    "AbstractButton", "Button", "CheckBox", "CheckDelegate", "DelayButton", "ItemDelegate",
    "MenuBarItem", "MenuItem", "RadioButton", "RadioDelegate", "RoundButton", "SwipeDelegate",
    "Switch", "SwitchDelegate", "TabButton", "ToolButton", "Slider", "RangeSlider", "Dial",
))

TEMPLATES_ALIAS = re.compile(r"^\s*import\s+QtQuick\.Templates(?:\s+[\d.]+)?\s+as\s+(\w+)\s*$", re.M)
TYPE_BEFORE = re.compile(r"(?:^|[^\w.$])((?:[A-Za-z_]\w*\.)*[A-Z]\w*)\s*$")
NO_BUTTON = re.compile(r"\bacceptedButtons\s*:\s*Qt\.NoButton\b")
QS_UI_CONTROL_FLOOR = 8
# The Qt Quick positioners and layouts, each of which places every visible
# child it holds.
POSITIONERS = frozenset(("Column", "Row", "Flow", "Grid", "ColumnLayout", "RowLayout", "GridLayout"))
DEFAULT_PROPERTY = re.compile(r"(?:^|[;\n])\s*default\s+property\b")
DEFAULT_DATA = re.compile(r"(?:^|[;\n])\s*default\s+property\s+alias\s+\w+\s*:\s*([A-Za-z_]\w*)\.(?:data|children)\s*(?=;|\n|$)")
OBJECT_ID = re.compile(r"(?:^|[;\n])\s*id\s*:\s*([A-Za-z_]\w*)\s*(?=;|\n|$)")
# qs_ui_positioners found 13 when this floor was set (Card, Dialog,
# Disclosure, GroupList, KeyCaps, KeyHints, Menu, Pane, Popover,
# RowActions, Section, SectionHeader, TimeChipList).
QS_UI_POSITIONER_FLOOR = 10


class Block:
    """One `{ }` block with the object type that opened it, when any."""

    def __init__(self, type_name, line, parent, open_at):
        self.type = type_name
        self.line = line
        self.parent = parent
        self.open_at = open_at
        self.close_at = None
        self.children = []
        self.own = []
        # The line of each character of `own`, for a rule that reports a
        # binding inside the block.
        self.own_lines = []

    def own_text(self):
        return "".join(self.own)


def blocks(code, *, strict=False):
    """Every block of `code`, after comments and string contents are blanked."""
    root = Block(None, 0, None, -1)
    found = []
    current = root
    line = 1
    segment_start = 0
    for i, ch in enumerate(code):
        if ch == "\n":
            line += 1
        if ch == "{":
            m = TYPE_BEFORE.search(code[segment_start:i])
            type_name, at = (m.group(1), line - code[segment_start + m.start(1):i].count("\n")) if m else (None, line)
            block = Block(type_name, at, current, i)
            current.children.append(block)
            found.append(block)
            current = block
            segment_start = i + 1
        elif ch == "}":
            if current.parent is not None:
                current.close_at = i
                current = current.parent
            elif strict:
                raise ValueError(f"unmatched closing brace on line {line}")
            segment_start = i + 1
        else:
            if ch == ";":
                segment_start = i + 1
            current.own.append(ch)
            current.own_lines.append(line)
    if strict and current is not root:
        raise ValueError(f"unclosed brace on line {current.line}")
    return found


def base_type(block_type, alias):
    if block_type is None:
        return ""
    if alias is not None and block_type.startswith(alias + "."):
        return block_type[len(alias) + 1:]
    if "." in block_type:
        return block_type.rsplit(".", 1)[1]
    return block_type


def marker(raw_lines, line, regex):
    """Whether the adjacent comment block above `line` holds `regex`."""
    above = line - 2
    while above >= 0 and raw_lines[above].lstrip().startswith("//"):
        if regex.match(raw_lines[above]):
            return True
        above -= 1
    return False


def template_alias(code):
    match = TEMPLATES_ALIAS.search(code)
    return match.group(1) if match else None


def takes_click(block, alias):
    kind = base_type(block.type, alias)
    if block.type == "MouseArea":
        return NO_BUTTON.search(block.own_text()) is None
    if block.type == "TapHandler":
        return True
    return alias is not None and block.type.startswith(alias + ".") and kind in TEMPLATE_CONTROLS


def qmldir_exports(repo, directory=os.path.join("shell", "Ui"), every=False):
    """Yield (name, path) for each versioned type the qmldir in `directory`
    exports, `name 1.0 file`. With `every`, its `singleton` and `internal`
    entries too, which a file of the module or an importer names in the
    same way. A qmldir that cannot be read raises OSError."""
    with open(os.path.join(repo, directory, "qmldir"), "r", encoding="utf-8") as handle:
        for raw in handle:
            parts = raw.split()
            if not parts or parts[0].startswith(("#", ".")) or parts[0] == "module":
                continue
            kind = parts[0] if parts[0] in ("internal", "singleton") else ""
            if kind:
                if not every:
                    continue
                parts = parts[1:]
            if kind == "internal" and len(parts) >= 2:
                yield parts[0], os.path.join(repo, directory, parts[1])
            elif kind != "internal" and len(parts) >= 3 and parts[1][0].isdigit():
                yield parts[0], os.path.join(repo, directory, parts[2])


def qs_ui_controls(repo):
    from qml_source import blank_comments

    controls = set()
    for name, path in qmldir_exports(repo):
        try:
            with open(path, "r", encoding="utf-8-sig") as handle:
                text = handle.read()
        except OSError:
            continue
        code = blank_comments(text)
        alias = template_alias(code)
        parsed = blocks(blank_comments(text, literals=False))
        root = next((block for block in parsed if block.type is not None), None)
        if root is None:
            continue
        kind = base_type(root.type, alias)
        if (alias is not None and root.type.startswith(alias + ".") and kind in TEMPLATE_CONTROLS) or kind == "Button":
            controls.add(name)
    if len(controls) < QS_UI_CONTROL_FLOOR:
        raise RuntimeError(f"qs-ui-controls-extractor-broken count={len(controls)} floor={QS_UI_CONTROL_FLOOR}")
    return frozenset(controls)


def qs_ui_positioners(repo):
    """The qs.Ui components that lay out the children declared in them: one
    whose default property aliases the `data` or `children` of a positioner,
    or of another such component, or whose root is one and which declares no
    default property of its own. Read from the qmldir and each file; a file
    that cannot be read raises OSError, and a count under the floor names
    the extractor as broken."""
    from qml_source import blank_comments

    holds = {}
    for name, path in qmldir_exports(repo):
        with open(path, "r", encoding="utf-8-sig") as handle:
            text = handle.read()
        parsed = blocks(blank_comments(text, literals=False))
        root = next((block for block in parsed if block.type is not None), None)
        if root is None:
            continue
        own = root.own_text()
        target = DEFAULT_DATA.search(own)
        if target is not None:
            held = next((block for block in parsed if block.type is not None
                         and (named := OBJECT_ID.search(block.own_text())) is not None and named.group(1) == target.group(1)), None)
            holds[name] = None if held is None else base_type(held.type, None)
        elif DEFAULT_PROPERTY.search(own) is None:
            holds[name] = base_type(root.type, None)
    found = set()
    grew = True
    while grew:
        grew = False
        for name, kind in holds.items():
            if name not in found and (kind in POSITIONERS or kind in found):
                found.add(name)
                grew = True
    if len(found) < QS_UI_POSITIONER_FLOOR:
        raise RuntimeError(f"qs-ui-positioners-extractor-broken count={len(found)} floor={QS_UI_POSITIONER_FLOOR}")
    return frozenset(found)
