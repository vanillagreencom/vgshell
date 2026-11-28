#!/usr/bin/env python3
"""Edit one owned Jarvis fixture with its named source operations.

--jarvis-launchers CHECKOUT TREE FIXTURE_ROOT prepares the QML commands.
--jarvis-launcher-value SITE reads one such QML value on stdin.
--jarvis-gate-daemon FILE GATE SEEN installs the daemon's output gate.
jarvis-session-twice SANDBOX plants a second boot-start request in its copy.
"""

import argparse
from contextlib import ExitStack
from dataclasses import dataclass, replace
from functools import partial
import json
import os
from pathlib import Path
import re
import stat
import sys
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
DELIMITER = re.compile(r"[(){}\[\]]")
MODULE_URI = r"[A-Za-z_]\w*(?:\.[A-Za-z_]\w*)*"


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
    return_type = ""
    prefix = r"(?:async[^\S\r\n\u2028\u2029]+)?"
    qml = declarations is None
    if qml:
        prefix = ""
        return_type = rf"(?:\s*:\s*{MODULE_URI})?"
        tokens = depth_tokens(code, owner.open_at + 1, owner.close_at, location, FUNCTION_TOKENS)
        declarations = {token.start() for token in tokens if token.group() == "function"}
    signature = re.compile(
        rf"(?:^|[;\n])\s*{prefix}(?P<keyword>function)\s+(?P<name>{re.escape(name)})\s*\([^(){{}}]*\){return_type}\s*$"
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
                if not qml or not (before.endswith(("=", ",")) or CONTINUE_LEFT.search(before)):
                    matches.append((child, at + match.start("name"), at + match.end("name")))
        at = child.close_at + 1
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
                matches[match.start("member")] = match
    return list(matches.values())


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
    openings.update(opening for _, _, _, opening in braced_controls(code, function, location))
    # Follow braced control statements and keep callbacks and object literals
    # outside the function's declaration search.
    pending = [function]
    while pending:
        block = pending.pop()
        yield block
        pending.extend(child for child in block.children if child.open_at in openings)


def matching_if(text, code, block, owner, reference, condition_string=None, assignment_target=None):
    body_start, body_stop = block.open_at + 1, block.close_at
    location = f"{owner}.if-{reference}"
    body = code[body_start:body_stop]
    name = dotted_name(reference)
    if condition_string is None:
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


def statement_starts(scope, tokens, scopes):
    starts = {scope.open_at + 1, *(token.end() for token in tokens if token.group() == ";")}
    starts.update(block.close_at + 1 for block in scopes if block.parent is scope)
    return sorted(starts)


@dataclass(frozen=True)
class Initializer:
    file: str
    component: str | None
    function: str
    member: str
    replacement: str
    declaration: str = "const"
    nested: bool = False


@dataclass(frozen=True)
class Binding:
    file: str
    component: str
    member: str
    replacement: str | None
    object_id: str | None = None


@dataclass(frozen=True)
class AssignmentStatement:
    file: str
    component: str
    member: str
    target: str
    replacement: str | None
    object_id: str | None = None
    array_literal: bool = False


def qml_object(text, code, mutation):
    owner = mutation.component
    candidates = [block for block in blocks(code, strict=True) if block.type == owner]
    if mutation.object_id is not None:
        owner += f"#{mutation.object_id}"
        candidates = [block for block in candidates if OBJECT_ID.findall(block.own_text()) == [mutation.object_id]]
    return unique(candidates, owner), owner


def located_binding(text, code, mutation):
    block, owner = qml_object(text, code, mutation)
    location = f"{owner}.{mutation.member}"
    tokens = list(direct_tokens(code, block))
    head = unique(binding_heads(code, block, tokens, mutation.member), location)
    return head, binding_end(code, block, head.end(), tokens, location), location


def replace_binding(text, mutation):
    code = blank_comments(text, literals=False)
    head, stop, location = located_binding(text, code, mutation)
    return replace_value(text, code, head.end(), stop, mutation.replacement, location)


def located_assignment(text, code, mutation):
    block, owner = qml_object(text, code, mutation)
    method = f"{owner}.{mutation.member}"
    function, _, _ = direct_function(code, block, mutation.member, method)
    location = f"{method}.assignment-{mutation.target}"
    target = dotted_name(mutation.target)
    pattern = re.compile(rf"\s*(?P<target>{target})\s*=(?![=>])")
    tokens = list(direct_tokens(code, function))
    scopes = statement_blocks(code, function, location)
    matches = [
        match for at in statement_starts(function, tokens, scopes)
        if (match := pattern.match(code, at, function.close_at)) is not None
    ]
    if mutation.array_literal:
        # Older account refreshes append the selected brain with a second
        # assignment. Only the array constructor owns the launcher argv.
        arrays = []
        for match in matches:
            opening = re.compile(r"\s*\[").match(code, match.end(), function.close_at)
            if opening is None:
                continue
            stop = statement_value_end(code, match.end(), tokens, location, "assignment")
            closing = delimiter_end(code, opening.end() - 1, stop, location)
            if not code[closing + 1:stop].strip():
                arrays.append((match, stop))
        assignment, stop = unique(arrays, location)
        return assignment, stop, location
    assignment = unique(matches, location)
    stop = statement_value_end(code, assignment.end(), tokens, location, "assignment")
    return assignment, stop, location


def replace_assignment_statement(text, mutation):
    code = blank_comments(text, literals=False)
    assignment, stop, location = located_assignment(text, code, mutation)
    return replace_value(text, code, assignment.end(), stop, mutation.replacement, location)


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
                    matches.append((match, tokens))
    initializer, tokens = unique(matches, location)
    start = initializer.end()
    stop = statement_value_end(code, start, tokens, location, "initializer")
    return replace_value(text, code, start, stop, mutation.replacement, location)


REWRITE = {
    Initializer: replace_initializer,
    Binding: replace_binding,
    AssignmentStatement: replace_assignment_statement,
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


def mutate_file(protected_depth, tree_parts, relative, rewrite, *, optional=False):
    *parents, file_name = Path(relative).parts
    parts = (*tree_parts, *parents)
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

        try:
            original = entry(file_name)
        except FileNotFoundError:
            if optional:
                return False
            raise
        if not stat.S_ISREG(original.st_mode) or original.st_nlink != 1 or not owned(original):
            raise Refused(f"unsafe-path=file-type-owner-or-links name={file_name}")
        descriptor = os.open(file_name, REGULAR, dir_fd=parent)
        with os.fdopen(descriptor, "rb") as reader:
            expected = version(original)

            def verify_source():
                verify_directories()
                if version(entry(file_name)) != expected or version(os.fstat(reader.fileno())) != expected:
                    raise Refused(f"changed=source name={file_name}")

            verify_source()
            source = reader.read()
            result = rewrite(source.decode("utf-8")).encode("utf-8")
            if result == source:
                raise Refused("changed=unchanged-mutation")
            verify_source()
            stage_file = f".smoke-mutation-{uuid4().hex}"
            stage_fd = os.open(stage_file, os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW | os.O_CLOEXEC,
                               0o600, dir_fd=parent)
            staged_identity = identity(os.fstat(stage_fd))
            staged = True
            try:
                with os.fdopen(stage_fd, "wb") as output:
                    output.write(result)
                    output.flush()
                    os.fchmod(output.fileno(), original.st_mode & 0o777)
                    stage_info = os.fstat(output.fileno())
                    verify_source()
                    if version(entry(stage_file)) != version(stage_info) or stage_info.st_nlink != 1:
                        raise Refused("changed=staged-file")
                    os.replace(stage_file, file_name, src_dir_fd=parent, dst_dir_fd=parent)
                    staged = False
                    verify_directories()
                    published = entry(file_name)
                    if identity(published) != identity(stage_info) or published.st_nlink != 1:
                        raise Refused("changed=published-file")
            finally:
                if staged:
                    try:
                        if identity(entry(stage_file)) == staged_identity:
                            os.unlink(stage_file, dir_fd=parent)
                    except FileNotFoundError:
                        pass
    return True

JARVIS_PLUGIN = "shell/plugins/vgs.jarvis/"

JARVIS_LAUNCHERS = {
    "service": Binding(JARVIS_PLUGIN + "Service.qml", "Process", "command", None, "child"),
    "keys": Binding(JARVIS_PLUGIN + "Keys.qml", "Process", "command", None, "probe"),
    "local": Binding(JARVIS_PLUGIN + "LocalRuntime.qml", "Item", "command", None, "root"),
    "tier": Binding(JARVIS_PLUGIN + "LocalTier.qml", "Item", "command", None, "root"),
    "clone": Binding(JARVIS_PLUGIN + "CloneRuntime.qml", "LocalRuntime", "command", None),
    "browser": Binding(JARVIS_PLUGIN + "BrowserRuntime.qml", "LocalRuntime", "command", None),
    "accounts": AssignmentStatement(
        JARVIS_PLUGIN + "Accounts.qml", "Item", "refresh", "probe.command", None, "root", array_literal=True,
    ),
    "models": AssignmentStatement(
        JARVIS_PLUGIN + "Accounts.qml", "Item", "readList", "lister.command", None, "root",
    ),
}

JARVIS_LAYOUTS = {
    "jarvis-world": ("repo",),
    "jarvis-installed-world": ("read-only-prefix", "usr", "share", "vgshell"),
}


def jarvis_tree(checkout, tree, root):
    target = canonical_parts(tree)
    parts = canonical_parts(root)
    if len(parts) < 2:
        raise Refused("unsafe-path=jarvis-fixture-root")
    arena, leaf = parts[:-1], parts[-1]
    if leaf in JARVIS_LAYOUTS:
        world = canonical_parts(os.environ.get("VGSHELL_WORLD_ROOT", ""))
        if (not world or arena[:-1] != (*world, "tmp") or not arena[-1].startswith("vgshell-smoke.")
                or target != (*arena, *JARVIS_LAYOUTS[leaf])):
            raise Refused("unsafe-path=jarvis-smoke-layout")
        protected_depth = len(world)
    elif leaf == "generated scratch's" and arena[-1].startswith("je-") and target == (*arena, "generated-tree"):
        private = os.lstat(Path("/", *arena))
        if not stat.S_ISDIR(private.st_mode) or private.st_uid != os.getuid() or private.st_mode & 0o077:
            raise Refused("unsafe-path=jarvis-generated-arena")
        protected_depth = len(arena)
    else:
        raise Refused("unsafe-path=jarvis-fixture-layout")
    source = canonical_parts(checkout)
    if Path("/", *source) != Path(__file__).resolve().parents[2]:
        raise Refused("unsafe-path=jarvis-checkout")
    if target == source[:len(target)]:
        raise Refused("unsafe-path=jarvis-fixture-overlaps-checkout")
    root_info = os.lstat(root)
    if not stat.S_ISDIR(root_info.st_mode) or not owned(root_info):
        raise Refused("unsafe-path=jarvis-fixture-root")
    return protected_depth, target


def jarvis_commands(checkout, root):
    fixture = Path(root)
    scripts = Path(checkout) / "scripts"
    jarvis = scripts / "fixtures/jarvis"
    status = scripts / "fixtures/jarvis-setup/status.py"
    tree = 'Quickshell.shellDir + "/.."'

    def literal(*arguments):
        return [json.dumps(str(argument)) for argument in arguments]

    launcher = literal(scripts / "lib/jarvis-env.sh", fixture / "standins")
    prefix = literal("env", "JARVIS_TEST_SCRATCH_ROOT=" + root, "bash")
    reader = [*launcher, '"--"']
    accounts = [*literal("node", jarvis / "accounts-world.js"), "program", *literal(fixture / "account-mode"), tree]
    commands = {
        "service": [*literal(fixture / "lease.sh"), *launcher, "root.daemon", tree],
        "keys": [*reader, *literal("node", jarvis / "keys-world.js"), "root.program", *literal(fixture / "key-mode")],
        "local": [*reader, *literal("python3", status, fixture / "local-mode")],
        "tier": [*reader, *literal("python3", status, "--choices", fixture / "local-tiers.json")],
        "clone": [*reader, *literal("python3", status, "--clone", fixture / "clone-status.json")],
        "browser": [*reader, *literal("node", jarvis / "browser-status.js", fixture / "browser-mode")],
        "accounts": [*reader, *accounts, "JSON.stringify(Providers.keyPresence(name => Quickshell.env(name)))"],
        "models": [*reader, *accounts, '"models"', "wanted"],
    }
    return {site: "[" + ", ".join([*prefix, *arguments]) + "]" for site, arguments in commands.items()}


def jarvis_has_models(text):
    code = blank_comments(text, literals=False)
    locator = JARVIS_LAUNCHERS["models"]
    block, owner = qml_object(text, code, locator)
    methods = direct_functions(code, block, locator.member, owner)
    processes = [
        child for child in block.children
        if child.type == "Process" and OBJECT_ID.findall(child.own_text()) == ["lister"]
    ]
    if not methods and not processes:
        return False
    unique(methods, owner + ".readList")
    unique(processes, owner + ".Process#lister")
    return True


def jarvis_apply(commands, site, text):
    mutation = replace(JARVIS_LAUNCHERS[site], replacement=commands[site])
    result = apply_edits((mutation,), text)
    if site == "accounts" and jarvis_has_models(text):
        models = replace(JARVIS_LAUNCHERS["models"], replacement=commands["models"])
        result = apply_edits((models,), result)
    return result


def prepare_jarvis(checkout, tree, root):
    protected_depth, target = jarvis_tree(checkout, tree, root)
    commands = jarvis_commands(checkout, root)
    for site, mutation in JARVIS_LAUNCHERS.items():
        if site == "models":
            continue
        written = mutate_file(protected_depth, target, mutation.file, partial(jarvis_apply, commands, site),
                              optional=site in ("service", "tier", "clone"))
        if site == "service" and not written:
            return


def jarvis_launcher_value(site, text):
    mutation = JARVIS_LAUNCHERS[site]
    code = blank_comments(text, literals=False)
    if isinstance(mutation, Binding):
        head, stop, location = located_binding(text, code, mutation)
    else:
        head, stop, location = located_assignment(text, code, mutation)
    start, stop = value_span(code, head.end(), stop, location)
    return text[start:stop]

JARVIS_STRICT = re.compile(r"""(?:\#![^\r\n]*(?:\r\n|\n))?\s*(?P<quote>['"])use strict(?P=quote)\s*;""")


def gate_daemon_paths(file, gate, seen):
    target = canonical_parts(file)
    gate_parts, seen_parts = canonical_parts(gate), canonical_parts(seen)
    if not gate_parts or not seen_parts or gate_parts[:-1] != seen_parts[:-1]:
        raise Refused("unsafe-path=jarvis-gate-records")
    arena = gate_parts[:-1]
    producer = (gate_parts[-1], seen_parts[-1])
    world_name = os.environ.get("VGSHELL_WORLD_ROOT")
    if world_name:
        world = canonical_parts(world_name)
        if not world or not arena or arena[:-1] != (*world, "tmp") or not arena[-1].startswith("vgshell-smoke."):
            raise Refused("unsafe-path=jarvis-gate-smoke-layout")
        if len(target) <= len(arena) or target[:len(arena)] != arena:
            raise Refused("unsafe-path=jarvis-gate-target")
        product, *file_parts = target[len(arena):]
        if tuple(file_parts) != (*Path(JARVIS_PLUGIN).parts, "backend", "jarvisd.js"):
            raise Refused("unsafe-path=jarvis-gate-target")
        if product == "repo":
            scene = re.fullmatch(r"(jarvis-console-(?:dark|light|rounded|catalog-[a-z0-9][a-z0-9-]*)-startup)-gate",
                                 producer[0])
            if scene is None or producer[1] != scene.group(1) + "-seen":
                raise Refused("unsafe-path=jarvis-gate-scene-records")
        elif not (product.startswith("tree-jarvis-keys-")
                  and producer == ("jarvis-key-startup-gate", "jarvis-key-startup-seen")):
            raise Refused("unsafe-path=jarvis-gate-key-records")
        protected_depth = len(world)
    else:
        home = canonical_parts(os.environ.get("HOME", ""))
        if len(home) < 2 or home[-1] != "home" or not home[-2].startswith("jv-"):
            raise Refused("unsafe-path=jarvis-gate-suite-home")
        world = home[:-1]
        if (len(arena) != len(world) + 3 or arena[:len(world)] != world
                or arena[-3] != "daemon-copies" or arena[-1] != "backend"
                or target != (*arena, "jarvisd.js")
                or producer not in (("mapped-output", "mapped-seen.jsonl"), ("hello-gate", "hello-seen"))):
            raise Refused("unsafe-path=jarvis-gate-suite-layout")
        protected_depth = len(world)
    for record in (gate, seen):
        try:
            entry = os.lstat(record)
        except FileNotFoundError:
            continue
        if not stat.S_ISREG(entry.st_mode) or entry.st_nlink != 1 or not owned(entry):
            raise Refused("unsafe-path=jarvis-gate-record-owner-or-type")
    return protected_depth, target


def gate_daemon_text(gate, seen, text):
    code = blank_comments(text, literals=False)
    directive = JARVIS_STRICT.match(blank_comments(text))
    if directive is None:
        raise Refused("locator=JavaScript.directive-use-strict matches=0")
    top = [block for block in blocks(code, strict=True) if block.parent.parent is None]
    openings = {match.end() - 1 for match in ELSE_BLOCK.finditer(code)}
    location = "JavaScript.entry-else.write"
    writers = [
        writer
        for scope in top if scope.open_at in openings
        for writer in direct_functions(
            code, scope, "write", location, javascript_declarations(code, scope.open_at + 1, scope.close_at, location),
        )
    ]
    writer, _, _ = unique(writers, location)
    guard, start, stop, location = matching_if(text, code, writer, location, "process.stdout.write")
    result = replace_located_if_body(text, code, writer, guard, start, stop, location, "fixtureWrite(wire);", True)
    fixture = r"""
const fixtureFs = require("node:fs");
const fixtureGate = GATE_PATH;
const fixtureSeen = SEEN_PATH;
const fixturePending = [];
const fixtureTimer = setInterval(() => {
    if (!fixtureFs.existsSync(fixtureGate)) return;
    while (fixturePending.length) process.stdout.write(fixturePending.shift() + "\n");
}, 10); // Wait for the row's explicit gate, not a startup delay.
process.stdin.once("end", () => clearInterval(fixtureTimer));
function fixtureWrite(wire) {
    fixtureFs.appendFileSync(fixtureSeen, wire + "\n");
    fixturePending.push(wire);
}
"""
    # Interpolate only the two fixed source tokens, once, with path literals.
    paths = {"GATE_PATH": gate, "SEEN_PATH": seen}
    fixture = re.sub(r"\b(?:GATE_PATH|SEEN_PATH)\b", lambda token: json.dumps(paths[token.group()]), fixture)
    return result[:directive.end()] + fixture + result[directive.end():]


def prepare_jarvis_gate(file, gate, seen):
    protected_depth, target = gate_daemon_paths(file, gate, seen)
    mutate_file(protected_depth, target[:-1], target[-1], partial(gate_daemon_text, gate, seen))

MUTATIONS = {
    "jarvis-session-twice": Initializer(
        "shell/plugins/vgs.jarvis/backend/session-control.js", None, "main.launch", "started",
        "await run(at, words).then(async first => { await run(at, words); return first; })",
    ),
}


def mutate(world, sandbox, name):
    world_parts = canonical_parts(world)
    sandbox_parts = canonical_parts(sandbox)
    if not world_parts or sandbox_parts[:-1] != (*world_parts, "tmp") or not sandbox_parts[-1].startswith("vgshell-smoke."):
        raise Refused("unsafe-path=sandbox-outside-world-tmp")
    registered = MUTATIONS[name]
    edits = registered if isinstance(registered, tuple) else (registered,)
    files = {}
    for edit in edits:
        files.setdefault(edit.file, []).append(edit)
    for relative, file_edits in files.items():
        mutate_file(len(world_parts), (*sandbox_parts, f"tree-{name}"), relative, partial(apply_edits, file_edits))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    jarvis = parser.add_mutually_exclusive_group()
    jarvis.add_argument("--jarvis-launchers", nargs=3, metavar=("CHECKOUT", "TREE", "FIXTURE_ROOT"))
    jarvis.add_argument("--jarvis-launcher-value", choices=JARVIS_LAUNCHERS, metavar="SITE")
    jarvis.add_argument("--jarvis-gate-daemon", nargs=3, metavar=("FILE", "GATE", "SEEN"))
    parser.add_argument("name", nargs="?", choices=MUTATIONS)
    parser.add_argument("sandbox", nargs="?")
    args = parser.parse_args()
    fixture = any(value is not None for value in
                  (args.jarvis_launchers, args.jarvis_launcher_value, args.jarvis_gate_daemon))
    if fixture and (args.name is not None or args.sandbox is not None):
        parser.error("Jarvis fixture mode takes no mutation name or sandbox")
    if not fixture and (args.name is None or args.sandbox is None):
        parser.error("mutation name and sandbox are required")
    try:
        if args.jarvis_launchers is not None:
            prepare_jarvis(*args.jarvis_launchers)
        elif args.jarvis_launcher_value is not None:
            source = sys.stdin.buffer.read().decode("utf-8")
            print(jarvis_launcher_value(args.jarvis_launcher_value, source))
        elif args.jarvis_gate_daemon is not None:
            prepare_jarvis_gate(*args.jarvis_gate_daemon)
        else:
            mutate(os.environ.get("VGSHELL_WORLD_ROOT", ""), args.sandbox, args.name)
    except (OSError, ValueError) as error:
        name = "jarvis-gate-daemon" if args.jarvis_gate_daemon is not None else "jarvis-launchers" if fixture else args.name
        print(f"smoke-mutation: refused name={name} {error}", file=sys.stderr)
        return 2
    return 0


if __name__ == "__main__":
    sys.exit(main())
