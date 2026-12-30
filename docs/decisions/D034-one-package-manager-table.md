# D034: One package-manager table in the core, and the shell never elevates for a package

[← Decision Index](INDEX.md)

**Date**: 2026-09-28
**Status**: Active
**Research**: [VGS-516](https://linear.app/vanillagreen/issue/VGS-516), the platform roadmap attached to [VGS-511](https://linear.app/vanillagreen/issue/VGS-511) § 2

**Decision**: `shell/Core/PackageManagers.js` is the one package-manager table, read by every package flow and every manifest judge. A package change runs in a terminal the user watches. [VGS-2625](https://linear.app/vanillagreen/issue/VGS-2625) admits one exception on Arch. Auto update lets a detached presenter run the table's full pacman upgrade once a day under a separate per-UID sudoers rule for that command alone. Only this plan names sudo and passes `--noconfirm`. The presenter runs the table's mise upgrade as the user even if pacman fails. Both steps close input. Update all handles AUR packages and VGS in the terminal. The shell itself never elevates.

**Why**: A shell process that elevated would hold root with no one watching, and separate per-flow lists disagree on argv. The grant survives reboot so expiry cannot silently stop system updates. Any program running as that user outside confinement can invoke the upgrade while the grant exists. Only VGS applies its schedule, power check, locks and inhibitor. `scripts/test-vgshell-pkg-table.js` holds the table.

**Rejected**: PackageKit. It is absent on Arch by default and has no AUR, Flatpak or mise. A daily paru upgrade would require authority to install locally built packages beyond the fixed pacman command. Paru's `--noconfirm` also suppresses the file-manager review in [D133](D133-paru-file-manager-review.md).

**Revisit when**: A supported manager cannot be expressed as argv steps, or another package change needs a detached operation.
