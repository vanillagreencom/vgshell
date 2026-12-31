# D133: The AUR review runs as paru's file-manager review

[← Decision Index](INDEX.md)

**Date**: 2026-11-13

**Status**: Active (named skip → [D155](D155-skip-builds-through-a-guard.md))

**Research**: [VGS-2482](https://linear.app/vanillagreen/issue/VGS-2482/package-review-the-aur-review-runs-inside-parus-own-review-step), [VGS-2472 approved design](https://linear.app/vanillagreen/issue/VGS-2472), [approval through Jarvis under the owner's delegated authority](https://linear.app/vanillagreen/issue/VGS-2482#comment-d72a05e4-4179-44d9-89ba-da9dc65a50c6)

**Decision**: Attended paru installs and updates use its file-manager review step for the agent review. The agent reads a private copy of the tracked recipe files and the comparison with paru's last accepted commit in the same clone. Paru builds the clones it supplied to that step. Yay keeps its own review menus.

[VGS-2625](https://linear.app/vanillagreen/issue/VGS-2625) reviews and builds the AUR and VGS updates of Auto update outside that step, because nobody is there to answer paru. The same agent judges a new clone of each recipe, compared with the commit paru last accepted. makepkg builds a recipe with no concern and installs nothing. One press then lets paru download the recipe again and install the built files through a guard, only for the reviewed Git tree. That press passes `--skipreview --noconfirm`, so paru's accepted commit does not move and an accepted concern can return with the next recipe. [D034](D034-one-package-manager-table.md) owns the right Auto update holds.

**Why**: A review before paru fetched its recipes could approve different files from those it built. Later comparisons stopped updates when mirrors or AUR metadata changed, yet version comparisons missed recipe changes without a version increase. Paru owns the reviewed clones and the build order. The private copy keeps agent writes away from those clones and from the run's verdict store. [D155](D155-skip-builds-through-a-guard.md) owns the attended Skip.

**Rejected**: Gathering a separate recipe copy and admitting later package steps with a receipt. That adds a second content judge without proving that paru builds the reviewed commit.

**Revisit when**: Paru changes its file-manager contract so it no longer builds the reviewed clones, or another supported helper provides an equivalent review step.
