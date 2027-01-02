# Network Traffic

See download and upload speeds in the bar. Click the widget to see traffic per app.

![Network Traffic showing app download and upload rates](../../../docs/images/plugins/vgs.traffic-panel.webp)

## Features

- Download, upload, or both speeds in the bar, on two lines or one.
- Search apps and sort them by download, upload or connection count.
- Click an app for Details, its processes and TCP connections, or for Close app, which asks first.
- Traffic from the system, other users and other protocols such as UDP, under Other traffic.
- See all network traffic opens the traffic of every app.

## Setup

Open Plugins > Network Traffic to change the layout, labels, speed and what the bar shows.

See all network traffic needs bandwhich, an optional tool. While it is missing, select Install beside `bandwhich` under Extras on the plugin's Settings tab. Once it is installed, Traffic of every app in the same group offers Allow when VGS needs your permission to show it. Every user of this computer can then read the network traffic. This works only with a bandwhich from your system's packages. A package update can remove the permission; reopen this page to check it again.

<details>
<summary>Show command</summary>

Allow gives these permissions to the installed bandwhich:

```sh
setcap cap_sys_ptrace,cap_dac_read_search,cap_net_raw,cap_net_admin+ep /usr/bin/bandwhich
```

The All network traffic window runs:

```sh
bandwhich
```

</details>

## Licence

[MIT](../../../LICENSE)
