# Screen mirroring

Share this computer's screen with a TV, use the TV as a second screen or show an Apple device's screen here. Open Screen mirroring in the bar or in System Settings.

![Screen mirroring with two TVs and Options closed](../../../docs/images/plugins/vgs.screen-mirroring-panel.webp)

## Features

- Select Mirror, pick a TV, then choose what to share. If the TV shows a code, type it in the menu.
- Select Extend to use the TV as a second screen. Pick a TV, then press Share in the window that opens. Your windows come back to this computer when you stop. Extend works with Google Cast TVs only. It needs the Capture plugin to be on.
- A TV with both Google Cast and AirPlay uses Google Cast. An AirPlay TV can play sound too.
- Turn on **AirPlay to this computer**. On your iPhone, iPad or Mac, choose this computer under Screen Mirroring. For a new device, enter the code from the menu on that device.
- The dot on the bar icon shows that AirPlay is on. Closing the menu or locking the screen leaves it on. It turns off when you lose the network or restart VGS.
- Open Options to save your choices. Under Best for, Film gives video more time to play smoothly. Desktop responds sooner. Mirror and Extend each remember their own choice. Under Sound, On the TV plays sound on the TV. Here keeps it on this computer.
- The red icon shows that sharing is active. To stop, use the button in the menu or press Super+Alt+M.
- A whole-screen mirror can continue at lock on Google Cast. Window, area and AirPlay sharing stop at lock. Extend continues, and the TV shows the lock screen.

## Setup

On the plugin's Settings tab, install the missing tools under Extras. Select Turn on beside Find devices to start the service that finds them. Receiving AirPlay needs UxPlay 1.73.7.

With UFW on, **Allow AirPlay to a TV** opens three UDP ports. **Allow AirPlay to this computer** opens three TCP and three UDP ports. These rules allow devices on any private network to reach those ports. The rules stay after you turn off AirPlay.

Some hotel networks keep devices apart. Pair with the TV first if the hotel asks. If the TV stays out of reach, use an HDMI cable.

If the picture plays but the sound stalls, stop mirroring and start again. Weak Wi-Fi can make the picture blocky.

## Casting from a browser

The browser finds TVs on its own. For YouTube, use Google Chrome or a Chromium build with casting enabled. Ungoogled Chromium can have casting disabled. Netflix offers no desktop browser casting, and a protected video can appear black when mirrored.
