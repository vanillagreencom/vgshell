# D034: One package-manager table in the core, and the shell never elevates for a package

[← Decision Index](INDEX.md)

**Date**: 2026-09-28
**Status**: Active
**Research**: [VGS-516](https://linear.app/vanillagreen/issue/VGS-516), the platform roadmap attached to [VGS-511](https://linear.app/vanillagreen/issue/VGS-511) § 2

**Decision**: `shell/Core/PackageManagers.js` is the one package-manager table, read by every package flow and every manifest judge. A package change runs in a terminal the user watches. [VGS-2625](https://linear.app/vanillagreen/issue/VGS-2625) admits one exception on Arch. Auto update lets a detached presenter run the table's full pacman upgrade once a day under a separate per-UID sudoers rule for that command alone. Only this plan names sudo. The presenter runs the table's mise upgrade as the user even if pacman fails. It then builds the AUR and VGS updates as the user and installs none of them. A press in a terminal installs them with the permission of that moment and never through this rule ([D133](D133-paru-file-manager-review.md)). A switch for each of the four sources stops its step. The unattended steps close input. The shell itself never elevates.

**Why**: A shell process that elevated would hold root with no one watching, and separate per-flow lists disagree on argv. The grant survives reboot so expiry cannot silently stop system updates. Any program running as that user outside confinement can invoke the upgrade while the grant exists. Only VGS applies its schedule, power check, locks and inhibitor. `scripts/test-vgshell-pkg-table.js` holds the table.

**Rejected**: PackageKit. It is absent on Arch by default and has no AUR, Flatpak or mise. A daily paru upgrade that also installs. It would need a standing right to install files the account built, which is full administrator right. A computer with nobody at the desk therefore gets no AUR or VGS install.

**Revisit when**: A supported manager cannot be expressed as argv steps, or another package change needs a detached operation.
