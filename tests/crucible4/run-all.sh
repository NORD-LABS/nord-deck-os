#!/usr/bin/env bash
# PROJECT MOSS — Crucible IV runner: executes every tests/crucible4/*
# scenario and emits per-scenario PASS/FAIL/BLOCKED/SKIPPED lines plus a
# JSON summary (results/crucible4-<ts>.json).
#
# Contract (docs/moss/CRUCIBLE-IV-PLAN.md):
#   - scenario exit codes: 0 PASS, 1 FAIL, 2 BLOCKED (missing root/loop/
#     KVM), 3 SKIPPED (--skip list or missing optional dep);
#   - per-scenario line: SCENARIO <id> <name> PASS|FAIL|BLOCKED|SKIPPED <dur_s>;
#   - never aborts the matrix on one failure;
#   - final exit: 1 if any FAIL, 2 if any BLOCKED (no FAIL), else 0 —
#     exit 0 only when every non-skipped scenario passed.
#
# Container scenarios (10/14/15/32/40) need root + loop devices. When the
# runner itself is not root but docker is available, they are executed in
# a privileged archlinux container (image built once, deps preinstalled).
# Without either they report BLOCKED — never a silent PASS.
set -uo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
C4_DIR="${REPO_DIR}/tests/crucible4"
RESULTS_DIR="${C4_DIR}/results"
mkdir -p "${RESULTS_DIR}"

SKIP_LIST=""
REQUIRE_KVM=0
while [[ $# -gt 0 ]]; do
  case "$1" in
    --skip)        SKIP_LIST="${2:-}"; shift 2 ;;
    --require-kvm) REQUIRE_KVM=1; shift ;;
    *) echo "usage: $0 [--skip id,id,...] [--require-kvm]" >&2; exit 64 ;;
  esac
done

is_skipped() { [[ ",${SKIP_LIST}," == *",$1,"* ]]; }

HOST_ROOT=0; [[ $EUID -eq 0 ]] && HOST_ROOT=1
HOST_KVM=0;  [[ -w /dev/kvm ]] && HOST_KVM=1
HAVE_DOCKER=0; command -v docker >/dev/null && docker info >/dev/null 2>&1 && HAVE_DOCKER=1
CONTAINER_IMG="${CRUCIBLE4_IMG:-crucible4/archlinux-deps}"

ensure_container_image() {
  docker image inspect "${CONTAINER_IMG}" >/dev/null 2>&1 && return 0
  echo "run-all: building container image ${CONTAINER_IMG} (one-time)" >&2
  docker build -t "${CONTAINER_IMG}" - <<'EOF' >/dev/null 2>&1
FROM archlinux:latest
RUN pacman -Sy --noconfirm btrfs-progs util-linux zstd python git dosfstools \
 && yes | pacman -Scc >/dev/null 2>&1 || true
EOF
}

# run_scenario <id> <name> <needs_root:0|1> <timeout_s> <cmd...>
run_scenario() {
  local id="$1" name="$2" needs_root="$3" tmo="$4"; shift 4
  local log="${RESULTS_DIR}/${id}-${name}.log"
  local started ended rc status
  started="$(date +%s)"
  if is_skipped "${id}"; then
    status="SKIPPED"; rc=3
  elif [[ ${needs_root} -eq 1 && ${HOST_ROOT} -ne 1 && ${HAVE_DOCKER} -ne 1 ]]; then
    echo "BLOCKED: needs root or docker (loopback Btrfs mounts)" > "${log}"
    status="BLOCKED"; rc=2
  elif [[ ${needs_root} -eq 1 && ${HOST_ROOT} -ne 1 ]]; then
    ensure_container_image || { echo "BLOCKED: cannot build container image" > "${log}"; status="BLOCKED"; rc=2; }
    if [[ ${rc:-0} -ne 2 ]]; then
      # Map host repo paths to the container mount (/src).
      local cargs=() a
      for a in "$@"; do cargs+=("${a/#${REPO_DIR}//src}"); done
      timeout "${tmo}" docker run --rm --privileged \
        -v "${REPO_DIR}":/src -w /src "${CONTAINER_IMG}" "${cargs[@]}" > "${log}" 2>&1
      rc=$?
      [[ ${rc} -eq 124 ]] && { echo "TIMEOUT after ${tmo}s" >> "${log}"; rc=1; }
      case ${rc} in 0) status="PASS";; 2) status="BLOCKED";; 3) status="SKIPPED";; *) status="FAIL";; esac
    fi
  else
    timeout "${tmo}" "$@" > "${log}" 2>&1
    rc=$?
    [[ ${rc} -eq 124 ]] && { echo "TIMEOUT after ${tmo}s" >> "${log}"; rc=1; }
    case ${rc} in 0) status="PASS";; 2) status="BLOCKED";; 3) status="SKIPPED";; *) status="FAIL";; esac
  fi
  ended="$(date +%s)"
  local dur=$((ended - started))
  printf 'SCENARIO %-10s %-22s %-7s %s\n' "${id}" "${name}" "${status}" "${dur}"
  printf '{"id":"%s","name":"%s","status":"%s","duration_s":%s,"log":"results/%s-%s.log"}\n' \
    "${id}" "${name}" "${status}" "${dur}" "${id}" "${name}" >> "${SCEN_JSONL}"
}

TS="$(date -u +%Y%m%dT%H%M%SZ)"
SCEN_JSONL="${RESULTS_DIR}/.scenarios-${TS}.jsonl"
: > "${SCEN_JSONL}"
echo "run-all: crucible4 started ${TS} (root=${HOST_ROOT} kvm=${HOST_KVM} docker=${HAVE_DOCKER})"

run_scenario "03"       "interrupt-verify"       0  300  bash "${C4_DIR}/03-interrupt-verify.sh"
run_scenario "04"       "interrupt-pre-snapshot" 0  300  bash "${C4_DIR}/04-interrupt-pre-snapshot.sh"
run_scenario "06"       "interrupt-pacman"       1  1800 bash "${C4_DIR}/06-interrupt-pacman.sh"
run_scenario "07"       "mount-exception"        0  300  python3 "${C4_DIR}/07-mount-exception.py"
run_scenario "10"       "held-mount"             1  1200 bash "${C4_DIR}/10-held-mount.sh"
run_scenario "14"       "bind-mount"             1  1200 bash "${C4_DIR}/14-bind-mount.sh"
run_scenario "15"       "symlink"                1  1200 bash "${C4_DIR}/15-symlink.sh"
run_scenario "16"       "wrong-dest"             0  300  bash "${C4_DIR}/16-wrong-dest.sh"
run_scenario "18"       "esp-gone"               1  1200 bash "${C4_DIR}/18-esp-gone.sh"
run_scenario "22"       "wrong-channel"          0  300  bash "${C4_DIR}/22-wrong-channel.sh"
run_scenario "32"       "interrupted-rollback"   1  1800 bash "${C4_DIR}/32-interrupted-rollback.sh"
run_scenario "36"       "restore-cancelled"      0  600  bash "${C4_DIR}/36-restore-cancelled.sh"
run_scenario "37"       "save-conflict"          0  300  bash "${C4_DIR}/37-save-conflict.sh"
run_scenario "38"       "dest-unplugged"         1  600  bash "${C4_DIR}/38-dest-unplugged.sh"
run_scenario "39"       "partial-restore"        1  1800 bash "${C4_DIR}/39-partial-restore.sh"
run_scenario "40"       "sage-regression"        1  1800 bash "${C4_DIR}/test-sage-regression-btrfs.sh"
run_scenario "mklibrary" "mklibrary-unit"        0  900  python3 "${C4_DIR}/test-mklibrary.py"

SUMMARY="${RESULTS_DIR}/crucible4-${TS}.json"
python3 - "${SUMMARY}" "${TS}" "${HOST_ROOT}" "${HOST_KVM}" "${REQUIRE_KVM}" "${SCEN_JSONL}" <<'PYJSON'
import json, sys
summary, ts, root, kvm, req_kvm, jsonl = sys.argv[1:7]
scenarios = [json.loads(line) for line in open(jsonl) if line.strip()]
totals = {"pass": 0, "fail": 0, "blocked": 0, "skipped": 0}
for s in scenarios:
    totals[s["status"].lower()] += 1
doc = {
    "suite": "crucible4",
    "started_utc": ts,
    "host": {"kvm": kvm == "1", "root": root == "1", "require_kvm": req_kvm == "1"},
    "scenarios": scenarios,
    "totals": totals,
}
with open(summary, "w") as fh:
    json.dump(doc, fh, indent=2)
    fh.write("\n")
print(json.dumps(totals))
PYJSON

TOTALS="$(cat "${SUMMARY}" | python3 -c "import json,sys;t=json.load(sys.stdin)['totals'];print(t['fail'],t['blocked'])")"
FAILS="${TOTALS%% *}"; BLOCKEDS="${TOTALS##* }"
rm -f "${SCEN_JSONL}"
echo "run-all: summary written to ${SUMMARY}"
if [[ "${FAILS}" -gt 0 ]]; then
  echo "run-all: FAIL (${FAILS} failed)" >&2; exit 1
fi
if [[ "${BLOCKEDS}" -gt 0 ]]; then
  echo "run-all: BLOCKED (${BLOCKEDS} blocked — not a pass)" >&2; exit 2
fi
echo "run-all: ALL NON-SKIPPED SCENARIOS PASS"
exit 0
