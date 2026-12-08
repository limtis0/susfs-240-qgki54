# Provenance

## Upstream

- Project: SUSFS (`susfs4ksu`)
- Author: simonpunk
- Repository: https://gitlab.com/simonpunk/susfs4ksu
- Branch: `gki-android13-5.10`
- Commit: `bd01caf9ca7c20a2aa87499850c3cc109d9ab88c` (2026-12-05)
- Version: `SUSFS_VERSION "v2.4.0"`

The files in `vendor/` are upstream 2.4.0. `include/linux/susfs.h` is byte-identical
to upstream. `fs/susfs.c` carries 48 added and 4 removed lines, every one a 5.4
compatibility change: `vmalloc.h`, `kfree_rcu` for pre-5.3, `LINUX_VERSION_CODE`
gates for fsnotify callback signatures (4.18/5.2/5.9), and `fsnotify_add_mark`
versus `fsnotify_add_inode_mark`. `include/linux/susfs_def.h` differs by three
lines (`bits.h` to `cred.h`, and `__kuid_val(current_uid())`).

## 5.4 port base

- Project: `midori01/susfs4ksu`
- Branch: `qgki-android11-5.4`
- Commit: `cdfac19387f2ca69329c3f12b545c9a1ff1cd989` (2026-12-05)
- Relationship: upstream history plus three commits by midori01:
  `chore: Drop unrelated files`, `kernel: Adapt susfs.c and susfs_def.h for non-GKI`,
  `kernel_patches: Add de-inlined hooks SUSFS for qgki-android11-5.4`

That branch was generated against a Samsung OneUI 5.4 vendor tree. Four hunks
reference context that exists only there (`CONFIG_NOMOUNT`, `CONFIG_FASTUH_KDP`,
`@fs.sec`, `linux/task_integrity.h`); this repository rewrites them for stock 5.4.

## Deltas applied here

1. `fs/Makefile`: add `obj-$(CONFIG_KSU_SUSFS) += susfs.o`. The port relies on a
   `CONFIG_NOMOUNT` anchor that does not exist here; without this line there is no
   build rule for `fs/susfs.c`.
2. `fs/namespace.c`: relocate the include block and the `susfs_def.h` guard.
3. `fs/namespace.c`: drop the hunk that adds `VFSMOUNT_MNT_FLAGS_KSU_UNSHARED_MNT`
   inside the Samsung `CONFIG_FASTUH_KDP` branch, and drop that branch: it
   references `struct kdp_mount`, which exists only in Samsung's tree. The
   non-FASTUH equivalent is unconditional.
4. `fs/proc/base.c`: relocate the include block.
5. Restore the eight KernelSU inline-hook call sites from upstream 2.4.0
   (`fs/exec.c`, `fs/open.c`, `fs/read_write.c`, `fs/stat.c`, `kernel/reboot.c`,
   `kernel/sys.c`, `drivers/input/input.c`), which the 5.4 port dropped.
   `020-ksu-inline-hooks.patch` carries the seven upstream sites;
   `021-ksu-vfs-fstat-hook.patch` adds `ksu_handle_vfs_fstat(fd, &stat->size)`
   in `vfs_statx_fd()` after the SUS_KSTAT block, the eighth site expected by
   BakaSU `main`.
6. SELinux hide and AVC log spoofing: implemented as
   `030-selinux-hide-avc.patch` for
   `security/selinux/{avc,hooks,selinuxfs,ss/services,status}.c`. The port record
   is `docs/selinux-hide-avc-port.md`.
7. Build-time kallsyms removal: implemented as `040-kallsyms.patch`. It adds
   the `--ksu-susfs-symbol-hide` flag to `scripts/kallsyms.c` and passes it
   from `scripts/link-vmlinux.sh`. `ksu_susfs_symbol_prefixes[]` is upstream's
   `ksu_susfs_prefixes[]`, 517 entries copied verbatim from SUSFS 2.4.0
   (branch `gki-android13-5.10`, commit
   `bd01caf9ca7c20a2aa87499850c3cc109d9ab88c`, file
   `kernel_patches/50_add_susfs_in_gki-android13-5.10.patch`, the
   `scripts/kallsyms.c` and `scripts/link-vmlinux.sh` hunks). The second table,
   `ksu_susfs_name_prefixes[]`, is 010's runtime family list in the same
   spelling plus `__initcall_kernelsu`. Design and evidence are in
   `docs/kallsyms-build-time-removal.md`.
8. `/proc/cmdline` spoofing: implemented as `050-cmdline-spoof.patch`. Upstream
   hooks `fs/proc/bootconfig.c`, which does not exist in 5.4, so the hook lives
   in `fs/proc/cmdline.c`.

## Known upstream bug carried here

`fs/susfs.c` does not compile with `CONFIG_KSU_SUSFS_ENABLE_LOG=n`:
`SUSFS_LOGI_RL` is undefined in that configuration. The series fixes the macro
rather than forcing logging on.

### `SUSFS_LOGI_RL` with `CONFIG_KSU_SUSFS_ENABLE_LOG=n`

Upstream 2.4.0 defines `SUSFS_LOGI_RL` and `SUSFS_LOGE_RL` only inside the
`CONFIG_KSU_SUSFS_ENABLE_LOG` branch, but `susfs_add_sus_type()` and
`susfs_add_sus_av_rule()` use `SUSFS_LOGI_RL` unconditionally, so the file
fails to build when logging is off. `vendor/fs/susfs.c` now defines both
ratelimited macros as no-ops in the `#else` branch, under a
`LINUX_VERSION_CODE < KERNEL_VERSION(5, 10, 0)` guard so the change stays
scoped to this 5.4 backport. The logging branch is untouched and logging
remains off: 6 added lines, no behaviour change.

## Licensing

SUSFS is GPL-2.0. Kernel patches derived from it remain GPL-2.0. See `LICENSE`.
