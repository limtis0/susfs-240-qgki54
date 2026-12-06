# SUSFS 2.4.0 backport for QGKI / non-GKI Linux 5.4

Status: **validated on hardware.** It boots on a POCO X5 5G running crDroid 10.11 and Linux 5.4.283 QGKI, with BakaSU `main` and full LTO and CFI.

This repository carries the kernel side of SUSFS 2.4.0 for Linux 5.4 vendor kernels, including the pieces the public 5.4 port omits.

In the current series (`patches/series`):

- core SUSFS 2.4.0 (`sus_path` UID filter, priority UID filter, `sus_map`, `open_redirect`, kstat and mount logic)
- the eight KernelSU inline-hook call sites that inline-hook forks enforce at build time
- SELinux hide and AVC log spoofing, covering the context oracle, the access query, the status page and hidden-type `setxattr`, which rejects a hidden type at the same stage as an unknown type
- build-time removal of `ksu_*` / `susfs_*` names from the kallsyms table
- `/proc/cmdline` spoofing for 5.4, which has no `/proc/bootconfig`

On the reference device, `ksu_susfs show version` reports `v2.4.0`, the feature list contains every configured SUSFS feature, `/proc/kallsyms` exposes no KSU or SUSFS names, the cmdline spoof round-trips, and SELinux stays enforcing with no AVC denials from the hidden paths.

It does not include KernelSU itself, a manager, or any userspace tooling.

## Layout

```
patches/               kernel patch series, applied in the order given by patches/series
vendor/fs/susfs.c      SUSFS 2.4.0 core, upstream code with 5.4 compatibility shims
vendor/include/linux/  susfs.h, susfs_def.h
scripts/apply.sh       applies the series and copies the vendor sources into a tree
```

## Use

```
git clone <kernel tree> linux
./scripts/apply.sh linux
```

The tree must be a 5.4 vendor kernel. The series is generated against crDroid's
`android_kernel_xiaomi_sm6375` 14.0 at `42e99ef7f`, and structurally against AOSP
`android11-5.4`.

## KernelSU integration

`020-ksu-inline-hooks.patch` adds seven call sites that KernelSU inline-hook
forks expect: `setresuid`, `execveat`, `faccessat`, `sys_read`, `stat`,
`sys_reboot`, `input_handle_event`. `021-ksu-vfs-fstat-hook.patch` adds the
eighth call site, `ksu_handle_vfs_fstat`, in `vfs_statx_fd()`.

These patches target BakaSU `main` (the eight-hook era, December 2026), which is
the version synchronised with SUSFS 2.4.0. BakaSU v4.2.0-rc3 predates 2.4.0 by
seven weeks: it only defines seven of them, so applying 021 against rc3 fails at
link time with `undefined symbol: ksu_handle_vfs_fstat`. Kernels using a
KernelSU variant that hooks these paths itself do not need this series.

## Provenance

See `PROVENANCE.md`. Upstream SUSFS is GPL-2.0; every patch keeps its original
authorship, and the deltas applied on top are listed there.

## Support

No support is implied. This is a vendor-kernel backport of a moving upstream, and
it is expected to need fixups for trees other than the one it was generated
against.
