# Paw-Kernel verification map

This directory is the maintained source for verifying user-facing behavior across `paw-builder` (host build pipeline & GitHub Actions CI) and `Paw-Kernel` (flashed POCO F7 `onyx` device over root ADB). Read this index before driving any feature, then follow the matching feature file as the recipe.

## Baseline preconditions

- Run from the `paw-builder` repository root.
- Create unique per-run directories: `SCRATCH_DIR="/tmp/paw-verify-scratch-${RUN_ID}"` and `EVIDENCE_DIR="/tmp/paw-verify-evidence-${RUN_ID}"`.
- Set `HARNESS=".agents/skills/verify-paw-kernel/scripts/verify_paw.sh"`.
- Run `"$HARNESS" doctor --mode host` (for builder/CI features) or `"$HARNESS" doctor --mode both` (when driving a connected `onyx` phone).
- For device features, connect a single rooted `onyx` phone running `6.6.*-Paw-CLO` with `sys.boot_completed=1`, or pass `--device <serial>`.
- Never run concurrent `local_build.sh` builds in the same checkout or concurrent mutating device drives against the same phone.

## Driving conventions

- Start every recipe from the baseline state unless its preconditions say otherwise.
- Treat every command as literal. Keep flags, paths, and config names unchanged.
- Drive every mapped check through `"$HARNESS" run <feature> --evidence-dir "$EVIDENCE_DIR" --scratch-dir "$SCRATCH_DIR"`.
- Restore any mutated device toggle (such as `--tether-ttl`) before completing the run.
- Run `"$HARNESS" cleanup --scratch-dir "$SCRATCH_DIR"` after every run (pass or fail). Never delete `$EVIDENCE_DIR` during cleanup.

## Proof and skip reporting

- Capture both the command executed and the resulting observed state (`commands.log`, `summary.txt`, and feature-specific captures inside `$EVIDENCE_DIR/<feature>/`).
- Host preflight and CI checks prove build/KMI readiness; they do **not** prove on-device boot or runtime behavior until flashed and verified on `onyx`.
- Device mutation proof (e.g., `--tether-ttl --allow-mutate`) must include a read-only second view confirming the side effect (live `iptables` rule) and a post-restore read confirming original state returned.
- Report any unreachable feature with the attempted command and the exact unmet precondition (for example, CI run still in progress or phone disconnected).
- Never report a skipped feature as verified through another feature.

## Feature entry contract

Each feature file starts with an H1 title and one paragraph describing the user-visible behavior. It then uses exactly four H2 sections in this order:

1. `Sub-features` lists short IDs with one line for each behavior.
2. `How to get to it (user POV)` lists every user entry point.
3. `Driving it with verify_paw.sh` starts with `Preconditions:` and uses labeled bullets pairing each action with an exact command and observable result.
4. `Gotchas` lists traps that can waste or invalidate a verification run.

## Features

- [Builder preflight](./builder-preflight.md) covers `sources.lock`, script syntax, `patches/series`, KMI-safe Kconfig fragment invariants, and the SuSFS `ENABLE_LOG=n` guard.
- [CI build gate](./ci-build-gate.md) covers GitHub Actions `build.yml` completion, KMI CRC / symbol gate results, and flashable AnyKernel3 `.zip` artifact presence.
- [Device kernel features](./device-kernel-features.md) covers live `onyx` `uname -r`, `/proc/config.gz`, ADIOS/ZRAM/BBRv3/le9uo/NTSync sysfs nodes, and `dmesg` error audit.
- [Device tuning CLI](./device-tuning-cli.md) covers `/data/adb/service.d/99-paw-tuning.sh` (`--net-status`, `--bypass`, `--tether-ttl`) and the background qdisc watcher.
- [Device DroidSpaces runtime](./device-droidspaces-runtime.md) covers DroidSpaces kernel namespaces, SysV IPC, OverlayFS, `/dev/fuse`, and container storage readiness.
