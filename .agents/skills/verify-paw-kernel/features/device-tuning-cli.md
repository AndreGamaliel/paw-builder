# Device tuning CLI

Device tuning CLI verifies that `/data/adb/service.d/99-paw-tuning.sh` (installed automatically by `anykernel/anykernel.sh`) responds accurately to its documented root CLI flags (`--net-status`, `--bypass status`, `--tether-ttl status`), keeps its background qdisc watcher alive, and optionally performs a safe, self-restoring `--tether-ttl` round-trip check.

## Sub-features

- `tuning-net-status` confirms `--net-status` prints `cc=bbr default_qdisc=fq` and active network qdiscs.
- `tuning-bypass-status` confirms `--bypass status` detects the kernel `gki_bypass_chg` backend and battery state.
- `tuning-tether-ttl-status` confirms `--tether-ttl status` reports a valid `on`/`off` state.
- `tuning-watcher-alive` verifies `/data/adb/.paw_net_watcher.pid` points to a live `99-paw-tuning.sh` process.
- `tuning-tether-ttl-roundtrip` (opt-in via `--allow-mutate`) enables TTL=65, verifies the live `iptables -t mangle` rule exists, restores the exact original state, and confirms restoration.

## How to get to it (user POV)

- Run `su -c "/data/adb/service.d/99-paw-tuning.sh --net-status"` in Termux or ADB.
- Run `su -c "/data/adb/service.d/99-paw-tuning.sh --bypass <on|off|status>"`.
- Run `su -c "/data/adb/service.d/99-paw-tuning.sh --tether-ttl <on|off|status>"`.

## Driving it with verify_paw.sh

Preconditions:

- A rooted POCO F7 (`onyx`) running `6.6.*-Paw-CLO*` with `/data/adb/service.d/99-paw-tuning.sh` installed is connected over ADB.
- `"$HARNESS" doctor --mode device` reports `paw_tuning_script=present` and `doctor_failures=0`.

- **Read-only CLI & watcher check.** Run `"$HARNESS" run device-tuning-cli --evidence-dir "$EVIDENCE_DIR" --scratch-dir "$SCRATCH_DIR"`. Exit code `0` confirms `tuning-cli-net-status`, `tuning-cli-bypass-status`, `tuning-cli-tether-ttl-status`, and `tuning-net-watcher-alive` all pass.
- **Optional mutating round-trip check.** Run `"$HARNESS" run device-tuning-cli --allow-mutate --evidence-dir "$EVIDENCE_DIR" --scratch-dir "$SCRATCH_DIR"`. Exit code `0` confirms `--tether-ttl on` inserts the `rmnet_data+` `TTL --ttl-set 65` mangle rule and cleanly restores the original setting.
- **Inspect proof.** Run `cat "$EVIDENCE_DIR/device-tuning-cli/net_status.txt"`, `cat "$EVIDENCE_DIR/device-tuning-cli/bypass_status.txt"`, and `cat "$EVIDENCE_DIR/device-tuning-cli/summary.txt"`.

## Gotchas

- Do **not** toggle `--bypass on` blindly during automated verification if the user's phone is unplugged or actively charging at low battery; keep bypass verification read-only (`--bypass status`) unless explicitly testing charging hardware.
- On older flashed builds (before commit `9fcff41`), `netd` may revert an already-up `rmnet_data2` bearer to `fq_codel` until `--net-apply` is run manually or the updated 60s periodic watcher is flashed.
- If `/data/adb` was inaccessible when AnyKernel3 flashed, `99-paw-tuning.sh` will be missing and `doctor` will flag `paw_tuning_script=missing`.
