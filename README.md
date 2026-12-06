# SUSFS 2.4.0 backport for QGKI / non-GKI Linux 5.4

Status: **work in progress.** It compiles against a 5.4.283 vendor tree and has not yet been boot-tested on hardware.

This repository carries the kernel side of SUSFS 2.4.0 for Linux 5.4 vendor kernels, including the pieces the public 5.4 port omits.

In the current series (`patches/series`):

- core SUSFS 2.4.0 (`sus_path` UID filter, priority UID filter, `sus_map`, `open_redirect`, kstat and mount logic)
- the seven KernelSU inline-hook call sites that inline-hook forks enforce at build time

Planned, not yet in the series:

- SELinux hide and AVC log spoofing — draft at `patches/draft/030-selinux-hide-avc.patch`, analysis at `docs/selinux-hide-avc-port.md`; not compiled yet
- build-time removal of `ksu_*` / `susfs_*` names from the kallsyms table
- `/proc/cmdline` spoofing for 5.4, which has no `/proc/bootconfig`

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

`020-ksu-inline-hooks.patch` adds the seven call sites that KernelSU inline-hook
forks expect: `setresuid`, `execveat`, `faccessat`, `sys_read`, `stat`,
`sys_reboot`, `input_handle_event`. It was written against BakaSU v4.2.0-rc3,
whose build-time hook check enforces them. Kernels using a KernelSU variant that
hooks these paths itself do not need this patch.

## Provenance

See `PROVENANCE.md`. Upstream SUSFS is GPL-2.0; every patch keeps its original
authorship, and the deltas applied on top are listed there.

## Support

No support is implied. This is a vendor-kernel backport of a moving upstream, and
it is expected to need fixups for trees other than the one it was generated
against.
