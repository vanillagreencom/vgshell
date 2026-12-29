# VGS operations

## Use temporary desktop access

Use this procedure for tools that use the Temporary unlock permission in [Lock settings](../shell/plugins/vgs.lock/README.md#setup).

A refusal or a missed transition ends the step. The tool must not ask for another grant on its own or restart VGS to recover.

<details>
<summary>Show command</summary>

1. Lock the session. Confirm that `locked:true` and `secure:true` appear in the status reply before requesting access.

   ```sh
   vgshell lock
   vgshell ipc call vgs.lock invoke status ''
   ```

2. Request temporary access. Set `seconds` to a whole number from 1 through 60.

   ```sh
   vgshell ipc call vgs.lock invoke delegate-unlock '{"seconds":60}'
   ```

3. Repeat the status call until `locked:false`, `secure:false` and `delegateActive:true` confirm temporary access. Wait for all three readings before using the desktop.

   ```sh
   vgshell ipc call vgs.lock invoke status ''
   ```

4. If the approved work needs more time, renew before the current interval expires. Each `ok` replaces the remaining time with 1 through 60 seconds from acceptance. Renew only while the work continues. A refusal ends the step. Go straight to the lock request.

   ```sh
   vgshell ipc call vgs.lock invoke delegate-renew '{"seconds":60}'
   ```

5. When the step ends, even after an error, request a lock.

   ```sh
   vgshell ipc call vgs.lock invoke lock ''
   ```

6. Repeat the status call until both `locked:true` and `secure:true` confirm the lock. If confirmation fails, report the last reading to the user and treat the desk as open.

</details>
