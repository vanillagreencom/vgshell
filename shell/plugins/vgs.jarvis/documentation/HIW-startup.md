# How does Jarvis start when I sign in?

On Jarvis main, with Start Jarvis at boot on, VGS asks the Jarvis package in your Jarvis home to start Jarvis, the long-running session, when you sign in after a boot. Session at boot chooses whether Jarvis resumes its last session or starts a new one. Jarvis Voice works with this setting off; only work that needs Jarvis waits for it. A Jarvis satellite starts no Jarvis session by itself.

```mermaid
flowchart LR
    SignIn[You sign in after a boot] -->|Start Jarvis at boot on| Package[Jarvis package]
    Package -->|Resume the last session| Resumed[Jarvis resumes]
    Package -->|Start a new session| New[Jarvis starts fresh]
    Package -->|Jarvis already running| Running[Jarvis keeps running]
```

## What starts Jarvis

Start Jarvis at boot is off until you turn it on, on Settings under Home. While it is on, VGS asks the Jarvis package to start Jarvis once each time the computer boots, when VGS first starts after you sign in. The package runs Jarvis in a tmux session in your Jarvis home, with the app and account Jarvis last ran with. Provider and key on Settings is Jarvis Voice's: it chooses who answers you in Jarvis Voice, and a change of it, Model or Effort never stops or starts Jarvis.

Start on the Jarvis session row of Setup starts Jarvis at any time, with the same choice. In a home where Jarvis has never run, Start first asks which signed-in app Jarvis runs in, once; an API key cannot run Jarvis. Stop on the same row asks first, then stops Jarvis until the next Start or boot. Turning Jarvis off with Enabled leaves Jarvis running.

On a Jarvis satellite, VGS starts no Jarvis session, whether at boot or when you turn Jarvis on again, and tries no start again. Settings hides Start Jarvis at boot and Session at boot there and keeps their values. Setup shows the Jarvis main row in place of the Jarvis session row. [How does a Jarvis satellite reach Jarvis main?](HIW-satellite.md) explains a satellite.

## Resume or new

Session at boot shows while Start Jarvis at boot is on.

- Resume the last session resumes Jarvis's saved conversation and checks its unfinished work. When that conversation is no longer available, a new session continues the saved work. Resume is the choice until you pick another.
- Start a new session starts a fresh conversation and continues the work saved in your Jarvis home. It erases none of that work.

Neither choice replaces a session that is already running. [How does work continue after a restart or handover?](https://github.com/vanillagreencom/kendex/blob/main/skills/jarvis/documentation/HIW-sessions.md) explains how the package resumes and hands over work.

## When Jarvis cannot start

The Jarvis session row on Setup shows Jarvis's state, its model and when it started. When Jarvis cannot start, the row names the cause and its fix, such as Repair for a damaged package or a link to Home folder. While Start Jarvis at boot is on, a session that could not start at sign-in shows as a warning.

A folder that Setup has not set up cannot run Jarvis or Jarvis Voice. Set up in the Home folder step makes it a Jarvis home. On a second computer, the step copies your main computer's home instead. [What belongs in my Jarvis home?](https://github.com/vanillagreencom/kendex/blob/main/skills/jarvis/documentation/HIW-home.md) explains a home that the Jarvis package sets up.

## Your choices

A change to Home folder while Jarvis runs is checked first. When the new choice passes, VGS stops that session and starts Jarvis in the new home; when it fails, the running session stays and the row names the cause.

## Related pages

- [How does Jarvis Voice work with Jarvis?](HIW-jarvis-voice.md)
- [How does a Jarvis satellite reach Jarvis main?](HIW-satellite.md)
- [How does work continue after a restart or handover?](https://github.com/vanillagreencom/kendex/blob/main/skills/jarvis/documentation/HIW-sessions.md)
