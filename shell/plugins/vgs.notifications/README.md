# Notifications

Notifications shows application notifications on each screen and keeps them in a panel to read later. Do Not Disturb keeps new notifications in History without showing them on screen.

![Three notifications on screen](../../../docs/images/plugins/vgs.notifications-toasts.webp)

![The inbox with three notifications](../../../docs/images/plugins/vgs.notifications-inbox.webp)

## Features

- `SUPER+N` opens and closes the panel of notifications you have not read.
- The bell on the bar shows the number of unread notifications. It changes when Do Not Disturb is on or Sound is off. A click on it opens and closes the panel at the top of the screen, on the side of the bar the bell is on.
- `SUPER+SHIFT+N` opens your newest notification, also after it leaves the screen.
- `SUPER+CTRL+N` marks every notification as read and closes their popups.
- History keeps notifications for 24 hours, at most the newest 100. Clear history or a restart of the computer empties it.
- Do Not Disturb keeps new notifications off the screen and silent. Urgent messages still show.
- The Sound icon turns the VGS notification sound on or off. The sound plays only once you choose one in System Settings → Sounds.
- While Do Not Disturb is on or the sound is muted, an app's own notification sound, such as the Slack chime, is silent too.
- A click runs a notification's main action and brings its app into view.
- A file notification opens the file in your editor, or in the default app for the file.
- Slack notifications show sender initials, workspace icons and emoji. See [Slack notifications](slack.md).
- Every VGS plugin's messages show here. With this plugin off, VGS drops them, except right after VGS starts, when another notification app can show them.

## Setup

Notifications draw as glass. Turn it off, or choose its style, in System Settings → Appearance → Glass.

| Setting | What it changes |
| --- | --- |
| Duration | The minimum time a normal notification stays on screen. An urgent one stays until you close it. |
| Position | Where notifications show on each screen, and where `SUPER+N` opens the panel. |
| Slack photos | Whether sender photos load from Slack workspaces. |
| Slack emoji | Whether your workspace's own emoji show in Slack notifications. |

The keys are under Keys on the plugin's Settings page. A missing tool has an Install button on the same page: under Needs attention when Notifications needs it, else under Slack photos or Extras.

### Sounds of apps

VGS prepares to mute the sounds of apps when Notifications starts. A new or updated setup takes effect when your sound service next starts, at the latest after you restart the computer. Signing out may leave it running. VGS keeps calls and other sound running during setup. While the muting does not work yet, Sounds of apps on the plugin's Details page says why.

While Sound is off or Do Not Disturb is on, a call or media that an app starts plays silent for its first second. If a notification from that app comes in that second, it stays silent until it pauses, at most 15 seconds. Sounds that VGS plays itself still play. Turning the plugin off removes the rule.

### Slack photos

Open Settings → Plugins → Notifications → Settings and turn on Slack photos. Each workspace you are signed in to in the Slack desktop app has a row and needs its own key, which Slack calls a User OAuth Token.

Select Create Slack app beside the workspace. The guide explains the permissions and takes you through creating and installing the app in Slack. Copy its User OAuth Token, then select Return to Notifications. If your workspace needs administrator approval, the guide explains what to request.

Paste the key beside the workspace and select Save. VGS keeps it in your keyring. Saved confirms storage; photos load after the key changes. You can also paste an existing key, replace a saved one or remove it. If no workspace row appears, sign in to the workspace in the Slack desktop app, then turn Notifications off and on.

The app requests read-only access to the photos of senders, workspace details and emoji. It does not request message or channel access. The guide takes no key. Cancel leaves your settings and saved keys unchanged.

With Slack photos off, VGS checks whether keys are saved but reads no key and asks Slack for nothing. Notifications keep sender initials, workspace icons and emoji that Slack has saved.

Developer details: [Developer reference](developer.md).
