---
name: yano-nixos-power
description: Wake, power off, reboot, hibernate or suspend the Linux desktop yanoNixOs (192.168.11.3) from the Mac. Use when asked to start, restart, put to sleep or shut down the Linux PC.
---

# yanoNixOs power

`yano-nixos-power` controls the Linux PC yanoNixOs from this Mac.

- `yano-nixos-power on` sends Wake-on-LAN. It starts the PC from power off (S5), and resumes it from hibernate (S4) and suspend (S3). It needs no approval in openclaw.
- `yano-nixos-power off`, `reboot`, `hibernate` and `suspend` run over SSH (`off` runs `systemctl poweroff`). In openclaw they wait for the Discord approval before they run.

Call `yano-nixos-power` instead of running `ssh ... systemctl ...` directly. `on` is the only way back from hibernate and suspend.

If `off`, `reboot`, `hibernate` or `suspend` exits 255, the SSH connection closed or failed. The request may already be in progress, so check the host before running the command again.
