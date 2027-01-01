# Themes

Themes changes your desktop colours and wallpaper. Select a theme to apply it to VGS and the applications a theme reaches.

![The theme browser showing an installed theme](../../../docs/images/plugins/vgs.themes-browser.webp)

## Features

- A full-screen theme browser on `SUPER+SHIFT+T`. Type to filter, and Enter applies the selected theme. A theme you do not have yet installs first.
- A full-screen wallpaper browser on `SUPER+SHIFT+W`, with the applied theme's wallpapers, every theme's wallpapers and your own. With two or more displays, it sets the image on all of them or on one.
- More themes in the Themes panel. Install adds a theme, and Download wallpapers fetches its wallpapers.
- A Themes panel on `SUPER+CTRL+J` to apply a theme, change the wallpaper, or install a theme from a git address.
- A Changed by you badge when the applied theme's file no longer matches the theme. Applying the theme again reverts the edit.
- Style in the launcher opens both browsers and the No window gaps switch.
- `SUPER+SHIFT+BACKSPACE` removes the space around and between tiled windows, or gives it back.
- Chromium, Google Chrome, Microsoft Edge and Brave take the theme's background colour.
- Each shortcut changes under Keys on the plugin's Settings page.

## Setup

Themes in your browser need a one-time step. The Arch and Fedora packages set it up for every user. On a home install, select Turn on beside Browser theme under Extras on the plugin's Settings tab. It opens a terminal where sudo asks for your password.

<details><summary>Show command</summary>

```bash
vgshell theme browser-policy install
```

</details>

Open Plugins > Themes to change the panel position, window gaps and shortcuts.

Window corners, borders and animations are on the Windows and Motion pages under Settings > Appearance.
