# ksu_susfs 2.4.0 userspace CLI (static arm64)

`tools/ksu_susfs` is the SUSFS 2.4.0 userspace CLI built as a static AArch64
ELF binary against glibc, for installing alongside the kernel side in this
repository.

## Binary

| | |
|---|---|
| Path | `tools/ksu_susfs` |
| Type | ELF 64-bit LSB executable, ARM aarch64, statically linked, stripped |
| Size | 564,312 bytes |
| SHA-256 | `bd0a4bab9f07b0023b589e12b5bce33eb4c4d8cfb5e89bb54e5209b31a04c135` |
| Checksum file | `tools/ksu_susfs.sha256` |
| Minimum kernel | GNU/Linux 3.7.0 (static glibc startup) |

Intended install path on device:

```
/data/adb/ksu/bin/ksu_susfs
```

It **must run as root**. `main()` exits with `-EPERM` when `getuid() != 0`,
before parsing any command.

## Source

- Project: SUSFS (`susfs4ksu`)
- Repository: <https://gitlab.com/simonpunk/susfs4ksu>
- Branch: `gki-android13-5.10`
- Commit: `bd01caf9ca7c20a2aa87499850c3cc109d9ab88c`
- Version: `SUSFS_VERSION "v2.4.0"` (`kernel_patches/include/linux/susfs.h`)
- CLI path inside the tree: `ksu_susfs/jni/` (`main.c`, `susfs_utils.c`,
  `features/*.c`, `includes/`, `Android.mk`, `Application.mk`)

The checkout is made at `work/susfs4ksu-240` (git-ignored). Only that checkout is
read; the repository's `vendor/` and `patches/` are not touched.

## Build

```
docker build -t moonstone-kbuild:1 tools
./tools/build-ksu_susfs.sh
```

`tools/Dockerfile` defines the build image: Ubuntu 22.04 with `binutils`,
`ca-certificates`, `gcc-aarch64-linux-gnu`, `git`, `make` and `patch`. Set
`IMAGE` to use a different tag.

The script is idempotent: it clones or checks out the commit if needed, copies
the CLI sources into a fresh scratch directory inside the Docker volume, applies
the compatibility patch, builds, verifies the result against
`tools/ksu_susfs.sha256`, and overwrites `tools/ksu_susfs`. Running it twice
produces the same SHA-256.

Environment:

- Image: `moonstone-kbuild:1`, built from `tools/Dockerfile`
- Volume: `b1-cli` (new scratch volume; recreated as needed)
- Compiler: `aarch64-linux-gnu-gcc` from the image. The script checks it with
  `docker run --rm "$IMAGE" aarch64-linux-gnu-gcc --version` and stops if it is
  missing.

The compile line is the C sources from `Android.mk` (`main.c`, `susfs_utils.c`,
`features/*.c`):

```
aarch64-linux-gnu-gcc \
    -static -O2 -s \
    -DPATH_MAX=4096 \
    -fstack-protector-strong -D_FORTIFY_SOURCE=2 \
    -ffunction-sections -fdata-sections -Wl,--gc-sections \
    -I tools/compat -I includes \
    -o tools/ksu_susfs \
    main.c susfs_utils.c features/*.c
```

The build runs inside the container as:

```
docker run --rm \
    -v work/susfs4ksu-240/ksu_susfs:/src:ro \
    -v tools/compat:/compat:ro \
    -v tools/patches:/patches:ro \
    -v tools:/out \
    -v b1-cli:/work \
    moonstone-kbuild:1 bash -euc '<copy, patch, compile, readelf checks>'
```

The script verifies the result with `readelf`: machine `AArch64` and no
`NEEDED` entries (i.e. not dynamically linked).

## Checksum

`tools/ksu_susfs.sha256` stores the expected digest. The build compares the new
binary against it and fails with `checksum mismatch` if they differ. To check a
binary by hand:

```
shasum -a 256 tools/ksu_susfs
```

## Glibc compatibility edits

The upstream CLI is an NDK/bionic project. Three changes were needed; nothing
else in the sources was modified.

1. **`struct stat` nanosecond fields** (`features/sus_kstat.c`, six accesses).
   bionic exposes `st_atime_nsec`, `st_mtime_nsec`, `st_ctime_nsec` and
   `st_atimensec`, `st_mtimensec`, `st_ctimensec`. glibc exposes the POSIX
   `struct timespec` members instead:
   `st_atim.tv_nsec`, `st_mtim.tv_nsec`, `st_ctim.tv_nsec`. The `st_atime`,
   `st_mtime`, `st_ctime` second fields are macros to `tv_sec` in both libcs
   and needed no change. Values written to the kernel structure are identical.
   Recorded in `tools/patches/ksu_susfs-2.4.0-glibc.patch`.

2. **`<android/log.h>` stub** (`tools/compat/android/log.h`).
   `includes/susfs_utils.h` includes the NDK logging header, which glibc does
   not provide. The CLI never calls the NDK logging functions: its `log()`
   macro in `includes/susfs_defs.h` is `printf`. The stub defines
   `android_LogPriority` and inline `__android_log_print`/`__android_log_write`
   only to satisfy the include and any incidental use.

3. **`PATH_MAX`** (compile flag, `-DPATH_MAX=4096`).
   The sources use `PATH_MAX` in `sus_kstat.c`, `sus_path.c`,
   `open_redirect.c` and `spoof_cmdline_or_bootconfig.c` without including
   `<limits.h>`. bionic provided it transitively; glibc does not. 4096 is the
   bionic value and matches the earlier 1.5.5 CLI port.

## Command surface

The subcommands in `main.c` match the 2.4.0 kernel command IDs in
`vendor/include/linux/susfs_def.h` (`0x55550`-`0x60030`), including
`add_sus_path_loop` (`0x55553`), `hide_sus_mnts_for_non_su_procs` (`0x55561`),
`enable_avc_log_spoofing` (`0x60010`) and `add_sus_map` (`0x60020`).

```
add_sus_path <path>
add_sus_path_loop <path>
set_sus_path_uid_filter <pkg[,pkg...]>
hide_sus_mnts_for_non_su_procs <0|1>
add_sus_map <path>
set_priority_uid_filter <pkg[,pkg...]>
add_open_redirect <target> <redirected> <uid_scheme>
add_sus_kstat_statically <path> <ino> <dev> <nlink> <size> \
    <atime> <atime_nsec> <mtime> <mtime_nsec> <ctime> <ctime_nsec> \
    <blocks> <blksize>
add_sus_kstat <path>
update_sus_kstat <path>
update_sus_kstat_full_clone <path>
enable_log <0|1>
set_cmdline_or_bootconfig <file>
enable_avc_log_spoofing <0|1>
set_uname <release> <version>
show <version|enabled_features|variant>
```

Running the binary with no arguments (as root) prints this help and exits
`-EINVAL`. `show enabled_features` prints the kernel's enabled SUSFS features;
on a kernel without SUSFS it prints
`[-] CMD: '0x555e2', SUSFS operation not supported, please enable it in kernel`.

## Layout

```
tools/ksu_susfs                              static arm64 binary
tools/ksu_susfs.sha256                       expected binary digest
tools/build-ksu_susfs.sh                     reproducible build script
tools/Dockerfile                             build image (Ubuntu 22.04 + cross gcc)
tools/patches/ksu_susfs-2.4.0-glibc.patch    struct stat compatibility edits
tools/compat/android/log.h                   local <android/log.h> stub
```
