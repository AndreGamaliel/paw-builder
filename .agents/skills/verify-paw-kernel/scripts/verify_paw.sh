#!/usr/bin/env bash
# verify_paw.sh — Executable verification harness for paw-builder & Paw-Kernel (onyx).
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/../../../.." && pwd)"

usage() {
  cat <<'EOF'
Usage:
  verify_paw.sh doctor [--mode host|device|both] [--device <serial>]
  verify_paw.sh run <feature> --evidence-dir <dir> [--scratch-dir <dir>] [--device <serial>] [--run-id <id>] [--variant ksunext|vanilla|any] [--allow-mutate]
  verify_paw.sh cleanup --scratch-dir <dir>

Features:
  builder-preflight         Validate scripts, configs, KMI guardrails, patches/series, sources.lock
  ci-build-gate             Verify GitHub Actions build.yml run status, KMI CRC gate & zip artifact
  device-kernel-features    Verify live onyx kernel config, sysfs, ADIOS/ZRAM/BBRv3/NTSync & dmesg
  device-tuning-cli         Verify /data/adb/service.d/99-paw-tuning.sh CLI & qdisc watcher on device
  device-droidspaces-runtime Verify DroidSpaces kernel namespaces, SysV IPC, OverlayFS & FUSE bind
EOF
}

adb_cmd() {
  if [[ -n "${ADB_SERIAL:-}" ]]; then
    adb -s "$ADB_SERIAL" "$@"
  else
    adb "$@"
  fi
}

adb_su() {
  adb_cmd shell "su -c '$1'" | tr -d '\r'
}

require_onyx_device() {
  command -v adb >/dev/null 2>&1 || { echo "FAIL: adb not installed on host" >&2; return 1; }
  local count
  if [[ -n "${ADB_SERIAL:-}" ]]; then
    adb_cmd get-state >/dev/null 2>&1 || { echo "FAIL: adb device '${ADB_SERIAL}' not connected" >&2; return 1; }
  else
    count="$(adb devices | awk 'NR>1 && $2=="device" {c++} END{print c+0}')"
    if [[ "$count" -eq 0 ]]; then
      echo "FAIL: no adb device connected" >&2
      return 1
    elif [[ "$count" -gt 1 ]]; then
      echo "FAIL: multiple adb devices connected (${count}); pass --device <serial>" >&2
      return 1
    fi
  fi
  local dev uid
  dev="$(adb_cmd shell getprop ro.product.device | tr -d '\r\n ')"
  uid="$(adb_su 'id -u' | tr -d '\r\n ')"
  if [[ "$uid" != "0" ]]; then
    echo "FAIL: root su not available via adb (id -u=${uid})" >&2
    return 1
  fi
  if [[ "$dev" != "onyx" ]]; then
    echo "FAIL: expected ro.product.device=onyx, got '${dev}'" >&2
    return 1
  fi
  return 0
}

do_doctor() {
  local mode="both"
  ADB_SERIAL=""
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --mode) shift; mode="${1:?missing --mode value}" ;;
      --device) shift; ADB_SERIAL="${1:?missing --device value}" ;;
      -h|--help) usage; exit 0 ;;
      *) echo "Unknown doctor option: $1" >&2; exit 2 ;;
    esac
    shift
  done

  local fails=0
  echo "=== verify-paw-kernel doctor (mode=${mode}) ==="
  echo "repo_root=${REPO_ROOT}"

  if [[ "$mode" == "host" || "$mode" == "both" ]]; then
    echo "--- [host] ---"
    local head dirty
    head="$(git -C "$REPO_ROOT" rev-parse --short HEAD 2>/dev/null || echo unknown)"
    dirty="$(git -C "$REPO_ROOT" status --porcelain 2>/dev/null | wc -l | tr -d ' ')"
    echo "git_head=${head} dirty_entries=${dirty}"

    if [[ -f "${REPO_ROOT}/sources.lock" ]]; then
      # shellcheck source=/dev/null
      source "${REPO_ROOT}/sources.lock"
      echo "sources_lock_kernel=${KERNEL_COMMON_URL:-MISSING} (${KERNEL_COMMON_VERSION:-?})"
      [[ "${KERNEL_COMMON_URL:-}" == *"AndreGamaliel/Paw-Kernel"* ]] || { echo "FAIL: unexpected KERNEL_COMMON_URL"; fails=$((fails + 1)); }
    else
      echo "FAIL: sources.lock missing"
      fails=$((fails + 1))
    fi

    for shf in "${REPO_ROOT}"/scripts/*.sh "${REPO_ROOT}/anykernel/anykernel.sh"; do
      if bash -n "$shf" 2>/dev/null; then
        echo "OK: bash -n $(basename "$shf")"
      else
        echo "FAIL: bash -n ${shf}"
        fails=$((fails + 1))
      fi
    done

    if awk '/^    cat << .EOF./{flag=1;next}/^EOF$/{flag=0}flag' "${REPO_ROOT}/anykernel/anykernel.sh" | sh -n 2>/dev/null; then
      echo "OK: embedded 99-paw-tuning.sh sh -n"
    else
      echo "FAIL: embedded 99-paw-tuning.sh sh -n"
      fails=$((fails + 1))
    fi

    if STRICT=0 bash "${REPO_ROOT}/scripts/check_env.sh" system thin >/dev/null 2>&1; then
      echo "OK: check_env.sh executed cleanly"
    else
      echo "WARN: check_env.sh reported missing local tools (CI build still available)"
    fi

    if command -v gh >/dev/null 2>&1 && gh auth status >/dev/null 2>&1; then
      local latest
      latest="$(gh run list -R AndreGamaliel/paw-builder --workflow=build.yml --limit 1 --json databaseId,status,conclusion,headSha --jq '.[0] | "\(.databaseId) \(.status)/\(if (.conclusion // "") == "" then "running" else .conclusion end) \(.headSha[0:7])"' 2>/dev/null || echo none)"
      echo "OK: gh authenticated; latest_ci_run=${latest}"
    else
      echo "WARN: gh not authenticated (ci-build-gate requires gh auth)"
    fi
  fi

  if [[ "$mode" == "device" || "$mode" == "both" ]]; then
    echo "--- [device] ---"
    if require_onyx_device; then
      local kver rom boot tune
      kver="$(adb_su 'uname -r')"
      rom="$(adb_cmd shell getprop ro.build.display.id | tr -d '\r\n')"
      boot="$(adb_cmd shell getprop sys.boot_completed | tr -d '\r\n ')"
      tune="$(adb_su '[ -x /data/adb/service.d/99-paw-tuning.sh ] && echo present || echo missing')"
      echo "OK: device=onyx root=yes boot_completed=${boot}"
      echo "kernel=${kver}"
      echo "rom=${rom}"
      echo "paw_tuning_script=${tune}"
      case "$kver" in
        6.6.*-Paw-CLO*) echo "OK: running Paw-CLO 6.6 kernel" ;;
        *) echo "FAIL: unexpected kernel version '${kver}' (expected 6.6.*-Paw-CLO*)"; fails=$((fails + 1)) ;;
      esac
      [[ "$boot" == "1" ]] || { echo "FAIL: sys.boot_completed=${boot}"; fails=$((fails + 1)); }
    else
      fails=$((fails + 1))
    fi
  fi

  echo "doctor_failures=${fails}"
  [[ "$fails" -eq 0 ]]
}

record_cmd() {
  local label="$1"
  shift
  {
    echo ""
    echo ">>> [${label}] CMD: $*"
  } >> "$CMD_LOG"
  set +e
  "$@" >> "$CMD_LOG" 2>&1
  local rc=$?
  set -e
  echo ">>> [${label}] EXIT=${rc}" >> "$CMD_LOG"
  return "$rc"
}

check_assert() {
  local name="$1"
  shift
  if record_cmd "$name" "$@"; then
    echo "PASS: ${name}" | tee -a "$SUMMARY_FILE"
    PASS_COUNT=$((PASS_COUNT + 1))
  else
    echo "FAIL: ${name}" | tee -a "$SUMMARY_FILE"
    FAIL_COUNT=$((FAIL_COUNT + 1))
  fi
}

run_builder_preflight() {
  check_assert "sources-lock-valid" bash -c "
    set -euo pipefail
    source '${REPO_ROOT}/sources.lock'
    [[ \"\$KERNEL_COMMON_URL\" == *'AndreGamaliel/Paw-Kernel'* ]]
    [[ -n \"\$KERNEL_COMMON_REF\" ]]
    [[ -n \"\$NOMOUNT_REF\" ]]
    echo \"KERNEL_COMMON_VERSION=\$KERNEL_COMMON_VERSION REF=\$KERNEL_COMMON_REF NOMOUNT_REF=\$NOMOUNT_REF\"
  "

  check_assert "shell-syntax-all-scripts" bash -c "
    set -euo pipefail
    for f in '${REPO_ROOT}'/scripts/*.sh '${REPO_ROOT}'/scripts/lib/*.sh '${REPO_ROOT}/anykernel/anykernel.sh'; do
      [[ -f \"\$f\" ]] || continue
      bash -n \"\$f\"
      echo \"syntax ok: \$f\"
    done
    awk '/^    cat << .EOF./{flag=1;next}/^EOF$/{flag=0}flag' '${REPO_ROOT}/anykernel/anykernel.sh' | sh -n
    echo 'syntax ok: embedded 99-paw-tuning.sh'
  "

  check_assert "patch-series-files-exist" bash -c "
    set -euo pipefail
    count=0
    while read -r p _cfg _sym; do
      [[ -z \"\$p\" || \"\$p\" == \#* ]] && continue
      [[ -s \"${REPO_ROOT}/patches/\$p\" ]] || { echo \"missing or empty patch: \$p\"; exit 1; }
      count=\$((count + 1))
    done < '${REPO_ROOT}/patches/series'
    echo \"verified \${count} patches in patches/series\"
  "

  check_assert "kmi-safety-config-fragments" python3 - "${REPO_ROOT}/configs" <<'PYEOF'
import pathlib, re, sys

cfg_dir = pathlib.Path(sys.argv[1])
forbidden_disable = {"CONFIG_SLUB_DEBUG", "CONFIG_SCHED_DEBUG"}
forbidden_enable = {"CONFIG_CGROUP_PIDS", "CONFIG_CGROUP_DEVICE", "CONFIG_CFS_BANDWIDTH"}
seen = {}
errors = []

for frag in sorted(cfg_dir.glob("*.fragment")):
    for lineno, raw in enumerate(frag.read_text().splitlines(), 1):
        line = raw.strip()
        if not line:
            continue
        m_dis = re.match(r'^#\s*(CONFIG_[A-Z0-9_]+)\s+is not set$', line)
        m_set = re.match(r'^(CONFIG_[A-Z0-9_]+)=(.+)$', line)
        if m_dis:
            k, v = m_dis.group(1), "n"
            if k in forbidden_disable:
                errors.append(f"{frag.name}:{lineno}: disabling {k} breaks GKI KMI CRCs")
        elif m_set:
            k, v = m_set.group(1), m_set.group(2)
            if k in forbidden_enable and v == "y":
                errors.append(f"{frag.name}:{lineno}: enabling {k}=y breaks GKI KMI CRCs")
        else:
            continue
        if k in seen and seen[k][0] != v:
            errors.append(f"conflicting {k}: {seen[k][1]}={seen[k][0]} vs {frag.name}:{lineno}={v}")
        seen[k] = (v, f"{frag.name}:{lineno}")

required = [
    ("CONFIG_LTO_CLANG_FULL", "y"),
    ("CONFIG_HZ_300", "y"),
    ("CONFIG_BPF_UNPRIV_DEFAULT_OFF", "y"),
    ("CONFIG_WQ_POWER_EFFICIENT_DEFAULT", "y"),
    ("CONFIG_MQ_IOSCHED_DEFAULT_ADIOS", "y"),
    ("CONFIG_DEFAULT_BBR", "y"),
    ("CONFIG_DEFAULT_FQ", "y"),
    ("CONFIG_NTSYNC", "y"),
    ("CONFIG_GKI_BYPASS_CHARGING", "y"),
    ("CONFIG_NOMOUNT", "y"),
    ("CONFIG_KSU_SUSFS", "y"),
    ("CONFIG_KSU_SUSFS_ENABLE_LOG", "n"),
]
for k, exp in required:
    got = seen.get(k, (None, None))[0]
    if got != exp:
        errors.append(f"expected {k}={exp}, got {got}")

if errors:
    for e in errors:
        print("ERROR:", e)
    sys.exit(1)
print(f"OK: {len(seen)} fragment symbols audited; 0 KMI hazards, 0 conflicts, {len(required)}/{len(required)} required keys matched")
PYEOF

  check_assert "susfs-enable-log-n-stub-guard" grep -q "SUSFS_LOGI_RL" "${REPO_ROOT}/scripts/local_build.sh"

  check_assert "variant-support-wiring" bash -c "
    set -euo pipefail
    grep -q 'ksunext|vanilla' '${REPO_ROOT}/scripts/local_build.sh'
    grep -q 'vanilla' '${REPO_ROOT}/.github/workflows/build.yml'
    grep -q 'Paw-CLO-\${{ matrix.variant }}-' '${REPO_ROOT}/.github/workflows/build.yml'
    echo 'local_build.sh and build.yml wired for ksunext + vanilla'
  "
}

run_ci_build_gate() {
  local target_run="${GH_RUN_ID:-}"
  if [[ -z "$target_run" ]]; then
    target_run="$(gh run list -R AndreGamaliel/paw-builder --workflow=build.yml --limit 1 --json databaseId --jq '.[0].databaseId')"
  fi
  [[ -n "$target_run" ]] || { echo "FAIL: no build.yml workflow runs found" | tee -a "$SUMMARY_FILE"; FAIL_COUNT=$((FAIL_COUNT + 1)); return; }

  local meta_file="${FEAT_EVIDENCE}/ci_run_${target_run}.json"
  check_assert "ci-fetch-run-metadata" bash -c "
    set -euo pipefail
    gh run view '${target_run}' -R AndreGamaliel/paw-builder \
      --json databaseId,status,conclusion,headSha,url,jobs,createdAt,updatedAt > '${meta_file}'
    cat '${meta_file}'
  "

  check_assert "ci-run-succeeded" python3 - "$meta_file" <<'PYEOF'
import json, sys
d = json.load(open(sys.argv[1]))
print(f"run={d['databaseId']} status={d['status']} conclusion={d['conclusion']} sha={d['headSha'][:7]} url={d['url']}")
if d["status"] != "completed":
    print("Run is still in progress (not yet completed).")
    sys.exit(1)
if d["conclusion"] != "success":
    print(f"Run failed with conclusion={d['conclusion']}")
    sys.exit(1)
PYEOF

  local art_pat='^Paw-CLO-(ksunext|vanilla)-'
  if [[ -n "${TARGET_VARIANT:-}" && "${TARGET_VARIANT}" != "any" ]]; then
    art_pat="^Paw-CLO-${TARGET_VARIANT}-"
  fi
  check_assert "ci-artifact-zip-present" bash -c "
    set -euo pipefail
    arts=\$(gh api 'repos/AndreGamaliel/paw-builder/actions/runs/${target_run}/artifacts' --jq '.artifacts[] | \"\(.name) (\(.size_in_bytes) bytes)\"')
    echo \"\$arts\"
    echo \"\$arts\" | grep -Eq '${art_pat}'
  "
}

adb_su_script() {
  adb_cmd shell "su -c sh" | tr -d '\r'
}

_assert_device_uname() {
  local kver
  kver="$(adb_su 'uname -r')"
  echo "uname -r = ${kver}"
  [[ "$kver" == 6.6.*-Paw-CLO* ]]
}

_assert_device_config() {
  local cfg_out="$1"
  adb_su 'zcat /proc/config.gz' > "${SCRATCH_DIR}/config.txt"
  grep -E '^(# )?CONFIG_(LTO_CLANG_FULL|HZ_300|MQ_IOSCHED_DEFAULT_ADIOS|KCOMPRESSD|TCP_CONG_BBR|TCP_CONG_BRUTAL|DEFAULT_FQ|NTSYNC|GKI_BYPASS_CHARGING|BOEFFLA_WL_BLOCKER|NOMOUNT|KSU|KSU_SUSFS|SYSVIPC|OVERLAY_FS|ZRAM_DEF_COMP_ZSTD|BPF_UNPRIV_DEFAULT_OFF|WQ_POWER_EFFICIENT_DEFAULT)=' "${SCRATCH_DIR}/config.txt" > "$cfg_out" || true
  cat "$cfg_out"
  local req
  for req in CONFIG_LTO_CLANG_FULL CONFIG_HZ_300 CONFIG_MQ_IOSCHED_DEFAULT_ADIOS CONFIG_KCOMPRESSD CONFIG_TCP_CONG_BBR CONFIG_TCP_CONG_BRUTAL CONFIG_DEFAULT_FQ CONFIG_NTSYNC CONFIG_GKI_BYPASS_CHARGING CONFIG_BOEFFLA_WL_BLOCKER CONFIG_NOMOUNT CONFIG_SYSVIPC CONFIG_OVERLAY_FS CONFIG_ZRAM_DEF_COMP_ZSTD; do
    grep -qx "${req}=y" "${SCRATCH_DIR}/config.txt" || { echo "MISSING: ${req}=y"; return 1; }
  done
  if [[ "${TARGET_VARIANT:-ksunext}" == "vanilla" ]]; then
    for forbidden in CONFIG_KSU CONFIG_KSU_SUSFS; do
      if grep -qx "${forbidden}=y" "${SCRATCH_DIR}/config.txt"; then
        echo "UNEXPECTED on vanilla: ${forbidden}=y"
        return 1
      fi
    done
  else
    for req in CONFIG_KSU CONFIG_KSU_SUSFS; do
      grep -qx "${req}=y" "${SCRATCH_DIR}/config.txt" || { echo "MISSING: ${req}=y"; return 1; }
    done
  fi
}

_assert_device_sysfs() {
  adb_su_script <<'DEVEOF'
set -e
echo "sched_sda=$(cat /sys/block/sda/queue/scheduler)"
echo "ra_sda=$(cat /sys/block/sda/queue/read_ahead_kb)"
echo "zram_alg=$(cat /sys/block/zram0/comp_algorithm)"
echo "tcp_cc=$(cat /proc/sys/net/ipv4/tcp_congestion_control)"
echo "qdisc=$(cat /proc/sys/net/core/default_qdisc)"
echo "wm_boost=$(cat /proc/sys/vm/watermark_boost_factor)"
echo "le9uo=$(cat /proc/sys/vm/workingset_protection)"
echo "bpf_unpriv=$(cat /proc/sys/kernel/unprivileged_bpf_disabled)"
echo "wq_pe=$(cat /sys/module/workqueue/parameters/power_efficient)"
ls -l /dev/ntsync
grep -q '\[adios\]' /sys/block/sda/queue/scheduler
grep -q '\[zstd\]' /sys/block/zram0/comp_algorithm
[ "$(cat /proc/sys/net/ipv4/tcp_congestion_control)" = "bbr" ]
[ "$(cat /proc/sys/net/core/default_qdisc)" = "fq" ]
[ "$(cat /proc/sys/vm/watermark_boost_factor)" = "0" ]
[ "$(cat /proc/sys/vm/workingset_protection)" = "1" ]
DEVEOF
}

_assert_device_dmesg() {
  local dmesg_out="$1"
  local warn_out="${FEAT_EVIDENCE}/dmesg_warnings.txt"
  local raw
  raw="$(adb_su 'dmesg')"
  printf '%s\n' "$raw" | grep -E '(Kernel panic|Internal error:|Unable to handle kernel|BUG: |Oops:|KASAN:|KFENCE:)' > "$dmesg_out" || true
  printf '%s\n' "$raw" | grep -E '(WARNING: CPU:|Call trace:)' > "$warn_out" || true
  echo "fatal_lines=$(wc -l < "$dmesg_out" | tr -d ' ') nonfatal_warn_lines=$(wc -l < "$warn_out" | tr -d ' ')"
  cat "$dmesg_out"
  [[ ! -s "$dmesg_out" ]]
}

run_device_kernel_features() {
  require_onyx_device || { echo "FAIL: onyx device precondition unmet" | tee -a "$SUMMARY_FILE"; FAIL_COUNT=$((FAIL_COUNT + 1)); return; }

  local cfg_out="${FEAT_EVIDENCE}/device_config_subset.txt"
  local dmesg_out="${FEAT_EVIDENCE}/dmesg_errors.txt"

  check_assert "device-uname-paw-clo" _assert_device_uname
  check_assert "device-proc-config-core-features" _assert_device_config "$cfg_out"
  check_assert "device-runtime-sysfs-and-nodes" _assert_device_sysfs
  check_assert "device-dmesg-no-panic-oops-bug" _assert_device_dmesg "$dmesg_out"
}

_assert_tuning_net_status() {
  local out="$1"
  adb_su '/data/adb/service.d/99-paw-tuning.sh --net-status' | tee "$out"
  grep -q 'cc=bbr default_qdisc=fq' "$out"
}

_assert_tuning_bypass_status() {
  local out="$1"
  adb_su '/data/adb/service.d/99-paw-tuning.sh --bypass status' | tee "$out"
  grep -q 'backend=gki_bypass_chg' "$out"
}

_assert_tuning_ttl_status() {
  local out="$1"
  adb_su '/data/adb/service.d/99-paw-tuning.sh --tether-ttl status' | tee "$out"
  grep -qE '^tether_ttl65=(on|off)$' "$out"
}

_assert_tuning_watcher() {
  adb_su_script <<'DEVEOF'
set -e
pid=$(cat /data/adb/.paw_net_watcher.pid 2>/dev/null | tr -d '\r\n ')
echo "watcher_pid=$pid"
[ -n "$pid" ] && [ -d "/proc/$pid" ] && grep -q '99-paw-tuning.sh' "/proc/$pid/cmdline"
DEVEOF
}

_assert_tuning_ttl_roundtrip() {
  local orig restore after
  orig="$(adb_su '/data/adb/service.d/99-paw-tuning.sh --tether-ttl status' | tr -d '\r\n ')"
  restore="off"
  [[ "$orig" == "tether_ttl65=on" ]] && restore="on"
  adb_su '/data/adb/service.d/99-paw-tuning.sh --tether-ttl on'
  local rc=0
  adb_su 'iptables -t mangle -C POSTROUTING -o rmnet_data+ -j TTL --ttl-set 65 && echo iptables_ttl65_ok' || rc=$?
  adb_su "/data/adb/service.d/99-paw-tuning.sh --tether-ttl ${restore}"
  after="$(adb_su '/data/adb/service.d/99-paw-tuning.sh --tether-ttl status' | tr -d '\r\n ')"
  echo "orig=${orig} after=${after}"
  [[ "$rc" -eq 0 && "$after" == "$orig" ]]
}

run_device_tuning_cli() {
  require_onyx_device || { echo "FAIL: onyx device precondition unmet" | tee -a "$SUMMARY_FILE"; FAIL_COUNT=$((FAIL_COUNT + 1)); return; }

  local net_out="${FEAT_EVIDENCE}/net_status.txt"
  local bypass_out="${FEAT_EVIDENCE}/bypass_status.txt"
  local ttl_out="${FEAT_EVIDENCE}/tether_ttl_status.txt"

  check_assert "tuning-cli-net-status" _assert_tuning_net_status "$net_out"
  check_assert "tuning-cli-bypass-status" _assert_tuning_bypass_status "$bypass_out"
  check_assert "tuning-cli-tether-ttl-status" _assert_tuning_ttl_status "$ttl_out"
  check_assert "tuning-net-watcher-alive" _assert_tuning_watcher

  if [[ "${ALLOW_MUTATE:-0}" == "1" ]]; then
    check_assert "tuning-cli-tether-ttl-roundtrip" _assert_tuning_ttl_roundtrip
  fi
}

_assert_droidspaces_ns() {
  local out="$1"
  adb_su_script <<'DEVEOF' | tee "$out"
set -e
ls /proc/self/ns/ipc /proc/self/ns/mnt /proc/self/ns/net /proc/self/ns/pid /proc/self/ns/user /proc/self/ns/uts
ls -l /dev/fuse
grep -qw overlay /proc/filesystems && echo overlayfs=ok
[ -d /proc/sysvipc ] && echo sysvipc=ok
DEVEOF
}

_assert_droidspaces_storage() {
  adb_su_script <<'DEVEOF'
set -e
if [ ! -d /mnt/Droidspaces ]; then
  echo "No /mnt/Droidspaces container root present on device"
  exit 1
fi
cname=$(ls -1 /mnt/Droidspaces | head -n1)
echo "container=$cname"
mount | grep -E ' /storage/emulated ' | head -n3
[ -d /storage/emulated/0/Android ] && echo "host_fuse_storage=ok"
DEVEOF
}

run_device_droidspaces_runtime() {
  require_onyx_device || { echo "FAIL: onyx device precondition unmet" | tee -a "$SUMMARY_FILE"; FAIL_COUNT=$((FAIL_COUNT + 1)); return; }

  local ds_out="${FEAT_EVIDENCE}/droidspaces_probe.txt"
  check_assert "droidspaces-kernel-namespaces-and-ipc" _assert_droidspaces_ns "$ds_out"
  check_assert "droidspaces-container-fuse-storage" _assert_droidspaces_storage
}

do_run() {
  local feature="${1:-}"
  shift || true
  [[ -n "$feature" ]] || { usage; exit 2; }

  EVIDENCE_DIR=""
  SCRATCH_DIR=""
  ADB_SERIAL=""
  GH_RUN_ID=""
  TARGET_VARIANT=""
  ALLOW_MUTATE=0

  while [[ $# -gt 0 ]]; do
    case "$1" in
      --evidence-dir) shift; EVIDENCE_DIR="${1:?missing --evidence-dir}" ;;
      --scratch-dir)  shift; SCRATCH_DIR="${1:?missing --scratch-dir}" ;;
      --device)       shift; ADB_SERIAL="${1:?missing --device}" ;;
      --run-id)       shift; GH_RUN_ID="${1:?missing --run-id}" ;;
      --variant)      shift; TARGET_VARIANT="${1:?missing --variant}" ;;
      --allow-mutate) ALLOW_MUTATE=1 ;;
      -h|--help)      usage; exit 0 ;;
      *) echo "Unknown run option: $1" >&2; exit 2 ;;
    esac
    shift
  done

  [[ -n "$EVIDENCE_DIR" ]] || { echo "Error: --evidence-dir is required" >&2; exit 2; }
  [[ -n "$SCRATCH_DIR" ]] || SCRATCH_DIR="/tmp/paw-verify-scratch-$$"

  FEAT_EVIDENCE="${EVIDENCE_DIR}/${feature}"
  mkdir -p "$FEAT_EVIDENCE" "$SCRATCH_DIR"
  CMD_LOG="${FEAT_EVIDENCE}/commands.log"
  SUMMARY_FILE="${FEAT_EVIDENCE}/summary.txt"

  PASS_COUNT=0
  FAIL_COUNT=0

  {
    echo "feature=${feature}"
    echo "timestamp=$(date -Iseconds)"
    echo "repo_head=$(git -C "$REPO_ROOT" rev-parse --short HEAD 2>/dev/null || echo unknown)"
    echo "evidence_dir=${FEAT_EVIDENCE}"
  } > "$SUMMARY_FILE"
  : > "$CMD_LOG"

  case "$feature" in
    builder-preflight)          run_builder_preflight ;;
    ci-build-gate)              run_ci_build_gate ;;
    device-kernel-features)     run_device_kernel_features ;;
    device-tuning-cli)          run_device_tuning_cli ;;
    device-droidspaces-runtime) run_device_droidspaces_runtime ;;
    *) echo "Unknown feature: ${feature}" >&2; usage; exit 2 ;;
  esac

  {
    echo "pass=${PASS_COUNT}"
    echo "fail=${FAIL_COUNT}"
  } | tee -a "$SUMMARY_FILE"

  [[ "$FAIL_COUNT" -eq 0 ]]
}

do_cleanup() {
  local scratch=""
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --scratch-dir) shift; scratch="${1:?missing --scratch-dir}" ;;
      -h|--help) usage; exit 0 ;;
      *) echo "Unknown cleanup option: $1" >&2; exit 2 ;;
    esac
    shift
  done

  [[ -n "$scratch" ]] || { echo "Error: --scratch-dir is required" >&2; exit 2; }
  case "$scratch" in
    /tmp/paw-verify-scratch-*) ;;
    *) echo "Refusing to delete unexpected scratch path: ${scratch}" >&2; exit 2 ;;
  esac

  if [[ -f "${scratch}/pids" ]]; then
    while read -r pid; do
      [[ -n "$pid" ]] && kill "$pid" 2>/dev/null || true
    done < "${scratch}/pids"
  fi
  rm -rf "$scratch"
  echo "Cleanup removed scratch dir: ${scratch} (evidence untouched)"
}

cmd="${1:-}"
shift || true
case "$cmd" in
  doctor)  do_doctor "$@" ;;
  run)     do_run "$@" ;;
  cleanup) do_cleanup "$@" ;;
  -h|--help|"") usage ;;
  *) echo "Unknown command: ${cmd}" >&2; usage; exit 2 ;;
esac
