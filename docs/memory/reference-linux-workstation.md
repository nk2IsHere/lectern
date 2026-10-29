---
name: reference-linux-workstation
description: The user's Linux build machine — ssh home-workstation (x86_64 Ubuntu 26.04, 16 cores, 60 GB RAM, Docker, clang), work on /mnt/storagelinux (~409 GB free); for Linux engine builds and other heavy Linux work
type: reference
---

User, 2026-10-17: "we can use linux workstation for it ssh home-workstation and it has /mnt/storagelinux drive for it."

- **Access:** `ssh home-workstation` (key auth works non-interactively: `ssh -o BatchMode=yes home-workstation …`).
- **Machine:** x86_64, Ubuntu 26.04 LTS, 16 cores, 60 GB RAM; git, python3, docker, curl, xz, clang installed; `/dev/kvm` exists (no qemu/virsh installed).
- **Storage:** `/mnt/storagelinux` (1.5 TB, ~409 GB free on 10-17). It also holds the user's other projects; work only in `/mnt/storagelinux/mcsm/`.
- **Already there:** `/mnt/storagelinux/mcsm/s1` and `s2` — copies of the game installs (13 GB, 10-09). Never modify them.
- **Use it for:** the patched Flutter engine's Linux builds (x64 native, arm64 cross), and other heavy Linux jobs (Linux runs of the player once it has a Linux runner).

**How to apply:** put new work under `/mnt/storagelinux/mcsm/<name>` (e.g. `engine/`), leave the user's other directories alone, and keep game data (s1/s2 and anything derived) off git as everywhere else.

**Windows build VM (user, 2026-10-17: "a Windows VM on the workstation"):** the container `mcsm-win` (`dockurr/windows`, Windows 11 under QEMU/KVM; 12 cores, 24 GB RAM, 200 GB disk in `/mnt/storagelinux/mcsm/windows/storage`; `--restart unless-stopped`). First-boot script `/mnt/storagelinux/mcsm/windows/oem/install.bat` enables OpenSSH (PowerShell shell) with the workstation's key, and long paths. Ports are bound to the workstation's 127.0.0.1 only: SSH `ssh home-workstation 'ssh -p 2222 mcsm@127.0.0.1 "<cmd>"'`, RDP 3389, the web console 8006 (tunnel it, e.g. `ssh -L 8006:127.0.0.1:8006 home-workstation`). Windows is unactivated (downloaded from Microsoft by the container); the user owns licensing. Use: the patched Flutter engine's Windows x64/arm64 builds (Visual Studio Build Tools + depot_tools go in the VM). Stop with `docker stop mcsm-win`; the user's other containers on that machine are not ours.

**Windows VM, as set up 2026-10-17 (engine agent):**
- **SSH port forwarding.** The container runs with user-mode networking (passt), which forwards only the ports listed in `USER_PORTS`. The first container had none, so SSH never answered. It was recreated with the same storage, the same settings and `-e USER_PORTS=22`; the disk image and the installed Windows were kept.
- **Long jobs** must run as scheduled tasks, because jobs started from an SSH session die with it: `schtasks /create /tn <name> /tr "powershell -NoProfile -ExecutionPolicy Bypass -File <script>" /sc once /st 23:59 /ru mcsm /rp mcsm-build /rl HIGHEST /f`, then `schtasks /run /tn <name>`.
- **GUI apps** (Flutter runs) need `/it` without `/rp`, so they run in the logged-in desktop session.
- **Installed:**
  - VS 2022 Build Tools 17 (MSVC 14.44, x64 and ARM64, ATL);
  - Windows SDK 10.0.22621 with Debugging Tools (and 10.0.26100);
  - Git and Python 3.12 (winget);
  - depot_tools, the engine checkout (`C:\mcsm\engine`) and Flutter 3.47.7 (`C:\mcsm\sdk`).
  
  Install script: `third_party/flutter_engine/windows-toolchain.ps1`; the engine build: `windows.ps1`.
- **Workstation smoke runs** use the Docker image `mcsm-linux-smoke` (Ubuntu 24.04, GTK dev, Xvfb, Mesa). Docker there is rootless: files written as the container's root belong to `nik`, and `tar` needs `TAR_OPTIONS=--no-same-owner`.


**Disks and the build VM (2026-10-26):** `/mnt/storagelinux` is a spinning 4 TB WD Red (`sda`); every VM disk and the Linux engine builds live on it, so link steps are I/O-bound. The SSDs (`nvme0n1`: Linux root with ~28 GB free plus an NTFS partition; `nvme1n1`: a 2 TB NTFS drive) are the user's. User: "we can't touch drives" — use only `/mnt/storagelinux/mcsm`. Instead the Windows build VM `mcsm-win2` is raised to 12 cores / 24 GB (from 5 / 6 GB, which paged while linking: flutter_windows.dll link arm64 1,021 s → x64 6.8 s; a fresh x64 engine build ~46 min); VM 1 (`mcsm-win`) takes the exe-oracle work. All the qemu processes used ~11.6 GB of the 60 GB before the change.

**Wine exe oracle (2026-10-29, fix-winecle):** S1's GameApp.exe under Wine 11 (`/opt/wine-stable`) + DXVK on the RTX, in `/mnt/storagelinux/mcsm/agents/winecle/` (its own prefix; never `~/.wine`), drawing into a headless Xvfb on display `:77` (unpacked from the xvfb .deb, nothing installed) and listening on 127.0.0.1:7879. `ptrace_scope` is 1 (gdb attaches only to its own children; the oracle debugs through `winedbg --gdb`). See [[reference-exe-oracle]] "Wine oracle" and `tools/oracle/wine/README.md`.
