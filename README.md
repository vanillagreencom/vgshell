# VG Shell (VGS)

A desktop shell for Hyprland, built on Quickshell. It draws the bar, panels and windows on each screen, and every part of it is a plugin you can turn on or off.

![A tour of VGS: the AI Usage panel with notifications and settings, the theme browser, Capture and the launcher](docs/images/vgs-tour.gif)

## Features

- A Plugins window on SUPER+PERIOD holds every plugin's settings, shortcuts and on/off switch.
- System Settings on SUPER+COMMA holds Sound, Displays, Bluetooth, Network, Tailscale, VPN, Mouse and Keyboard.
- Themes change the colours, wallpaper and window borders in one click.
- [Appearance > Glass](shell/plugins/vgs.glass/README.md) lets you choose the glass style and where it appears.
- The Updates window installs system, VGS, plugin and theme updates. An AI agent can review third-party packages before installation.
- Plugins do not depend on each other: turn one off and the others keep running.

## Install

VGS installs on Arch Linux, Fedora 44, Debian 14 (forky) and NixOS.

Debian 14 and NixOS need Hyprland 0.57.0 with Lua configuration. The installer refuses an older Hyprland.

Arch Linux:

<details>
<summary>Show command</summary>

```bash
paru -S vgshell-git
```

</details>

Fedora 44:

<details>
<summary>Show command</summary>

```bash
sudo dnf copr enable vanillagreen/vgshell
sudo dnf install vgshell
```

</details>

Debian 14 (forky), or a copy in your home directory on Arch Linux or Fedora 44:

<details>
<summary>Show command</summary>

On Arch, the curl install and checkout need an installed AUR helper: paru or yay.

```bash
curl -fsSL https://raw.githubusercontent.com/vanillagreencom/vgshell/main/install.sh | bash -s -- --git
```

</details>

NixOS:

<details>
<summary>Show command</summary>

```bash
nix run github:vanillagreencom/vgshell -- start
```

</details>

From a checkout:

<details>
<summary>Show command</summary>

```bash
git clone https://github.com/vanillagreencom/vgshell
vgshell/bin/vgshell start
```

</details>

## How it works

VGS starts with Hyprland and draws the bar, panels and windows on each screen. Each of those is a plugin you can turn on, turn off, add or remove. A theme sets the colours every plugin uses.

## Plugins

<!-- Generated from each plugin's manifest.json by `node scripts/check-readme.js --write-plugins`. Do not edit by hand. -->

| Plugin | What it does |
|---|---|
| [Agent Debug](shell/plugins/vgs.agent-debug/README.md) | When a program crashes, ask an AI agent why. |
| [Agent Warden](shell/plugins/vgs.agent-warden/README.md) | Stops AI agents from taking all the memory of this computer. |
| [AI Usage](shell/plugins/vgs.ai-usage/README.md) | See how much is left of your Claude Code, Codex and Copilot plans. |
| [Automations](shell/plugins/vgs.automations/README.md) | Run commands and copy folders at set times. |
| [Bar](shell/plugins/vgs.bar/README.md) | The bar at the top of each display, with your widgets. |
| [Bluetooth](shell/plugins/vgs.bluetooth/README.md) | Pair and connect your Bluetooth devices. |
| [Capture](shell/plugins/vgs.capture/README.md) | Take screenshots, record the screen and copy text from the screen. |
| [Clipboard](shell/plugins/vgs.clipboard/README.md) | Find and paste anything you copied earlier. Your history is saved on disk, and Shift+Delete in the Clipboard list clears it, except for pinned entries. |
| [Clock](shell/plugins/vgs.clock/README.md) | Shows the date and time on the bar. Click to open the calendar. |
| [Dev Tools](shell/plugins/vgs.devtools/README.md) | Install and update developer tools. |
| [Displays](shell/plugins/vgs.displays/README.md) | Change the resolution, scale, orientation and brightness of your displays. |
| [Dock](shell/plugins/vgs.dock/README.md) | Open and switch apps from a row of icons at the edge of the screen. |
| [Fonts](shell/plugins/vgs.fonts/README.md) | Change the font of VGS and of your terminal. |
| [VGS Components](shell/plugins/vgs.gallery/README.md) | Preview VGS controls in the current theme. |
| [Glass](shell/plugins/vgs.glass/README.md) | See-through, blurred backgrounds for windows, menus and other parts of the screen. |
| [Google Drive](shell/plugins/vgs.google-drive/README.md) | Keep folders on this computer the same as on Google Drive. |
| [Login screen](shell/plugins/vgs.greeter/README.md) | Log in on a screen that looks like your VGS. |
| [Jarvis](shell/plugins/vgs.jarvis/README.md) | Ask for things by voice or text, and Jarvis does them on this computer. |
| [Keyboard](shell/plugins/vgs.keyboard/README.md) | Change keyboard layouts and key repeat. |
| [Keyboard Shortcuts](shell/plugins/vgs.keyhints/README.md) | See and change every shortcut VGS adds. |
| [Launcher](shell/plugins/vgs.launcher/README.md) | Find and open apps, files and system actions. |
| [Local Sync](shell/plugins/vgs.local-sync/README.md) | See what copies your folders on this computer, and if it works. |
| [Lock](shell/plugins/vgs.lock/README.md) | Lock your screen. |
| [Motion](shell/plugins/vgs.motion/README.md) | Change how things move on the screen, and how fast. |
| [Mouse](shell/plugins/vgs.mouse/README.md) | Change how your mouse and touchpad work. |
| [Network](shell/plugins/vgs.network/README.md) | Connect to Wi-Fi, share it, and see your network. |
| [Notifications](shell/plugins/vgs.notifications/README.md) | Read and silence your notifications. |
| [Packages](shell/plugins/vgs.packages/README.md) | Choose how packages are updated and when an AI checks them first. |
| [Password prompts](shell/plugins/vgs.polkit/README.md) | Enter your password when an app needs administrator access. |
| [Power](shell/plugins/vgs.power/README.md) | Choose when the screen locks and the computer sleeps, and see your battery. |
| [Printers](shell/plugins/vgs.printers/README.md) | Add or remove printers and set your default. |
| [Remote desktop](shell/plugins/vgs.remote-desktop/README.md) | Use your other computers from this one. |
| [Scratchpads](shell/plugins/vgs.scratchpads/README.md) | Keep an app hidden, and show it with one shortcut. |
| [Screen mirroring](shell/plugins/vgs.screen-mirroring/README.md) | Show your screen on a TV, or your iPhone on this computer. |
| [Screensaver](shell/plugins/vgs.screensaver/README.md) | Moving text and pictures when you do not use the computer. |
| [Plugins](shell/plugins/vgs.settings/README.md) | Turn plugins on or off and change their settings and shortcuts. |
| [Sound](shell/plugins/vgs.sound/README.md) | Set the volume, the sound devices and each app's volume. |
| [Sounds](shell/plugins/vgs.sounds/README.md) | Change or mute the sound of each event. |
| [Passwordless Sudo](shell/plugins/vgs.sudo/README.md) | Run administrator commands without your password, for a time you choose. |
| [System Monitor](shell/plugins/vgs.sysmon/README.md) | See how busy your computer is. |
| [System Settings](shell/plugins/vgs.system/README.md) | Sound, displays, network and other system settings in one window. |
| [Tailscale](shell/plugins/vgs.tailscale/README.md) | Reach your own devices from anywhere, and use one of them as your way to the internet. |
| [Themes](shell/plugins/vgs.themes/README.md) | Change the colours and the wallpaper of VGS and your apps. |
| [Network Traffic](shell/plugins/vgs.traffic/README.md) | See network speed and traffic per app. |
| [Tray](shell/plugins/vgs.tray/README.md) | The small icons of your apps, in the bar. |
| [Corners](shell/plugins/vgs.ui/README.md) | Round or square corners for buttons, panels, the launcher and notifications. |
| [Updates](shell/plugins/vgs.updates/README.md) | Update your system, VGS, plugins, themes and tools. |
| [Voice](shell/plugins/vgs.voice/README.md) | Speak, and VGS types your words. |
| [VPN](shell/plugins/vgs.vpn/README.md) | Connect to your VPNs, by hand or automatically. |
| [Web Apps](shell/plugins/vgs.webapps/README.md) | Turn a website into an app with its own window. |
| [Windows](shell/plugins/vgs.windows/README.md) | Change window corners, borders and shadows. |
| [Workspaces](shell/plugins/vgs.workspaces/README.md) | Your workspaces as numbers in the bar. Click one to go there. |

## Setup

The Arch and Fedora packages start VGS after installation. They start it at login in a uwsm session, or after you choose Connect in the welcome screen.

Voice dictation and Jarvis’s local voice need [Voxtype](https://github.com/peteonrails/voxtype/releases) 2.0.0 or later.

For a curl, Nix or checkout install, add the startup line to `~/.config/hypr/hyprland.lua`:

<details>
<summary>Show command</summary>

```lua
hl.on("hyprland.start", function () hl.exec_cmd("vgshell start") end)
```

</details>
## Writing a plugin

Read the [plugin architecture](docs/architecture/overview.md) and [developer guide](DEVELOPMENT.md). An agent uses the `vgs-plugin` skill to scaffold and check a plugin.

## Licence

VGS is under the MIT licence: [LICENSE](LICENSE). Bundled fonts, icons and other third-party files are listed in [DEVELOPMENT.md](DEVELOPMENT.md).
