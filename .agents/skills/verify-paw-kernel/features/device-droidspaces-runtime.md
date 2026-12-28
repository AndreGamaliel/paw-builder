# Device DroidSpaces runtime

Device DroidSpaces runtime verifies that Paw-Kernel provides every Linux container primitive required by DroidSpaces (`SYSVIPC`, namespaces `ipc`/`mnt`/`net`/`pid`/`user`/`uts`, `overlayfs`, `/dev/fuse`) and that the host Android FUSE storage mount used by containers is live and accessible.

## Sub-features

- `droidspaces-ns-ipc` confirms all 6 container namespaces, `/proc/sysvipc`, `overlay` filesystem support, and `/dev/fuse` exist in the running kernel.
- `droidspaces-storage` confirms `/mnt/Droidspaces` is present and host `/storage/emulated/0/Android` is backed by live FUSE storage (not an empty pre-unlock `tmpfs` stub).

## How to get to it (user POV)

- Install and enable the DroidSpaces KernelSU module with a container (for example `ubuntu`) under `/mnt/Droidspaces/`.
- Start the container and access `/storage/emulated/0` or run `systemd` services inside it.

## Driving it with verify_paw.sh

Preconditions:

- A rooted POCO F7 (`onyx`) running `6.6.*-Paw-CLO*` with DroidSpaces installed is connected over ADB.
- The phone has been unlocked at least once after boot so credential-encrypted storage (`/storage/emulated/0/Android`) is mounted via FUSE.
- `"$HARNESS" doctor --mode device` reports `doctor_failures=0`.

- **Run DroidSpaces kernel & storage check.** Execute `"$HARNESS" run device-droidspaces-runtime --evidence-dir "$EVIDENCE_DIR" --scratch-dir "$SCRATCH_DIR"`. Exit code `0` confirms both `droidspaces-kernel-namespaces-and-ipc` and `droidspaces-container-fuse-storage` passed.
- **Inspect proof.** Run `cat "$EVIDENCE_DIR/device-droidspaces-runtime/droidspaces_probe.txt"` and `cat "$EVIDENCE_DIR/device-droidspaces-runtime/summary.txt"`. `summary.txt` records `pass=2` and `fail=0`.

## Gotchas

- If the phone has just rebooted and has **not** been unlocked yet (Direct Boot / pre-CE), `/storage/emulated/0/Android` will not exist yet and `droidspaces-container-fuse-storage` will fail with an unmet precondition. Unlock the phone and wait for FUSE to mount rather than weakening the check.
- If DroidSpaces is not installed on the target device, `/mnt/Droidspaces` will be absent; report `droidspaces-container-fuse-storage` as blocked by unmet precondition instead of skipping it silently.
- Kernel `CONFIG_CGROUP_PIDS`, `CONFIG_CGROUP_DEVICE`, and `CONFIG_CFS_BANDWIDTH` are intentionally disabled in `configs/droidspaces.fragment` to preserve Android 15 GKI KMI CRCs; do not flag their absence as a failure.
