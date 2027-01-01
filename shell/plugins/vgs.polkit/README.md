# Password prompts

Password prompts asks for your password when an app needs administrator access. The prompt uses your theme.

![The password prompt for a program run with pkexec](../../../docs/images/plugins/vgs.polkit-prompt.webp)

## Features

- A dialog over a dimmed screen with the request's message, its polkit action, the account it authenticates as and the password field.
- A choice of account when the request accepts several, such as every member of an administrators' group. Tab and Shift+Tab reach it from the keyboard.
- Enter or Allow submits the password. Escape or Cancel denies the request.
- A wrong password, and every message PAM sends, shows under the field. The dialog then asks again.
- The password is cleared from the field as soon as it is sent.

## Setup

Open Settings → Plugins → Password prompts. While VGS cannot show them, a row with the same name stands under Needs attention at the top of the page. Only one app can show these prompts at a time. If another app handles them, VGS names it and offers Uninstall, or Stop when another installed app needs it.

If `pkexec` is missing, select Install beside it under Needs attention. When VGS cannot check or show prompts, the row says what to try. After a successful setup action, VGS can show prompts without a new login.
