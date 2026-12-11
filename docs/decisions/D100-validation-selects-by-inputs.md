# D100: A change runs the checks its files reach

[← Decision Index](INDEX.md)

**Date**: 2026-10-03

**Status**: Active (smoke row inputs → D143; rerun of a passed reached row → D117; per-item styling and text selection → D156)

**Research**: [VGS-786](https://linear.app/vanillagreen/issue/VGS-786)

**Decision**: Every change that adds a surface, a service, a plugin or a check adds its validation row in the same change, and the nested sandbox is the only place a shell starts. [D156](D156-styling-and-text-changes-skip-the-nested-run.md) defines the per-item exceptions for recognized documentation paths and proven styling, on-screen text and ordinary comments. A diff outside those classes keeps input-based selection. An explicit full or release run keeps every check. Every row declares its inputs in its own file, and other diff-scoped runs execute only the rows a change reaches, with the core rows always on and an undeclarable row always run when the nested smoke is selected. A shared harness input is traced by the changed function and its callers; a top-level or unreadable hunk selects every row. A restack compares against the last validated commit and intersects incoming reach with the branch's selected inputs, including unchanged dependencies. A lane validates its final diff once with the rows its change names; a batch run of main covers the rest and gates nothing. On the fleet host, an hourly VGS automation starts `scripts/main-run.sh unit qml` whenever `scripts/main-run.sh --due unit qml` says a batch is due.

**Why**: A 29-minute smoke on almost every change made each fix round cost a full run, while an audit of the 943 checks found 7 to delete and 9 to merge, saving 23 s of the 5,162 s the three measured runs took on host cachy on 2026-10-03. The time is in checks that guard real failures, so only selection can cut it. A missing declaration that ran nothing would lose coverage silently, so it runs the row instead. `scripts/test-validate.sh` holds the selection.

**Rejected**: Deleting or merging checks to shorten the run, and validation per release, which finds a regression long after the change.

**Revisit when**: CI gains a Wayland-capable runner, a check needs host state the sandbox cannot reproduce, or a regression lands that an unselected row would have caught.
