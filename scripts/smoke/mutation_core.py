"""Locate structural smoke edits and publish them to owned disposable files."""

from contextlib import ExitStack
import ast
from dataclasses import dataclass
from functools import partial
import json
import os
from pathlib import Path
import re
import stat
import sys
from textwrap import dedent
from uuid import uuid4

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from qml_controls import OBJECT_ID, blocks
from qml_source import blank_comments


DIRECTORY = os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW | os.O_CLOEXEC
REGULAR = os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK | os.O_CLOEXEC
CLOSERS = {"(": ")", "[": "]", "{": "}"}
TOKENS = re.compile(r"(?<![\w$])const(?![\w$])|[(){}\[\],;\n]")
DECLARATION_TOKENS = re.compile(r"(?<![\w$.])(?:const|let|var)(?![\w$])|[(){}\[\],;\n]")
FUNCTION_TOKENS = re.compile(r"(?<![\w$.])function(?![\w$])|[(){}\[\]]")
JS_DIRECTIVE = re.compile(r"^\.(?:pragma|import)\b")
ASYNC_PREFIX = re.compile(r"(?<![\w$.])async[^\S\r\n\u2028\u2029]+$")
CONTINUE_LEFT = re.compile(r"(?:&&|\|\||===?|!==?|=>|(?<!\+)\+|[.?:]|\btypeof)$")
CONTINUE_RIGHT = re.compile(r"(?:&&|\|\||===?|!==?|\+(?!\+)|[.?:(])")
QML_MEMBER = re.compile(r"(?:(?:property|readonly|required|default|function|signal|component|enum)\b|[\w.]+\s*[:{])")
INLINE_IF = re.compile(r"\s*if\s*\([^(){}]*\)")
IF_START = re.compile(r"(?:^|(?<=[;\n{}]))\s*(?:(?P<else>else)\s+)?(?P<keyword>if)\s*\(")
CONTROL_BLOCK = re.compile(r"(?:^|(?<=[;\n{}]))\s*(?:else\s+)?(?P<kind>if|for|while)\s*\(")
ELSE_BLOCK = re.compile(r"[;}]\s*else\s*\{")
TRY_BLOCK = re.compile(r"(?:^|(?<=[;\n{}]))\s*try\s*\{")
TRY_HANDLER = re.compile(r"\s*(?:catch(?:\s*\([^(){}]*\))?|finally)\s*")
DELIMITER = re.compile(r"[(){}\[\]]")
DISJUNCTION_TOKENS = re.compile(rf"\|\||{DELIMITER.pattern}")
SWITCH_START = re.compile(r"(?:^|(?<=[;\n{}]))\s*switch\s*\(")
CASE_TOKENS = re.compile(rf"(?<![\w$.])(?:case|default)(?![\w$])|{DELIMITER.pattern}")
RETURN_HEAD = re.compile(r"\s*(?P<keyword>return)(?![\w$])[^\S\r\n\u2028\u2029]*")
EMITTED_STRING = re.compile(r'"(?:\\[^\r\n]|[^"\\\r\n])*"')
MODULE_URI = r"[A-Za-z_]\w*(?:\.[A-Za-z_]\w*)*"
RELATIVE_IMPORT = r"[\w.-]+(?:/[\w.-]+)*"
QML_IMPORT = re.compile(
    rf"^(?P<indent>[ \t]*)import[ \t]+(?P<target>{MODULE_URI}|(?P<quote>['\"]){RELATIVE_IMPORT}(?P=quote))"
    r"(?:[ \t]+\d+(?:\.\d+)?)?(?:[ \t]+as[ \t]+(?P<alias>[A-Za-z_]\w*))?[ \t]*;?[ \t]*(?=\r?$)",
    re.M,
)
CHILD_HEADS = re.compile(rf"(?<![\w.$])(?P<type>{MODULE_URI})\s*(?=\{{)|{DELIMITER.pattern}")
ARROW_PARAMETER = r"[$A-Za-z_][$\w]*"
ARROW_PARAMETERS = rf"{ARROW_PARAMETER}(?:\s*,\s*{ARROW_PARAMETER})*\s*,?"
BLOCK_BINDING_HEAD = re.compile(
    rf"\s*(?:(?:{ARROW_PARAMETER}|\(\s*(?:{ARROW_PARAMETERS})?\s*\))"
    r"[^\S\r\n\u2028\u2029]*=>\s*)?\{"
)


class Refused(ValueError):
    pass


def unique(matches, location):
    if len(matches) != 1:
        raise Refused(f"locator={location} matches={len(matches)}")
    return matches[0]


def function_block(code, component, name):
    top = [block for block in blocks(code, strict=True) if block.parent.parent is None]
    if component is None:
        location = f"JavaScript.{name}"
        if not top:
            raise Refused(f"locator={location} matches=0")
        owner = top[0].parent
        for part in name.split("."):
            stop = owner.close_at if owner.close_at is not None else len(code)
            declarations = javascript_declarations(code, owner.open_at + 1, stop, location)
            match = direct_function(code, owner, part, location, declarations)
            owner = match[0]
        return match
    root = unique(top, "root")
    if root.type != component:
        raise Refused(f"locator=root expected={component} actual={root.type}")
    return direct_function(code, root, name, f"{component}.{name}")


def direct_function(code, owner, name, location, declarations=None):
    return unique(direct_functions(code, owner, name, location, declarations), location)


def javascript_declarations(code, start, stop, location):
    declarations = set()
    for token in depth_tokens(code, start, stop, location, FUNCTION_TOKENS):
        before = ASYNC_PREFIX.sub("", code[start:token.start()]).rstrip()
        if not before or before.endswith((";", "}")) or JS_DIRECTIVE.match(before.rsplit("\n", 1)[-1].lstrip()):
            declarations.add(token.start())
    return declarations


def direct_functions(code, owner, name, location, declarations=None):
    if declarations is not None:
        return javascript_functions(code, owner, name, location, declarations)
    return_type = rf"(?:\s*:\s*{MODULE_URI})?"
    tokens = depth_tokens(code, owner.open_at + 1, owner.close_at, location, FUNCTION_TOKENS)
    declarations = {token.start() for token in tokens if token.group() == "function"}
    signature = re.compile(
        rf"(?:^|[;\n])\s*(?P<keyword>function)\s+(?P<name>{re.escape(name)})\s*\([^(){{}}]*\){return_type}\s*$"
    )
    matches = []
    at = owner.open_at + 1
    for child in owner.children:
        match = signature.search(code[at:child.open_at])
        if match is not None:
            keyword = at + match.start("keyword")
            if keyword in declarations:
                before = code[at:keyword].rstrip()
                # A named function expression can occupy its own line in a
                # binding. Only the QML object's method can identify it.
                if not (before.endswith(("=", ",")) or CONTINUE_LEFT.search(before)):
                    matches.append((child, at + match.start("name"), at + match.end("name")))
        at = child.close_at + 1
    return matches


def javascript_functions(code, owner, name, location, declarations):
    signature = re.compile(rf"function\s+(?P<name>{re.escape(name)})\s*\(")
    children = {child.open_at: child for child in owner.children}
    limit = len(code) if owner.close_at is None else owner.close_at
    matches = []
    for at in sorted(declarations):
        declaration = signature.match(code, at, limit)
        if declaration is None:
            continue
        end = delimiter_end(code, declaration.end() - 1, limit, location)
        opening = re.match(r"\s*\{", code[end + 1:limit])
        if opening is not None:
            body = children.get(end + opening.end())
            if body is not None:
                matches.append((body, *declaration.span("name")))
    return matches


def direct_tokens(code, block):
    """Yield the semicolons, declarations and line boundaries at body depth."""
    return depth_tokens(code, block.open_at + 1, block.close_at, "body")


def depth_tokens(code, start, stop, location, pattern=TOKENS):
    pending = []
    for token in pattern.finditer(code, start, stop):
        word = token.group()
        if word in CLOSERS:
            pending.append(CLOSERS[word])
        elif word in ")]}":
            if not pending or pending.pop() != word:
                raise Refused(f"locator={location} unbalanced-delimiter")
        elif not pending:
            yield token
    if pending:
        raise Refused(f"locator={location} unbalanced-delimiter")


@dataclass(frozen=True)
class Initializer:
    file: str
    component: str | None
    function: str
    member: str
    replacement: str
    declaration: str = "const"
    nested: bool = False
    before: bool = False
    after: bool = False
    call_array: tuple[str, tuple[str, ...]] | None = None


@dataclass(frozen=True)
class GlobalInitializer:
    file: str
    member: str
    replacement: str
    declaration: str = "const"


@dataclass(frozen=True, kw_only=True)
class QmlSelector:
    object_name: str | None = None
    parent_id: str | None = None
    child_id: str | None = None
    method: str | None = None
    on_property: str | None = None
    has_binding: str | None = None
    binding_reference: tuple[str, str] | None = None
    parent_binding: str | None = None
    bound_to: str | None = None


@dataclass(frozen=True)
class Binding(QmlSelector):
    file: str
    component: str
    member: str
    replacement: str | None
    object_id: str | None = None
    group: str | None = None
    array_command: str | None = None


@dataclass(frozen=True)
class PropertyType(QmlSelector):
    file: str
    component: str
    member: str
    replacement: str
    object_id: str | None = None


@dataclass(frozen=True)
class AddBinding(QmlSelector):
    file: str
    component: str
    member: str
    replacement: str
    after: str
    object_id: str | None = None
    declaration: str | None = None


@dataclass(frozen=True)
class AddMethod(QmlSelector):
    file: str
    component: str
    name: str
    body: str
    after: str
    object_id: str | None = None
    parameters: str = ""


@dataclass(frozen=True)
class AddSignal(QmlSelector):
    file: str
    component: str
    name: str
    after: str
    object_id: str | None = None


@dataclass(frozen=True)
class BindingFunction(QmlSelector):
    file: str
    component: str
    member: str
    function_name: str
    initial_value: str
    object_id: str | None = None


@dataclass(frozen=True)
class AddImport:
    file: str
    after: str
    module: str
    alias: str | None = None


@dataclass(frozen=True)
class RelativeImport:
    file: str
    alias: str
    replacement: str


@dataclass(frozen=True)
class AddChild(QmlSelector):
    file: str
    component: str
    declaration: str
    object_id: str | None = None
    before: str | None = None


@dataclass(frozen=True)
class MoveChild(QmlSelector):
    file: str
    component: str
    object_id: str | None
    destination_component: str
    destination_id: str | None
    before: str
    destination_child_id: str | None = None


@dataclass(frozen=True)
class RemoveChild(QmlSelector):
    file: str
    component: str
    object_id: str | None = None
    keep_child: tuple[str, str] | None = None


@dataclass(frozen=True)
class ObjectType(QmlSelector):
    file: str
    component: str
    replacement: str
    object_id: str | None = None


@dataclass(frozen=True)
class FunctionBody(QmlSelector):
    file: str
    component: str | None
    function: str
    replacement: str
    object_id: str | None = None


@dataclass(frozen=True)
class PrependStatement(QmlSelector):
    file: str
    component: str | None
    function: str
    statement: str
    object_id: str | None = None
    before_if: str | None = None


@dataclass(frozen=True)
class AppendLoopStatement(QmlSelector):
    file: str
    component: str
    function: str
    reference: str
    statement: str
    object_id: str | None = None


@dataclass(frozen=True)
class FunctionName(QmlSelector):
    file: str
    component: str
    function: str
    replacement: str
    object_id: str | None = None


@dataclass(frozen=True)
class IfCondition(QmlSelector):
    file: str
    component: str | None
    function: str
    reference: str
    replacement: str
    object_id: str | None = None
    in_binding: bool = False
    condition_string: str | None = None
    assignment_target: str | None = None
    condition_comparison: tuple[str, int] | None = None


@dataclass(frozen=True)
class RemoveIfDisjunct(QmlSelector):
    file: str
    component: str
    function: str
    reference: str
    condition_string: str
    object_id: str | None = None


@dataclass(frozen=True)
class RemoveGlobalArrayElement:
    file: str
    member: str
    element: str
    declaration: str = "var"


@dataclass(frozen=True)
class IfBody(IfCondition):
    whole_statement: bool = False


@dataclass(frozen=True)
class CallArgument(QmlSelector):
    file: str
    component: str
    member: str
    callee: str
    replacement: str | None
    object_id: str | None = None
    in_function: bool = False
    argument_index: int | None = None
    first_argument: str | None = None
    first_argument_reference: str | None = None
    replace_call: bool = False
    object_property: str | None = None


@dataclass(frozen=True)
class CallStatement(QmlSelector):
    file: str
    component: str | None
    function: str
    callee: str
    replacement: str | None = None
    object_id: str | None = None
    nested: bool = False
    in_binding: bool = False
    after: bool = False
    first_argument: str | None = None


@dataclass(frozen=True)
class AssignmentStatement(QmlSelector):
    file: str
    component: str | None
    member: str
    target: str
    replacement: str | None
    object_id: str | None = None
    in_binding: bool = False
    nested: bool = False
    index_key: str | None = None
    if_reference: str | None = None
    target_replacement: str | None = None
    after: bool = False
    before: bool = False
    array_command: str | None = None
    source_call: str | None = None
    source_module: str | None = None
    array_literal: bool = False
    whole_statement: bool = False


@dataclass(frozen=True)
class SwitchCaseStatement(QmlSelector):
    file: str
    component: str
    function: str
    switch_on: str
    case_string: str
    replacement: str
    object_id: str | None = None
    in_binding: bool = False
    assignment: str | None = None
    first_if: bool = False


@dataclass(frozen=True)
class ReturnedArrayElement:
    file: str
    function: str
    leading: str
    replacement: str | None = None
    concat: bool = False
    concat_literals: bool = False
    before: bool = False


@dataclass(frozen=True)
class ReturnStatement(QmlSelector):
    file: str
    component: str | None
    function: str
    replacement: str
    object_id: str | None = None
    before: bool = False


@dataclass(frozen=True)
class ReturnedObjectProperty(QmlSelector):
    file: str
    component: str | None
    function: str
    member: str
    replacement: str
    object_id: str | None = None


def value_span(code, start, stop, location):
    value = code[start:stop]
    if not value.strip():
        raise Refused(f"locator={location} value-missing")
    return start + len(value) - len(value.lstrip()), stop - (len(value) - len(value.rstrip()))


def replace_value(text, code, start, stop, replacement, location):
    start, stop = value_span(code, start, stop, location)
    if text[start:stop] == replacement:
        raise Refused(f"locator={location} unchanged")
    return text[:start] + replacement + text[stop:]


def replace_initializer(text, mutation):
    code = blank_comments(text, literals=False)
    function, _, _ = function_block(code, mutation.component, mutation.function)
    owner = mutation.component or "JavaScript"
    location = f"{owner}.{mutation.function}.{mutation.declaration}-{mutation.member}"
    declaration = re.compile(rf"{re.escape(mutation.declaration)}\s+{re.escape(mutation.member)}\s*=(?!=)")
    scopes = statement_blocks(code, function, location) if mutation.nested else (function,)
    matches = []
    for scope in scopes:
        tokens = list(depth_tokens(code, scope.open_at + 1, scope.close_at, location, DECLARATION_TOKENS))
        for token in tokens:
            if token.group() == mutation.declaration:
                match = declaration.match(code, token.start(), scope.close_at)
                if match is not None:
                    matches.append((match, tokens, scope))
    initializer, tokens, scope = unique(matches, location)
    start = initializer.end()
    stop = statement_value_end(code, start, tokens, location, "initializer")
    if mutation.before or mutation.after:
        if mutation.before and mutation.after:
            raise Refused(f"locator={location} expected-one-statement-position")
        starts = statement_starts(scope, tokens, statement_blocks(code, scope, location))
        if not any(at <= initializer.start() and not code[at:initializer.start()].strip() for at in starts):
            raise Refused(f"locator={location} expected-direct-initializer")
        value_span(code, start, stop, location)
        if mutation.before:
            return insert_before_once(text, scope.open_at + 1, initializer.start(), mutation.replacement, location)
        return insert_after_once(text, stop + 1, scope.close_at, mutation.replacement, location)
    if mutation.call_array is not None:
        start, stop = initializer_call_array(text, code, start, stop, mutation.call_array, location)
    return replace_value(text, code, start, stop, mutation.replacement, location)


def statement_value_end(code, start, tokens, location, value_kind):
    after = [token for token in tokens if token.start() >= start]
    end = next((token for token in after if token.group() != "\n"), None)
    if end is None or end.group() != ";":
        raise Refused(f"locator={location} expected-single-semicolon-terminated-{value_kind}")
    stop = end.start()
    # Outside grouping, accept the supported expressions' explicit line
    # continuations. A missing semicolon must not consume the next statement.
    for token in after:
        at = token.start()
        if at == stop:
            break
        left, right = code[start:at].rstrip(), code[at + 1:stop].lstrip()
        if left and right and not (CONTINUE_LEFT.search(left) or CONTINUE_RIGHT.match(right)):
            raise Refused(f"locator={location} unsupported-line-break")
    return stop


def binding_end(code, block, start, tokens, location):
    # Keep an inline handler's condition and action together across a reflow.
    value = code[start:block.close_at]
    body_start = start
    if re.match(r"\s*if\b", value):
        condition = INLINE_IF.match(value)
        if condition is None:
            raise Refused(f"locator={location} unsupported-inline-if")
        body_start += condition.end()
    for token in tokens:
        at = token.start()
        if at < body_start:
            continue
        word = token.group()
        if word not in ("\n", ";"):
            raise Refused(f"locator={location} unsupported-binding-value")
        left = code[body_start:at].rstrip()
        right = code[at + 1:block.close_at].lstrip()
        if not left:
            if word == ";" or QML_MEMBER.match(right):
                raise Refused(f"locator={location} value-missing")
            continue
        if word == "\n" and (CONTINUE_LEFT.search(left) or CONTINUE_RIGHT.match(right)):
            continue
        # Refuse a continuation the reader cannot distinguish from a member.
        if right and not QML_MEMBER.match(right):
            raise Refused(f"locator={location} unsupported-binding-boundary")
        return at
    if not code[body_start:block.close_at].strip():
        raise Refused(f"locator={location} value-missing")
    return block.close_at


def binding_heads(code, block, tokens, member):
    head = re.compile(r"[^\S\n]*(?P<declaration>(?:(?:readonly|required|default)\s+)*property\s+[\w.]+\s+)?"
                      rf"(?P<member>{re.escape(member)})\s*:")
    matches = {}
    starts = [block.open_at + 1, *(token.end() for token in tokens if token.group() in ("\n", ";"))]
    for at in starts:
        if (match := head.match(code, at, block.close_at)) is not None:
            if not CONTINUE_LEFT.search(code[block.open_at + 1:at].rstrip()):
                # A reflowed declaration also matches at its continued name.
                # The first head includes the declaration and its indentation.
                matches.setdefault(match.start("member"), match)
    return list(matches.values())


def qml_object(text, code, mutation):
    owner = mutation.component
    objects = blocks(code, strict=True)
    if mutation.on_property is None:
        candidates = [block for block in objects if block.type == owner]
    else:
        head = re.compile(rf"(?<![\w$.]){re.escape(owner)}\s+on\s+{re.escape(mutation.on_property)}\s*$")
        candidates = [
            block for block in objects
            if block.type is None and head.search(code, block.parent.open_at + 1, block.open_at)
        ]
        owner += f" on {mutation.on_property}"
    if mutation.object_id is not None:
        owner += f"#{mutation.object_id}"
        candidates = [block for block in candidates if OBJECT_ID.findall(block.own_text()) == [mutation.object_id]]
    if mutation.parent_id is not None:
        owner = f"#{mutation.parent_id}>{owner}"
        candidates = [block for block in candidates if OBJECT_ID.findall(block.parent.own_text()) == [mutation.parent_id]]
    if mutation.parent_binding is not None:
        owner = f"[binding={mutation.parent_binding}]>{owner}"
        candidates = [
            block for block in candidates if block.parent.parent is not None
            and binding_heads(code, block.parent, direct_tokens(code, block.parent), mutation.parent_binding)
        ]
    if mutation.bound_to is not None:
        owner = f"{owner}[bound-to={mutation.bound_to}]"
        value_head = re.compile(rf"\s*{re.escape(mutation.component)}\s*\{{")
        bound = []
        for block in candidates:
            parent = block.parent
            if parent.parent is None:
                continue
            heads = binding_heads(code, parent, direct_tokens(code, parent), mutation.bound_to)
            if heads:
                start = unique(heads, f"{owner}.binding").end()
                if value_head.fullmatch(code, start, block.open_at + 1):
                    bound.append(block)
        candidates = bound
    if mutation.child_id is not None:
        owner += f"[child={mutation.child_id}]"
        candidates = [
            block for block in candidates
            if any(OBJECT_ID.findall(child.own_text()) == [mutation.child_id]
                   for child, _ in declared_children(code, block, owner))
        ]
    if mutation.has_binding is not None:
        owner += f"[binding={mutation.has_binding}]"
        candidates = [
            block for block in candidates
            if binding_heads(code, block, direct_tokens(code, block), mutation.has_binding)
        ]
    if mutation.object_name is not None:
        owner += f"[objectName={mutation.object_name}]"
        literals = blank_comments(text)
        named = []
        for block in candidates:
            tokens = list(direct_tokens(code, block))
            heads = binding_heads(code, block, tokens, "objectName")
            if heads:
                start = unique(heads, f"{owner}.objectName").end()
                stop = binding_end(code, block, start, tokens, f"{owner}.objectName")
                value = literals[start:stop].strip()
                if value in (f'"{mutation.object_name}"', f"'{mutation.object_name}'"):
                    named.append(block)
        candidates = named
    if mutation.method is not None:
        owner += f"[method={mutation.method}]"
        matching = []
        for block in candidates:
            methods = direct_functions(code, block, mutation.method, owner)
            if methods:
                unique(methods, f"{owner}.{mutation.method}")
                matching.append(block)
        candidates = matching
    if mutation.binding_reference is not None:
        member, reference = mutation.binding_reference
        owner += f"[{member}={reference}]"
        expression = re.compile(rf"\s*{dotted_name(reference)}\s*")
        matching = []
        for block in candidates:
            tokens = list(direct_tokens(code, block))
            heads = binding_heads(code, block, tokens, member)
            if not heads:
                continue
            start = unique(heads, f"{owner}.{member}").end()
            stop = binding_end(code, block, start, tokens, f"{owner}.{member}")
            if expression.fullmatch(code, start, stop):
                matching.append(block)
        candidates = matching
    return unique(candidates, owner), owner


def located_binding(text, code, mutation):
    block, owner = qml_object(text, code, mutation)
    if mutation.group is not None:
        owner = f"{owner}.{mutation.group}"
        heads = braced_member_heads(code, block, owner)
        block = unique([
            child for child in block.children
            if child.type is None and child.open_at in heads and heads[child.open_at].group("type") == mutation.group
        ], owner)
    location = f"{owner}.{mutation.member}"
    tokens = list(direct_tokens(code, block))
    head = unique(binding_heads(code, block, tokens, mutation.member), location)
    return head, binding_end(code, block, head.end(), tokens, location), location


def replace_binding(text, mutation):
    code = blank_comments(text, literals=False)
    head, stop, location = located_binding(text, code, mutation)
    if mutation.replacement is None:
        # Delete the declaration and its terminator but leave preceding
        # comments and any line boundary shared with another member.
        line_start = text.rfind("\n", 0, head.start()) + 1
        end = stop + (code[stop] == ";" or (code[stop] == "\n" and head.start() == line_start))
        if end == stop and code[stop] == "\n" and text[stop - 1] == "\r":
            end -= 1
        return text[:head.start()] + text[end:]
    start = head.end()
    if mutation.array_command is not None:
        start, stop = array_command_span(text, code, start, stop, mutation.array_command, location)
    return replace_value(text, code, start, stop, mutation.replacement, location)


def replace_property_type(text, mutation):
    code = blank_comments(text, literals=False)
    block, owner = qml_object(text, code, mutation)
    location = f"{owner}.{mutation.member}.type"
    head = unique(binding_heads(code, block, direct_tokens(code, block), mutation.member), location)
    declaration = head.group("declaration") or ""
    name = re.fullmatch(rf"(?:(?:readonly|required|default)\s+)*property\s+(?P<type>{MODULE_URI})\s+", declaration)
    if name is None or re.fullmatch(MODULE_URI, mutation.replacement) is None:
        raise Refused(f"locator={location} expected-property-type")
    start, stop = name.span("type")
    at = head.start("declaration")
    return replace_value(text, code, at + start, at + stop, mutation.replacement, location)


def add_binding(text, mutation):
    code = blank_comments(text, literals=False)
    block, owner = qml_object(text, code, mutation)
    tokens = list(direct_tokens(code, block))
    location = f"{owner}.{mutation.member}"
    if binding_heads(code, block, tokens, mutation.member):
        raise Refused(f"locator={location} already-present")
    prefix = mutation.declaration or ""
    if prefix and re.fullmatch(rf"(?:readonly )?property {MODULE_URI}", prefix) is None:
        raise Refused(f"locator={location} expected-property-declaration")
    declaration = f"{mutation.member}: {mutation.replacement}"
    if prefix:
        declaration = f"{prefix} {declaration}"
    return insert_member_after(text, code, block, tokens, owner, mutation.after, declaration)


def add_method(text, mutation):
    code = blank_comments(text, literals=False)
    block, owner = qml_object(text, code, mutation)
    location = f"{owner}.{mutation.name}"
    if re.fullmatch(ARROW_PARAMETER, mutation.name) is None or (
        mutation.parameters and re.fullmatch(ARROW_PARAMETERS, mutation.parameters) is None
    ):
        raise Refused(f"locator={location} expected-method-signature")
    if direct_functions(code, block, mutation.name, owner) or binding_heads(
        code, block, list(direct_tokens(code, block)), mutation.name
    ):
        raise Refused(f"locator={location} already-present")
    declaration = f"function {mutation.name}({mutation.parameters}) {{\n"
    declaration += "\n".join(f"    {line}" if line else "" for line in mutation.body.splitlines())
    declaration += "\n}"
    tokens = list(direct_tokens(code, block))
    return insert_member_after(text, code, block, tokens, owner, mutation.after, declaration)


def add_signal(text, mutation):
    code = blank_comments(text, literals=False)
    block, owner = qml_object(text, code, mutation)
    location = f"{owner}.{mutation.name}"
    if re.fullmatch(ARROW_PARAMETER, mutation.name) is None:
        raise Refused(f"locator={location} expected-signal-name")
    tokens = list(direct_tokens(code, block))
    signal = re.compile(rf"\s*signal\s+{re.escape(mutation.name)}(?![\w$])")
    starts = [block.open_at + 1, *(token.end() for token in tokens if token.group() in ("\n", ";"))]
    if any(signal.match(code, at, block.close_at) for at in starts):
        raise Refused(f"locator={location} already-present")
    return insert_member_after(text, code, block, tokens, owner, mutation.after, f"signal {mutation.name}()")


def insert_member_after(text, code, block, tokens, owner, after, declaration):
    location = f"{owner}.{after}"
    anchor = unique(binding_heads(code, block, tokens, after), location)
    stop = binding_end(code, block, anchor.end(), tokens, location)
    if code[stop] == "\n":
        indent_start = text.rfind("\n", 0, anchor.start()) + 1
        indent = re.match(r"[ \t]*", text[indent_start:]).group()
        end = stop - (text[stop - 1] == "\r")
        newline = text[end:stop + 1]
        added = newline.join(indent + line if line else "" for line in declaration.splitlines())
        return text[:end] + newline + added + text[end:]
    if code[stop] == ";":
        return text[:stop + 1] + " " + declaration + ";" + text[stop + 1:]
    return text[:stop] + "; " + declaration + " " + text[stop:]


def binding_function(text, mutation):
    code = blank_comments(text, literals=False)
    block, owner = qml_object(text, code, mutation)
    location = f"{owner}.{mutation.member}"
    tokens = list(direct_tokens(code, block))
    head = unique(binding_heads(code, block, tokens, mutation.member), location)
    readonly = re.match(r"readonly\s+(?=property\s+)", head.group("declaration") or "")
    if readonly is None:
        raise Refused(f"locator={location} expected-readonly-property")
    if direct_functions(code, block, mutation.function_name, owner):
        raise Refused(f"locator={owner}.{mutation.function_name} already-present")
    end = binding_end(code, block, head.end(), tokens, location)
    value_start, value_end = value_span(code, head.end(), end, location)
    value = text[value_start:value_end]
    declaration = head.start("declaration")
    method = f"function {mutation.function_name}() {{ return {value}; }}"
    if code[end] == "\n":
        line = text.rfind("\n", 0, declaration) + 1
        indent = re.match(r"[ \t]*", text[line:declaration]).group()
        newline = "\r\n" if text[end - 1:end] == "\r" else "\n"
        end -= len(newline) - 1
        # Leave the property's trailing comment with the original line.
        suffix = text[value_end:end] + newline + indent + method + text[end:]
    else:
        suffix = ";" + text[value_end:end] + " " + method + text[end + (code[end] == ";"):]
    return (text[:declaration] + text[declaration + readonly.end():value_start]
            + mutation.initial_value + suffix)


def import_heads(text, comments=None):
    code = blank_comments(text, comments=comments)
    structural = blank_comments(text, literals=False)
    root = unique([block for block in blocks(structural, strict=True) if block.parent.parent is None], "root")
    return code, root.open_at, list(QML_IMPORT.finditer(code, 0, root.open_at))


def add_import(text, mutation):
    comments = []
    code, limit, imports = import_heads(text, comments)
    location = f"import-{mutation.module}"
    target = mutation.module
    if re.fullmatch(MODULE_URI, target) is None:
        if mutation.alias is None or re.fullmatch(RELATIVE_IMPORT, target) is None:
            raise Refused(f"locator={location} expected-module-uri-or-qualified-relative-path")
        target = json.dumps(target)
    if mutation.alias is not None and re.fullmatch(r"[A-Za-z_]\w*", mutation.alias) is None:
        raise Refused(f"locator={location} expected-alias")
    if any(imported.group("target").strip("\"'") == mutation.module or
           (mutation.alias is not None and imported.group("alias") == mutation.alias)
           for imported in imports):
        raise Refused(f"locator={location} already-present")
    anchor = unique([imported for imported in imports if imported.group("target") == mutation.after],
                    f"import-{mutation.after}")
    end = after_line(code, anchor.end(), limit, comments, f"import-{mutation.after}")
    newline = "\r\n" if text[end - 2:end] == "\r\n" else "\n"
    alias = "" if mutation.alias is None else f" as {mutation.alias}"
    declaration = f'{anchor.group("indent")}import {target}{alias}{newline}'
    return text[:end] + declaration + text[end:]


def replace_relative_import(text, mutation):
    code, _, imports = import_heads(text)
    location = f"import-as-{mutation.alias}"
    original = unique([imported for imported in imports if imported.group("alias") == mutation.alias], location)
    quote = original.group("quote")
    if quote is None or re.fullmatch(RELATIVE_IMPORT, mutation.replacement) is None:
        raise Refused(f"locator={location} expected-relative-path")
    replacement = f"{quote}{mutation.replacement}{quote}"
    return replace_value(text, code, *original.span("target"), replacement, location)


def after_line(code, at, limit, comments, location):
    line_end = code.find("\n", at, limit)
    for start, stop in comments:
        if start <= line_end < stop:
            line_end = code.find("\n", stop, limit)
    if line_end < 0 or code[at:line_end].strip():
        raise Refused(f"locator={location} expected-line-end")
    return line_end + 1


def braced_member_heads(code, parent, location):
    tokens = depth_tokens(code, parent.open_at + 1, parent.close_at, location, CHILD_HEADS)
    return {token.end(): token for token in tokens if token.group("type") is not None}


def declared_children(code, parent, location):
    heads = braced_member_heads(code, parent, location)
    at = parent.open_at + 1
    for child in parent.children:
        head = heads.get(child.open_at)
        if head is not None and head.group("type") == child.type:
            prefix = code[at:head.start()]
            before = prefix.rstrip()
            # An object used as a binding value is not a default child,
            # including when the ':' and type occupy different lines.
            if (not before or before.endswith(";") or
                    (not prefix.rsplit("\n", 1)[-1].strip() and not CONTINUE_LEFT.search(before))):
                yield child, head.start()
        at = child.close_at + 1


def add_child(text, mutation):
    comments = []
    code = blank_comments(text, literals=False, comments=comments)
    parent, owner = qml_object(text, code, mutation)
    children = list(declared_children(code, parent, owner))
    declaration = mutation.declaration.strip()
    child_code = blank_comments(declaration, literals=False)
    child = unique([block for block in blocks(child_code, strict=True) if block.parent.parent is None], f"{owner}.new-child")
    if (child.type is None or not re.fullmatch(rf"{MODULE_URI}\s*", child_code[:child.open_at]) or
            child_code[child.close_at + 1:].strip()):
        raise Refused(f"locator={owner} expected-child-declaration")
    if mutation.before is None:
        location = f"{owner}.id"
        tokens = list(direct_tokens(code, parent))
        head = unique(binding_heads(code, parent, tokens, "id"), location)
        stop = binding_end(code, parent, head.end(), tokens, location)
        at = after_line(code, stop + (code[stop] == ";"), parent.close_at, comments, location)
        if children and children[0][1] < at:
            raise Refused(f"locator={location} expected-before-children")
        indent_at = text.rfind("\n", 0, head.start("member")) + 1
    else:
        location = f"{owner}.child-{mutation.before}"
        start = unique([start for block, start in children if block.type == mutation.before], location)
        at = text.rfind("\n", 0, start) + 1
        # Keep attached line or block comments with the original child.
        for lo, hi in reversed(comments):
            if hi <= start:
                line = text.rfind("\n", 0, lo) + 1
                if lo < at < hi or (not code[line:lo].strip() and re.fullmatch(r"[ \t\r]*\n", text[hi:at])):
                    at = line
        if at <= parent.open_at or code[at:start].strip():
            raise Refused(f"locator={location} expected-line-start")
        indent_at = at
    newline = "\r\n" if text[at - 2:at] == "\r\n" else "\n"
    indent = re.match(r"[ \t]*", text[indent_at:]).group()
    insertion = newline.join(indent + line for line in declaration.splitlines())
    if any(text[start:block.close_at + 1] == insertion[len(indent):] for block, start in children):
        raise Refused(f"locator={owner}.{child.type} already-present")
    return text[:at] + insertion + newline + text[at:]


def move_child(text, mutation):
    code = blank_comments(text, literals=False)
    child, location = qml_object(text, code, mutation)
    _, start = unique([(block, at) for block, at in declared_children(code, child.parent, location)
                       if block is child], location)
    line = text.rfind("\n", 0, start) + 1
    indent = text[line:start]
    if indent.strip():
        raise Refused(f"locator={location} expected-line-start")
    end = child.close_at + 1
    declaration = dedent(text[line:end])
    trailing_separator = re.compile(r"[^\S\n]*;").match(code, end, child.parent.close_at)
    if trailing_separator is not None:
        end = trailing_separator.end()
    line_end = text.find("\n", end, child.parent.close_at)
    if line_end != -1 and not text[end:line_end].strip():
        end = line_end + 1
    return add_child(
        text[:line] + text[end:],
        AddChild(mutation.file, mutation.destination_component, declaration,
                 mutation.destination_id, mutation.before, child_id=mutation.destination_child_id),
    )


def remove_child(text, mutation):
    code = blank_comments(text, literals=False)
    child, location = qml_object(text, code, mutation)
    _, start = unique([(block, at) for block, at in declared_children(code, child.parent, location)
                       if block is child], location)
    stop = child.close_at + 1
    if mutation.keep_child is not None:
        kept, kept_at = unique(list(declared_children(code, child, location)), f"{location}.child")
        child_type, child_id = mutation.keep_child
        if kept.type != child_type or OBJECT_ID.findall(kept.own_text()) != [child_id]:
            raise Refused(f"locator={location}.child expected={child_type}#{child_id}")
        return text[:start] + text[kept_at:kept.close_at + 1] + text[stop:]
    separator = re.match(r"[^\S\n]*;", code[stop:child.parent.close_at])
    if separator is not None:
        stop += separator.end()
    line = text.rfind("\n", 0, start) + 1
    end = text.find("\n", stop, child.parent.close_at)
    if end != -1 and not text[line:start].strip() and not text[stop:end].strip():
        start, stop = line, end + 1
    return text[:start] + text[stop:]


def replace_object_type(text, mutation):
    code = blank_comments(text, literals=False)
    block, owner = qml_object(text, code, mutation)
    location = f"{owner}.type"
    head = re.compile(rf"(?<![\w$.])(?P<name>{re.escape(mutation.component)})\s*$")
    match = head.search(code, block.parent.open_at + 1, block.open_at)
    if match is None or re.fullmatch(MODULE_URI, mutation.replacement) is None:
        raise Refused(f"locator={location} expected-object-type")
    return replace_value(text, code, *match.span("name"), mutation.replacement, location)


def selected_function(text, code, mutation):
    if mutation.component is None:
        return function_block(code, None, mutation.function), f"JavaScript.{mutation.function}"
    block, owner = qml_object(text, code, mutation)
    location = f"{owner}.{mutation.function}"
    return direct_function(code, block, mutation.function, location), location


def replace_function_body(text, mutation):
    code = blank_comments(text, literals=False)
    (function, _, _), location = selected_function(text, code, mutation)
    return replace_value(text, code, function.open_at + 1, function.close_at, mutation.replacement, location)


def replace_function_name(text, mutation):
    code = blank_comments(text, literals=False)
    (_, start, stop), location = selected_function(text, code, mutation)
    return replace_value(text, code, start, stop, mutation.replacement, location)


def delimiter_end(code, opening, limit, location):
    pending = []
    for token in DELIMITER.finditer(code, opening, limit):
        word = token.group()
        if word in CLOSERS:
            pending.append(CLOSERS[word])
        elif pending.pop() != word:
            break
        elif not pending:
            return token.start()
    raise Refused(f"locator={location} unbalanced-delimiter")


def braced_controls(code, function, location):
    start = function.open_at + 1
    stop = function.close_at
    for head in CONTROL_BLOCK.finditer(code[start:stop]):
        begin = start + head.end()
        end = delimiter_end(code, begin - 1, stop, location)
        body = re.match(r"\s*\{", code[end + 1:stop])
        if body is not None:
            yield head.group("kind"), begin, end, end + body.end()


def statement_blocks(code, function, location):
    start = function.open_at + 1
    stop = function.close_at
    openings = {match.end() - 1 for match in ELSE_BLOCK.finditer(code, start, stop)}
    openings.update(match.end() - 1 for match in TRY_BLOCK.finditer(code, start, stop))
    openings.update(opening for _, _, _, opening in braced_controls(code, function, location))
    # Follow braced control statements and keep callbacks and object literals
    # outside the function's declaration search.
    pending = [function]
    while pending:
        block = pending.pop()
        yield block
        pending.extend(child for child in block.children if child.open_at in openings)


def selected_binding_span(code, block, member, location):
    tokens = list(direct_tokens(code, block))
    start = unique(binding_heads(code, block, tokens, member), location).end()
    return start, binding_end(code, block, start, tokens, location)


def selected_binding_block(text, code, mutation, member):
    block, owner = qml_object(text, code, mutation)
    location = f"{owner}.{member}"
    start, stop = selected_binding_span(code, block, member, location)
    opening = BLOCK_BINDING_HEAD.match(code, start, stop)
    if opening is not None:
        start = opening.end() - 1
        for child in block.children:
            if child.open_at == start and not code[child.close_at + 1:stop].strip():
                return child, location
    raise Refused(f"locator={location} expected-block-binding")


def selected_if(text, code, mutation):
    if mutation.in_binding:
        block, owner = selected_binding_block(text, code, mutation, mutation.function)
    else:
        (block, _, _), owner = selected_function(text, code, mutation)
    guard, start, stop, location = matching_if(
        text, code, block, owner, mutation.reference, mutation.condition_string, mutation.assignment_target,
        mutation.condition_comparison,
    )
    return block, guard, start, stop, location


def matching_if(text, code, block, owner, reference, condition_string=None, assignment_target=None,
                condition_comparison=None):
    body_start, body_stop = block.open_at + 1, block.close_at
    location = f"{owner}.if-{reference}"
    body = code[body_start:body_stop]
    name = dotted_name(reference)
    if condition_comparison is not None:
        operator, number = condition_comparison
        if operator not in ("===", "!==") or type(number) is not int or condition_string is not None:
            raise Refused(f"locator={location} unsupported-condition-comparison")
        matches_reference = re.compile(rf"\s*{name}\s*{operator}\s*{number}\s*").fullmatch
        operands = code
    elif condition_string is None:
        matches_reference = re.compile(rf"(?<![\w$]){name}(?![\w$])").search
        operands = code
    else:
        value = re.escape(json.dumps(condition_string))
        matches_reference = re.compile(rf"\s*{name}\s*===\s*{value}\s*").fullmatch
        operands = blank_comments(text)
    assignment = None if assignment_target is None else re.compile(rf"\s*{dotted_name(assignment_target)}\s*=(?![=>])")
    matches = []
    # Loops and branches can enclose the target statement. Require one
    # reference across the function, including its nested blocks.
    for guard in IF_START.finditer(body):
        start = body_start + guard.end()
        stop = delimiter_end(code, start - 1, body_stop, location)
        if matches_reference(operands, start, stop) and (assignment is None or assignment.match(code, stop + 1, body_stop)):
            matches.append((guard, start, stop))
    guard, start, stop = unique(matches, location)
    return guard, start, stop, location


def remove_selected_term(text, spans, index, location):
    if len(spans) < 2:
        raise Refused(f"locator={location} expected-other-terms")
    start, stop = spans[index]
    if index == 0:
        stop = spans[1][0]
    else:
        start = spans[index - 1][1]
    return text[:start] + text[stop:]


def string_spellings(value):
    return {json.dumps(value), "'" + value.replace("\\", "\\\\").replace("'", "\\'") + "'"}


def remove_if_disjunct(text, mutation):
    code = blank_comments(text, literals=False)
    literals = blank_comments(text)
    (function, _, _), owner = selected_function(text, code, mutation)
    location = f"{owner}.if-disjunct-{mutation.condition_string}"
    spelling = "|".join(re.escape(value) for value in sorted(string_spellings(mutation.condition_string)))
    equality = re.compile(rf"\s*{dotted_name(mutation.reference)}\s*===\s*(?:{spelling})\s*")
    choices = []
    for guard in IF_START.finditer(code[function.open_at + 1:function.close_at]):
        start = function.open_at + 1 + guard.end()
        stop = delimiter_end(code, start - 1, function.close_at, location)
        joins = [token for token in depth_tokens(code, start, stop, location, DISJUNCTION_TOKENS)
                 if token.group() == "||"]
        spans = list(zip([start, *(join.end() for join in joins)], [*(join.start() for join in joins), stop]))
        choices.extend((spans, at) for at, (left, right) in enumerate(spans) if equality.fullmatch(literals, left, right))
    spans, at = unique(choices, location)
    return remove_selected_term(text, spans, at, location)


def global_initializer(code, declaration, member, location):
    head = re.compile(rf"{re.escape(declaration)}\s+{re.escape(member)}\s*=(?!=)\s*")
    tokens = list(depth_tokens(code, 0, len(code), location, DECLARATION_TOKENS))
    match = unique([match for token in tokens if token.group() == declaration and
                    (match := head.match(code, token.start())) is not None], location)
    start = match.end()
    return start, statement_value_end(code, start, tokens, location, "initializer")


def replace_global_initializer(text, mutation):
    code = blank_comments(text, literals=False)
    location = f"JavaScript.{mutation.declaration}-{mutation.member}"
    start, stop = global_initializer(code, mutation.declaration, mutation.member, location)
    return replace_value(text, code, start, stop, mutation.replacement, location)


def remove_global_array_element(text, mutation):
    code = blank_comments(text, literals=False)
    literals = blank_comments(text)
    location = f"JavaScript.{mutation.declaration}-{mutation.member}.array-{mutation.element}"
    opening, end = global_initializer(code, mutation.declaration, mutation.member, location)
    if code[opening:opening + 1] != "[":
        raise Refused(f"locator={location} expected-array-literal")
    closing = delimiter_end(code, opening, len(code), location)
    if code[closing + 1:end].strip():
        raise Refused(f"locator={location} expected-array-literal")
    spans = comma_separated_spans(code, opening, closing, location)
    if not code[spans[-1][0]:closing].strip():
        spans.pop()
    spellings = string_spellings(mutation.element)
    at = unique([i for i, (left, right) in enumerate(spans) if literals[left:right].strip() in spellings], location)
    return remove_selected_term(text, spans, at, location)


def replace_if_condition(text, mutation):
    code = blank_comments(text, literals=False)
    _, _, start, stop, location = selected_if(text, code, mutation)
    return replace_value(text, code, start, stop, mutation.replacement, location)


def replace_if_body(text, mutation):
    code = blank_comments(text, literals=False)
    block, guard, condition_start, condition_end, location = selected_if(text, code, mutation)
    return replace_located_if_body(
        text, code, block, guard, condition_start, condition_end, location, mutation.replacement, mutation.whole_statement,
    )


def replace_located_if_body(text, code, block, guard, condition_start, condition_end, location, replacement, whole):
    start = condition_end + 1
    opening = re.compile(r"\s*\{").match(code, start, block.close_at)
    if opening is not None:
        start = opening.end()
        end = delimiter_end(code, start - 1, block.close_at, location)
        statement_end = end + 1
    else:
        tokens = []
        for token in depth_tokens(code, start, block.close_at, location):
            tokens.append(token)
            if token.group() == ";":
                break
        statement_end = end = statement_value_end(code, start, tokens, location, "if-body") + 1
    if whole:
        if guard.group("else") or re.compile(r"\s*else\b").match(code, statement_end, block.close_at):
            raise Refused(f"locator={location} if-has-else")
        start = condition_start - guard.end() + guard.start("keyword")
        end = statement_end
    return replace_value(text, code, start, end, replacement, location)


def dotted_name(name):
    return r"\s*\.\s*".join(re.escape(part) for part in name.split("."))


def comma_separated_spans(code, opening, closing, location):
    commas = [token.start() for token in depth_tokens(code, opening + 1, closing, location) if token.group() == ","]
    boundaries = [opening, *commas, closing]
    return [(left + 1, right) for left, right in zip(boundaries, boundaries[1:])]


def scoped_calls(code, start, stop, callee, *, spread=False):
    boundary = r"(?:(?<![\w$.])|(?<=\.\.\.))" if spread else r"(?<![\w$.])"
    pattern = re.compile(rf"{boundary}{dotted_name(callee)}\s*\(")
    calls = []
    for call in pattern.finditer(code, start, stop):
        prefix = code[start:call.start()].rstrip()
        if not prefix.endswith(".") or (spread and prefix.endswith("...")):
            calls.append(call)
    return calls


def initializer_call_array(text, code, start, stop, selector, location):
    callee, elements = selector
    location = f"{location}.call-{callee}"
    call = unique(scoped_calls(code, start, stop, callee, spread=True), location)
    call_end = delimiter_end(code, call.end() - 1, stop, location)
    array = re.compile(r"\s*\[").match(code, call.end(), call_end)
    if array is None:
        raise Refused(f"locator={location} expected-first-array")
    left = array.end() - 1
    right = delimiter_end(code, left, call_end, location)
    members = comma_separated_spans(code, left, right, location)
    if not code[members[-1][0]:right].strip():
        members.pop()
    literals = blank_comments(text)
    if len(members) != len(elements) or any(
        literals[lo:hi].strip() not in string_spellings(expected) for (lo, hi), expected in zip(members, elements)
    ):
        raise Refused(f"locator={location} expected-array-elements")
    return left, right + 1


def object_member(code, opening, closing, name, location, *, required=True, keyed_only=False):
    head = re.compile(r"\s*(?P<key>[$A-Za-z_][$\w]*)")
    matches = []
    for left, right in comma_separated_spans(code, opening, closing, location):
        if right == closing and not code[left:right].strip():
            continue
        match = head.match(code, left, right)
        colon = None if match is None else re.compile(r"\s*:").match(code, match.end(), right)
        if keyed_only and colon is None:
            raise Refused(f"locator={location} expected-keyed-object-property")
        if match is None or match.group("key") != name:
            continue
        if colon is not None:
            start, stop = value_span(code, colon.end(), right, location)
            matches.append((start, stop, True))
        elif not code[match.end():right].strip():
            matches.append((match.start("key"), match.end(), False))
    if not matches and not required:
        return None
    return unique(matches, location)


def array_command_span(text, code, start, stop, command, location):
    opening = re.compile(r"\s*\[").match(code, start, stop)
    if opening is None:
        raise Refused(f"locator={location} expected-command-array")
    opening = opening.end() - 1
    close = delimiter_end(code, opening, stop, location)
    start, stop = comma_separated_spans(code, opening, close, location)[0]
    if blank_comments(text[start:stop]).strip() not in (f'"{command}"', f"'{command}'"):
        raise Refused(f"locator={location} expected-executable={command}")
    return start, stop


def first_string_argument(value):
    literals = "|".join(map(re.escape, sorted(string_spellings(value))))
    return re.compile(rf"\s*(?:{literals})\s*(?=[,)])")


def replace_call_argument(text, mutation):
    code = blank_comments(text, literals=False)
    block, owner = qml_object(text, code, mutation)
    member_location = f"{owner}.{mutation.member}"
    if mutation.in_function:
        function, _, _ = direct_function(code, block, mutation.member, member_location)
        start, stop = function.open_at + 1, function.close_at
    else:
        start, stop = selected_binding_span(code, block, mutation.member, member_location)

    location = f"{member_location}.call-{mutation.callee}"
    calls = scoped_calls(code, start, stop, mutation.callee)
    if mutation.first_argument is not None and mutation.first_argument_reference is not None:
        raise Refused(f"locator={location} conflicting-first-argument-selectors")
    if mutation.first_argument is not None:
        first = first_string_argument(mutation.first_argument)
        literals = blank_comments(text)
        calls = [candidate for candidate in calls if first.match(literals, candidate.end(), stop)]
    elif mutation.first_argument_reference is not None:
        first = re.compile(rf"\s*{dotted_name(mutation.first_argument_reference)}\s*(?=[,)])")
        calls = [candidate for candidate in calls if first.match(code, candidate.end(), stop)]
    call = unique(calls, location)
    opening = call.end() - 1
    last = delimiter_end(code, opening, stop, location)
    if mutation.replace_call:
        if mutation.replacement is None or mutation.argument_index is not None:
            raise Refused(f"locator={location} expected-call-expression")
        return replace_value(text, code, call.start(), last + 1, mutation.replacement, location)
    arguments = comma_separated_spans(code, opening, last, location)
    index = mutation.argument_index
    if (len(arguments) > 1 or index is not None) and not code[arguments[-1][0]:last].strip():
        arguments.pop()  # Reflow may leave a trailing comma.
    if index is None:
        if len(arguments) != 1:
            raise Refused(f"locator={location} expected-one-argument")
        index = 0
    if not 0 <= index < len(arguments):
        raise Refused(f"locator={location} argument-index={index} arguments={len(arguments)}")
    start, stop = arguments[index]
    if mutation.object_property is not None:
        obj = re.compile(r"\s*\{").match(code, start, stop)
        if obj is None:
            raise Refused(f"locator={location} expected-object-argument")
        left = obj.end() - 1
        right = delimiter_end(code, left, stop, location)
        if code[right + 1:stop].strip():
            raise Refused(f"locator={location} expected-object-argument")
        location = f"{location}.{mutation.object_property}"
        start, stop, _ = object_member(code, left, right, mutation.object_property, location, keyed_only=True)
        return replace_value(text, code, start, stop, mutation.replacement, location)
    if mutation.replacement is None:
        value_span(code, start, stop, location)
        if index + 1 < len(arguments):
            stop += 1
        elif index > 0:
            start -= 1
        elif stop < last:
            stop += 1  # A sole argument can carry a trailing comma.
        return text[:start] + text[stop:]
    return replace_value(text, code, start, stop, mutation.replacement, location)


def statement_starts(scope, tokens, scopes):
    starts = {scope.open_at + 1, *(token.end() for token in tokens if token.group() == ";")}
    starts.update(block.close_at + 1 for block in scopes if block.parent is scope)
    return sorted(starts)


def insert_statement_before(text, first, start, statement):
    line = text.rfind("\n", first, start) + 1
    indent = text[line:start]
    newline = "\r\n" if text[line - 2:line] == "\r\n" else "\n"
    separator = " " if indent.strip() else newline + indent
    return text[:start] + statement + separator + text[start:]


def insert_before_once(text, first, start, statement, location):
    if blank_comments(text)[first:start].rstrip().endswith(blank_comments(statement)):
        raise Refused(f"locator={location} unchanged")
    return insert_statement_before(text, first, start, statement)


def insert_after_once(text, end, last, statement, location):
    if blank_comments(text)[end:last].lstrip().startswith(blank_comments(statement)):
        raise Refused(f"locator={location} unchanged")
    return text[:end] + " " + statement + text[end:]


def prepend_statement(text, mutation):
    code = blank_comments(text, literals=False)
    (block, _, _), location = selected_function(text, code, mutation)
    first = block.open_at + 1
    statement = blank_comments(mutation.statement, literals=False)
    if mutation.before_if is None:
        body = text[first:block.close_at]
        start = first + len(body) - len(body.lstrip())
        unchanged = code[start:block.close_at].startswith(statement)
    else:
        guard, condition_start, _, location = matching_if(text, code, block, location, mutation.before_if)
        start = condition_start - guard.end() + guard.start("keyword")
        scopes = statement_blocks(code, block, location)
        starts = statement_starts(block, direct_tokens(code, block), scopes)
        if guard.group("else") or not any(at <= start and not code[at:start].strip() for at in starts):
            raise Refused(f"locator={location} expected-direct-if")
        unchanged = code[first:start].rstrip().endswith(statement)
    if unchanged:
        raise Refused(f"locator={location} unchanged")
    return insert_statement_before(text, first, start, mutation.statement)


def append_loop_statement(text, mutation):
    code = blank_comments(text, literals=False)
    (function, _, _), owner = selected_function(text, code, mutation)
    location = f"{owner}.for-{mutation.reference}"
    reference = re.compile(rf"(?<![\w$]){dotted_name(mutation.reference)}(?![\w$])")
    openings = {
        opening for kind, begin, end, opening in braced_controls(code, function, location)
        if kind == "for" and reference.search(code, begin, end)
    }
    body = unique([child for child in function.children if child.open_at in openings], location)
    first, stop = body.open_at + 1, body.close_at
    statement = " ".join(blank_comments(mutation.statement, literals=False).split())
    if " ".join(code[first:stop].split()).endswith(statement):
        raise Refused(f"locator={location} unchanged")
    last_line = text.rfind("\n", first, stop)
    if last_line < 0 or text[last_line + 1:stop].strip():
        return text[:stop] + " " + " ".join(mutation.statement.splitlines()) + " " + text[stop:]
    body_first = re.search(r"(?m)^(?P<indent>[ \t]*)(?=\S)", text[first:stop])
    if body_first is None:
        raise Refused(f"locator={location} expected-loop-statement")
    indent = body_first.group("indent")
    newline = "\r\n" if text[last_line - 1:last_line] == "\r" else "\n"
    insertion = newline.join(indent + line for line in mutation.statement.splitlines()) + newline
    return text[:last_line + 1] + insertion + text[last_line + 1:]


def replace_call_statement(text, mutation):
    code = blank_comments(text, literals=False)
    if mutation.in_binding:
        function, owner = selected_binding_block(text, code, mutation, mutation.function)
    else:
        (function, _, _), owner = selected_function(text, code, mutation)
    location = f"{owner}.statement-{mutation.callee}"
    scopes = list(statement_blocks(code, function, location))
    pattern = re.compile(rf"\s*(?P<callee>{dotted_name(mutation.callee)})\s*\(")
    first = None if mutation.first_argument is None else first_string_argument(mutation.first_argument)
    literals = blank_comments(text) if first is not None else code
    matches = []
    for scope in scopes if mutation.nested else (function,):
        last = scope.close_at
        for at in statement_starts(scope, direct_tokens(code, scope), scopes):
            call = pattern.match(code, at, last)
            if call is None or (first is not None and first.match(literals, call.end(), last) is None):
                continue
            close = delimiter_end(code, call.end() - 1, last, location)
            terminator = re.match(r"\s*;", code[close + 1:last])
            if terminator is not None:
                matches.append((scope, call.start("callee"), close + 1 + terminator.end()))
    scope, start, stop = unique(matches, location)
    if mutation.replacement is None:
        return text[:start] + text[stop:]
    if mutation.after:
        return insert_after_once(text, stop, scope.close_at, mutation.replacement, location)
    return insert_before_once(text, scope.open_at + 1, start, mutation.replacement, location)


def located_assignment(text, code, mutation):
    if mutation.in_binding:
        block, owner = selected_binding_block(text, code, mutation, mutation.member)
    elif mutation.component is None:
        block, _, _ = function_block(code, None, mutation.member)
        owner = f"JavaScript.{mutation.member}"
    else:
        block, object_location = qml_object(text, code, mutation)
        owner = f"{object_location}.{mutation.member}"
        block, _, _ = direct_function(code, block, mutation.member, owner)
    target = dotted_name(mutation.target)
    target_name = mutation.target
    if mutation.index_key is not None:
        target += rf"\s*\[\s*{dotted_name(mutation.index_key)}\s*\]"
        target_name += f"[{mutation.index_key}]"
    if mutation.if_reference is not None:
        _, _, condition_end, owner = matching_if(text, code, block, owner, mutation.if_reference)
        opening = re.compile(r"\s*\{").match(code, condition_end + 1, block.close_at)
        if opening is None:
            raise Refused(f"locator={owner} expected-braced-body")
        block = unique([scope for scope in statement_blocks(code, block, owner)
                        if scope.open_at == opening.end() - 1], owner)
    location = f"{owner}.assignment-{target_name}"
    pattern = re.compile(rf"\s*(?P<target>{target})\s*=(?![=>])")
    scopes = list(statement_blocks(code, block, location))
    matches = []
    literals = blank_comments(text) if mutation.source_module is not None else code
    for scope in scopes if mutation.nested else (block,):
        tokens = list(direct_tokens(code, scope))
        for at in statement_starts(scope, tokens, scopes):
            match = pattern.match(code, at, scope.close_at)
            if match is not None:
                if mutation.source_call is not None:
                    stop = statement_value_end(code, match.end(), tokens, location, "assignment")
                    if not is_assignment_call(code, literals, match.end(), stop, location, mutation):
                        continue
                matches.append((match, tokens, scope))
    if mutation.array_literal:
        # Older account refreshes append the selected brain with a second
        # assignment. Only the array constructor owns the launcher argv.
        arrays = []
        for match, tokens, scope in matches:
            opening = re.compile(r"\s*\[").match(code, match.end(), scope.close_at)
            if opening is None:
                continue
            stop = statement_value_end(code, match.end(), tokens, location, "assignment")
            closing = delimiter_end(code, opening.end() - 1, stop, location)
            if not code[closing + 1:stop].strip():
                arrays.append((match, stop, scope))
        assignment, stop, scope = unique(arrays, location)
        return assignment, stop, scope, location
    assignment, tokens, scope = unique(matches, location)
    stop = statement_value_end(code, assignment.end(), tokens, location, "assignment")
    return assignment, stop, scope, location


def is_assignment_call(code, literals, start, stop, location, mutation):
    callee = dotted_name(mutation.source_call)
    if mutation.source_module is not None:
        module = re.escape(json.dumps(mutation.source_module))
        callee = rf"require\s*\(\s*{module}\s*\)\s*\.\s*{callee}"
    match = re.compile(rf"\s*{callee}\s*\(").match(literals, start, stop)
    if match is None:
        return False
    closing = delimiter_end(code, match.end() - 1, stop, location)
    if mutation.source_module is not None and code[match.end():closing].strip():
        return False
    return not code[closing + 1:stop].strip()


def replace_assignment_statement(text, mutation):
    code = blank_comments(text, literals=False)
    assignment, stop, scope, location = located_assignment(text, code, mutation)
    start = assignment.end()
    if mutation.before or mutation.after:
        replacement = mutation.replacement
        if replacement is None or mutation.target_replacement is not None or (mutation.before and mutation.after):
            raise Refused(f"locator={location} expected-one-statement-position")
        value_span(code, start, stop, location)
        if mutation.before:
            return insert_before_once(text, scope.open_at + 1, assignment.start("target"), replacement, location)
        return insert_after_once(text, stop + 1, scope.close_at, replacement, location)
    if mutation.target_replacement is not None:
        return replace_value(text, code, *assignment.span("target"), mutation.target_replacement, location)
    if mutation.whole_statement:
        return replace_value(text, code, assignment.start("target"), stop + 1, mutation.replacement, location)
    if mutation.replacement is None:
        if not code[start:stop].strip():
            raise Refused(f"locator={location} value-missing")
        return text[:assignment.start("target")] + text[stop + 1:]
    if mutation.array_command is not None:
        start, stop = array_command_span(text, code, start, stop, mutation.array_command, location)
    return replace_value(text, code, start, stop, mutation.replacement, location)


def switch_case_span(text, code, mutation):
    if mutation.in_binding:
        block, owner = selected_binding_block(text, code, mutation, mutation.function)
    else:
        (block, _, _), owner = selected_function(text, code, mutation)
    location = f"{owner}.switch-{mutation.switch_on}"
    reference = re.compile(rf"\s*{dotted_name(mutation.switch_on)}\s*")
    matches = []
    first = block.open_at + 1
    for switch in SWITCH_START.finditer(code[first:block.close_at]):
        operand = first + switch.end()
        stop = delimiter_end(code, operand - 1, block.close_at, location)
        if not reference.fullmatch(code, operand, stop):
            continue
        opening = re.compile(r"\s*\{").match(code, stop + 1, block.close_at)
        if opening is None:
            raise Refused(f"locator={location} expected-switch-block")
        matches.append(opening.end())
    start = unique(matches, location)
    stop = delimiter_end(code, start - 1, block.close_at, location)
    tokens = list(depth_tokens(code, start, stop, location, CASE_TOKENS))
    location += f".case-{mutation.case_string!r}"
    label = re.compile(rf"\s*{re.escape(json.dumps(mutation.case_string))}\s*:")
    literals = blank_comments(text)
    cases = []
    for index, token in enumerate(tokens):
        if token.group() == "case":
            boundary = tokens[index + 1].start() if index + 1 < len(tokens) else stop
            head = label.match(literals, token.end(), boundary)
            if head is not None:
                cases.append((head.end(), boundary))
    return (*unique(cases, location), location)


def replace_switch_case_statement(text, mutation):
    code = blank_comments(text, literals=False)
    start, stop, location = switch_case_span(text, code, mutation)
    if mutation.assignment is not None:
        tokens = list(depth_tokens(code, start, stop, location))
        target = re.compile(rf"\s*(?P<name>{dotted_name(mutation.assignment)})\s*=(?![=>])")
        starts = [start, *(token.end() for token in tokens if token.group() == ";")]
        assignment = unique([match for at in starts if (match := target.match(code, at, stop))], location)
        end = statement_value_end(code, assignment.end(), tokens, location, "case-assignment") + 1
        return replace_value(text, code, assignment.start("name"), end, mutation.replacement, location)
    body, _ = value_span(code, start, stop, location)
    if mutation.first_if:
        guard = re.compile(r"if\s*\(").match(code, body, stop)
        if guard is None:
            raise Refused(f"locator={location} expected-first-if")
        condition_end = delimiter_end(code, guard.end() - 1, stop, location)
        call = re.compile(r"\s*[\w$]+(?:\s*\.\s*[\w$]+)*\s*\(").match(code, condition_end + 1, stop)
        if call is None:
            raise Refused(f"locator={location} expected-inline-call")
        call_end = delimiter_end(code, call.end() - 1, stop, location)
        terminator = re.compile(r"\s*;").match(code, call_end + 1, stop)
        if terminator is None or re.compile(r"\s*else\b").match(code, terminator.end(), stop):
            raise Refused(f"locator={location} expected-unpaired-if-call")
        return replace_value(text, code, body, terminator.end(), mutation.replacement, location)
    if code[body:stop].startswith(blank_comments(mutation.replacement, literals=False)):
        raise Refused(f"locator={location} unchanged")
    return insert_statement_before(text, start, body, mutation.replacement)


def direct_return(code, function, location):
    tokens = list(direct_tokens(code, function))
    starts = set(statement_starts(function, tokens, statement_blocks(code, function, location)))
    tries = {match.end() - 1 for match in TRY_BLOCK.finditer(code, function.open_at + 1, function.close_at)}
    previous = None
    part_of_try = False
    # A handler's close ends a direct statement while its body stays outside
    # the nested mutation walk.
    for child in function.children:
        handler = part_of_try and TRY_HANDLER.fullmatch(code, previous.close_at + 1, child.open_at)
        if handler:
            starts.add(child.close_at + 1)
        part_of_try = bool(handler) or child.open_at in tries
        previous = child
    head = unique([head for at in starts if (head := RETURN_HEAD.match(code, at, function.close_at))], location)
    return head, tokens


def replace_return_statement(text, mutation):
    code = blank_comments(text, literals=False)
    (function, _, _), owner = selected_function(text, code, mutation)
    location = f"{owner}.return"
    returned, tokens = direct_return(code, function, location)
    start = returned.end()
    if code[start:start + 1] in ("\r", "\n", "\u2028", "\u2029"):
        raise Refused(f"locator={location} expected-return-value")
    stop = statement_value_end(code, start, tokens, location, "return")
    if mutation.before:
        value_span(code, start, stop, location)
        first = function.open_at + 1
        at = returned.start("keyword")
        if code[first:at].rstrip().endswith(blank_comments(mutation.replacement, literals=False)):
            raise Refused(f"locator={location} unchanged")
        return insert_statement_before(text, first, at, mutation.replacement)
    return replace_value(text, code, start, stop, mutation.replacement, location)


def replace_returned_object_property(text, mutation):
    code = blank_comments(text, literals=False)
    (function, _, _), owner = selected_function(text, code, mutation)
    location = f"{owner}.returned-object-{mutation.member}"
    returned, _ = direct_return(code, function, location)
    opening = returned.end()
    limit = function.close_at
    if code[opening:opening + 1] != "{":
        raise Refused(f"locator={location} expected-returned-object")
    closing = delimiter_end(code, opening, limit, location)
    if re.compile(r"\s*;").match(code, closing + 1, limit) is None:
        raise Refused(f"locator={location} expected-returned-object")
    start, stop, _ = object_member(code, opening, closing, mutation.member, location, keyed_only=True)
    return replace_value(text, code, start, stop, mutation.replacement, location)


def returned_arrays(code, function, location, mutation):
    limit = function.close_at
    returned, _ = direct_return(code, function, location)
    prefix = rf"{dotted_name('lines.concat')}\s*\(\s*\[" if mutation.concat else r"\["
    array_head = re.match(prefix, code[returned.end():limit])
    if array_head is None:
        raise Refused(f"locator={location} expected-returned-array")
    opening = returned.end() + array_head.end() - 1
    closing = delimiter_end(code, opening, limit, location)
    arrays = [(opening, closing)]
    if mutation.concat_literals:
        concat = re.match(r"\s*\.\s*concat\s*\(", code[closing + 1:limit])
        if concat is None:
            raise Refused(f"locator={location} expected-array-concat")
        concat_opening = closing + concat.end()
        concat_closing = delimiter_end(code, concat_opening, limit, location)
        if not re.match(r"\s*;", code[concat_closing + 1:limit]):
            raise Refused(f"locator={location} expected-concat-terminator")
        for left, right in comma_separated_spans(code, concat_opening, concat_closing, location):
            argument = re.match(r"\s*\[", code[left:right])
            if argument is not None:
                start = left + argument.end() - 1
                stop = delimiter_end(code, start, right, location)
                if not code[stop + 1:right].strip():
                    arrays.append((start, stop))
    else:
        end = r"\s*\)\s*;" if mutation.concat else r"\s*;"
        if not re.match(end, code[closing + 1:limit]):
            raise Refused(f"locator={location} expected-returned-array")
    return arrays


def replace_returned_array_element(text, mutation):
    code = blank_comments(text, literals=False)
    function, _, _ = function_block(code, None, mutation.function)
    location = f"JavaScript.{mutation.function}.returned-array"
    arrays = returned_arrays(code, function, location, mutation)
    location += f".element-{mutation.leading!r}"
    matches = []
    for opening, closing in arrays:
        elements = comma_separated_spans(code, opening, closing, location)
        if not code[elements[-1][0]:closing].strip():
            elements.pop()
        for left, right in elements:
            start, stop = value_span(code, left, right, location)
            literal = EMITTED_STRING.match(text, start, stop)
            if literal is None:
                continue
            # HyprlandLayer emits Lua lines from JSON-compatible string literals.
            try:
                leading = json.loads(literal.group())
            except ValueError as error:
                raise Refused(f"locator={location} unsupported-leading-string") from error
            if leading == mutation.leading:
                matches.append((opening, closing, left, right, start, stop))
    opening, closing, left, right, start, stop = unique(matches, location)
    if mutation.before:
        statement = f"{mutation.replacement},"
        if code[opening + 1:start].rstrip().endswith(blank_comments(statement, literals=False)):
            raise Refused(f"locator={location} unchanged")
        return insert_statement_before(text, opening + 1, start, statement)
    if mutation.replacement is not None:
        return replace_value(text, code, start, stop, mutation.replacement, location)
    if right != closing:
        return text[:start] + text[stop:right] + text[right + 1:]
    if left != opening + 1:
        return text[:left - 1] + text[left:start] + text[stop:]
    return text[:start] + text[stop:]


@dataclass(frozen=True)
class ShellStartGuard:
    file: str


@dataclass(frozen=True)
class ShellInheritedLaunch:
    file: str


SHELL_GAP = re.compile(r"\\\n|#[^\n]*|\s+|(.)")


def shell_operators(text, start, end):
    # In gaps between scanned words, only delimiters, redirections and
    # comments remain. Keep the position of each actual operator.
    return [(token[1], token.start()) for token in SHELL_GAP.finditer(text, start, end)
            if token[1] is not None]


def shell_scan(text, location):
    from shell_source import Scan

    scan = Scan(text)
    if scan.broken or scan.partition_broken:
        raise Refused(f"locator={location} unreadable-bash")
    return scan


def shell_words(command):
    return tuple(word[2].replace("\\\n", "") for word in command)


def suppress_shell_start_guard(text, _mutation):
    location = "Bash.command.start.running-guard"
    scan = shell_scan(text, location)
    top = [command for command in scan.commands
           if not any(first <= command[0][3] < last for _, first, last in scan.spans)]
    case = unique([command for command in top
                   if len(command) == 3 and command[0][1] == "case" and command[-1][1] == "in"
                   and shell_words(command)[1] in ('$cmd', '"$cmd"', '${cmd}', '"${cmd}"')], location)
    arms = [(command[0][1], command[0][3], command[0][4]) for command in top if len(command) == 1
            and case[-1][4] < command[0][3] and re.match(r"(?:[ \t]|\\\n)*\)", text[command[0][4]:])]
    start = unique([end for name, _, end in arms if name == "start"], location)
    run = unique([first for name, first, _ in arms if name == "run" and start < first], location)
    matches = []
    for command in top:
        if len(command) != 1 or command[0][0] != "pid=":
            continue
        left, right = command[0][3:5]
        if not start < left < right < run:
            continue
        if not any(start < at < end <= left and word == "if" and not shell_operators(text, end, left)
                   for at, end, word in scan.words):
            continue
        inner = [nested for nested in scan.commands if left < nested[0][3] < nested[-1][4] < right]
        if len(inner) != 1 or shell_words(inner[0]) != ("shell_pid", "2", "/dev/null"):
            continue
        call, descriptor, path = inner[0]
        opening = tuple(op for op, _ in shell_operators(text, left + len("pid="), call[3]))
        redirect = tuple(op for op, _ in shell_operators(text, descriptor[4], path[3]))
        closing = tuple(op for op, _ in shell_operators(text, path[4], right))
        if redirect == (">",) and (opening, closing) in ((("$", "("), (")",)),
                                                        (('"', "$", "("), (")", '"'))):
            matches.append(left)
    at = unique(matches, location)
    return text[:at] + "false && " + text[at:]


def inherit_shell_launch_lock(text, _mutation):
    from shell_source import head as shell_command_head

    location = "Bash.shell_launch.child-lock"
    scan = shell_scan(text, location)
    start, end = unique([(first, last) for name, first, last in scan.spans if name == "shell_launch"], location)
    body = [command for command in scan.commands if start < command[0][3] < command[-1][4] < end]
    version_export = unique([command for command in body if len(command) == 2
                             and command[0][1] == "export" and command[1][0] == "VGSHELL_VERSION="], location)
    pid_write = unique([command for command in body if len(command) == 3 and command[0][1] == "printf"
                        and shell_words(command)[2] in ('"$BASHPID"', '"${BASHPID}"')], location)
    close = unique([command for command in body if shell_words(command) == ("exec", "9")], location)
    launch = unique([command for command in body if command[0][0] == "VGSHELL_RUNNER_PID=" and
                     shell_words(command)[shell_command_head(command):] ==
                     ("exec", "setpriv", "--pdeathsig", "TERM", "--", "qs", "-p", '"$shell_dir"')], location)
    child = unique([command[0][3] for command in body if shell_words(command) == ("shell_child=$!",)], location)
    open_group = shell_operators(text, version_export[-1][4], pid_write[0][3])
    close_group = shell_operators(text, launch[-1][4], child)
    if [op for op, _ in open_group] == [";", "("]:
        open_group = open_group[1:]
    if [op for op, _ in close_group] == [";", ")", "&"]:
        close_group = close_group[1:]
    if ([op for op, _ in open_group] != ["("] or [op for op, _ in close_group] != [")", "&"] or
            not pid_write[-1][4] < close[0][3] < launch[0][3] < child):
        raise Refused(f"locator={location} changed-launch-group")
    unique([first for first, _, word in scan.words if word == "9" and pid_write[-1][4] <= first < close[0][3]
            and [op for op, _ in shell_operators(text, pid_write[-1][4], first)] == [">", "&"]], location)
    close_end = unique([last for first, last, word in scan.words if word == "-" and close[-1][4] <= first < launch[0][3]
                        and [op for op, _ in shell_operators(text, close[-1][4], first)] == [">", "&"]], location)
    # Run the launch in the lock owner's process. The remaining assignment
    # is unreachable after exec; leave the stock launch arguments intact.
    group_open = open_group[0][1]
    group_close, background = (at for _, at in close_group)
    return (text[:group_open] + text[group_open + 1:close[0][3]] + ":" + text[close_end:group_close]
            + "\n" + text[group_close + 1:background] + text[background + 1:])


LUA_HOLD_RULE_SITES = {
    "restart": (
        ("end", 'read_hold ( store ~= nil and store : find ( 0 , "hold" ) or nil )',
         'finish_readiness ( "ready" ) end'),
        "if false then ", " end",
    ),
    "lease": (
        ("", "local function holder_present ( pid )", "for client in clients : iterate ( ) do"),
        "", "\n  if true then return true end",
    ),
    "deadline": (
        ("", "if",
         'entry . origin == "rule" then local source = event : get_source ( ) entry . deadline = Core . timeout_add ('),
        "", " false and",
    ),
}
LUA_RULE_TOKEN = re.compile(
    r"(?P<long>(?P<comment>--)?\[(?P<equals>=*)\[)"
    r"|(?P<ignore>\s+|--[^\r\n]*)|(?P<quote>['\"])|\w+|[~=<>]=|\.{2,3}|.",
    re.ASCII,
)
LUA_RULE_QUOTED = re.compile(
    r"""(?P<quote>['"])(?:\\(?:z\s*(?!\s)|\r\n?|\n\r?|[^z\r\n])|(?!(?P=quote))[^\\\r\n])*(?P=quote)""",
    re.ASCII,
)


def lua_hold_rule_tokens(text, location):
    # Keep source spans so edits leave whitespace, comments and literal bytes
    # intact. Long comments and strings end at their opener's bracket level.
    offset = 0
    while offset < len(text):
        token = LUA_RULE_TOKEN.match(text, offset)
        start, offset = offset, token.end()
        if token.group("long") is not None:
            closing = "]" + token.group("equals") + "]"
            end = text.find(closing, offset)
            if end < 0:
                raise Refused(f"locator={location} unterminated-lua-long-bracket")
            offset = end + len(closing)
            if token.group("comment") is not None:
                continue
        elif token.group("ignore") is not None:
            continue
        elif token.group("quote") is not None:
            quoted = LUA_RULE_QUOTED.match(text, start)
            if quoted is None:
                raise Refused(f"locator={location} unterminated-lua-string")
            offset = quoted.end()
        yield text[start:offset], start, offset


def replace_lua_hold_rule(site, text):
    location = f"Lua.notifications-hold-rule.{site}"
    anchor, prefix, suffix = LUA_HOLD_RULE_SITES[site]
    before, target, after = (part.split() for part in anchor)
    pattern = before + target + after
    tokens = list(lua_hold_rule_tokens(text, location))
    values = [token for token, _, _ in tokens]
    size = len(pattern)
    index = unique([i for i in range(len(tokens) - size + 1) if values[i:i + size] == pattern], location)
    start = tokens[index + len(before)][1]
    stop = tokens[index + len(before) + len(target) - 1][2]
    return text[:start] + prefix + text[start:stop] + suffix + text[stop:]


@dataclass(frozen=True)
class PythonExpression:
    file: str
    scope: tuple[str, ...]
    original: str
    replacement: str
    count: int = 1
    assigned_to: str | None = None


@dataclass(frozen=True)
class PythonAssignment:
    file: str
    name: str
    original: str
    replacement: str


def python_scope_expressions(scope, assigned_to):
    pending = list(scope.body)
    while pending:
        node = pending.pop()
        if isinstance(node, (ast.ClassDef, ast.FunctionDef, ast.AsyncFunctionDef, ast.Lambda)):
            continue
        if assigned_to is None and isinstance(node, ast.expr):
            yield node
        elif isinstance(node, ast.Assign) and any(
            isinstance(target, ast.Name) and target.id == assigned_to for target in node.targets
        ):
            yield node.value
        pending.extend(ast.iter_child_nodes(node))


def replace_python_expression(text, mutation):
    location = "Python." + ".".join(mutation.scope)
    try:
        scope = ast.parse(text)
        original = ast.parse(mutation.original, mode="eval").body
        replacement = ast.parse(mutation.replacement, mode="eval").body
    except SyntaxError as error:
        raise Refused(f"locator={location} syntax line={error.lineno}") from error
    for name in mutation.scope:
        scope = unique([node for node in scope.body if
                        isinstance(node, (ast.ClassDef, ast.FunctionDef, ast.AsyncFunctionDef)) and
                        node.name == name], location)
    expected = ast.dump(original)
    if ast.dump(replacement) == expected:
        raise Refused(f"locator={location} unchanged")
    matches = [node for node in python_scope_expressions(scope, mutation.assigned_to)
               if type(node) is type(original) and ast.dump(node) == expected]
    if len(matches) != mutation.count:
        raise Refused(f"locator={location} matches={len(matches)}")
    for expression in sorted(matches, key=lambda node: (node.lineno, node.col_offset), reverse=True):
        text = splice_python_expression(text, expression, mutation.replacement)
    return text


def replace_python_assignment(text, mutation):
    location = f"Python.{mutation.name}"
    try:
        source = ast.parse(text)
        original = ast.parse(mutation.original, mode="eval").body
        replacement = ast.parse(mutation.replacement, mode="eval").body
    except SyntaxError as error:
        raise Refused(f"locator={location} syntax line={error.lineno}") from error
    matches = [node for node in source.body if isinstance(node, ast.Assign) and
               len(node.targets) == 1 and isinstance(node.targets[0], ast.Name) and
               node.targets[0].id == mutation.name]
    assignment = unique(matches, location)
    actual = ast.dump(assignment.value)
    if actual == ast.dump(replacement):
        raise Refused(f"locator={location} unchanged")
    if actual != ast.dump(original):
        raise Refused(f"locator={location} value-unexpected")
    return splice_python_expression(text, assignment.value, mutation.replacement)


def splice_python_expression(text, expression, replacement):
    # Python's AST columns count UTF-8 bytes. Keep the surrounding source as
    # bytes through the splice so earlier non-ASCII text cannot shift a target.
    raw = text.encode("utf-8")
    starts = [0]
    for line in raw.splitlines(keepends=True):
        starts.append(starts[-1] + len(line))
    start = starts[expression.lineno - 1] + expression.col_offset
    stop = starts[expression.end_lineno - 1] + expression.end_col_offset
    # An original whose parentheses spanned lines can have its opening
    # delimiter outside the span. A parenthesized replacement fits either form.
    changed = raw[:start] + f"({replacement})".encode() + raw[stop:]
    return changed.decode("utf-8")


REWRITE = {
    Initializer: replace_initializer,
    GlobalInitializer: replace_global_initializer,
    Binding: replace_binding,
    PropertyType: replace_property_type,
    AddBinding: add_binding,
    AddMethod: add_method,
    AddSignal: add_signal,
    BindingFunction: binding_function,
    AddImport: add_import,
    RelativeImport: replace_relative_import,
    AddChild: add_child,
    MoveChild: move_child,
    RemoveChild: remove_child,
    ObjectType: replace_object_type,
    FunctionBody: replace_function_body,
    PrependStatement: prepend_statement,
    AppendLoopStatement: append_loop_statement,
    FunctionName: replace_function_name,
    IfCondition: replace_if_condition,
    RemoveIfDisjunct: remove_if_disjunct,
    RemoveGlobalArrayElement: remove_global_array_element,
    IfBody: replace_if_body,
    CallArgument: replace_call_argument,
    CallStatement: replace_call_statement,
    AssignmentStatement: replace_assignment_statement,
    SwitchCaseStatement: replace_switch_case_statement,
    ReturnedArrayElement: replace_returned_array_element,
    ReturnedObjectProperty: replace_returned_object_property,
    ReturnStatement: replace_return_statement,
    ShellStartGuard: suppress_shell_start_guard,
    ShellInheritedLaunch: inherit_shell_launch_lock,
    PythonExpression: replace_python_expression,
    PythonAssignment: replace_python_assignment,
}


def canonical_parts(path):
    parsed = Path(path)
    if parsed.anchor != "/" or ".." in parsed.parts or str(parsed) != path:
        raise Refused(f"unsafe-path={path!r} expected-canonical-absolute-path")
    return parsed.parts[1:]


def identity(info):
    return info.st_dev, info.st_ino


def version(info):
    return identity(info), info.st_uid, info.st_mode, info.st_nlink, info.st_size, info.st_mtime_ns, info.st_ctime_ns


def owned(info):
    return info.st_uid == os.getuid() and not info.st_mode & 0o022


def apply_edits(edits, text):
    for mutation in edits:
        text = REWRITE[type(mutation)](text, mutation)
    return text


def mutate_file(protected_depth, tree_parts, relative, rewrite, *, optional=False, siblings=(),
                companion=None, fixture=None, derived_name=None):
    *parents, file_name = Path(relative).parts
    parts = (*tree_parts, *parents)
    primary_name = derived_name if derived_name is not None else file_name
    with ExitStack() as acquired:
        parent = os.open("/", DIRECTORY)
        acquired.callback(os.close, parent)
        edges = []
        for depth, part in enumerate(parts, 1):
            try:
                child = os.open(part, DIRECTORY, dir_fd=parent)
            except FileNotFoundError:
                if optional and depth > len(tree_parts):
                    return False
                raise
            acquired.callback(os.close, child)
            info = os.fstat(child)
            protected = depth >= protected_depth
            if protected and not owned(info):
                raise Refused(f"unsafe-path=directory-owner-or-mode name={part}")
            edges.append((parent, part, identity(info), protected))
            parent = child

        def entry(file):
            return os.stat(file, dir_fd=parent, follow_symlinks=False)

        def verify_directories():
            for directory, part, expected, protected in edges:
                current = os.stat(part, dir_fd=directory, follow_symlinks=False)
                if identity(current) != expected or (protected and not owned(current)):
                    raise Refused(f"changed=directory name={part}")

        expected = {}
        readers = {}
        rewrites = {}

        def read_source(name, rewrite_source):
            original = entry(name)
            if not stat.S_ISREG(original.st_mode) or original.st_nlink != 1 or not owned(original):
                raise Refused(f"unsafe-path=file-type-owner-or-links name={name}")
            reader = acquired.enter_context(os.fdopen(os.open(name, REGULAR, dir_fd=parent), "rb"))
            expected[name] = version(original)
            readers[name] = reader
            if version(os.fstat(reader.fileno())) != expected[name]:
                raise Refused(f"changed=source name={name}")
            source = reader.read()
            result = rewrite_source(source.decode("utf-8")).encode("utf-8")
            if result == source:
                raise Refused("changed=unchanged-mutation")
            rewrites[name] = (source, result, original.st_mode & 0o777)

        def remove_stage(name, held):
            try:
                if identity(entry(name)) == held:
                    os.unlink(name, dir_fd=parent)
            except FileNotFoundError:
                pass

        def stage(data, mode):
            name = f".smoke-mutation-{uuid4().hex}"
            descriptor = os.open(name, os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW | os.O_CLOEXEC,
                                 0o600, dir_fd=parent)
            with os.fdopen(descriptor, "wb") as output:
                acquired.callback(remove_stage, name, identity(os.fstat(output.fileno())))
                output.write(data)
                output.flush()
                os.fchmod(output.fileno(), mode)
                info = os.fstat(output.fileno())
            return name, info

        def verify_sources():
            verify_directories()
            for name, before in expected.items():
                try:
                    current = version(entry(name))
                except FileNotFoundError:
                    current = None
                if current != before or (name in readers and version(os.fstat(readers[name].fileno())) != before):
                    kind = "sibling" if name in siblings else "source"
                    raise Refused(f"changed={kind} name={name}")

        for sibling in siblings:
            info = entry(sibling)
            if not stat.S_ISREG(info.st_mode) or info.st_nlink != 1 or not owned(info):
                raise Refused(f"unsafe-path=sibling-type-owner-or-links name={sibling}")
            expected[sibling] = version(info)
        if optional:
            try:
                entry(file_name)
            except FileNotFoundError:
                return False
        if fixture is not None:
            fixture_name, fixture_source = fixture
            try:
                entry(fixture_name)
            except FileNotFoundError:
                expected[fixture_name] = None
            else:
                raise Refused(f"unsafe-path=scripted-fixture-exists name={fixture_name}")
        if derived_name is not None:
            try:
                entry(derived_name)
            except FileNotFoundError:
                expected[derived_name] = None
            else:
                raise Refused(f"unsafe-path=derived-file-exists name={derived_name}")

        read_source(file_name, rewrite)
        if companion is not None:
            companion_name, companion_rewrite = companion
            read_source(companion_name, companion_rewrite)
        # All edits must have a unique target before any fixture file appears.
        verify_sources()
        outputs = {name: stage(result, mode) for name, (_, result, mode) in rewrites.items()}
        if fixture is not None:
            outputs[fixture_name] = stage(fixture_source, 0o600)
        backup = stage(rewrites[companion_name][0], rewrites[companion_name][2]) if companion is not None else None
        published = []

        def publish(name, staged, *, create=False):
            stage_name, info = staged
            before = entry(stage_name)
            if version(before) != version(info) or before.st_nlink != 1:
                raise Refused("changed=staged-file")
            if create:
                os.link(stage_name, name, src_dir_fd=parent, dst_dir_fd=parent, follow_symlinks=False)
                published.append((name, identity(info)))
                os.unlink(stage_name, dir_fd=parent)
            else:
                os.replace(stage_name, name, src_dir_fd=parent, dst_dir_fd=parent)
                published.append((name, identity(info)))
            readers.pop(name, None)
            installed = entry(name)
            if identity(installed) != identity(info) or installed.st_nlink != 1:
                raise Refused("changed=published-file")
            expected[name] = version(installed)

        try:
            if fixture is not None:
                verify_sources()
                publish(fixture_name, outputs[fixture_name], create=True)
            if companion is not None:
                verify_sources()
                publish(companion_name, outputs[companion_name])
            verify_sources()
            publish(primary_name, outputs[file_name], create=derived_name is not None)
            verify_directories()
        except (OSError, Refused):
            # Revert adjacent publications while the original stays stock.
            if published and (derived_name is not None or published[-1][0] != primary_name):
                verify_directories()
                for name, held in reversed(published):
                    if identity(entry(name)) != held:
                        raise Refused(f"changed=rollback-target name={name}")
                    if companion is not None and name == companion_name:
                        stage_name, info = backup
                        if version(entry(stage_name)) != version(info):
                            raise Refused("changed=staged-file")
                        os.replace(stage_name, name, src_dir_fd=parent, dst_dir_fd=parent)
                    else:
                        os.unlink(name, dir_fd=parent)
            raise
        if derived_name is not None:
            return published[-1][1]
    return True


def mutate_named_tree(world, sandbox, name, registered):
    world_parts = canonical_parts(world)
    sandbox_parts = canonical_parts(sandbox)
    if not world_parts or sandbox_parts[:-1] != (*world_parts, "tmp") or not sandbox_parts[-1].startswith("vgshell-smoke."):
        raise Refused("unsafe-path=sandbox-outside-world-tmp")
    edits = registered if isinstance(registered, tuple) else (registered,)
    apply_tree_edits(len(world_parts), (*sandbox_parts, f"tree-{name}"), edits)


def apply_tree_edits(protected_depth, tree_parts, edits):
    files = {}
    for edit in edits:
        files.setdefault(edit.file, []).append(edit)
    for relative, file_edits in files.items():
        mutate_file(protected_depth, tree_parts, relative, partial(apply_edits, file_edits))


def mutate_timing_tree(tree, names, edits):
    world = canonical_parts(os.environ.get("VGSHELL_WORLD_ROOT", ""))
    parts = canonical_parts(str(tree))
    if (not world or parts[:-2] != (*world, "tmp") or not parts[-2].startswith("vgshell-smoke.")
            or not parts[-1].startswith("tree-") or parts[-1] not in set(names)):
        raise Refused("unsafe-path=timing-smoke-layout")
    edits = tuple(edits)
    for edit in edits:
        relative = Path(edit.file)
        if relative.parts[:1] != ("shell",) or ".." in relative.parts or str(relative) != edit.file:
            raise Refused(f"unsafe-path=timing-source value={edit.file}")
    apply_tree_edits(len(world), parts, edits)
