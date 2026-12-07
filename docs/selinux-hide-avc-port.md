# SUSFS 2.4.0 SELinux hide + AVC spoofing: 5.10 -> 5.4 port

Patch: `patches/030-selinux-hide-avc.patch` (791 insertions, 2 deletions, five
files: `avc.c`, `hooks.c`, `selinuxfs.c`, `ss/services.c`, `ss/status.c`). It is
in `patches/series`, builds under full LTO and CFI, and runs on the reference
device.

Kernel tree: crDroid 14.0 at `42e99ef7f` (Linux 5.4.283).
Upstream: susfs4ksu `gki-android13-5.10` @ `bd01caf`, file
`kernel_patches/50_add_susfs_in_gki-android13-5.10.patch` (hunks at lines
3005-3982).
KernelSU: BakaSU `main` `8b98ae91`, `kernel/feature/selinux_hide/`.

## 1. Upstream 5.10 hunks and their 5.4 counterparts

| # | File (5.10) | Hunk | What it does | Structures used | 5.4 difference |
|---|---|---|---|---|---|
| 1 | `security/selinux/avc.c` 3005-3016 | include block | extern `susfs_ksu_sid`, `susfs_priv_app_sid`, `susfs_is_avc_log_spoofing_enabled` | `struct static_key_false` | none; needs `linux/jump_label.h` explicitly in 5.4 |
| 2 | `avc.c` 3018-3046 | `avc_audit_post_callback()` | when `sad->tsid == susfs_ksu_sid`, print `tsid=<priv_app_sid>` or `tcontext=u:r:priv_app:s0:c512,c768`, then jump past the real print | `common_audit_data`, `selinux_audit_data` (`state`, `ssid`, `tsid`, `tclass`, `denied`); **no `avc_node` involvement** | 5.4 body is the same logic but braces + `kfree(scontext)`; upstream leaks `scontext` when `rc==0` (fixed here) |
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

## 3. KernelSU contract

`kernel/tools/susfs_compat.mk` in BakaSU `main` greps
`security/selinux/hooks.c` for `ksu_selinux_hide_running`. When this patch is
applied the name is present, so the build defines
`KSU_COMPAT_HAS_SUSFS_FEATURE_SELINUX_HIDE` and compiles
`kernel/feature/selinux_hide/selinux_hide_susfs.c` (the manual-hook path)
instead of `selinux_hide_auto.c`.

Symbols BakaSU provides and this patch reads:

- `ksu_selinux_hide_running` (gate and build-time detection marker)
- `fake_status` (`struct page *`), `fake_status_initialize_key`,
  `initialize_fake_status()`
- `susfs_ksu_sid`, `susfs_priv_app_sid` (`kernel/selinux/selinux.c`)
- `susfs_is_current_ksu_domain()`

BakaSU keeps `ksu_selinux_status_lock` internal.

On 5.4, `kernel/tools/kernel_compat.mk` finds `struct selinux_state` in
`security/selinux/include/security.h`, defines `KSU_COMPAT_HAS_SELINUX_STATE`,
and BakaSU derives `KSU_COMPAT_USE_SELINUX_STATE` from it. Its
`initialize_fake_status()` therefore takes `selinux_state.ss->status_lock` and
`selinux_state.ss->status_page`, both of which exist in the 5.4 layout above.
The fake status page needs no KernelSU-side change.

AVC log spoofing has no KernelSU reader: the kernel's `avc.c` hunk reads
`susfs_is_avc_log_spoofing_enabled` (defined in `vendor/fs/susfs.c`) and the
two SIDs supplied by BakaSU.

## 4. Implementation

| File | Change |
|---|---|
| `security/selinux/ss/services.c` | externs; seqno preservation at `security_load_policy()` (two sites) and `security_set_bools()`; SUSFS context-to-SID and compute_av helpers rewritten for `state->ss`, `policy_rwlock`, `hashtab_search`, `avd_init(state,avd)` and `context_struct_to_sid()` |
| `security/selinux/avc.c` | `jump_label.h` and externs; spoof branch in `avc_audit_post_callback()`, with `scontext` freed on both paths |
| `security/selinux/hooks.c` | externs; clones of setxattr/post_setxattr and setprocattr using `selinux_state.initialized`; swaps the LSM hook entries |
| `security/selinux/selinuxfs.c` | externs and `jump_label.h`; fake status page in `sel_open_handle_status()`; context/access wrappers; `write_op[]` entries |
| `security/selinux/ss/status.c` | two KSU-domain bypasses using `state->ss->status_page` and `state->ss->status_lock` |

## 5. Limitations

1. **KernelSU symbol dependency.** The patch expects the symbols listed in
   section 3. None of `selinux_state`, `current_sid`, the `susfs_*` helpers or
   `susfs_ksu_sid` is `EXPORT_SYMBOL`ed: SUSFS assumes KernelSU is built into
   vmlinux. Exporting them would enlarge the ABI and kallsyms surface and
   defeat the hiding goal.
2. **Policy seqno semantics.** 5.4 has no `selinux_policy` and no commit
   callback, so the port edits `security_load_policy()` directly while holding
   `write_lock_irq()`. Getting the conditional wrong changes `avdSeqNo`
   globally, which is detectable. `avc_ss_reset()` is monotonic, so an
   unchanged seqno is safe.
3. **Upstream AVC leak.** Upstream frees `scontext` only on the non-spoof path;
   when the KSU SID resolves it leaks one string per spoofed audit record. This
   port frees it before the fixed `tcontext` print.
4. **Locking model change.** The 5.10 helpers rely on RCU
   (`rcu_read_lock`, `-ESTALE` retry). A literal copy would not compile or
   would take the wrong lock; the port uses
   `read_lock(&state->ss->policy_rwlock)` and `context_struct_to_sid()` (which
   computes the hash), with no retry loop.
5. **Divergence from stock SELinux.** The patch clones two stock functions
   (`selinux_inode_setxattr`, `selinux_setprocattr`). Any future SELinux fixup
   or vendor patch must be mirrored, or the hook silently keeps the old
   behaviour. Low probability in a frozen vendor tree.
6. **`enum sel_inos` / `write_op[]` indexing.** Only relevant if KernelSU falls
   back to its own hooks (no `ksu_selinux_hide_running` in `hooks.c`). With
   this patch the compat flag is auto-set and the table is wired at compile
   time.
7. **No kernel ABI/UAPI change.** No struct layout, syscall or exported symbol
   changes in the five files. The only ABI-adjacent risk is the KernelSU symbol
   dependency above.
