# Voice

Voice types what you say into the focused field. It uses voxtype to record and recognise your speech, and puts a mic in the bar's right section.

![The Voice Settings page with setup needed](../../../docs/images/plugins/vgs.voice-page.webp)

![The plasma orb at the bottom of the screen while Voice records](../../../docs/images/plugins/vgs.voice-osd.webp)

## Features

- Choose a Toggle key under Keys on the plugin's Settings page to start and stop dictation with that key.
- `F9` dictates while you hold it.
- A tap of Right Alt or Right Ctrl, alone, starts and stops dictation. Right Alt as AltGr types as usual.
- An orb on screen that moves with your voice while you speak, on a soft dark disc that keeps it visible over any wallpaper.
- A tone when dictation starts, stops or fails. Sounds in System Settings turns the tones off or on.
- A bar mic that shows when Voice records. A click starts and stops dictation.
- Each key changes under Keys on the plugin's Settings page.

## Setup

Open Plugin settings from the launcher and choose Voice. Needs attention, at the top of the page, lists what Voice still needs. Voice requires voxtype 2.0.0 or later. Use Install for a missing tool or Update for an older version.

Set up beside Dictation prepares voxtype and downloads the speech model. A step that needs your password says so before it asks. VGS then runs voxtype itself; Voice needs no voxtype service of your own. If another voxtype is already running, Other dictation service in the same group offers Stop the other voxtype, and asks before it turns that service off.

If voxtype can no longer use your old Parakeet model, Update speech model can download about 740 MB and changes one setting to use the new model. Your old model stays on disk. For another retired model, use Choose model.

On Settings, On-screen display chooses the Plasma orb, the Ring or Off. Use Configure to change voxtype's settings. Details shows the speech backend in use and offers Choose model.
