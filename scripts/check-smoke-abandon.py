#!/usr/bin/env python3
# loads: scripts/smoke/rows/*.sh -- the check reads every row file it lists
"""Find source sites where an abandoned smoke row may leave shared state.

Read explicit > or >> redirects, cp/mv/ln destinations, mkdir operands
and sentinel_stand_over targets under $shim or $repo/shell. A write in
either tree can change the fixture or product bytes the next row observes.
A copy, move or link uses the positional destination with no options,
short flags or --. Remove commands and source-side moves are outside this
inventory.

Report a cp destination whose basename contains a -before segment when
the row also copies or moves it back to the original source, directly or
via a file moved onto the original. These relations require the same
spelling of each operand. Indirect restores stay in manual review.

An earlier nonempty smoke_row_abandon=(...) in the same lexical function
scope is source evidence of a registration site. An intervening =()
clears that evidence. A registration in a different scope of the same
file, or in a file whose function scopes the scanner cannot partition,
leaves the site unproved. Review holds conditions, call order, computed
paths, embedded code, and what the callback restores. The inventory can
include normal teardown writes.

Usage: check-smoke-abandon.py [--report] [DIR]
DIR defaults to scripts/smoke/rows. Findings name the kind, file position and
registration state. Unproved sites include the source reason for review.
Exit 1 on missing, later or cleared registration. The default also exits 1
on unproved registration. With --report, unproved sites still print and
do not affect the exit status. Exit 2 in either mode on unreadable input,
including a directory with no rows.
"""
import argparse
from pathlib import Path
import re
import sys

from shell_source import Scan, head

ROWS = Path(__file__).resolve().parent / "smoke/rows"
CALLBACK = "smoke_row_abandon"
SNAPSHOT = re.compile(r"-before(?:[.-]|$)")
REDIRECT = re.compile(r"(?<![\\<>])(?P<op>>>?|<<<|<>|<)[ \t]*$")
SHORT_OPTIONS = re.compile(r"-[A-Za-z]+")
DIRECT_PATH = re.compile(r'\$(?:(shim|repo)|\{(shim|repo)(?::\?)?\})(/.*)?\Z')
FINDINGS = {"missing", "later", "cleared"}


def explicit_tree(word):
    # The observed forms leave the path bare, quote it whole, or quote the
    # variable prefix. A single-quoted or escaped dollar is literal data.
    if word.startswith('"'):
        prefix, _, suffix = word[1:].partition('"')
        if suffix and (not suffix.startswith("/") or "/" in prefix):
            return None
        word = prefix + suffix
    if any(ch in word for ch in ('"', "'", "\\")):
        return None
    path = DIRECT_PATH.fullmatch(word)
    if path is None:
        return None
    bare, braced, suffix = path.groups()
    if suffix and ".." in suffix.split("/"):
        return None
    if (bare or braced) == "shim":
        return "shim-write"
    if suffix == "/shell" or (suffix and suffix.startswith("/shell/")):
        return "source-write"
    return None


def command_words(source, words):
    """Separate this scanner command's simple redirections from its words."""
    args, outputs = [], []
    previous = None
    for word in words:
        start = word[3]
        gap_start = previous[4] if previous else source.rfind("\n", 0, start) + 1
        gap = source[gap_start:start].replace("\\\n", "")
        operator = REDIRECT.search(gap)
        if operator:
            if previous and args and args[-1] == previous and previous[2].isdigit() and operator.start() == 0:
                args.pop()  # An attached I/O number belongs to the redirect.
            if operator["op"] in (">", ">>"):
                outputs.append(word)
        else:
            args.append(word)
        previous = word
    if args and args[-1] == previous and previous[2].isdigit() and source.startswith((">&", "<&"), previous[4]):
        # The scanner ends the command at & even in a descriptor transfer.
        args.pop()
    return args, outputs


def operands(words):
    """Read plain operands in the observed short-option and -- forms."""
    args = []
    options = True
    for word in words:
        literal = word[1]
        if options and literal == "--":
            options = False
        elif options and literal and literal.startswith("-"):
            # -t changes the destination to an option's argument.
            if not SHORT_OPTIONS.fullmatch(literal) or "t" in literal:
                return []
        else:
            args.append(word)
    return args


def sites(source, scan):
    snapshots, transfers, moves = [], {}, set()
    for words in scan.commands:
        if words[head(words)][1] == "[[":
            continue  # Comparison operators are not redirects.
        args, outputs = command_words(source, words)
        for word in outputs:
            kind = explicit_tree(word[2])
            if kind:
                yield word[3], kind
        if not args:
            continue
        at = head(args)
        name = args[at][1]
        if name not in ("cp", "mv", "ln", "mkdir", "sentinel_stand_over"):
            continue
        targets = operands(args[at + 1:])
        if name in ("cp", "mv", "ln"):
            if len(targets) < 2:
                continue
            if len(targets) == 2 and name in ("cp", "mv"):
                origin, saved = targets[0][2], targets[1][2]
                transfers.setdefault(origin, set()).add(saved)
                if name == "mv":
                    moves.add((origin, saved))
                elif SNAPSHOT.search(saved.strip("'\"").rsplit("/", 1)[-1]):
                    snapshots.append((targets[1][3], origin, saved))
            targets = targets[-1:]
        for word in targets:
            kind = explicit_tree(word[2])
            if kind:
                yield word[3], kind
    for offset, original, snapshot in snapshots:
        returned = transfers.get(snapshot, ())
        if original in returned or any((stage, original) in moves for stage in returned):
            yield offset, "before-snapshot"


def scope_at(scan, offset):
    return max((start for _, start, end in scan.spans if start <= offset < end), default=None)


def registration(scan, registrations, offset):
    if not any(present for events in registrations.values() for _, present in events):
        return "missing", None
    if scan.partition_broken:
        return "unproved", "review-function-partition"
    scope = scope_at(scan, offset)
    local = registrations.get(scope, [])
    earlier = [present for start, present in local if start < offset]
    if earlier:
        return ("earlier" if earlier[-1] else "cleared"), None
    if any(present for _, present in local):
        # A row registration may already be active when its helper runs.
        if scope is not None and any(present for _, present in registrations.get(None, [])):
            return "unproved", "review-cross-scope"
        return "later", None
    return "unproved", "review-cross-scope"


def inventory(directory):
    paths = sorted(path for path in directory.iterdir() if path.suffix == ".sh")
    if not paths:
        raise ValueError(f"{directory}: no row found")
    for path in paths:
        try:
            source = path.read_text(encoding="utf-8")
        except (OSError, UnicodeDecodeError) as exc:
            raise ValueError(f"{path}: {exc}") from exc
        scan = Scan(source)
        if scan.broken:
            raise ValueError(f"{path}: incomplete Bash scan")
        registrations = {}
        for name, offset, words in sorted(scan.arrays, key=lambda entry: entry[1]):
            if name == CALLBACK:
                present = bool(words and words[0][2] not in ("''", '""'))
                registrations.setdefault(scope_at(scan, offset), []).append((offset, present))
        for offset, kind in sorted(set(sites(source, scan))):
            line = source.count("\n", 0, offset) + 1
            column = offset - source.rfind("\n", 0, offset)
            state, disposition = registration(scan, registrations, offset)
            yield kind, path, line, column, state, disposition


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--report", action="store_true")
    parser.add_argument("directory", nargs="?", type=Path, default=ROWS)
    args = parser.parse_args()
    try:
        candidates = list(inventory(args.directory))
    except (OSError, ValueError) as exc:
        print(f"check-smoke-abandon: unreadable: {exc}", file=sys.stderr)
        return 2
    findings = sum(state in FINDINGS for *_, state, _ in candidates)
    unproved = sum(state == "unproved" for *_, state, _ in candidates)
    for kind, path, line, column, state, disposition in candidates:
        if state == "earlier":
            continue
        detail = f" disposition={disposition}" if disposition else ""
        print(f"smoke-abandon-{kind} {path}:{line}:{column} registration={state}{detail}")
    print(f"check-smoke-abandon: candidates={len(candidates)} findings={findings} unproved={unproved}")
    return int(bool(findings or (unproved and not args.report)))


if __name__ == "__main__":
    sys.exit(main())
