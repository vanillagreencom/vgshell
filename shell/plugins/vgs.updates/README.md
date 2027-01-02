# Updates

Updates checks your system, VGS, plugins, themes and developer tools for updates, and installs them. Its bar icon shows how many wait.

![The Updates window with its System row open](../../../docs/images/plugins/vgs.updates-window.webp)

## Features

- Checks system packages, AUR packages, verified packages such as gliff, Flatpak apps, mise tools, VGS itself, installed plugins and installed themes.
- A bar icon with the update count, and a warning when a check fails.
- A window on `SUPER+U` or a click on the icon, with one row per source. Update installs one source, and Update all installs all of them.
- Open last log shows the log of the last update run.
- A system snapshot before updates when Snapper or Timeshift is installed and set up.
- An optional AI review of Arch system and AUR packages before installation. A flagged package lets you skip it or install it anyway.

## Setup

Open Plugins > Updates to change the time between checks, icon visibility and update options. System snapshot can turn snapshots off. With Update plugins without asking, new versions of plugins and themes install without a question.

The gear at the top of the Updates window opens System Settings > General > Packages, where you choose how AI reviews packages.

On CachyOS, Restart messages sets whether CachyOS shows its own restart message after package updates, including updates through VGS. With either choice, VGS asks for a restart only when that run changed a package that needs it.
