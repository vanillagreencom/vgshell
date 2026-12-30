# D034: One package-manager table in the core, and the shell never elevates for a package

[← Decision Index](INDEX.md)

**Date**: 2026-09-28
**Status**: Active
**Research**: [VGS-516](https://linear.app/vanillagreen/issue/VGS-516), the platform roadmap attached to [VGS-511](https://linear.app/vanillagreen/issue/VGS-511) § 2

**Decision**: `shell/Core/PackageManagers.js` is the one package-manager table, read by every package flow and every manifest judge. A package change runs in a terminal the user watches. [VGS-2625](https://linear.app/vanillagreen/issue/VGS-2625) admits one exception. The saved Auto update choice lets a detached presenter run the table's full pacman upgrade and reviewed paru upgrade with closed input and an existing sudo grant. Only these plans name sudo and use noninteractive flags. After the package step, the presenter runs the table's mise upgrade as the user with closed input and no administrator rights, even if the package step failed. The shell itself never elevates.

**Why**: A shell process that elevated would hold root with no one watching, and separate per-flow lists disagree on argv. `scripts/test-vgshell-pkg-table.js` holds the table.

**Rejected**: PackageKit. It is absent on Arch by default and has no AUR, Flatpak or mise.

**Revisit when**: A supported manager cannot be expressed as argv steps, or another package change needs a detached operation.
