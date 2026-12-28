# Device kernel features

Device kernel features verifies on a live, booted POCO F7 (`onyx`) phone that the flashed Paw-Kernel exposes all expected Kconfig options, runtime sysfs tuning defaults (ADIOS, ZRAM `zstd`, BBRv3 + `fq`, `le9uo`, `watermark_boost_factor=0`), `/dev/ntsync`, and a clean `dmesg` free of kernel panics, oopses, or BUG splats.

## Sub-features

- `device-uname` confirms the active kernel matches `6.6.*-Paw-CLO*`.
- `device-config` checks live `/proc/config.gz` for all core Paw-Kernel built-in options (`LTO_CLANG_FULL`, `HZ_300`, `ADIOS`, `KCOMPRESSD`, `BBR`, `TCP_BRUTAL`, `FQ`, `NTSYNC`, `GKI_BYPASS_CHARGING`, `BOEFFLA_WL_BLOCKER`, `NOMOUNT`, `KSU`, `KSU_SUSFS`, `SYSVIPC`, `OVERLAY_FS`, `ZRAM_DEF_COMP_ZSTD`).
- `device-sysfs` checks live runtime state on UFS `sda`, `zram0`, TCP/qdisc sysctls, VM/`le9uo` sysctls, eBPF/workqueue defaults, and `/dev/ntsync`.
- `device-dmesg-health` scans `dmesg` for kernel panics, BUGs, oopses, call traces, or memory-sanitizer faults.

## How to get to it (user POV)

- Flash the AnyKernel3 `Paw-CLO-ksunext-*.zip` in KernelSU-Next / recovery and reboot the phone.
- Open a root shell (Termux `su` or `adb shell "su -c ..."`), check `uname -r`, `/proc/config.gz`, `/sys/block/sda/queue/scheduler`, `/sys/block/zram0/comp_algorithm`, and `dmesg`.

## Driving it with verify_paw.sh

Preconditions:

- A rooted POCO F7 (`onyx`) running `6.6.*-Paw-CLO*` is connected over ADB with `sys.boot_completed=1`.
- `"$HARNESS" doctor --mode device` reports `doctor_failures=0`.

- **Run live kernel verification.** Execute `"$HARNESS" run device-kernel-features --evidence-dir "$EVIDENCE_DIR" --scratch-dir "$SCRATCH_DIR"`. Exit code `0` confirms all 4 assertions (`device-uname-paw-clo`, `device-proc-config-core-features`, `device-runtime-sysfs-and-nodes`, `device-dmesg-no-panic-oops-bug`) passed.
- **Inspect captured config and dmesg proof.** Run `cat "$EVIDENCE_DIR/device-kernel-features/device_config_subset.txt"` and `cat "$EVIDENCE_DIR/device-kernel-features/summary.txt"`. `summary.txt` shows `pass=4`, `fail=0`, and `dmesg_errors.txt` is empty.

## Gotchas

- `CONFIG_BPF_UNPRIV_DEFAULT_OFF=y` and `CONFIG_WQ_POWER_EFFICIENT_DEFAULT=y` only take effect after flashing a build from commit `9fcff41` or newer; older flashed builds will print `bpf_unpriv=0` and `wq_pe=N` in `commands.log` even while the core feature check passes.
- Stock Xiaomi `/vendor_dlkm` `bq27z561.ko` can emit benign `fuelgauge_ic cksum` lines and `bootmonitor.ko` emits a non-fatal `WARN_ON` (`blkdev_flush_mapping`) when exiting at ~25s after boot; non-fatal warnings are logged to `dmesg_warnings.txt` and do not fail `device-dmesg-no-panic-oops-bug`.
- Never run this check before `sys.boot_completed=1` + ~10s, because `/data/adb/service.d/99-paw-tuning.sh` applies `watermark_boost_factor=0`, `workingset_protection=1`, and UFS `read_ahead_kb=128` shortly after boot completion.
