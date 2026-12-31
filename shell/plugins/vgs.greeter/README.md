# Login screen

Login screen logs you in with your VGS theme and background. It is for a computer that starts VGS at boot.

![The login screen: the time, the account, the password field and the session picker](../../../docs/images/plugins/vgs.greeter-screen.webp)

## Features

- Shows the time on every screen, in your theme over your background. The active screen shows your accounts and a password field.
- Lists every installed session: Hyprland, Hyprland (uwsm-managed), GNOME, Plasma and any other Wayland or X11 session.
- Chooses Hyprland (uwsm-managed) on the first login, then remembers your last account and each account's last session.
- Unlocks your login keyring with your password, so apps that use the keyring start signed in.
- Types with the system keyboard layout. A layout without Latin letters gets US English first, and Left Alt + Right Alt switches between them.
- Accepts a fingerprint or another method your login configuration sets: press Enter with the password field empty.
- Offers Suspend, Restart and Shut down.
- Copies your theme and background for the login screen each time you change them.
- Uses your saved display layout and puts the login form on the primary display you choose in System Settings → Displays.

## Setup

The plugin ships with VGS. The login screen is off until you turn it on: open Plugins, choose Login screen and press Set up. A terminal shows each file the setup writes and asks for your password once. The login screen shows at the next boot.

Setup needs greetd and a VGS installed for all users. The login screen handles every password on this computer, so it does not run a VGS from a folder your account owns. To use it from such a folder, [install VGS for all users](../../../README.md#install). If another login screen, such as GDM or SDDM, is turned on, Set up is not offered and VGS leaves that login screen alone. To use the VGS login screen, turn the other one off. Until then, choose Hyprland (uwsm-managed) on it to start the same session.

Removing the setup puts back the login configuration that was there before.

<details>
<summary>Show command</summary>

```sh
vgshell system apply greeter
vgshell system undo greeter
```

</details>

Until the login screen is set up, Login screen stands under Needs attention on the Settings tab. The Login screen theme reading on the Details tab shows whether its copy of your theme is up to date.
