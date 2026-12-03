# D124: Comment-only source changes select text checks

[← Decision Index](INDEX.md)

**Date**: 2026-11-05

**Status**: Active

**Research**: [VGS-2334](https://linear.app/vanillagreen/issue/VGS-2334/validation-a-comment-only-qml-or-js-diff-gets-text-only-selection-and)

**Refines**: [D100](D100-validation-selects-by-inputs.md), extending its text-only selection to proven comment-only QML and JavaScript changes under `shell/`. All other selection rules remain active.

**Decision**: A readable diff containing only text files and existing QML or JavaScript files under `shell/` whose code stays identical after `scripts/qml_source.py` `blank_comments` removes ordinary comments selects text checks plus the keyboard and pointer-cursor checks. Comment whitespace may change. Code, literal contents and code whitespace stay identical. The comparison preserves block-comment line terminators that can change behavior and treats Quickshell `//@ pragma` directives as code. Changes to `// keyboard-path:`, `// pointer-cursor-exempt:`, `// focus-indicator:` or `// loads:` directives take input-based selection. Added, removed, renamed or unreadable source files, fixture QML and self-reading JavaScript tests also take input-based selection. Explicit QML runs use input-based selection for source changes. Full and release runs keep every check.

Source comments also select reached offline `cli` and `logic` rows and reached offline consumers of `bin/lib/qml-library.js` identified by the existing input index. Ordinary restack, fallback and pass reuse rules apply to those offline rows. If the reader cannot establish table reach, retain the ordinary fallback within the offline table. Diffs limited to Markdown or other text keep D100 selection.

**Why**: Ordinary comments leave product code unchanged. Static checks can read directives. Offline suites can read source bytes as fixture data, and the canonical library loader reads headers before evaluation. Keeping their ordinary input reach preserves checks on the comments they can observe.

**Rejected**: Extension-only text selection runs product checks for ordinary comment edits. Skipping checks for comment-only source changes misses directive and source-byte readers.

**Revisit when**: A skipped row depends on source comments, the shared comment reader misclassifies a supported QML or JavaScript construct, or a comment-only change causes a product regression that these checks miss.
