# Displays

Displays changes the resolution, scale, orientation and brightness of your displays. Apple Pro Display XDR and Apple Studio Display brightness works over USB, other external displays over DDC, and a laptop's built-in display over its backlight.

![System Settings → Displays: one row per display with its brightness, and the screen each display shows on](../../../docs/images/plugins/vgs.displays-pane.webp)

## Features

- A brightness item in each bar. Scroll over it to change the brightness, or click it for a slider per display.
- The brightness keys change the display you work on, or every display, and show the new level on screen.
- System Settings → Displays: arrange your displays and set each one's resolution, refresh rate, scale, orientation, colour and HDR.
- A mode change runs as a trial. Keep saves it; otherwise the old mode comes back.
- Once the login screen is set up, it shows your displays as your last session arranged them, with your saved layout taking precedence. A display that was off stays off there while another display is on. A display that was unplugged gets the login screen's defaults.
- Choose the primary display. Only the login screen uses it, to ask for your password there. With Automatic, that is the display with the most pixels.
- Identify shows each screen's name, so you can tell two displays of one model apart.
- The displays dim after a time without input. A playing video keeps them bright.

## Setup

Brightness control for Apple displays and other external displays can need a one-time permission. When it does, select Allow beside Apple displays or External displays, under Brightness step on the plugin's Settings tab. It opens a terminal that shows the setup and asks for your password.

<details><summary>Show command</summary>

```bash
vgshell system apply apple-displays
vgshell system apply i2c-dev
```

</details>

| Setting | What it changes |
| --- | --- |
| Brightness step | How much one brightness key press or bar scroll changes the level. |
| Brightness keys change | The display in use, or all displays. |
| Change brightness together | A change moves every display by the same amount. |
| Dim displays after | Time without input before the displays dim, or Never. |
| Dimmed brightness | The level the displays dim to. A display already darker keeps its level. |

The keys are `XF86MonBrightnessUp` and `XF86MonBrightnessDown`. The Keys row on the plugin's Settings page changes them.
