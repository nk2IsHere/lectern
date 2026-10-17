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
