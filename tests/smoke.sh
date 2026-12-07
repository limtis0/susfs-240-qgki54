#!/usr/bin/env bash
set -euo pipefail

PROJECT_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

KERNEL_REPO="${1:?usage: smoke.sh <kernel-git-repo> <kusu-source-dir> [workdir]}"
KSU_SRC="${2:?usage: smoke.sh <kernel-git-repo> <kusu-source-dir> [workdir]}"
WORK_DIR="${3:-$PROJECT_ROOT/out/smoke}"
TARGET_ARCH="${ARCH:-arm64}"
BUILD_JOBS="${JOBS:-2}"
KERNEL_MAKE="${MAKE:-make}"

KERNEL_TREE="$WORK_DIR/kernel"
BUILD_OUT="$WORK_DIR/out"

TOUCHED_KERNEL_OBJECTS=(
    block/ioprio.o
    drivers/input/input.o
    fs/exec.o
    fs/namei.o
    fs/namespace.o
    fs/notify/fdinfo.o
    fs/open.o
    fs/proc/base.o
    fs/proc/cmdline.o
    fs/proc/fd.o
    fs/proc/task_mmu.o
    fs/proc_namespace.o
    fs/read_write.o
    fs/readdir.o
    fs/stat.o
    fs/statfs.o
    fs/super.o
    kernel/kallsyms.o
    kernel/reboot.o
    kernel/sys.o
    mm/memory.o
)

announce_step() {
    local message="$1"

    echo "== $message"
}

require_git_checkout() {
    local repo_path="$1"

    if [ ! -d "$repo_path/.git" ]; then
        echo "not a git repo: $repo_path" >&2
        exit 1
    fi
}

require_kernelsu_source() {
    local ksu_dir="$1"

    if [ ! -d "$ksu_dir/kernel" ]; then
        echo "not a KernelSU source tree: $ksu_dir" >&2
        exit 1
    fi
}

clear_workdir() {
    local work_dir="$1"

    case "$work_dir" in
        "" | / | "${HOME:-}" | "${HOME:-}/")
            echo "refusing to remove unsafe workdir: '$work_dir'" >&2
            exit 1
            ;;
    esac

    rm -rf -- "$work_dir"
}

create_kernel_tree_dir() {
    local tree_path="$1"

    mkdir -p "$tree_path"
}

extract_kernel_tree() {
    local repo_path="$1"
    local tree_path="$2"

    git -C "$repo_path" archive HEAD | tar -x -C "$tree_path"
}

apply_patch_series() {
    local tree_path="$1"

    "$PROJECT_ROOT/scripts/apply.sh" "$tree_path"
}

copy_kernelsu_source() {
    local ksu_dir="$1"
    local tree_path="$2"

    cp -a "$ksu_dir" "$tree_path/KernelSU"
}

link_kernelsu_driver() {
    local tree_path="$1"

    rm -f "$tree_path/drivers/kernelsu"
    ln -s ../KernelSU/kernel "$tree_path/drivers/kernelsu"
}

add_kernelsu_kconfig_source() {
    local tree_path="$1"
    local kconfig_file="$tree_path/drivers/Kconfig"

    if ! grep -q 'drivers/kernelsu/Kconfig' "$kconfig_file"; then
        awk '/^endmenu$/ && !done { print "source \"drivers/kernelsu/Kconfig\""; done = 1 } { print }' \
            "$kconfig_file" >"$kconfig_file.new"
        mv "$kconfig_file.new" "$kconfig_file"
    fi
}

add_kernelsu_makefile_entry() {
    local tree_path="$1"
    local makefile="$tree_path/drivers/Makefile"

    if ! grep -q "obj-\$(CONFIG_KSU) += kernelsu/" "$makefile"; then
        printf "\nobj-\$(CONFIG_KSU) += kernelsu/\n" >>"$makefile"
    fi
}

create_build_output_dir() {
    local out_dir="$1"

    mkdir -p "$out_dir"
}

run_kernel_make() {
    local tree_path="$1"
    local out_dir="$2"
    local arch="$3"
    shift 3

    "$KERNEL_MAKE" -C "$tree_path" O="$out_dir" ARCH="$arch" "$@"
}

configure_moonstone_defconfig() {
    local tree_path="$1"
    local out_dir="$2"
    local arch="$3"

    run_kernel_make "$tree_path" "$out_dir" "$arch" moonstone_defconfig
}

enable_ksu_susfs_options() {
    local tree_path="$1"
    local config_file="$2"

    "$tree_path/scripts/config" --file "$config_file" \
        -e KSU \
        -e KSU_SUSFS \
        -e KSU_SUSFS_SUS_PATH \
        -e KSU_SUSFS_SUS_MOUNT \
        -e KSU_SUSFS_SUS_KSTAT \
        -e KSU_SUSFS_SPOOF_UNAME \
        -e KSU_SUSFS_HIDE_KSU_SUSFS_SYMBOLS \
        -e KSU_SUSFS_OPEN_REDIRECT \
        -e KSU_SUSFS_SUS_MAP \
        -d KSU_SUSFS_ENABLE_LOG \
        -e KSU_SUSFS_SPOOF_CMDLINE_OR_BOOTCONFIG
}

refresh_kernel_config() {
    local tree_path="$1"
    local out_dir="$2"
    local arch="$3"

    run_kernel_make "$tree_path" "$out_dir" "$arch" olddefconfig
}

show_ksu_susfs_config() {
    local config_file="$1"

    grep '^CONFIG_KSU' "$config_file" || true
}

generate_compile_header() {
    local tree_path="$1"
    local out_dir="$2"
    local arch="$3"

    run_kernel_make "$tree_path" "$out_dir" "$arch" init/version.o
}

build_core_targets() {
    local tree_path="$1"
    local out_dir="$2"
    local arch="$3"

    run_kernel_make "$tree_path" "$out_dir" "$arch" -j"$BUILD_JOBS" \
        security/selinux/ drivers/kernelsu/ fs/susfs.o
}

build_touched_objects() {
    local tree_path="$1"
    local out_dir="$2"
    local arch="$3"

    run_kernel_make "$tree_path" "$out_dir" "$arch" -j"$BUILD_JOBS" \
        "${TOUCHED_KERNEL_OBJECTS[@]}"
}

require_git_checkout "$KERNEL_REPO"
require_kernelsu_source "$KSU_SRC"

clear_workdir "$WORK_DIR"
create_kernel_tree_dir "$KERNEL_TREE"

announce_step "assembling $KERNEL_TREE from $KERNEL_REPO"
extract_kernel_tree "$KERNEL_REPO" "$KERNEL_TREE"

announce_step "applying series"
apply_patch_series "$KERNEL_TREE"

announce_step "installing KernelSU from $KSU_SRC"
copy_kernelsu_source "$KSU_SRC" "$KERNEL_TREE"
link_kernelsu_driver "$KERNEL_TREE"

add_kernelsu_kconfig_source "$KERNEL_TREE"
add_kernelsu_makefile_entry "$KERNEL_TREE"

create_build_output_dir "$BUILD_OUT"

announce_step "moonstone_defconfig"
configure_moonstone_defconfig "$KERNEL_TREE" "$BUILD_OUT" "$TARGET_ARCH"

announce_step "enabling KSU and SUSFS options"
enable_ksu_susfs_options "$KERNEL_TREE" "$BUILD_OUT/.config"

refresh_kernel_config "$KERNEL_TREE" "$BUILD_OUT" "$TARGET_ARCH"

announce_step "KSU_SUSFS config"
show_ksu_susfs_config "$BUILD_OUT/.config"

announce_step "generating include/generated/compile.h"
generate_compile_header "$KERNEL_TREE" "$BUILD_OUT" "$TARGET_ARCH"

announce_step "building security/selinux/ drivers/kernelsu/ fs/susfs.o"
build_core_targets "$KERNEL_TREE" "$BUILD_OUT" "$TARGET_ARCH"

announce_step "building every object the series touches"
build_touched_objects "$KERNEL_TREE" "$BUILD_OUT" "$TARGET_ARCH"

announce_step "smoke gate passed"
