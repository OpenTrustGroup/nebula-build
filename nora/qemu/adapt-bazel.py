#!/usr/bin/env python3
# Copyright 2026 Open Trust Group. All rights reserved.
# Use of this source code is governed by a BSD-style license that can be
# found in the LICENSE file.
#
# The REE bazel workspace as open-ddk builds it, offline and with linux 6.6
# only. bazel/ree/ is a farm of symlinks into build/bazel/ree/ (build/
# bazel_symlink.sh); this replaces two of its links with edited copies and
# leaves build/ as it is:
#   WORKSPACE    rules_nbl from nora/qemu/rules_nbl/, not the upstream Gerrit (or,
#                on NORA-dev, not third_party/rules_nbl/);
#                no linux 4.9, 4.19 or 5.4 tree; gRPC's extra dependencies
#                from nora/qemu/bazel/, which names the Go SDK by its
#                checksum (rules_go would otherwise ask golang.org for its
#                list of releases every time, which no cache can answer)
#   BUILD.bazel  gen_init_cpio from linux 6.6; no images of the old kernels;
#                the root file system is open-ddk's (qemu/linux-rootfs.genrule):
#                busybox, rprocd, nblruncmd and gzfs_d, dropbear, socat, iperf3 -- not
#                Nebula's TEE-era daemons, tests and test keys
# Each edit must find what it edits: a tag that changes these files stops
# here instead of building something else.
#   adapt-bazel.py <nebula root>
import os
import re
import sys

root = os.path.abspath(sys.argv[1])
ree = os.path.join(root, 'bazel', 'ree')


def edit(name, edits):
    src = os.path.join(root, 'build', 'bazel', 'ree', name)
    s = open(src).read()
    for what, pattern, repl in edits:
        s, n = re.subn(pattern, repl, s, flags=re.M | re.S)
        if not n:
            sys.exit('adapt-bazel: %s: no %s' % (name, what))
    dst = os.path.join(ree, name)
    if os.path.lexists(dst):
        os.remove(dst)
    open(dst, 'w').write(s)


def drop_repo(name):
    return ('the %s repository' % name,
            r'^new_local_repository\(\n    name = "%s",\n.*?^\)\n\n?' % re.escape(name), '')


edit('WORKSPACE', [
    ('rules_nbl from Gerrit or third_party/',
     r'^(git|local)_repository\(\n    name = "io_bazel_rules_nbl",\n.*?^\)\n',
     'local_repository(\n    name = "io_bazel_rules_nbl",\n'
     '    path = "../../nora/qemu/rules_nbl",\n)\n'),
    drop_repo('linux_4.9'), drop_repo('linux_4.19'), drop_repo('linux_5.4'),
    ('gRPC\'s extra dependencies',
     r'^load\("@com_github_grpc_grpc//bazel:grpc_extra_deps\.bzl", "grpc_extra_deps"\)\n+grpc_extra_deps\(\)\n',
     'local_repository(\n    name = "open_ddk_qemu",\n    path = "../../nora/qemu/bazel",\n)\n\n'
     'load("@open_ddk_qemu//:grpc_extra_deps.bzl", "grpc_extra_deps_offline")\n\n'
     'grpc_extra_deps_offline()\n'),
])
ROOTFS = open(os.path.join(os.path.dirname(os.path.abspath(__file__)), 'linux-rootfs.genrule')).read()
# The guest test files go in only as far as the tree's build has them: each
# line naming a guest_test_* target stays where the build fork's
# scripts.BUILD declares that target (a line's targets may be newer than the
# build fork, as guest_test_rdinit is than feature/sow-2026's), and
# /test_utils with them. The files the guest's inittab runs come as a set:
# a build fork with some of them and not the others stops the adaptation.
_scripts = os.path.join(root, 'bazel', 'ree', 'scripts.BUILD')
_declared = set(re.findall(r'name\s*=\s*"(guest_test_\w+)"', open(_scripts).read())
                if os.path.exists(_scripts) else [])
_base = {'guest_test_inittab', 'guest_test_console', 'guest_test_mount'}
if _declared and not _base <= _declared:
    sys.exit('adapt-bazel: bazel/ree/scripts.BUILD declares %s of the guest test files '
             'but not %s' % (', '.join(sorted(_declared & _base)),
                             ', '.join(sorted(_base - _declared))))
_kept = []
for _l in ROOTFS.splitlines(True):
    _names = set(re.findall(r'guest_test_\w+', _l))
    _names.discard('guest_test')
    if _names - _declared:
        continue
    _kept.append(_l)
if not _declared:
    _kept = [l for l in _kept if l.strip() != 'dir /test_utils 755 0 0']
ROOTFS = ''.join(_kept)
edit('BUILD.bazel', [
    ('gen_init_cpio from linux 4.9', r'"@linux_4\.9//:gen_init_cpio\.c"', '"@linux_6.6//:gen_init_cpio.c"'),
    ('the old kernel images', r'^build_linux_image\("(4\.9|4\.19|5\.4)"\)\n', ''),
    ('the root file system', r'^genrule\(\n    name = "linux-rootfs",\n.*?^\)\n', lambda m: ROOTFS),
])
print('bazel/ree: WORKSPACE and BUILD.bazel adapted')
