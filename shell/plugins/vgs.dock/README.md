# Dock

Open apps and switch between their windows from any edge of the screen. Turn on Dock in Settings to use it.

![The dock with pinned and running apps in one row](../../../docs/images/plugins/vgs.dock-row.webp)

## Features

- Click **All apps** or press Super+Alt+Space to see your apps in alphabetical order.
- Type to narrow the list. Use the arrow keys to choose an app and press Enter to open it. Escape closes the grid.
- Drag an app from the grid to its place in the dock. You can also press Ctrl+Enter or right-click the app and choose **Pin to dock**.
- A dot marks an open app. A bar marks the app in use.
- Click an app to open it or go to its last window. Click the app in use again to cycle through its windows, including any scratchpad. If its only window is a scratchpad, click to show it and click again to put it away.
- Middle-click an app to open a new window. Sites added through Web Apps use one window. Click the site to open it or return to it.
- Pinned apps stay in place after you close them. New apps appear at the end of the row, before the divider for minimized windows.
- Press Super+Z to minimize the window in use. You can also right-click an app and choose **Minimize window**. These actions require Hyprland's Lua configuration.
- Each minimized window has its own frame at the end of the dock. Click it or choose **Restore window** from its menu to return it to the current workspace. Turning off the dock brings all minimized windows back.
- Drag an app to a new spot. The dock remembers the order of pinned apps after a restart.
- Drag a pinned app out of the dock to unpin it. Its open windows stay open.
- Right-click an app for **Pin to dock**, **Unpin from dock** or **Close window**. Use **Move left** or **Move right** to shift a pinned app one place. On a side edge, use **Move up** or **Move down**.
- Right-click between icons for **Dock settings**, **Always show** or **Hidden**. When hidden, the dock appears as you rest the pointer at its edge.

## Settings

Set **Position** to **Bottom**, **Left**, **Right** or **Top**. The dock starts at the bottom. At the top it sits below the bar.

Under **Visibility**, the default **Always show** reserves space along the chosen edge. With **Hidden**, rest the pointer at the edge to show the dock.

Turn off **All apps button** to hide the button and keep the shortcut.

Set the icon size from 32 to 80 pixels or turn off the background. To change the glass style, open [Appearance > Glass](../vgs.glass/README.md).

Under **Motion**, turn on **Icons grow under the pointer** to enlarge the icon and its neighbours. Set **Size under the pointer** from 110% to 200% of the usual size. The default is 120%.

**Icons bounce while apps start** makes the icon bounce until a new window appears or the animation ends. Reduced motion turns off both effects.

Under **Pinned apps**, choose **Add app** and pick an app to pin it without opening it. Remove an app with the control on its row.

Change **All apps** and **Minimize window** shortcuts under **Keys**.
