# SUSFS 2.4.0 SELinux hide + AVC spoofing: 5.10 -> 5.4 port assessment

Status: **draft.** The accompanying patch has not been compiled. It applies cleanly
to the pristine tree (`git apply --check`), but it is deliberately not listed in
`patches/series`. It becomes `030-selinux-hide-avc.patch` when B2 starts.

Draft: `patches/draft/030-selinux-hide-avc.patch` (991 lines, 802 insertions,
5 files: avc.c, hooks.c, selinuxfs.c, ss/services.c, ss/status.c).

Target tree: `/Users/vladimir/Projects/moonstone-susfs-kernel/work/kernel` (crDroid 14.0, `42e99ef7f`).
Repo under assessment: `/Users/vladimir/Projects/susfs-240-qgki54`.
Upstream: susfs4ksu `gki-android13-5.10` @ `bd01caf`, file
`kernel_patches/50_add_susfs_in_gki-android13-5.10.patch` (hunks at lines 3005-3982).
KernelSU side: BakaSU v4.2.0-rc3 `kernel/feature/selinux_hide.c` (2145 lines).

## 0. Repo state

`patches/` contains only `series` (`010-susfs-core-2.4.0.patch`,
`020-ksu-inline-hooks.patch`); the patch files themselves are absent, so the
SELinux port described in README/PROVENANCE is planned, not present. This report
and the draft `030-selinux-hide-avc.patch` are the first implementation.

## 1. Upstream 5.10 hunks and their 5.4 counterparts

| # | File (5.10) | Hunk | What it does | Structures used | 5.4 difference |
|---|---|---|---|---|---|
| 1 | `security/selinux/avc.c` 3005-3016 | include block | extern `susfs_ksu_sid`, `susfs_priv_app_sid`, `susfs_is_avc_log_spoofing_enabled` | `struct static_key_false` | none; needs `linux/jump_label.h` explicitly in 5.4 |
| 2 | `avc.c` 3018-3046 | `avc_audit_post_callback()` | when `sad->tsid == susfs_ksu_sid`, print `tsid=<priv_app_sid>` or `tcontext=u:r:priv_app:s0:c512,c768`, then jump past the real print | `common_audit_data`, `selinux_audit_data` (`state`, `ssid`, `tsid`, `tclass`, `denied`); **no `avc_node` involvement** | 5.4 body is the same logic but braces + `kfree(scontext)`; upstream leak when `rc==0` (fixed in draft) |
| 3 | `hooks.c` 3048-3066 | extern block after `struct selinux_state selinux_state;` | `ksu_selinux_hide_running`, `susfs_security_context_to_sid(_force)` | `selinux_state` | 5.4 defines `selinux_state` under `CONFIG_QCOM_RTIC __rticdata`; externs unaffected |
| 4 | `hooks.c` 3068-3222 | clone of `selinux_inode_setxattr` + `post_setxattr` | alternate setxattr path that resolves labels through the SUSFS context lookup (hidden types fail with EINVAL), app UID (>=10000) + hide-running gate; swaps two `LSM_HOOK_INIT` entries | `inode_security_struct` (`sid`,`sclass`,`initialized`,`lock`), `superblock_security_struct` (`flags`,`sid`), `common_audit_data`, `has_cap_mac_admin` | `selinux_initialized(&state)` does not exist in 5.4; use `selinux_state.initialized`. Function signatures identical. `has_cap_mac_admin` present at hooks.c:3145 |
| 5 | `hooks.c` 3224-3384 | clone of `selinux_setprocattr` | intercepts writes of `current` for app UIDs, resolves context through SUSFS lookup before `commit_creds`; swaps `setprocattr` hook | `task_security_struct` (`sid`,`exec_sid`,`create_sid`,`keycreate_sid`,`sockcreate_sid`) | same prototype in 5.4 (`hooks.c:6408`); comment refers to `selinux_bprm_set_creds` not `_for_exec` |
| 6 | `selinuxfs.c` 3417-3450 | extern block | fake status page + SUSFS lookup helpers | `struct page`, `struct static_key_false`, `av_decision` | none |
| 7 | `selinuxfs.c` 3452-3486 | `sel_open_handle_status()` | app UIDs get `fake_status` page; late init via key | `selinux_fs_info->state`, `selinux_kernel_status` | 5.4 page is `state->ss->status_page` (only used by KernelSU, not by this hunk) |
| 8 | `selinuxfs.c` 3488-3541 | `susfs_sel_write_context` + wrapper | `/sys/fs/selinux/context` through SUSFS lookup | `selinux_fs_info`, `avc_has_perm` | identical in 5.4 (`selinuxfs.c:592`) |
| 9 | `selinuxfs.c` 3543-3560, 3592-3620 | `write_op[]` table | route `SEL_ACCESS`/`SEL_CONTEXT` through wrappers | `static ssize_t (*const write_op[])` | identical table at `selinuxfs.c:769` |
| 10 | `selinuxfs.c` 3562-3590 | `susfs_sel_write_access` + wrapper | `/sys/fs/selinux/access` via SUSFS compute_av | `av_decision` | identical in 5.4 (`selinuxfs.c:812`) |
| 11 | `ss/services.c` 3622-3640 | extern block | `susfs_is_current_ksu_domain`, `susfs_is_sus_type_rcu`, `susfs_spoof_avd_allowed_rcu`, `selinux_state` | - | `selinux_state` already extern in `security.h` |
| 12 | `ss/services.c` 3642-3672 | `selinux_policy_commit()` | if KSU domain, keep `oldpolicy->latest_granting` so `avdSeqNo` does not advance | `struct selinux_policy` (`policydb`,`sidtab`,`latest_granting`), `state->policy`, `state->policy_mutex` | **no `selinux_policy` in 5.4** and no commit function: patch `security_load_policy()` at the two `seqno = ++state->ss->latest_granting` sites (`ss/services.c:2208`, `:2282`) |
| 13 | `ss/services.c` 3674-3704 | `security_set_bools()` | same seqno preservation | `struct selinux_policy` | 5.4 uses `state->ss->latest_granting` inline (`:2986`); conditional assignment |
| 14 | `ss/services.c` 3706-3932 | appended helpers: `susfs_string_to_context_struct`, `susfs_security_context_to_sid_core`, `_to_sid`, `_str_to_sid`, `_to_sid_default`, `_to_sid_force`, `susfs_security_compute_av_user` | context-to-SID that refuses hidden types; AV computation that applies `susfs_spoof_avd_allowed_rcu()` | 5.10: `state->policy` + RCU, `policy->policydb/sidtab`, `avd_init(policy,avd)`, `sidtab_search()` | 5.4: `state->ss->policydb/sidtab` under `read_lock(&state->ss->policy_rwlock)`; `avd_init(state,avd)`; `string_to_context_struct` has **no length arg** and uses `hashtab_search(pol->p_users.table, ...)` instead of `symtab_search`; no `-ESTALE` retry; must insert via `context_struct_to_sid()` so `context->hash` is computed |
| 15 | `status.c` 3934-3982 | `selinux_status_update_setenforce/policyload` | when KSU domain, write value but skip the seqlock `sequence++` pair | `selinux_state->status_page`, `status_lock`, `struct selinux_kernel_status` | **file is `security/selinux/ss/status.c` in 5.4**, and both page and mutex live in `state->ss` (`ss/services.h:24-33`) |

## 2. Confirmed 5.4 layout (read from the pristine tree)

- `security/selinux/include/security.h:100-113`:
  `struct selinux_state { bool disabled, enforcing, checkreqprot, initialized,
  policycap[], android_netlink_*; struct selinux_avc *avc; struct selinux_ss *ss; }`.
  No `policy`, no `policy_mutex`, no `status_page`, no `status_lock`.
- `security/selinux/ss/services.h:24-33`:
  `struct selinux_ss { struct sidtab *sidtab; struct policydb policydb; rwlock_t
  policy_rwlock; u32 latest_granting; struct selinux_map map; struct page
  *status_page; struct mutex status_lock; }`.
- `ss/services.c:86` `static struct selinux_ss selinux_ss;` and `:88`
  `selinux_ss_init()` -> `selinux_state.ss` points at that file-static object.
  **Consequence: there is no global symbol `selinux_status_lock` and no
  `selinux_status_page` on 5.4.**
- 5.4's ACK backports mean `ss/services.c` is already 5.10-shaped in places:
  `context_struct_compute_av(policydb, ...)` at `:613`, `avd_init(state,avd)` at
  `:935`, `security_compute_av_user()` at `:1149`. That is why the upstream
  helper code ports with only locking/API changes.

## 3. What BakaSU v4.2.0-rc3 needs from the kernel

All paths are `kernel/feature/selinux_hide.c` unless noted.

Symbols it defines and upstream SUSFS reads (non-static because
`KSU_COMPAT_HAS_SUSFS_FEATURE_SELINUX_HIDE` makes `__maybe_static` empty):

| Symbol | Line | Needed by |
|---|---|---|
| `ksu_selinux_hide_enabled` | 49 | selinuxfs.c (declared, not used in upstream hunk) |
| `ksu_selinux_hide_running` | 51 | hooks.c, selinuxfs.c gates **and BakaSU's own build detection** (`kernel/tools/susfs_compat.mk` greps `security/selinux/hooks.c` for this name) |
| `fake_status_initialize_key` (`struct static_key_false`) | 56 | selinuxfs.c late init |
| `fake_status` (`struct page *`) | 61 | selinuxfs.c open hook |
| `initialize_fake_status()` | 63, 788 | selinuxfs.c open hook |
| `ksu_selinux_status_lock` (internal) | 62 | its own init |

Kernel-side requirements of its own (standalone) hook path, all skipped when the
manual-hook marker is present:

- `struct security_hook_list`, `security_hook_heads.setprocattr`, `hp->lsm`,
  `hp->hook.setprocattr`, `ksu_patch_text()` - setprocattr interception at
  585-621; unhook at 432-445. Declares `extern setprocattr_fn ksu_orig_setprocattr` (298).
- `extern ssize_t (*const write_op[])(...)` (550) or kallsyms `write_op` (548),
  then `ksu_patch_text(&write_op[SEL_CONTEXT])` (559-577). It also duplicates
  `enum sel_inos` locally (66-88) and indexes the array numerically - fragile if
  the enum changes.
- `extern struct file_operations sel_handle_status_ops` (393) or kallsyms (391);
  patches `ops->open` (400-409).
- `struct selinux_ss` fields: `policy_rwlock` (520), `latest_granting` (528),
  `policydb` (531), `sidtab` (533) - via `fake_state.ss` (514).
- Status page: `selinux_state.ss->status_lock` (794) and
  `selinux_state.ss->status_page` (813) are only used in the branch gated by
  `KSU_COMPAT_USE_SELINUX_STATE`, **which is never defined in this BakaSU release**
  (grep over v4.2.0-rc3 finds no definition). For 5.4 it therefore falls to
  `#elif defined(CONFIG_KALLSYMS_ALL)` (795-800) or `extern struct mutex
  selinux_status_lock;` (802) - neither exists on 5.4 (see section 2).
- SELinux service functions used in its standalone copies:
  `security_context_to_sid` / `security_sid_to_context` /
  `security_compute_av_user` / `avc_has_perm` with `&fake_state` / `&selinux_state`
  (173, 177, 265, 322), plus `sidtab_destroy` (759) and its own local copies of
  `context_struct_compute_av`, `avd_init`, `string_to_context_struct` (872-2145).
- Kconfig: `kernel/Kconfig:104 config KSU_SUSFS` (bool, depends on
  `THREAD_INFO_IN_TASK && 64BIT`), with per-feature switches at 169-238.
  `KSU_COMPAT_HAS_SUSFS_FEATURE_SELINUX_HIDE` is set by
  `kernel/tools/susfs_compat.mk` when `ksu_selinux_hide_running` appears in
  `security/selinux/hooks.c` - i.e. exactly when this 030 patch is applied.

**AVC log spoofing reader:** BakaSU has none. The reader is upstream `avc.c`
(our hunk) gated by `susfs_is_avc_log_spoofing_enabled` (already defined in
`vendor/fs/susfs.c:2220`), with the two SIDs supplied by KernelSU
(`susfs_ksu_sid`, `susfs_priv_app_sid`; BakaSU defines both under
`CONFIG_KSU_SUSFS` in `kernel/selinux/selinux.c:124-125`).

## 4. Ordered port plan (file by file)

| Step | Work | Risk |
|---|---|---|
| 1 | `security/selinux/ss/services.c`: add the three externs; add seqno-preservation at `security_load_policy` (`:2208`,`:2282`) and `security_set_bools` (`:2986`); append the SUSFS lookup + compute_av block, rewritten for `state->ss` + `policy_rwlock`, `hashtab_search`, `avd_init(state,avd)`, `context_struct_to_sid()` | **High** - new policy-path code, lock discipline, hidden-type semantics |
| 2 | `security/selinux/avc.c`: externs + `jump_label.h`; spoof branch in `avc_audit_post_callback` | Low |
| 3 | `security/selinux/hooks.c`: externs; clone setxattr/post_setxattr and setprocattr with `selinux_state.initialized`; swap 2+1 LSM hook entries | Low-Medium (large verbatim copy; must track upstream fixes) |
| 4 | `security/selinux/selinuxfs.c`: externs + `jump_label.h`; `sel_open_handle_status` fake page; `susfs_sel_write_context`/`susfs_sel_write_access` + wrappers; `write_op[]` entries | Low-Medium (table wiring; fake page lifetime) |
| 5 | `security/selinux/ss/status.c`: extern + two KSU-domain bypasses using `state->ss->status_page/status_lock` | Low |
| 6 | KernelSU side (outside this repo): add a 5.4 branch in `initialize_fake_status()` using `&selinux_state.ss->status_lock` and `selinux_state.ss->status_page` (or define a compat macro). Without it the second-stage call crashes or fails to link | **High / blocker for the fake status page only** |
| 7 | Enable `CONFIG_KSU_SUSFS`, build, verify AVC spoofing with `dmesg`, `/sys/fs/selinux/{context,access,status}`, and a setxattr of a hidden type | Medium (runtime only) |

Estimate: 1 day for steps 1-5 with the draft patch as the base (most of the
mechanical work is already done), half a day for step 6+7 on a device, plus
review. The 1-2 day target is realistic for someone who knows this tree.

## 5. Things that cannot be ported as-is / are unsafe

1. **Fake status page on 5.4 (blocker, KernelSU side).** `selinux_status_lock`
   and `selinux_status_page` are fields of the file-static `struct selinux_ss`;
   no such symbols exist. BakaSU v4.2.0-rc3's `initialize_fake_status()` takes a
   NULL mutex on 5.4 (KALLSYMS_ALL) or fails to link (otherwise). The kernel
   patch cannot fix this alone because KernelSU owns `fake_status`. Fix: a
   3-line 5.4 branch in `kernel/feature/selinux_hide.c` (use `selinux_state.ss`).
   Consequence: fake `/sys/fs/selinux/status` is unavailable until then; the
   AVC/context/seqno masking still works because `status.c` edits the real page.
2. **Module builds.** None of `selinux_state`, `current_sid`, the new
   `susfs_*` helpers, or `susfs_ksu_sid` are `EXPORT_SYMBOL`ed. SUSFS assumes
   KernelSU is built into vmlinux. Exporting them would enlarge the ABI/kallsyms
   surface and defeat the hiding goal. Do not "fix" this by exporting.
3. **Policy seqno semantics.** 5.4 has no `selinux_policy` and no commit
   callback; the port has to edit `security_load_policy()` directly while
   holding `write_lock_irq()`. Getting the conditional wrong changes
   `avdSeqNo` globally, which is detectable. `avc_ss_reset()` is monotonic, so
   an unchanged seqno is safe.
4. **Upstream AVC leak.** Upstream frees `scontext` only on the non-spoof path;
   when the KSU SID resolves it leaks one string per spoofed audit record. The
   draft frees it before the fixed `tcontext` print.
5. **Locking model change.** 5.10 helpers rely on RCU (`rcu_read_lock`,
   `-ESTALE` retry). A literal copy into 5.4 would either not compile or take
   the wrong lock; the draft uses `read_lock(&state->ss->policy_rwlock)` and
   `context_struct_to_sid()` (hash computation), with no retry loop.
6. **Divergence from stock SELinux.** Steps 3-4 clone two stock functions. Any
   future SELinux fixup (or vendor patch) must be mirrored or the hook silently
   keeps old behaviour. Low probability in a frozen vendor tree.
7. **`enum sel_inos` / `write_op[]` indexing.** Only relevant if KernelSU falls
   back to its own hooks (no `ksu_selinux_hide_running` in hooks.c). With this
   patch the compat flag is auto-set and the table is wired at compile time.
8. **No kernel ABI/UAPI change** in any of the five files: no struct layout,
   syscall, or exported symbol changes. The only ABI-adjacent risk is the
   KernelSU symbol dependency described above.

## 6. Draft patch

`/tmp/selinux-port/030-selinux-hide-avc.patch` (991 lines, 802 insertions,
3 deletions, 5 files):

```
security/selinux/avc.c         +25
security/selinux/hooks.c       +334
security/selinux/selinuxfs.c   +161
security/selinux/ss/services.c +260/-3
security/selinux/ss/status.c   +25
```

Validated with `git apply --check --cached` against pristine `42e99ef7f`
(forward) and `git apply --check --reverse` against the edited worktree.
`checkpatch.pl`: 0 errors, 29 style warnings (externs in .c, split strings,
barriers without comments - all inherited from upstream style).
Not build-tested, per instructions.

Known gaps in the draft, intentional:
- depends on KernelSU-provided `ksu_selinux_hide_running`, `fake_status`,
  `fake_status_initialize_key`, `initialize_fake_status`, `susfs_ksu_sid`,
  `susfs_priv_app_sid`, `susfs_is_current_ksu_domain` (same contract as upstream);
- fake status page runtime is blocked by item 5.1 above;
- no Kconfig/Makefile changes (KernelSU supplies `CONFIG_KSU_SUSFS`);
- no device/runtime validation.
