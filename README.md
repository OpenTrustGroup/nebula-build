# nebula-build

Builds the nebula hypervisor image a MediaTek BSP flashes, `gz.img`, signed:
zircon and garnet from a nebula source tree with a product's packages, packed
by the BSP's gz kit and signed by its signing kit.

The gz kit and the signing kit are the BSP's and are not in this repository:
give their paths.

It also builds the same tree for QEMU and boots it there (`qemu-build.sh`,
`qemu-test.sh`, [QEMU](#qemu)).

## What it needs

- **A nebula source tree**: a jiri checkout of the nebula tag to build, with
  zircon's source, its toolchains (`zircon/prebuilt/`, `buildtools/`) and the
  host packages the nebula build documents. It is built in place: its `out/`
  receives the build; its sources are not changed.
- **A product**: one or more product directories, each with
  `buildroot_packages/` (files laid over `garnet/packages` and the buildroot's
  package lists: package files, bootfs manifests, `cmdline.txt`) and, in the
  last one, `product.json` (its `platform` and `product` name the boot shim and
  the bootdata image). Later products' files replace earlier ones'.
  `products/default` and `products/mtk8668` here are MT8668's.
- **The BSP's gz kit**: its hypervisor prebuilt directory, with `build-gz.sh`,
  its `nebula/host-tools/` (the build uses its `dtc`) and a directory per BSP
  project.
- **The BSP's signing kit**: its `sign-image_v2` directory, with `sign_flow.py`,
  and Python 3.12, the only version its bytecode runs on.
- `python2` on `PATH` (the tree's package resolver).

## Build

```sh
./build.sh --nebula-src ~/nebula \
    --product products/default --product products/mtk8668 \
    --gz-kit <BSP's gz kit> \
    --sign-kit <BSP's sign-image_v2> \
    --bsp-project auto8668p1_64_sos_sta \
    --python3 /opt/python3.12/bin/python3.12 \
    -o out/mt8668
```

`-o` is a directory outside the tree and the kits:

```
out/mt8668/gz.img           signed
out/mt8668/gz-rel.img       signed, release build
out/mt8668/unsigned/        the same, unsigned
out/mt8668/images/          what the gz kit packed: boot-shim, zircon,
                            bootdata-fs, each also -rel
out/mt8668/SHA256SUMS
out/mt8668/work/            logs and the kits' working copies
```

A later run replaces a directory an earlier run made, and refuses any other
non-empty one.

`--bsp-project` is the BSP project the image is for: `auto8668p1_64_sos_sta`
for MT8668 with the TBox (3OS), `auto8668p1_64_sos` without it.

`--sign-platform` (default `mt6881`) and `--sign-env-cfg` (default
`env_3072.cfg`) are passed to the signer.

### Keeping zircon

`--keep-zircon` uses the zircon the tree has built (`out/build-zircon*`:
arm64, and venus-hee debug and release) instead of building it:
kernels built on purpose some other way (a release's, with its version strings
and build times, to check an image byte for byte), or to save the time when
only garnet changed. Use it only when `out/` is what the tree's `zircon/`
makes.

## What it does

1. zircon: arm64, and venus-hee debug and release, as the nebula release flow
   builds them. venus-tee, the TEE's, is no part of `gz.img`: not built.
2. The products' package set: `garnet/packages` with every product over it,
   resolved into one package file, so that only what the image is made of is
   built.
3. garnet for venus-hee (`fx build`, in an emptied `out/venus-hee/arm64`:
   an output an earlier build left fails its manifests' checks), the
   buildroot (what `fx export-buildroot` makes, of venus-hee alone), the
   products over its package lists, and the product's images
   (`buildroot_gen_product.py`).
4. The gz kit's `build-gz.sh --project <bsp-project> --no-ddk` on a copy of
   the kit with the images in `nebula/prebuilt-images-<IC>/`; the board the
   image claims (its PLID) is the kit's.
5. The signing kit's `sign_flow.py` on a copy of the kit, for `gz.img` and
   `gz-rel.img`.

## QEMU

`qemu-build.sh` builds what `fx run-venus` boots in QEMU from a nebula tree
whose garnet, HEE and REE are NORA's (OpenTrustGroup/NORA): a BSP's tree on
its own zircon, which builds no longer once its garnet, HEE and REE are
NORA's open-ddk exports. It is NORA's `nora/build.sh` for such a tree: the
hypervisor image (venus-hee) with NORA's package set, linux 6.6 and its root
file system, TF-A without a TEE (`--tee none`), and QEMU. venus-tee, the TEE
and `fx make-sdk` are not built.

```sh
./qemu-build.sh --nebula-src ~/nebula [--bazel-assets <NORA's out/nora-bazel>]
./qemu-test.sh --nebula-src ~/nebula
```

- What NORA's build reads besides the tree is in this repository, taken
  from NORA (its release `NORA-v2.1.2`) and unchanged but for copyright
  headers added where there were none: `nora/` (the package set
  `nora/product/`, `trim.txt` and `trim-packages.py`, the GN stubs
  `nora/gn-stubs/` and their stand-ins for Trusty's user library
  `nora/trusty/`, which answer Nebula's license port with `nora/license/`,
  the bazel adaptation `nora/qemu/`) and `vendor/otg/` (the
  QEMU board's kernel command line). Added to them, not from NORA:
  `nora/qemu/rules_nbl/`, OpenTrustGroup/rules_nbl `open-ddk-v2.0.0` with
  its `LICENSE`, with the same exception.
  `nora/` is copied to the tree's `nora/`, where its files look for the
  build (`//nora/...`); a `nora/` this script did not make, such as a NORA
  tree's own, is not replaced: a NORA tree builds with NORA's
  `nora/build.sh`. The package set is resolved with
  `lib/product-packages.py`, as `build.sh` resolves a product's.
- `--nora`: optional, a NORA checkout whose `nora/` and `vendor/otg/` to
  build with instead of this repository's, e.g. another NORA release.
- `--rules-nbl`: optional, a rules_nbl checkout to build with instead of
  `nora/qemu/rules_nbl/`, e.g. another release; it replaces that directory
  in the tree's copy of `nora/`.
- `--ci`: builds the test image instead of the default one, as NORA's
  `nora/build.sh --ci`: zircon's venus-ci project with the package set
  `garnet/packages/nora_ci` (NORA's package and the OTG test packages of
  garnet's venus-ci), whose guest manager starts no SOS and leaves the
  guests to the tests, and the release boot images besides the debug ones.
  The tree's zircon needs a venus-ci project. `--ci-mt8668` adds the MT8668
  board's drivers (`nora_ci_mt8668`), for a test image the board runs.
- `--bazel-assets`: bazel and what its workspaces download, as NORA's
  release assets unpack them (`bazelisk/`, `repos/`), for a host with no
  network. Without it, bazel and bazelisk take them from their own caches,
  or download them.
- The host needs what NORA's README names (the device-tree compiler `dtc`),
  and QEMU's build fetches its meson subprojects with git.

zircon is built as NORA builds it but for one thing: a tree whose zircon has
no `system/legacy` (a BSP's, Nebula's own) is built without `LEGACY_ULIB`
and `zircon_nebula_api`, which export that directory's libraries, and
without `zircon_nora`, which builds the Rust code for NORA's zircon.

`qemu-test.sh` boots it with the tree's `fx run-venus -z -9 -d -j 1 -c
"hee:ls /boot/bin:30"` (expect mode, no terminal) and passes when run-venus
exits 0 and the log has `Finished: HEE-BOOT.exp` and
`Finished: REE-BOOT.exp`: the hypervisor reached its shell, and so did the
REE, a guest of the hypervisor whose shell is on the HEE console
(`vmm shell`). `-o` names the log directory (default `out/nora/qemu-test/`:
`run-venus.log` and the serial consoles' logs; as with `build.sh`'s `-o`, a
later run replaces a directory an earlier run made, and refuses any other
non-empty one), `--timeout` the seconds before QEMU is stopped (600). By
hand, in a terminal: `source scripts/env.sh && fx
run-venus -z -9 -d` (in tmux add `-x`).

`qemu-test.sh --ci` runs the test image's tests, the tree's `fx ci-run
--suite venus_all`, and passes when no required test failed. Some of them
boot the default image, so build that one first, then the test image:

```sh
./qemu-build.sh --nebula-src ~/nebula
./qemu-build.sh --nebula-src ~/nebula --ci
./qemu-test.sh --nebula-src ~/nebula --ci
```

The log directory gets ci-run's `report.json`, `junit.xml` and `logs/`. The
tests boot QEMU themselves, each with a time limit of its own (`--timeout`
is not for them), on the ports 54320 to 54322: run one at a time on a host.
The tests that boot straight into zircon's `core-tests` are skipped, with the
reason in the report, on a zircon that does not build it (a BSP's).

`build.sh` and `qemu-build.sh` build into the same `out/venus-hee/arm64`
and `.config` of the tree, each from an empty directory: run `qemu-test.sh`
after `qemu-build.sh`, before `build.sh` runs on the tree again. The
same holds for `qemu-test.sh --ci`, whose suite boots the default image too:
after `build.sh`, build both images again first.

## Layout

| path | what |
| --- | --- |
| `build.sh` | the build |
| `qemu-build.sh`, `qemu-test.sh` | the QEMU build, its boot test and, with `--ci`, its test suite |
| `nora/`, `vendor/otg/` | NORA's files for a QEMU build, from `NORA-v2.1.2`, unchanged but for copyright headers added where there were none; `nora/qemu/bazel/grpc_extra_deps.bzl` is gRPC's, Apache-2.0 (its `LICENSE`, `NOTICE`); `nora/qemu/rules_nbl/` is rules_nbl `open-ddk-v2.0.0`, with the same exception |
| `lib/product-packages.py` | resolves a product's package set into one package file |
| `products/default`, `products/mtk8668` | MT8668's product |
