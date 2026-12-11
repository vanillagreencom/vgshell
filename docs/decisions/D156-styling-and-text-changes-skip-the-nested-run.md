# D156: Styling and text changes skip the nested run

[← Decision Index](INDEX.md)

**Date**: 2026-12-11

**Status**: Active

**Research**: [VGS-2900](https://linear.app/vanillagreen/issue/VGS-2900)

**Supersedes**: [D100](D100-validation-selects-by-inputs.md)'s text-file selection and its requirement to run reached nested rows on the per-item diff. The matching rule in [Validation § Selection](../architecture/validation.md#selection) now uses this decision for eligible items. This decision also replaces the per-item check selection for source comments in [D124](D124-comment-only-validation-selection.md).

**Decision**: A per-item diff can qualify by changing the whole value of a recognized Qt Quick visual property in existing QML under `shell/Ui/` or `shell/plugins/`. The value qualifies when it is one literal on both sides, or one `Theme.<group>.<token>` path replaced by another token of the same group. `scripts/check-design-tokens.py` lists the tokens. A diff can also qualify by changing the shipped screensaver logo text, or ordinary comments in existing QML or JavaScript under `shell/` as defined by [D124](D124-comment-only-validation-selection.md). Recognized documentation paths may accompany those changes and use text checks alone in a documentation-only diff. `scripts/validate` owns the accepted paths, types and properties. The complete diff determines eligibility. Any unclassified path or hunk keeps ordinary input selection. A qualifying styling or text diff selects offline checks and the QML unit tests. Capture dark and light before and after pictures for each changed view following [Screenshot baselines](../architecture/validation.md#screenshot-baselines). Explicit full runs select all rows in their requested area. The main batch runs the nested rows skipped by eligible items.

**Why**: Shared look components reach most nested groups, so a visual edit can occupy a Home slot for hours. Pictures check the changed view, the offline and QML unit checks give per-item feedback, and the main batch checks the remaining nested assertions after landing.

**Rejected**: Run reached nested groups for every styling or text edit. That spends a nested slot before landing even when the pictures and fast checks cover the edit.

**Revisit when**: The classifier admits a behavior change, a nested assertion finds a regression that should have held an item, or the main batch stops covering the skipped rows.
