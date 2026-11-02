---
name: reference-linux-workstation
description: A Linux x86-64 workstation with an NVIDIA GPU and Docker runs the Wine exe oracles, the regression corpus, Linux engine/player builds and heavy Linux jobs; it also hosts the Windows VMs. Connection details are in private config
type: reference
---

- **What it is:** an x86-64 Linux machine with Docker, clang and an NVIDIA RTX GPU, shared with its owner's other work. It hosts the Wine exe oracles ([[reference-exe-oracle]]), the regression corpus (`packages/mcsm_game/tool/corpus_ws.sh`), the Linux engine and player builds, and the Windows VMs (Docker containers running Windows under QEMU/KVM).
- **How scripts reach it:** `MCSM_WS_HOST` (its ssh alias) and `MCSM_WS_ROOT` (the project's directory on it), from the environment or the private config (`private/config/*.env`, loaded by `tools/toolchain/private_env.sh`; Dart tools: `tools/oracle/machine_config.dart`). The Windows VMs' account is `MCSM_VM_USER`, its password `MCSM_VM_PASS` (private secrets). Host names, paths, accounts, disk layout and VM sizes are in `private/machines/`.
- **Rules:** work only under `$MCSM_WS_ROOT`, in your own agent directory (`$MCSM_WS_ROOT/agents/<name>`); never touch the owner's other directories, drives or containers; game data (s1/s2 copies there and anything derived) stays off git as everywhere else; long Windows-VM jobs run as scheduled tasks (jobs started from an SSH session die with it).
