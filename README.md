# SUSFS 2.4.0 backport for QGKI / non-GKI Linux 5.4

Kernel side of SUSFS 2.4.0 for Linux 5.4 vendor kernels, including the pieces the
public 5.4 port omits. Provenance is recorded in `PROVENANCE.md`.

## Series

`patches/series`, applied in order:

- `010-susfs-core-2.4.0.patch`: SUSFS 2.4.0 core (`sus_path` UID filter, priority
  UID filter, `sus_map`, `open_redirect`, kstat and mount logic)
- `020-ksu-inline-hooks.patch`, `021-ksu-vfs-fstat-hook.patch`: the eight
  KernelSU inline-hook call sites that inline-hook forks enforce at build time
- `030-selinux-hide-avc.patch`: SELinux hide and AVC log spoofing (context
  oracle, access query, status page, hidden-type `setxattr`)
- `040-kallsyms.patch`: build-time removal of `ksu_*` / `susfs_*` names from the
  kallsyms table
- `050-cmdline-spoof.patch`: `/proc/cmdline` spoofing for 5.4, which has no
  `/proc/bootconfig`

## Apply

```
./scripts/apply.sh /path/to/kernel
```

The series and the `vendor/` sources are generated against crDroid's
`android_kernel_xiaomi_sm6375` 14.0 at `42e99ef7f`, structurally against AOSP
`android11-5.4`.

## CLI

Build:

```
./tools/build-ksu_susfs.sh
```

Install as root on the device:

```
adb push tools/ksu_susfs /data/adb/ksu/bin/ksu_susfs
adb shell su -c 'chmod 0755 /data/adb/ksu/bin/ksu_susfs'
```

`ksu_susfs` must run as root. See `tools/README.md`.
