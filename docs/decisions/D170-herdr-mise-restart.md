# D170: Herdr restarts from the mise install

[← Decision Index](INDEX.md)

**Date**: 2026-12-31

**Status**: Active

**Research**: [VGS-2625](https://linear.app/vanillagreen/issue/VGS-2625/updates-auto-update-keeps-system-packages-and-mise-tools-current-daily)

**Decision**: Auto update uses the newer mise-installed `hc` for Herdr's [planned restart](https://github.com/herdrdev/herdr-core/blob/v0.1.23/crates/herdr-core/src/cli/server.rs) only for a live, older core on the default socket. Agent-runtime checks the guarded shell entry for recovery, and the owner and Jarvis verify that it stays effective through the swap and rollback before rollout on each host.

**Why**: The [client](https://github.com/herdrdev/herdr-core/blob/v0.1.23/crates/herdr-core/src/client.rs) starts the replacement from its own executable. Checking the running version lets the next daily run catch up after a manual upgrade or a missed restart. Read status on the existing socket because [the CLI](https://github.com/herdrdev/herdr-core/blob/v0.1.23/crates/herdr-core/src/cli.rs) can start a stopped core. Pass that same socket as [`HC_SOCKET`](https://github.com/herdrdev/herdr-core/blob/v0.1.23/crates/herdr-core/src/paths.rs) so the restart targets the core that answered.

**Rejected**: [`hc update --from`](https://github.com/herdrdev/herdr-core/blob/v0.1.23/crates/herdr-core/src/cli/update.rs) replaces the caller's executable and refuses a mise install. Mise owns the files.

**Revisit when**: Herdr changes how it selects the replacement executable or preserves terminals and their recovery shell.
