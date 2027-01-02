#!/bin/bash
# Copyright 2026 Open Trust Group. All rights reserved.
# Use of this source code is governed by a BSD-style license that can be
# found in the LICENSE file.
#
# Build what `fx run-venus` boots in QEMU from a nebula source tree, the way
# NORA's nora/build.sh does: the hypervisor image (venus-hee) with NORA's
# package set, linux 6.6 and its root file system, TF-A without a TEE
# (--tee none), and QEMU itself. For a tree whose zircon is not NORA's: a
# BSP's nebula tree with NORA's open garnet, HEE and REE. What NORA's build
# reads besides the tree is in this repository (nora/ with rules_nbl,
# vendor/otg/; README.md); qemu-test.sh boots the result.
#
#   qemu-build.sh --nebula-src DIR [--rules-nbl DIR] [--bazel-assets DIR]
#                 [--nora DIR] [--ci | --ci-mt8668]
#
# Without --ci, the image is venus-hee with NORA's package (garnet/packages/
# nora). --ci builds the test image instead, as nora/build.sh --ci: zircon's
# venus-ci and garnet/packages/nora_ci, NORA's package with the OTG packages
# of garnet's venus-ci, whose guest manager starts no SOS, and the release
# boot images too. --ci-mt8668 is --ci with the MT8668 board's drivers
# (nora_ci_mt8668), for the board, where without the watchdog's driver the
# SoC resets. qemu-test.sh --ci runs the test image's tests (venus_all);
# some of them boot the default image, from the out/venus-hee.config its
# build writes: build it first, then --ci (.config and out/arm64 name the
# last build).
#
# The build goes to the tree's out/, as fx builds; besides it, the tree gets
# nora/ (a copy of this repository's) and what fx bazel-ree and fx build-atf
# write.

set -eo pipefail; [[ "${TRACE}" ]] && set -x
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

usage() {
  cat >&2 <<EOF
usage: $0 --nebula-src DIR [--rules-nbl DIR] [--bazel-assets DIR] [--nora DIR]
       [--ci | --ci-mt8668]

  --nebula-src    the nebula source tree (a jiri checkout, zircon's source included)
  --rules-nbl     a rules_nbl checkout to build with instead of nora/qemu/rules_nbl
                  (e.g. another release)
  --bazel-assets  bazel and its downloads, as NORA's release assets unpack them
                  (bazelisk/, repos/); without it bazel's own caches are used
  --nora          a NORA checkout whose nora/ and vendor/otg/ to build with instead
                  of this repository's (another NORA release)
  --ci            the test image (venus-ci) instead of the default one (venus-hee)
  --ci-mt8668     the test image with the MT8668 board's drivers too
EOF
  exit 1
}

NORA="${HERE}"
PROJECT=venus-hee; PACKAGE=garnet/packages/nora
BOOTFS='"//build/bootfs:bootdata-combo-qemu-virt"'
ci() {
  [[ "${PROJECT}" == venus-hee ]] || usage   # one of --ci and --ci-mt8668
  PROJECT=venus-ci; PACKAGE="$1"
  BOOTFS+=', "//build/bootfs:bootdata-combo-qemu-virt-rel"'
}
while [[ $# -ne 0 ]]; do
  case "$1" in
    --nebula-src) NEBULA="$(realpath "$2")"; shift ;;
    --rules-nbl) RULES_NBL="$(realpath "$2")"; shift ;;
    --bazel-assets) BAZEL_ASSETS="$(realpath "$2")"; shift ;;
    --nora) NORA="$(realpath "$2")"; shift ;;
    --ci) ci garnet/packages/nora_ci ;;
    --ci-mt8668) ci garnet/packages/nora_ci_mt8668 ;;
    *) usage ;;
  esac
  [[ $# -ge 1 ]] || usage
  shift
done
[[ -n "${NEBULA}" ]] || usage

fail() { echo "error: $*" >&2; exit 1; }
[[ -f "${NEBULA}/zircon/makefile" && -d "${NEBULA}/garnet/packages" &&
   -f "${NEBULA}/build/gn/dotfile.gn" && -f "${NEBULA}/scripts/env.sh" ]] ||
  fail "${NEBULA} is not a nebula source tree (zircon/, garnet/, build/, scripts/)"
[[ -f "${NORA}/nora/qemu/adapt-bazel.py" && -d "${NORA}/nora/gn-stubs" && -d "${NORA}/vendor/otg" ]] ||
  fail "${NORA} has no NORA files (nora/, vendor/otg/)"
if [[ -n "${RULES_NBL}" ]]; then
  [[ -f "${RULES_NBL}/WORKSPACE" ]] || fail "${RULES_NBL} is not rules_nbl (no WORKSPACE)"
else
  [[ -f "${NORA}/nora/qemu/rules_nbl/WORKSPACE" ]] ||
    fail "${NORA} has no nora/qemu/rules_nbl; give --rules-nbl"
fi
if [[ -n "${BAZEL_ASSETS}" ]]; then
  [[ -d "${BAZEL_ASSETS}/bazelisk" && -d "${BAZEL_ASSETS}/repos" ]] ||
    fail "${BAZEL_ASSETS} has no bazelisk/ and repos/"
fi
[[ -f "${NORA}/nora/product/default/buildroot_packages/${PACKAGE}" ]] ||
  fail "${NORA} has no ${PACKAGE} (nora/product/default)"
[[ -f "${NEBULA}/zircon/kernel/project/${PROJECT}.mk" ]] ||
  fail "${NEBULA}'s zircon has no project ${PROJECT}"
command -v python2 >/dev/null || fail "python2 is not on PATH (the tree's package resolver needs it)"

cd "${NEBULA}"
# A FUCHSIA_* variable left from another tree makes fx build that one.
unset FUCHSIA_DIR FUCHSIA_CONFIG FUCHSIA_OUT_DIR FUCHSIA_BUILD_DIR

# NORA's files find the build through nora/.. (the GN stubs' //nora/ paths and
# link to build/secondary/, rules_nbl's path in the adapted bazel workspace):
# a copy of this repository's nora/, with its rules_nbl or --rules-nbl's, at
# the top of the tree, which only ever replaces a copy this script made (a
# NORA tree's own nora/ is not; such a tree builds with NORA's nora/build.sh).
case "${RULES_NBL}/" in
  "${NEBULA}/nora/"*) fail "--rules-nbl must not be inside ${NEBULA}/nora, which is replaced" ;;
esac
if [[ -e nora && ! -f nora/.nebula-build ]]; then
  fail "${NEBULA}/nora is not a copy this script made; refusing to replace it"
fi
rm -rf nora
cp -r "${NORA}/nora" nora
touch nora/.nebula-build
if [[ -n "${RULES_NBL}" ]]; then
  rm -rf nora/qemu/rules_nbl
  cp -r "${RULES_NBL}" nora/qemu/rules_nbl
fi

# GN looks for a BUILD.gn that is not in its place in the secondary tree the
# build's dotfile names: a copy of the dotfile naming nora/gn-stubs/, stubs for
# what a GN file refers to and NORA does not carry.
mkdir -p out/nora
sed 's|^secondary_source = .*|secondary_source = "//nora/gn-stubs/"|' \
  build/gn/dotfile.gn > out/nora/dotfile.gn
grep -qx 'secondary_source = "//nora/gn-stubs/"' out/nora/dotfile.gn ||
  fail "build/gn/dotfile.gn names no secondary_source"
# the QEMU board's kernel command line (build/bootfs: bootfs_cmdline_vendor)
rm -rf out/nora/vendor; mkdir -p out/nora/vendor
cp -r "${NORA}/vendor/otg" out/nora/vendor/otg

mkdir -p .jiri_root/bin   # (env.sh copies jiri there; a tree from a tarball has none)
source scripts/env.sh
# fx sets FUCHSIA_DIR; zircon's make reads it (a BSP's libnbl_license), and
# build-zircon.sh is run here without fx.
export FUCHSIA_DIR="${NEBULA}"

# zircon: the project, debug and release, with clang, as NORA's build-zircon.sh.
# NORA's zircon exports the libraries garnet is written against from its
# system/legacy (LEGACY_ULIB, zircon_nebula_api); a BSP's zircon is Nebula's
# own and has none to export.
echo "building zircon"
if [[ -d zircon/system/legacy ]]; then
  LEGACY=1
  grep -qx 'LEGACY_ULIB := 1' zircon/local.mk 2>/dev/null ||
    echo 'LEGACY_ULIB := 1' >> zircon/local.mk
elif [[ -f zircon/local.mk ]]; then
  sed -i '/^LEGACY_ULIB := 1$/d' zircon/local.mk
fi
# QEMU's board takes a VMM's vCPU groups and scheduling parameters as the
# MT8668 board does, where zircon has the switch (WITH_QEMU_VCPU_SCHED):
# without it the SOS's vCPUs keep the VM-call priority and the REE boot
# hangs about every second time. Only in this build's local.mk, as above.
if grep -qs WITH_QEMU_VCPU_SCHED zircon/trusty/lk/trusty/lib/sm/rules.mk; then
  grep -qx 'WITH_QEMU_VCPU_SCHED := true' zircon/local.mk 2>/dev/null ||
    echo 'WITH_QEMU_VCPU_SCHED := true' >> zircon/local.mk
elif [[ -f zircon/local.mk ]]; then
  sed -i '/^WITH_QEMU_VCPU_SCHED := true$/d' zircon/local.mk
fi
Z=scripts/build-zircon.sh; A=(USE_CLANG=true WITH_SYZKALLER=0)
$Z -t "${PROJECT}" "${A[@]}"
$Z -r -t "${PROJECT}" "${A[@]}"

# The QEMU board's package set, as nora/build.sh resolves it: garnet's
# packages with NORA's over them, less nora/trim.txt's, and for both images
# their boot images (bootdata-combo-qemu-virt, and -rel for the test image),
# nothing else of //build/bootfs.
echo "building ${PROJECT}"
P="${NEBULA}/out/nora/pkgroot"; Q="${NEBULA}/out/nora/packages"
rm -rf "$P" "$Q"; mkdir -p "$P/garnet" "$Q"
cp -r garnet/packages "$P/garnet/"
cp -r nora/product/default/buildroot_packages/. "$P/"
python3 nora/trim-packages.py "$P" "${NEBULA}/out/nora/trimmed"
NEBULA_SRC="${NEBULA}" python2 "${HERE}/lib/product-packages.py" --root "$P" \
  --package "${PACKAGE}" --out "$Q/nora"
echo "{ \"labels\": [ ${BOOTFS} ] }" > "$Q/bootfs"
# `fx set-venus ${PROJECT}` with these package files, from an empty directory
# (an output the build no longer makes fails finalize_manifests).
d="out/${PROJECT}/arm64"
rm -rf "$d" out/arm64; mkdir -p "$d"; ln -s "${NEBULA}/$d" out/arm64
{
  echo 'target_cpu = "arm64"'
  echo "zircon_project = \"${PROJECT}\""
  echo 'bootfs_packages = true'
  echo 'with_syzkaller = 0'
  echo 'nebula_tee_services = false'
  # NORA's zircon only: garnet's use of its system/legacy, and the Rust code's
  # of its binary interface, which is not in every detail Nebula's.
  if [[ -n "${LEGACY}" ]]; then
    echo 'zircon_nebula_api = true'
    echo 'zircon_nora = true'
  fi
  echo 'bootfs_cmdline_vendor = "//out/nora/vendor/otg"'
  if [[ -n "${CCACHE_DIR:-}" && -d "${CCACHE_DIR}" ]]; then echo 'use_ccache = true'; fi
  echo 'fuchsia_packages = [ "out/nora/packages/nora", "out/nora/packages/bootfs" ]'
} > "$d/args.gn"
buildtools/gn gen "$d" --root=. --dotfile="${NEBULA}/out/nora/dotfile.gn" --check
# .config names out/arm64, the image last built; out/<project>.config this
# project's own directory: the test suite boots venus-hee from
# out/venus-hee.config while .config is venus-ci's.
(source scripts/devshell/lib/vars.sh && zircon_project="${PROJECT}" variant= &&
 fx-config-write out/arm64 "" linux_6.6 2.10 none 0 &&
 FUCHSIA_CONFIG="${NEBULA}/out/${PROJECT}.config" &&
 fx-config-write "$d" "" linux_6.6 2.10 none 0)

# REE and QEMU: the bazel workspaces as NORA adapts them (linux 6.6 and its
# root file system; rules_nbl from nora/qemu/rules_nbl), set up before the GN
# build, which on venus-ci takes outputs of the REE's.
source scripts/devshell/lib/vars.sh
source buildtools/vars.sh
fx-config-read
FUCHSIA_DIR="${NEBULA}" source build/bazel_symlink.sh
python3 nora/qemu/adapt-bazel.py "${NEBULA}"
CACHE=()
if [[ -n "${BAZEL_ASSETS}" ]]; then
  export BAZELISK_HOME="${BAZEL_ASSETS}/bazelisk"
  CACHE=(--repository_cache="${BAZEL_ASSETS}/repos")
fi
# no bazel server left behind
trap '(cd bazel/ree && bazelisk shutdown) 2>/dev/null; (cd bazel/host && bazelisk shutdown) 2>/dev/null' EXIT

# the version string the REE carries, written where `fx bazel-ree` writes it
# (empty in a tree without git, as nora/build.sh leaves it)
version="$(git -C third_party/ree-trusty describe --always --tags 2>/dev/null || true)"
cat > third_party/ree-trusty/version.bzl <<EOF
"""Nebula Version Bazel Helper"""

NEBULA_VERSION_STR = "\"${version}\""

# The following provides "NEBULA_VERSION_STR" to genrule
def _nebula_version_str_impl(ctx):
  return [
    platform_common.TemplateVariableInfo({
      "NEBULA_VERSION_STR": NEBULA_VERSION_STR
    })
  ]

nebula_version_str = rule(
  implementation = _nebula_version_str_impl,
)
EOF

# The GCC's triple, which its tools and sysroot are named by.
GCC_TOOLCHAIN_TRIPLE="$("${LINARO_AARCH64_CROSS_COMPILE}gcc" -dumpmachine)"
GCC_TOOLCHAIN_SYSROOT="${LINARO_AARCH64_TOOLCHAIN_HOME}/${GCC_TOOLCHAIN_TRIPLE}/libc"
# bazel_ree TARGET...: build the REE's TARGETs
bazel_ree() {
  (cd bazel/ree && bazelisk build "${CACHE[@]}" --config=linux_6.6 "$@" \
     --action_env=CLANG_TOOLCHAIN_PREFIX="${BUILDTOOLS_CLANG_DIR}/bin" \
     --action_env=CLANG_TOOLCHAIN_SYSROOT="${GCC_TOOLCHAIN_SYSROOT}" \
     --action_env=GCC_TOOLCHAIN_PREFIX="${LINARO_AARCH64_TOOLCHAIN_HOME}/bin" \
     --action_env=GCC_TOOLCHAIN_SYSROOT="${GCC_TOOLCHAIN_SYSROOT}" \
     --action_env=GCC_TOOLCHAIN_TRIPLE="${GCC_TOOLCHAIN_TRIPLE}" \
     --action_env=CCACHE_DIR="${CCACHE_DIR}" \
     --action_env=TEE_SPD="${TEE_SPD}")
}

# venus-ci's guest test disk carries the REE's kernel and the busybox of its
# initramfs, which the GN build copies in; neither needs the GN build (the
# REE's root file system does).
if [[ "${PROJECT}" == venus-ci ]]; then
  echo "building linux"
  bazel_ree //:linux-image-6.6 //:generate-cpio-rootfs
  ln -sfn "${BAZEL_REE_OUT}/linux" out/build-linux
fi

# (the tree's fx by its path: a tree jiri did not check out has none on PATH)
scripts/fx build

echo "building linux and QEMU"
bazel_ree //:linux-image-6.6 //:linux-rootfs
mkdir -p out/arm64/linux
ln -sf "${BAZEL_REE_OUT}/linux/arch/arm64/boot/Image" out/arm64/linux/Image
ln -sfn "${BAZEL_REE_OUT}/linux" out/build-linux
ln -sfn "${BAZEL_REE_OUT}/rootfs" out/build-linux-rootfs
(cd bazel/host && bazelisk build "${CACHE[@]}" //:qemu //:soc_term)

echo "building TF-A"
scripts/fx build-atf
if [[ "${PROJECT}" == venus-ci ]]; then
  echo "built; qemu-test.sh --ci runs its tests"
  [[ -f out/venus-hee.config && -f out/venus-hee/arm64/bootdata-combo-qemu-virt.bin ]] ||
    echo "note: some of the tests boot the default image, which this tree has" \
      "not built: run $0 without --ci, then with it again" >&2
else
  echo "built; qemu-test.sh boots it, or by hand:" \
    "source scripts/env.sh && scripts/fx run-venus -z -9 -d"
fi
