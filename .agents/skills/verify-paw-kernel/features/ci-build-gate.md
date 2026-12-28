# CI build gate

CI build gate verifies that the GitHub Actions `build.yml` workflow on `AndreGamaliel/paw-builder` completes cleanly, passes both `System.map` feature symbol probes and the Android 15 GKI KMI CRC gate (`abi_gki_aarch64.stg`), and publishes a flashable AnyKernel3 `.zip` + `.sha256` artifact.

## Sub-features

- `ci-metadata` fetches run status, conclusion, commit SHA, and job URL from GitHub Actions.
- `ci-success` asserts the workflow run reached `status=completed` and `conclusion=success`.
- `ci-artifact` confirms the `Paw-CLO-<variant>-*` (`ksunext` or `vanilla`) AnyKernel3 `.zip` artifact is uploaded and non-empty.

## How to get to it (user POV)

- Trigger `Build Paw-Kernel (POCO F7 onyx / Pure CLO GKI 6.6)` from the GitHub Actions UI or via `gh workflow run build.yml -R AndreGamaliel/paw-builder -f variant=<ksunext|vanilla|both> -f lto=full -f clang=system -f hz=300 -f kernel_name=-Paw-CLO`.
- Inspect the run status and download the flashable zip from `https://github.com/AndreGamaliel/paw-builder/actions`.

## Driving it with verify_paw.sh

Preconditions:

- `gh` CLI is installed and authenticated (`gh auth status` exits `0`) with read access to `AndreGamaliel/paw-builder`.
- A `build.yml` run has completed (or pass `--run-id <id>` to inspect a specific run).

- **Check latest or targeted CI run.** Run `"$HARNESS" run ci-build-gate --evidence-dir "$EVIDENCE_DIR" --scratch-dir "$SCRATCH_DIR"` (optionally add `--run-id <id>` and `--variant <ksunext|vanilla>`). Exit code `0` proves `ci-fetch-run-metadata`, `ci-run-succeeded`, and `ci-artifact-zip-present` all passed.
- **Inspect captured metadata.** Run `cat "$EVIDENCE_DIR/ci-build-gate/summary.txt"` and `ls -la "$EVIDENCE_DIR/ci-build-gate/"`. The directory contains `ci_run_<id>.json`, `commands.log`, and `summary.txt` with `pass=3` and `fail=0`.
- **Download flashable zip (optional next step).** Run `gh run download <id> -R AndreGamaliel/paw-builder -n Paw-CLO-<variant>-fulllto-300hz` and verify `sha256sum -c Paw-CLO-<variant>-*.zip.sha256`.

## Gotchas

- If a Full LTO workflow run is still executing (typically 25–45 minutes), `ci-run-succeeded` intentionally fails with `Run is still in progress` rather than reporting a false pass. Wait for completion and re-run.
- When a run fails, GitHub Actions uploads `build-log-<variant>` instead of `Paw-CLO-<variant>-*`. Download that log artifact and grep for `error:` rather than trusting only the tail of parallel `make -j3` output.
- Verify that `headSha` in `ci_run_<id>.json` matches the commit you intend to test; checking an older successful run does not verify a newer unbuilt commit.
