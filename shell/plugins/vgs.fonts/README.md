# Fonts

Fonts changes the font of VGS and of your terminal. It is for anyone who wants another typeface than the theme gives.

![The Fonts section of the System Settings window, with the Interface and Terminal rows](../../../docs/images/plugins/vgs.fonts-pane.webp)

## Features

- A Fonts section under Appearance in the System Settings window.
- Each value follows the theme until you change it. Use theme value puts the theme's value back.
- The Terminal list holds only fixed-width fonts.
- The values stay in effect when you disable this plugin.

## Setup

| Value | What it changes |
| --- | --- |
| Interface | The font of the text in VGS. Code, key names, the launcher and notifications keep their own fonts. |
| Terminal | The font of Kitty and Ghostty. Without a font here, each terminal keeps the font from its own config. |

The terminal font works after you apply a theme in Themes. After that, a font you choose reaches your terminal. Kitty changes at once. In Ghostty, open a new window if the font does not change. A font your own Kitty config sets after the VGS line stays in effect.
