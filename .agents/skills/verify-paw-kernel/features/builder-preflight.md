# Builder preflight

Builder preflight validates that `paw-builder`'s lockfile, shell scripts, embedded AnyKernel3 tuning script, patch series, and Kconfig fragments are syntactically valid and free of GKI KMI-breaking config hazards before spending 20–45 minutes compiling a Full LTO kernel.

## Sub-features

- `preflight-sources` confirms `sources.lock` points to `AndreGamaliel/Paw-Kernel` with pinned kernel and NoMount commits.
- `preflight-shell` syntax-checks `scripts/*.sh`, `scripts/lib/*.sh`, `anykernel/anykernel.sh`, and the embedded `99-paw-tuning.sh` heredoc.
- `preflight-patches` verifies every non-comment entry in `patches/series` resolves to a non-empty patch file.
- `preflight-kmi-fragments` audits `configs/*.fragment` for duplicate/conflicting keys, forbidden KMI-breaking toggles (`CONFIG_SLUB_DEBUG=n`, `CONFIG_SCHED_DEBUG=n`, `CONFIG_CGROUP_PIDS=y`, `CONFIG_CGROUP_DEVICE=y`, `CONFIG_CFS_BANDWIDTH=y`), and required Paw-Kernel options.
- `preflight-susfs-guard` confirms `scripts/local_build.sh` carries the `SUSFS_LOGI_RL` no-op stub guard required when `CONFIG_KSU_SUSFS_ENABLE_LOG` is disabled.
- `preflight-variant-wiring` confirms both `scripts/local_build.sh` and `.github/workflows/build.yml` support `ksunext` and `vanilla` variants cleanly.

## How to get to it (user POV)

- Run `./scripts/check_env.sh` and `./scripts/local_build.sh ksunext --patch-only` before a local build.
- Push changes to `AndreGamaliel/paw-builder` and dispatch `.github/workflows/build.yml`.
- Run `.agents/skills/verify-paw-kernel/scripts/verify_paw.sh run builder-preflight --evidence-dir "$EVIDENCE_DIR" --scratch-dir "$SCRATCH_DIR"`.

## Driving it with verify_paw.sh

Preconditions:

- Current working directory is the `paw-builder` repository root.
- `bash`, `awk`, `grep`, and `python3` are available on `PATH`.
- `"$HARNESS" doctor --mode host` reports `doctor_failures=0`.

- **Run preflight suite.** Execute `"$HARNESS" run builder-preflight --evidence-dir "$EVIDENCE_DIR" --scratch-dir "$SCRATCH_DIR"`. Exit code `0` and stdout print `PASS:` for all 6 sub-checks (`sources-lock-valid`, `shell-syntax-all-scripts`, `patch-series-files-exist`, `kmi-safety-config-fragments`, `susfs-enable-log-n-stub-guard`, `variant-support-wiring`).
- **Inspect proof.** Run `cat "$EVIDENCE_DIR/builder-preflight/summary.txt"` and `cat "$EVIDENCE_DIR/builder-preflight/commands.log"`. `summary.txt` shows `pass=6` and `fail=0`; `commands.log` records the fragment count and patch count audited.
- **Optional local patch dry-run (when `.build/` is populated).** Run `./scripts/local_build.sh ksunext --patch-only --lto full --hz 300 --name -Paw-CLO` (or `vanilla` for no-root). Exit code `0` confirms zero-fuzz patch application and `olddefconfig` retention of every `REQUIRED_CFGS` entry.

## Gotchas

- `bash -n anykernel/anykernel.sh` alone does **not** syntax-check the `99-paw-tuning.sh` script inside the `cat << 'EOF'` heredoc; `verify_paw.sh` extracts and runs `sh -n` on that embedded body explicitly.
- Passing `builder-preflight` does not test upstream `KernelSU-Next` or `susfs4ksu` compilation (those repos track floating branches in `sources.lock`); follow up with `ci-build-gate` or `--patch-only` + compile.
- Disabling `CONFIG_SLUB_DEBUG` or `CONFIG_SCHED_DEBUG` in any fragment breaks Android 15 GKI `module_layout` CRCs; never relax `forbidden_disable` to make a test pass.
