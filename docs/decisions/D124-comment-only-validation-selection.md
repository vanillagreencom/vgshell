# D124: Identify ordinary comment changes in QML and JavaScript

[← Decision Index](INDEX.md)

**Date**: 2026-11-05

**Status**: Active (per-item check selection → D156)

**Research**: [VGS-2334](https://linear.app/vanillagreen/issue/VGS-2334/validation-a-comment-only-qml-or-js-diff-gets-text-only-selection-and)

**Refines**: [D100](D100-validation-selects-by-inputs.md), establishing how to identify ordinary comments in QML and JavaScript under `shell/`.

**Decision**: Recognize a change to an existing regular QML or JavaScript file under `shell/` as ordinary comments when `scripts/qml_source.py` `blank_comments` proves its code stays identical. Comment whitespace may change. Code, literal contents and code whitespace stay identical. The comparison preserves block-comment line terminators that can change behavior and treats Quickshell `//@ pragma` directives as code. Changes to `// keyboard-path:`, `// pointer-cursor-exempt:`, `// focus-indicator:` or `// loads:` directives take input-based selection. Path or mode changes, unreadable source and test fixtures outside `shell/` also take input-based selection. [D156](D156-styling-and-text-changes-skip-the-nested-run.md) owns per-item check selection for proven source comment changes.

**Why**: Ordinary comments leave product code unchanged. Static checks can read directives. Offline suites can read source bytes as fixture data, and the canonical library loader reads headers before evaluation. Keeping their ordinary input reach preserves checks on the comments they can observe.

**Rejected**: Extension-only text selection runs product checks for ordinary comment edits. Skipping checks for comment-only source changes misses directive and source-byte readers.

**Revisit when**: A skipped row depends on source comments, the shared comment reader misclassifies a supported QML or JavaScript construct, or a comment-only change causes a product regression that these checks miss.
