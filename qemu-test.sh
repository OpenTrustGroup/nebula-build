#!/bin/bash
# Copyright 2026 Open Trust Group. All rights reserved.
# Use of this source code is governed by a BSD-style license that can be
# found in the LICENSE file.
#
# Boot what qemu-build.sh built in QEMU, without a terminal, and say whether
# the hypervisor and its REE came up: the tree's own `fx run-venus` in its
# expect mode, which boots it, waits for the HEE shell (HEE-BOOT) and the
# REE's shell (REE-BOOT), and runs a command in the HEE.
#
#   qemu-test.sh --nebula-src DIR [-o LOG_DIR] [--timeout SECONDS]
#   qemu-test.sh --nebula-src DIR --ci [-o LOG_DIR]
#
# Passes when run-venus exits 0 and the log has "Finished: HEE-BOOT.exp" and
# "Finished: REE-BOOT.exp". LOG_DIR (default: the tree's
# out/nora/qemu-test) gets run-venus.log and the serial consoles' logs; a
# later run replaces a directory an earlier run made, and refuses any other
# non-empty one.
#
# --ci runs the test image's tests instead, on a tree qemu-build.sh built
# without --ci and then with it: the tree's `fx ci-run --suite venus_all`,
# whose tests boot QEMU themselves, each with a time limit of its own.
# Passes when no required test failed; LOG_DIR gets ci-run's report.json,
# junit.xml and logs/. It takes the serial consoles' ports 54320 to 54322,
# so one runs at a time on a host.

set -eo pipefail; [[ "${TRACE}" ]] && set -x

usage() {
  cat >&2 <<EOF
usage: $0 --nebula-src DIR [-o LOG_DIR] [--timeout SECONDS]
       $0 --nebula-src DIR --ci [-o LOG_DIR]

  --nebula-src  the nebula source tree qemu-build.sh built
  -o            where the logs go (default: <tree>/out/nora/qemu-test); a
                non-empty directory this script did not make is refused
  --timeout     seconds before QEMU is stopped (default: 600; not with --ci)
  --ci          run the tests of a qemu-build.sh --ci build (venus_all)
EOF
  exit 1
}

CI=""; TIMEOUT=""
while [[ $# -ne 0 ]]; do
  case "$1" in
    --nebula-src) NEBULA="$(realpath "$2")"; shift ;;
    -o) LOG_DIR="$(realpath -m "$2")"; shift ;;
    --timeout) TIMEOUT="$2"; shift ;;
    --ci) CI=1 ;;
    *) usage ;;
  esac
  [[ $# -ge 1 ]] || usage
  shift
done
[[ -n "${NEBULA}" ]] || usage
[[ -z "${CI}" || -z "${TIMEOUT}" ]] || usage
TIMEOUT="${TIMEOUT:-600}"
LOG_DIR="${LOG_DIR:-${NEBULA}/out/nora/qemu-test}"

fail() { echo "error: $*" >&2; exit 1; }
[[ -f "${NEBULA}/scripts/env.sh" ]] || fail "${NEBULA} is not a nebula source tree"
[[ -e "${NEBULA}/out/build-atf/images" && -e "${NEBULA}/out/arm64/linux/Image" ]] ||
  fail "nothing to boot in ${NEBULA}/out: run qemu-build.sh first"

if [[ -n "${CI}" ]]; then
  grep -qsx "ZIRCON_PROJECT='venus-ci'" "${NEBULA}/.config" ||
    fail "the last build of ${NEBULA} is not the test image: run qemu-build.sh --ci"
  [[ -f "${NEBULA}/out/venus-hee.config" &&
     -f "${NEBULA}/out/venus-hee/arm64/bootdata-combo-qemu-virt.bin" ]] ||
    fail "some tests boot the default image: run qemu-build.sh without --ci, then with it"
elif grep -qsx "ZIRCON_PROJECT='venus-ci'" "${NEBULA}/.config"; then
  fail "the last build of ${NEBULA} is the test image, which boots no REE: give --ci"
fi

# -z -9: the active hypervisor on a cortex-a710, which the linux 6.6 guest
# needs (without -z, HEE-BOOT times out once the guest is entered). -d: the
# expect mode; -j 1: one QEMU; -c: once the HEE shell is up, list its boot
# files, which the shell can only do when the hypervisor's file system is up.
ARGS=(-z -9 -d -j 1 -c "hee:ls /boot/bin:30")

# Only ever delete a previous log directory of this script, which it marks.
if [[ -e "${LOG_DIR}" ]]; then
  if [[ -f "${LOG_DIR}/.nebula-build" ]]; then
    rm -rf "${LOG_DIR}"
  elif [[ -n "$(ls -A "${LOG_DIR}")" ]]; then
    fail "${LOG_DIR} is not empty and was not made by this script; refusing to replace it"
  fi
fi
mkdir -p "${LOG_DIR}"; touch "${LOG_DIR}/.nebula-build"
LOG="${LOG_DIR}/run-venus.log"
cd "${NEBULA}"
unset FUCHSIA_DIR FUCHSIA_CONFIG FUCHSIA_OUT_DIR FUCHSIA_BUILD_DIR
mkdir -p .jiri_root/bin   # (env.sh puts it on PATH; a tree from a tarball has none)
source scripts/env.sh
if [[ -n "${CI}" ]]; then
  # A userboot test boots straight into a program of zircon's boot file
  # system and ends when that powers the machine off. A BSP's zircon (one
  # without NORA's system/legacy) does not build core-tests: there the test
  # could only time out, so ci-run gets a copy of the tree's manifest that
  # skips it, with the reason in the report.
  python3 - "${LOG_DIR}/ci-manifest.json" <<'EOF'
import json, os, re, sys
with open('scripts/devshell/ci-manifest.json', encoding='utf-8') as f:
    manifest = json.load(f)
for test in manifest['tests']:
    backend = manifest['backends'].get(test.get('backend'), {})
    if backend.get('type') != 'venus_userboot' or os.path.isdir('zircon/system/legacy'):
        continue
    with open(backend.get('fx_config', '.config'), encoding='utf-8') as f:
        project = re.search(r"^ZIRCON_PROJECT='(.+)'$", f.read(), re.M).group(1)
    with open('out/build-zircon/build-%s/bootfs.manifest' % project, encoding='utf-8') as f:
        files = {re.sub(r'^\{[^}]*\}', '', line).split('=')[0] for line in f}
    if test['command'] not in files:
        test['disabled'] = True
        test['disabled_reason'] = "%s's zircon has no %s" % (project, test['command'])
        print('skipping %s: %s' % (test['id'], test['disabled_reason']))
with open(sys.argv[1], 'w', encoding='utf-8') as f:
    json.dump(manifest, f, indent=2)
EOF
  rc=0
  scripts/fx ci-run --suite venus_all --manifest "${LOG_DIR}/ci-manifest.json" \
    --out-dir "${LOG_DIR}" --junit || rc=$?
  echo "fx ci-run exited ${rc}; report and logs: ${LOG_DIR}"
  [[ ${rc} -eq 0 ]] || fail "venus_all did not pass"
  echo "passed."
  exit 0
fi
echo "fx run-venus ${ARGS[*]}" | tee "${LOG}"
rc=0
TERM=xterm timeout "${TIMEOUT}" scripts/fx run-venus "${ARGS[@]}" >> "${LOG}" 2>&1 || rc=$?

# run-venus leaves the serial consoles' logs beside TF-A's images, named by
# the expect script's pid
pid="$(sed -nE 's/^\[[0-9:]+\] \(([0-9]+)\) QEMU-0 starting.*/\1/p' "${LOG}" | head -1)"
if [[ -n "${pid}" ]]; then
  cp out/build-atf/images/serial-*-"${pid}".log "${LOG_DIR}/" 2>/dev/null || true
fi

failed=()
for exp in HEE-BOOT REE-BOOT; do
  if grep -q "Finished: ${exp}.exp" "${LOG}"; then
    r=passed
  else
    r="did not pass"; failed+=("${exp}")
  fi
  echo "${exp}: ${r}"
done
echo "fx run-venus exited ${rc}; logs: ${LOG_DIR}"
[[ ${#failed[@]} -eq 0 ]] || fail "QEMU did not boot to the shell: ${failed[*]} did not pass"
[[ ${rc} -eq 0 ]] || fail "fx run-venus exited ${rc}"
echo "passed."
