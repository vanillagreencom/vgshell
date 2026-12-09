# D152: Stay awake is a switch

[← Decision Index](INDEX.md)

**Date**: 2026-12-09

**Status**: Active

**Research**: [VGS-2871](https://linear.app/vanillagreen/issue/VGS-2871)

**Refines**: [D136](D136-stay-awake-source-scope.md), replacing timed holds and absolute ends only.

**Decision**: Power saves one on/off choice for Stay awake and takes a core hold without a timer. The flyout and Settings use the same switch. The core still scopes display and lock stages as D136 prescribes. The migration preserves an explicitly indefinite hold, but a timed hold migrates off.

**Why**: The owner wants one switch, not a duration picker and separately labelled actions. A request for a limited hold does not authorize an indefinite one.

**Rejected**: Keeping a hidden deadline would let the switch turn off unexpectedly. Converting every active hold to on would extend a previously bounded sleep inhibit.

**Revisit when**: An approved use case needs a separate timed inhibit.
