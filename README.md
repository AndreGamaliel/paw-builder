# paw-builder — Paw-Kernel Builder for POCO F7 (`onyx`)

Clean, reproducible builder for **Paw-Kernel**: a **pure CodeLinaro CLO (`kernel.lnx.6.6.r18-rel`, Linux `6.6.139`)** GKI 6.6 kernel tailored for the **POCO F7 / Redmi Turbo 4 Pro (`onyx`, SM8735)** across **HyperOS 3 (A16)**, **HyperOS 4 (A17)**, and **AOSP** ROMs.

## Highlights
- **Base:** Pure CLO [`AndreGamaliel/Paw-Kernel`](https://github.com/AndreGamaliel/Paw-Kernel) (`kernel.lnx.6.6.r18-rel`, `6.6.139`), 100% GKI KMI-compliant (`module_layout` preserved for HOS3 / HOS4 / AOSP stock `vendor_dlkm`)
- **Compiler & Tuning:** Full LTO (`CONFIG_LTO_CLANG_FULL=y`), `300Hz`, `-mtune=cortex-a720`
- **CPU Scheduler:** Native Qualcomm WALT (`sched_walt.ko` from `vendor_dlkm`) + EEVDF (no BORE contention) + upstream EEVDF backports
- **Root & Stealth:** KernelSU-Next (`dev-susfs`) + SuSFS + NoMount (`v2.4.0+`) + Baseband Guard + Re:Kernel (shared single netlink socket)
- **I/O, Memory & Compression:** ADIOS `v3.3.0` default, Kcompressd `v0.5`, le9uo `v1.15b`, `lib/zstd v1.5.7` (`zstd` default ZRAM)
- **Gaming & Peripherals:** Mainline Linux 6.14 NTSync (`/dev/ntsync`), full Gamepad HID (Xbox, PlayStation/DS4 clones, Switch, Steam, Logitech), OTG/FS (`NTFS3`, `SquashFS`, `CIFS/SMB3`, `FUSE`), Droidspaces container support
- **Networking & Power:** Google BBRv3 (`fq` + CAKE), TCP Brutal `v2.0.2`, Netfilter/Tethering helpers (`TTL`/`HL`/`TCPMSS`/`CHECKSUM`), Boeffla Wakelock Blocker, and Hardware **Bypass Charging** CLI/boot support (`Xiaomi Surge MCA` + `qcom-battery` + generic AOSP)
- **Performance Backports:** All 15 KMI-safe upstream backports (ARM64 4-way PMULL CRC32, RCU NOCB/Lazy, epoll, swap, EROFS, F2FS, fd, pipe, COW, EEVDF, MGLRU)

## Quick Start (Local WSL2 / Linux)
```bash
./scripts/fetch_sources.sh
./scripts/local_build.sh ksunext --lto full --hz 300 --name -Paw-CLO
```

## Runtime CLI Controls (on device via root)
```bash
# Hardware Bypass Charging (Xiaomi Surge MCA / QCOM / AOSP auto-detect)
su -c "/data/adb/service.d/99-paw-tuning.sh --bypass on"
su -c "/data/adb/service.d/99-paw-tuning.sh --bypass off"
su -c "/data/adb/service.d/99-paw-tuning.sh --bypass status"

# Network & Tethering status / optional TTL=65
su -c "/data/adb/service.d/99-paw-tuning.sh --net-status"
su -c "/data/adb/service.d/99-paw-tuning.sh --tether-ttl on"
```
