# Lock

Lock protects your session with your password. The lock screen uses your theme and background. While locked, the session stays locked if VGS stops or crashes.

![The lock screen after a wrong password](../../../docs/images/plugins/vgs.lock-screen.webp)

## Features

- Locks with `SUPER+DELETE` or the launcher's Lock row.
- Locks after a time without input, and before the computer sleeps.
- Shows the time, the date and the password field on every screen.
- Pauses the password check for two minutes after ten wrong passwords.
- Can allow temporary password-free access without stopping VGS. This is off until you turn it on.
- Needs no setup. A missing tool installs from the requirement notice in one click.

## Setup

| Setting | What it changes |
| --- | --- |
| Lock after | Time without input before the screen locks. Never turns it off. Immediately, offered while the screensaver starts after inactivity, sets the screensaver's start time. The Screensaver page and System Settings → Power edit the same time. |
| Lock before sleep | Whether the computer waits for the lock before it sleeps. |
| Temporary unlock | Any app that you run can unlock the screen without your password, for as long as it keeps asking. Off by default. |

The key is under Keys on the plugin's Settings page.

To let Jarvis open the lock for a task, open Settings → Plugins → Lock → Settings and turn on Temporary unlock. VGS cannot tell whether Jarvis sent a request or whether you approved its step. Other applications running as you can use the same permission and can change your VGS settings. Turning the permission off ends an active temporary unlock and requests a lock.

An app can keep the screen open for as long as it asks again in time. Each request sets a new limit of 1 to 60 seconds. The first unlock shows a notification. The Details tab shows whether access is off, allowed or active.

The lock key ends access immediately. With Lock before sleep on, preparing to sleep also ends access. The idle lock and display-off timers wait during access and start counting again when it ends.

VGS must stay running and responsive to lock again. If VGS crashes or stops while deliberately unlocked, the desktop stays unlocked until VGS starts again, which locks it at once. A stall can delay expiry. With Lock before sleep off, sleep can extend access beyond the requested time.

Script authors: [Use temporary desktop access](../../../docs/runbook.md#use-temporary-desktop-access).
