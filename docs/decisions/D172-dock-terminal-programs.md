# D172: Dock identity for terminal programs

[← Decision Index](INDEX.md)

**Date**: 2027-01-01

**Status**: Active

**Research**: [VGS-3002](https://linear.app/vanillagreen/issue/VGS-3002/dock-a-plugin-with-the-kept-apps-the-running-apps-and-the-windows-put)

**Decision**: While the dock is enabled, the compositor's executable reader batches new terminal windows for one read about a second after they open. It also reads the terminal windows present at startup. A window takes a desktop entry's dock identity when exactly one of its direct children matches exactly one terminal desktop entry by executable. The result lasts until the window closes.

**Why**: In the nested trace, btop appeared as a direct child at the opening announcement in Alacritty, by the 100 ms sample in Ghostty and by the 500 ms sample in kitty, alongside two helpers. Each window had its own terminal process. When btop started inside a shell, the shell was the direct child.

**Rejected**: A custom class breaks exact Hyprland rules for the terminal. Ghostty's forced title suppresses title updates from the program.

**Revisit when**: A terminal uses one process for several windows.
