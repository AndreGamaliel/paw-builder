---
name: verify-paw-kernel
description: "Verify paw-builder and Paw-Kernel (POCO F7 onyx, Pure CLO GKI 6.6) end-to-end: preflight scripts/configs/patches, GitHub Actions KMI CRC & AnyKernel3 build gates, live device kernel features over root ADB, 99-paw-tuning.sh CLI, and DroidSpaces runtime. Reach for this skill after editing configs, patches, local_build.sh, anykernel.sh, or flashing a new Paw-Kernel build."
---

# Verify Paw-Kernel (`paw-builder` + `Paw-Kernel`)

This skill drives the real user-facing surfaces of `paw-builder` (host build pipeline & GitHub Actions `build.yml`) and `Paw-Kernel` (live POCO F7 `onyx` device over root ADB) using the executable harness at `.agents/skills/verify-paw-kernel/scripts/verify_paw.sh`.

Read [`features/README.md`](./features/README.md) before driving any feature.

## Surfaces & Isolation

- **Host builder CLI (`paw-builder`):** `scripts/check_env.sh`, `scripts/fetch_sources.sh`, `scripts/local_build.sh`, `anykernel/anykernel.sh`, `configs/*.fragment`, `patches/series`, and `.github/workflows/build.yml`.
- **Target Android device (`onyx` over root ADB):** Flashed `6.6.*-Paw-CLO` kernel, `/proc/config.gz`, `/sys/*`, `/dev/ntsync`, KernelSU-Next + SuSFS + NoMount, DroidSpaces container runtime, and `/data/adb/service.d/99-paw-tuning.sh`.
- **Isolation rules:**
  - Never run two `local_build.sh` invocations concurrently in the same checkout (`.build/kernel-source` and `out/` are shared mutable paths).
  - Never drive two mutating ADB sessions against the same connected phone simultaneously. Pass `--device <serial>` whenever more than one ADB device is attached.
  - Give every verification run a unique `RUN_ID` (`$(date +%Y%m%d-%H%M%S)-$$`), separate `SCRATCH_DIR="/tmp/paw-verify-scratch-${RUN_ID}"` (disposable), and `EVIDENCE_DIR="/tmp/paw-verify-evidence-${RUN_ID}"` (preserved across cleanup).

## Launch

Paw-Kernel is a CLI build pipeline + flashed kernel target (there is no long-lived local dev server to launch). "Launch" prepares the isolated run directories and verifies readiness before driving any feature:

```bash
REPO_ROOT="$(git rev-parse --show-toplevel)"
HARNESS="${REPO_ROOT}/.agents/skills/verify-paw-kernel/scripts/verify_paw.sh"
RUN_ID="$(date +%Y%m%d-%H%M%S)-$$"
SCRATCH_DIR="/tmp/paw-verify-scratch-${RUN_ID}"
EVIDENCE_DIR="/tmp/paw-verify-evidence-${RUN_ID}"
mkdir -p "$SCRATCH_DIR" "$EVIDENCE_DIR"
```

- **Host-only patch/config launch (optional local dry-run, requires ~4 GiB disk & fetched `.build/`):**
  ```bash
  ./scripts/fetch_sources.sh
  ./scripts/local_build.sh ksunext --patch-only --lto full --hz 300 --name -Paw-CLO
  ```
  Ready when `All required Kconfig options verified =y` and `--patch-only set; stopping before compilation.` appear with exit code `0`.
- **Cloud CI launch (recommended when local RAM+swap < 14 GiB or free disk < 15 GiB):**
  ```bash
  gh workflow run build.yml -R AndreGamaliel/paw-builder \
    -f variant=ksunext -f lto=full -f clang=system -f hz=300 -f kernel_name=-Paw-CLO
  # (Use -f variant=vanilla or -f variant=both when building vanilla)
  ```
- **Device target launch:** Boot the flashed `onyx` device to Android (`sys.boot_completed=1`), unlock once if verifying DroidSpaces FUSE storage, and attach over USB/ADB with root `su` granted to shell.

## Doctor

Run one read-only preflight check before driving any feature (and whenever a run looks off):

```bash
"$HARNESS" doctor --mode both
```

Modes: `--mode host`, `--mode device`, or `--mode both` (default). Pass `--device <serial>` if multiple ADB devices are attached.

Doctor verifies (without mutating repo or phone):
- Repo root, HEAD commit, dirty working tree status, and `sources.lock` URL (`AndreGamaliel/Paw-Kernel`).
- `bash -n` syntax on `scripts/*.sh`, `anykernel/anykernel.sh`, and the embedded `99-paw-tuning.sh` heredoc.
- Local toolchain/RAM/disk via `STRICT=0 ./scripts/check_env.sh` and GitHub CLI (`gh`) auth + latest `build.yml` run state.
- Connected ADB `onyx` device identity (`ro.product.device=onyx`), running kernel (`uname -r` matching `6.6.*-Paw-CLO`), root `su` access, and `/data/adb/service.d/99-paw-tuning.sh` presence.

If `--mode device` or `--mode both` is requested and no rooted `onyx` phone is connected, doctor fails fast with exit code `1` instead of letting feature drives fail ambiguously.

## Drive

Run any mapped feature through `verify_paw.sh run`:

```bash
# 1. Host builder preflight (scripts, fragments, KMI guardrails, patches, sources.lock)
"$HARNESS" run builder-preflight --evidence-dir "$EVIDENCE_DIR" --scratch-dir "$SCRATCH_DIR"

# 2. GitHub Actions build & KMI CRC gate (latest run or specific --run-id / --variant)
"$HARNESS" run ci-build-gate --evidence-dir "$EVIDENCE_DIR" --scratch-dir "$SCRATCH_DIR" [--run-id <id>] [--variant ksunext|vanilla]

# 3. Live device kernel features, sysfs tuning, KSU/SuSFS/NoMount, and dmesg health
"$HARNESS" run device-kernel-features --evidence-dir "$EVIDENCE_DIR" --scratch-dir "$SCRATCH_DIR" [--device <serial>]

# 4. Live device 99-paw-tuning.sh CLI (--net-status, --bypass status, --tether-ttl status)
"$HARNESS" run device-tuning-cli --evidence-dir "$EVIDENCE_DIR" --scratch-dir "$SCRATCH_DIR" [--device <serial>] [--allow-mutate]

# 5. Live device DroidSpaces kernel prerequisites & container FUSE bind check
"$HARNESS" run device-droidspaces-runtime --evidence-dir "$EVIDENCE_DIR" --scratch-dir "$SCRATCH_DIR" [--device <serial>]
```

Consult the corresponding recipe in [`features/`](./features/README.md) for exact preconditions, assertions, and gotchas.

## Evidence

Every `verify_paw.sh run` call writes structured proof under `${EVIDENCE_DIR}/<feature>/`:
- `summary.txt` — timestamp, git HEAD, feature ID, entry point, pass/fail counts, and final exit code.
- `commands.log` — every exact command executed, its stdout/stderr, and its exit code.
- Feature-specific raw captures (e.g., `device_config_subset.txt`, `net_status.txt`, `dmesg_errors.txt`, `ci_run.json`).

**Proof standards:**
- Exercise the real user entry points (`scripts/check_env.sh`, `anykernel/anykernel.sh`, `gh run view`, `/data/adb/service.d/99-paw-tuning.sh`, live `/proc/config.gz` and `/sys/*` on `onyx`) — never fake pass results from source inspection alone.
- Capture both the action and the resulting observed state (for mutations such as `--tether-ttl` under `--allow-mutate`, read back the state file and `iptables` rule, then restore and read back again).
- When `--patch-only` or host-only verification is used as a stand-in for a full flashed boot, explicitly report which on-device runtime steps remain unverified until flashed.
- Never report a skipped or failed check as verified through a different feature.

## Cleanup

Tear down only the scratch directory and any tracked PIDs recorded in `${SCRATCH_DIR}/pids`:

```bash
"$HARNESS" cleanup --scratch-dir "$SCRATCH_DIR"
```

- Cleanup **never** kills processes by name (only PIDs explicitly recorded in `${SCRATCH_DIR}/pids`).
- Cleanup **never** deletes `${EVIDENCE_DIR}` — verify `ls -la "$EVIDENCE_DIR"` after cleanup to confirm proof artifacts survived intact.
- Run cleanup after failed iterations as well.

## Helpers

- **`.agents/skills/verify-paw-kernel/scripts/verify_paw.sh`** (executable): implements `doctor`, `run <feature>`, and `cleanup`. Run `"$HARNESS" --help` for full flags.
