# Build-time removal of ksu_* / susfs_* names from the kallsyms table

Status: **implemented and compile-tested.** `patches/040-kallsyms.patch` is not
listed in `patches/series`; `010` + `020` + `021` + this patch builds and links
a 5.4.283 vendor kernel (arm64, clang, LTO and CFI off for the gate).

Patch: `patches/040-kallsyms.patch` (699 lines, 620 insertions, 1 deletion, two
files: `scripts/kallsyms.c`, `scripts/link-vmlinux.sh`).

Target tree: `/Users/vladimir/Projects/moonstone-susfs-kernel/work/kernel`
(crDroid 14.0, `42e99ef7f`, Linux 5.4.283).
Upstream: susfs4ksu `gki-android13-5.10` @ `bd01caf`, file
`kernel_patches/50_add_susfs_in_gki-android13-5.10.patch`, hunks
`scripts/kallsyms.c` (lines 2421-2989) and `scripts/link-vmlinux.sh`
(lines 2990-3004).

## 1. What 2.4.0 does, and what 010 did

010 ports the *runtime* filter from `10_enable_susfs_for_ksu.patch`: under
`CONFIG_KSU_SUSFS_HIDE_KSU_SUSFS_SYMBOLS`, `s_show()` in `kernel/kallsyms.c`
returns 0 for names in a fixed family list. The names stay in the image; only
the `/proc/kallsyms` listing is filtered, so a dump of `vmlinux`, or anything
that reads the kernel's own table, still sees them.

2.4.0 also removes them at build time: `scripts/kallsyms` gets a
`--ksu-susfs-symbol-hide` flag which drops matching symbols before the table is
compressed, and `scripts/link-vmlinux.sh` passes the flag when
`CONFIG_KSU_SUSFS_HIDE_KSU_SUSFS_SYMBOLS` is set. The names then never reach
`kallsyms_names` or `kallsyms_token_table`.

## 2. The 5.4 port

| Upstream 5.10 | This tree (5.4) |
|---|---|
| filter at the top of `is_ignored_symbol()`, called from `read_symbol()` | filter at the top of `symbol_valid()`, called by `build_initial_tok_table()` before `write_src()`; 5.4 has no `is_ignored_symbol()` |
| `--all-symbols`, `--absolute-percpu`, `--base-relative`, `--lto` | `--all-symbols`, `--absolute-percpu`, `--base-relative`; there is no `--lto` option here, so nothing to copy for it |
| flag added in `kallsyms()` of `link-vmlinux.sh` | same function, after the `CONFIG_KALLSYMS_ALL` block |

`symbol_valid()` is the 5.4 place where a symbol is dropped from the table for
good: `build_initial_tok_table()` compacts the array and frees the rejected
entries before the token table is learned, so a dropped name contributes
nothing to `kallsyms_names`, `kallsyms_markers` or the compression dictionary.
It runs in both kallsyms passes, so pass 1 and pass 2 agree.

`link-vmlinux.sh` sources `include/config/auto.conf` itself (line 333), so the
flag is controlled by the generated config, not by the environment.

## 3. The two prefix tables

`ksu_susfs_symbol_prefixes[]` is upstream's `ksu_susfs_prefixes[]`, 517 entries,
copied verbatim (attribution is in the comment above the table and in the patch
header). It catches the names that carry no `ksu_`/`susfs_` prefix
(`anon_ksu_fops`, `fake_status`, `add_rule`, `cached_adbd_sid`, `do_get_info`,
`reset_avc_cache`, ...).

`ksu_susfs_name_prefixes[]` is the family list 010 hides at runtime, in the same
spelling, plus one entry: `__initcall__kmod_kernelsu`, `__initcall_kernelsu`,
`__ksu_`, `apply_kernelsu`, `escape_to_`, `getenforce`, `handle_sepolicy`,
`is_ksu_`, `is_manager_`, `is_zygote`, `kernelsu`, `ksu_`, `ksud`,
`on_post_fs_data`, `setenforce`, `setup_selinux`, `susfs_`, `track_throne`,
`try_umount`.

It is needed because upstream's list is a snapshot of one build's symbol names.
It pins `__initcall__kmod_kernelsu__355_187_kernelsu_init6`, an id that changes
per build and does not even exist when KernelSU is built in (`=y` produces
`__initcall_kernelsu_init6`), and it does not cover names a later KernelSU
adds. `__initcall_kernelsu` is that built-in variant; without it the gate left
exactly one KSU name in the table.

Two guards deviate from a literal copy:

- entries shorter than three characters are matched exactly. The upstream list
  contains the static `g`; as a prefix it would drop every symbol beginning with
  `g` (`get_*`, `generic_*`, ...) from the table, and with it from ftrace
  filters, kprobes, `%pS` and BPF name lookups. In the gate 2398 `g*` symbols
  were kept and only `g` itself was dropped.
- `__cfi_<name>` and `__kcfi_typeid_<name>` are unwrapped before matching. 5.4
  CFI (`-fsanitize=cfi`) emits `__cfi_<name>` for every address-taken function,
  so `__cfi_ksu_handle_execveat` would otherwise survive. Upstream lists
  `__kcfi_typeid_*` for its own CFI variant only.

## 4. Interaction with 010's runtime filter

With `CONFIG_KSU_SUSFS_HIDE_KSU_SUSFS_SYMBOLS=y` the build-time filter removes
the names, so `s_show()` has nothing left to match: the runtime filter becomes a
no-op. It is kept unchanged on purpose.

- it costs one short `strncmp` chain per printed symbol, only in the config that
  already accepts the build-time filter, and nothing when the option is unset;
- it still covers a kernel linked without the new flag (an old `vmlinux` object,
  or a build that bypasses this `link-vmlinux.sh`);
- keeping it means 010 stays byte-identical, which matters for bisecting the
  series.

With the option unset, `link-vmlinux.sh` adds no flag and `scripts/kallsyms`
behaves exactly as before: no build change, no `#ifdef` in the host tool.

## 5. Compile gate

Docker `moonstone-kbuild:1`, `--platform linux/arm64`, fresh volume
`b3-kallsyms`, clang/LLD, `-j8`. Deletions: LTO and CFI off, as required.

```
git -C <kernel> archive HEAD | tar -x -C /build
/repo/scripts/apply.sh /build                      # 010, 020, 021
patch -p1 --forward < /repo/patches/040-kallsyms.patch
cp -a <BakaSU main>/. /build/KernelSU/
ln -s ../KernelSU/kernel drivers/kernelsu
make O=/build/out ARCH=arm64 CC=clang HOSTCC=gcc LD=ld.lld LLVM=1 LLVM_IAS=1 moonstone_defconfig
scripts/config --file out/.config -e KSU -e KSU_SUSFS -e KSU_SUSFS_SUS_PATH \
    -e KSU_SUSFS_SUS_MOUNT -e KSU_SUSFS_SUS_KSTAT -e KSU_SUSFS_SPOOF_UNAME \
    -e KSU_SUSFS_HIDE_KSU_SUSFS_SYMBOLS -e KSU_SUSFS_OPEN_REDIRECT \
    -e KSU_SUSFS_SUS_MAP -d KSU_SUSFS_ENABLE_LOG \
    -d KSU_SUSFS_SPOOF_CMDLINE_OR_BOOTCONFIG -d LTO_CLANG -d CFI_CLANG
make ... olddefconfig
make ... scripts                                   # HOSTCC scripts/kallsyms
make ... -j8                                       # full build, exit 0
```

Resulting config: `CONFIG_KSU=y`, `CONFIG_KSU_SUSFS=y`,
`CONFIG_KSU_SUSFS_HIDE_KSU_SUSFS_SYMBOLS=y`, `CONFIG_KALLSYMS=y`,
`CONFIG_KALLSYMS_ALL=y`, `CONFIG_KALLSYMS_BASE_RELATIVE=y`, `CONFIG_LTO_NONE=y`,
no `CONFIG_CFI_CLANG`. The build ran both kallsyms passes
(`KSYM .tmp_vmlinux.kallsyms1.o`, `KSYM .tmp_vmlinux.kallsyms2.o`) and
`OBJCOPY arch/arm64/boot/Image`.

Evidence. The table was decoded from each vmlinux: `kallsyms_names`,
`kallsyms_num_syms`, `kallsyms_token_table` and `kallsyms_token_index` are read
out of the ELF, the compressed names are expanded exactly as
`kallsyms_expand_symbol()` does (5.4: one length byte, no `0x80` extension),
and the leading type character is stripped. "Unfiltered" is the same link with
`CONFIG_KSU_SUSFS_HIDE_KSU_SUSFS_SYMBOLS` removed from
`out/include/config/auto.conf` (the file `link-vmlinux.sh` sources), everything
else identical; only 3 objects were rebuilt (version stamp), the link and both
kallsyms passes ran again.

| check | filtered (option `y`) | unfiltered (flag off) |
|---|---|---|
| decoded `kallsyms_num_syms` | **160035** | **160565** |
| distinct decoded names | 149766 | 150291 |
| names in the hide families (`ksu_`, `__ksu_`, `susfs_`, `ksud`, `kernelsu`, `is_ksu_`, `is_manager_`, `escape_to_`, `setup_selinux`, `track_throne`, `is_zygote`, `getenforce`, `setenforce`, `on_post_fs_data`, `try_umount`, `apply_kernelsu`, `handle_sepolicy`, `__initcall*kernelsu`) | **0** | **369** |
| distinct names dropped by the flag | 525 | - |
| `nm vmlinux` symbols matching `ksu_`/`susfs_` | 348 | 348 |
| `.rodata` size | 0xa139bd | 0xa15f9d |

The ELF check is the control: the code and data are still there
(`T ksu_handle_vfs_fstat`, `T ksu_handle_execveat`, `T susfs_init`), only the
table changed. `kallsyms_num_syms` differs by exactly the 530 dropped entries
(525 distinct names).

`strings vmlinux | grep -c` is **not** a usable check here: names live in the
token-compressed table, so both images report the same 674 `ksu_` and 230
`susfs_` hits (paths and messages, plus leftover tokens). Decoding the table is
what proves the effect.

Classification of the 525 dropped names: 520 belong to KernelSU or SUSFS (513
are defined in `drivers/kernelsu/built-in.a` or `fs/susfs.o`, the rest are SUSFS
statics added to `fs/namespace.c` and `fs/proc_namespace.c` by 010, plus
`__initcall_kernelsu_init6`, which the linker generates). Five kernel statics
are collateral, all `b`/`d` symbols in vendor drivers, all harmless to a running
system (their code and data stay; only the name entry goes):

| name | object |
|---|---|
| `is_inited` | `drivers/soc/qcom/subsys-pil-tz.o` |
| `is_init_done` | `techpack/audio/dsp/digital-cdc-rsc-mgr.o` |
| `is_initialized` | `drivers/staging/qca-wifi-host-cmn/os_if/linux/wlan_osif_request_manager.o` |
| `filenametr_cmp` | `security/selinux/ss/policydb.o` |
| `filenametr_hash` | `security/selinux/ss/policydb.o` |

The last two come straight from upstream's table; they cost a name-based
kprobe/ftrace/`%pS` lookup on those statics, nothing else. Pruning those four
entries from the copied table would remove the collateral if the owner prefers
exactness over a verbatim copy. The `g` entry is not collateral: the only `g`
symbol in this build is `fs/susfs.o`'s own static.

## 6. Residual risk

- **CFI** (`CONFIG_CFI_CLANG=y`, the default in `moonstone_defconfig`): handled by
  unwrapping `__cfi_`. Not compiled here (the gate disables LTO/CFI); the
  generated `__cfi_*` names are matched by prefix, which is the same mechanism
  that is proven on the plain build.
- **LTO** (`CONFIG_LTO_CLANG=y`, also default): not compiled here. ThinLTO
  appends `.llvm.<hash>` to local names; prefix matching still drops
  `ksu_foo.llvm.123`. It may also promote a static to a global without a suffix,
  which the family list still catches. A full LTO build should be run before
  shipping.
- **Upstream list drift**: the 517 entries are from 2.4.0. A future KernelSU
  name outside the families is not dropped until the list is refreshed; the
  family list is what makes this unlikely.
- **The ELF keeps the names**: `nm vmlinux` still lists `ksu_*`/`susfs_*`, and
  strings in the image still mention paths and module params. Anything that
  scans the whole image rather than kallsyms is not addressed here.
- **`/proc/kallsyms` count**: `kallsyms_num_syms` shrinks by the dropped
  entries; nothing in the kernel assumes the old value.
- **KernelSU's own symbol resolver** looks up kernel symbols by name
  (`do_execveat_common`, ...), none of which are in the dropped set, so the
  hooks that resolve symbols keep working.
