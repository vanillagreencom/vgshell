# D175: Setup actions in plugin windows and panels

[← Decision Index](INDEX.md)

**Date**: 2027-01-01

**Status**: Active

**Research**: [VGS-2924](https://linear.app/vanillagreen/issue/VGS-2924/vgs-redesign-one-modern-design-system-for-every-plugin) and the owner's December 29 answer to [BRAD-607](https://linear.app/vanillagreen/issue/BRAD-607).

**Decision**: When a plugin cannot perform the requested task, its window or panel shows the first usable setup action in place of the blocked controls. A missing optional tool leaves working controls available.

**Why**: The person who opens Bluetooth can start its service there. A person opening Google Drive needs to add keys and sign in before adding a folder pair. Showing the next action where the task stopped saves a trip through Settings.

**Rejected**: Leave disabled controls visible and send the user to Settings. The user would have to find the step that unlocks the task.

**Revisit when**: A plugin has independent tasks that need different setup actions in the same view.

## Format Reference

Follow the decider package's decision format and criteria for adding a record.
