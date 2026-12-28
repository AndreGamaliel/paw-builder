---
description: Guardrails for Paw-Kernel (POCO F7 onyx, Pure CLO GKI 6.6) builds, KMI safety, and verification.
---

# paw-builder Rules

## GKI KMI CRC Invariants (Non-Negotiable)
- Never disable `CONFIG_SLUB_DEBUG` or `CONFIG_SCHED_DEBUG` in any fragment; both change core struct layouts and break Android 15 GKI `module_layout` CRCs required by stock `/vendor_dlkm` modules across HOS3, HOS4, COS17, and AOSP.
- Never enable `CONFIG_CGROUP_PIDS`, `CONFIG_CGROUP_DEVICE`, or `CONFIG_CFS_BANDWIDTH` in `configs/droidspaces.fragment`.
- Any new required Kconfig option added to `configs/*.fragment` must also be checked in `REQUIRED_CFGS` inside `scripts/local_build.sh`.

## Build & CI Workflow
- Do not run Full LTO (`--lto full`) locally on low-RAM laptops (<14 GiB RAM+swap or <15 GiB free disk). Commit, push, and trigger GitHub Actions:
  `gh workflow run build.yml -R AndreGamaliel/paw-builder -f variant=<ksunext|vanilla|both> -f lto=full -f clang=system -f hz=300 -f kernel_name=-Paw-CLO`
- When a parallel CI build (`make -j3`) fails, do not rely on the tail of the job log. Download the `build-log-<variant>` artifact and grep for `error:`.
- Whenever editing `anykernel/anykernel.sh`, syntax-check both the outer script (`bash -n anykernel/anykernel.sh`) and the embedded `99-paw-tuning.sh` heredoc (`sh -n`).

## Verification
- After modifying configs, scripts, patches, or flashing a new build onto `onyx`, run `.agents/skills/verify-paw-kernel/scripts/verify_paw.sh` (see `.agents/skills/verify-paw-kernel/SKILL.md`).
