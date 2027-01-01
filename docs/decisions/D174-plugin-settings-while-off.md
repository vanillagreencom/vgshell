# D174. Plugin settings while off

[VGS-3017](https://linear.app/vanillagreen/issue/VGS-3017/the-settings-of-a-plugin-can-be-changed-while-the-plugin-is-off)

## Decision

Keep version 13. A user can prepare a plugin before it starts. Save settings and keys in its existing row. When the plugin is off, the same write adds its id to the effective disabled list. A row alone can enable a third-party service, so the two changes must reach disk together. An empty key reset creates no row. A draft survives a change of enablement and the switch alone never saves it.

A plugin whose only kind is a bar widget follows placement. Saving its row adds no disablement. A later layout entry can still start it. An existing explicit disable retains its meaning. A bundled `alwaysOn` declaration still wins.

## Updates and removal

Before `vgshell plugin update` adds another kind to an off widget with a saved row, the judge records disablement. A manual change to the manifest can still make the row enable the plugin. A bundled rename carries the row and disablement. Removal keeps both for the same id. The current manifest judges each stored value.

## Live work

Enablement delivers saved settings and publishes shortcuts. It never replays choice handlers. A stored idle time remains editable while its owner is off. Its stage waits for the owner. A missing or changed owner still refuses the write.

Lock actions that need a running plugin, including automatic update consent, live choices, secret writes and status actions. A press shows the shared reason. Keep custom values and stored list edits available.

## Checks

The plugin logic tests exercise all three enablement cases. The manager row clicks the Dock switch, reads disk and checks the running instance and Hyprland bindings. The CLI tests cover the change of kind. The disabled reason tests exercise pointer, touch and keys.
