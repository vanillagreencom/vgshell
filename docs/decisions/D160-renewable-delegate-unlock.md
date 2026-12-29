# D160: The session user can opt into renewable delegate unlock

[← Decision Index](INDEX.md)

**Date**: 2026-12-29

**Status**: Active

**Research**: [VGS-2958](https://linear.app/vanillagreen/issue/VGS-2958)

**Supersedes**: [D114](D114-bounded-delegate-unlock.md) for temporary access under [D062](D062-native-lock-and-polkit-plugins.md).

**Decision**: Temporary unlock starts off. With permission on, any session IPC caller can release a confirmed lock for 1 through 60 seconds. Before expiry, any caller can replace the remaining time with a new interval of 1 through 60 seconds from acceptance. There is no total limit. SessionLock owns the timer. It writes the marker before unlocking and removes it after secure relock. A normal lock ends access immediately. Expiry, revocation, loss of a required sleep hook and holder disposal request relock. A late renewal requests relock and fails. The caller owns approval and requests a lock when work ends.

**Why**: The owner wants long tasks to finish without stopping the shell. A caller that stops renewing leaves at most one minute of running time. The owner accepts that any program running as the user can keep the desk open indefinitely. VGS cannot verify Jarvis or the owner's approval. A stalled shell can delay expiry. If the shell dies during access, the desk stays open until the next shell starts and locks from the marker. Renewal adds no time to that case. With Lock before sleep off, suspend can extend access.

**Rejected**: A fixed total limit cuts off longer tasks. Permanent unlock leaves the desk open after the caller stops. A plugin timer disappears with its owner.

**Revisit when**: The user needs caller isolation, a total limit or relock without a responsive shell.
