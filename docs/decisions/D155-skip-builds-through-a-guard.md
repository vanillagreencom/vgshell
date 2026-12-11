# D155: A Skip builds the rest through the review's build guard

[← Decision Index](INDEX.md)

**Date**: 2026-12-10

**Status**: Active

**Research**: [VGS-2899](https://linear.app/vanillagreen/issue/VGS-2899)

**Supersedes**: [D133](D133-paru-file-manager-review.md)'s named skip, which repeated paru's two review questions once

**Decision**: A Skip at the AUR review never reruns paru. The review records the skipped bases, their dependents and the pending bases only skipped packages need, and lets paru go on. Paru runs makepkg through VGS's build guard, given as `--makepkg` with `--nofailfast` beside the file-manager review. The guard builds only a base/tree pair the run's review accepted, in a clone paru handed the review, and refuses every other call, so paru builds and installs the rest in the same call. A base paru builds outside the review's view, such as a PKGBUILD repository's, is outside the review: the guard refuses it and the step ends saying so. Paru's failure counts as the skip only on positive evidence: the guard refused only skipped bases, every call it let through passed, and the local package database holds each accepted base's packages at the versions its makepkg listed. Under paru's Chroot setting, or when VGS cannot read it, a Skip ends the AUR step and builds nothing, and VGS leaves the setting as it is.

**Why**: Paru's only switch for its own questions, `--noconfirm`, also turns off the file-manager review, so a rerun asks Proceed to review and Accept changes again. Without FailFast, paru 2.2.0 goes on past a failed base and installs the rest, so `--nofailfast` lets a refused base cost only that base. Paru also exits 1 for failures the guard never sees, such as a failed install, so only the installed versions show that the rest reached the system; the versions come from makepkg's package list, since a devel base's pkgver() changes the version its .SRCINFO names. Under Chroot, makechrootpkg downloads a base's sources and runs its pkgver() and prepare() before paru first calls makepkg for it, so a guard there comes too late for a skipped base.

**Rejected**: Rerunning paru with the skipped names ignored. It asks each paru question twice, and a changed tree in the rerun needs a second review.

**Revisit when**: Paru lets a file manager drop bases from its build, gains a confirmation switch that keeps the file-manager review, or calls makepkg in the clone before any chroot build step.
