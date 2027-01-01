# Glass

Glass gives windows, menus and other parts of the screen see-through, blurred backgrounds. You choose where it appears and how it looks.

![The Glass page in System Settings, with Style set to Auto](../../../docs/images/plugins/vgs.glass-pane.webp)

## Features

- A Glass section under Appearance in the System Settings window.
- One switch turns glass on or off everywhere and keeps your other choices.
- Choose Auto, Light, Dark or Clear for the launcher, notifications and Jarvis. Auto follows your theme.
- Clear is see-through, with white text. It needs Lens effect, which also darkens a bright background so that the text stays readable.
- A checkbox for each place: windows, tooltips, bar panels, menus, the launcher, notifications, Jarvis, the dock, dialogs, volume and brightness, and the clipboard. Buttons, switches and fields take the look of the card they are on.
- A Window glow switch while Windows has glass.
- Optional Lens effect bends what is behind the glass at its edges, like a real lens. You see it on notifications and on Jarvis in every style. With the Clear style, you also see it on the launcher and the notification inbox.

## Setup

Open System Settings and choose Glass under Appearance.

Clear needs Lens effect. Until Lens effect is ready, Clear is not see-through, and the page says why.

Lens effect starts off. It uses hyprglass, a plugin for Hyprland. Turning it on opens the setup window. Check again reads its current state. Turning it off unloads the whole hyprglass plugin and removes VGS's hyprglass settings, while keeping its packages and your configuration. A failed or canceled request stays visible. Rebuild asks first and refuses a rebuild that would change unrelated plugins. With the Glass switch off, hyprglass stays loaded and draws on no part of VGS.

VGS disables hyprglass window glass globally. A foreign `hyprglass_enabled` tag is your choice: VGS never writes or clears one, so a tagged window can still have glass.

An update moves your earlier glass choices here. If glass was on everywhere, the page offers Restore earlier choices for the choices that setting overrode.
