#!/usr/bin/env bash
set -euo pipefail

SUSFS_REPO_URL="https://gitlab.com/simonpunk/susfs4ksu.git"
SUSFS_BRANCH="gki-android13-5.10"
SUSFS_COMMIT="bd01caf9ca7c20a2aa87499850c3cc109d9ab88c"

IMAGE="${IMAGE:-moonstone-kbuild:1}"
VOLUME="${VOLUME:-b1-cli}"
SUSFS_SRC="${SUSFS_SRC:-/tmp/susfs4ksu-240}"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
OUT_BIN="$SCRIPT_DIR/ksu_susfs"

die() {
    echo "error: $*" >&2; exit 1
}

require_docker_image() {
    command -v docker >/dev/null 2>&1 || die "docker is not installed"
    docker image inspect "$IMAGE" >/dev/null 2>&1 ||
        die "image $IMAGE not found; build or load moonstone-kbuild:1 first"
}

clone_sources_if_missing() {
    if [ ! -d "$SUSFS_SRC/.git" ]; then
        echo "[*] cloning $SUSFS_REPO_URL ($SUSFS_BRANCH)"
        rm -rf "$SUSFS_SRC"
        git clone --depth 1 --branch "$SUSFS_BRANCH" \
            "$SUSFS_REPO_URL" "$SUSFS_SRC"
    fi
}

checkout_pinned_sources() {
    if [ "$(git -C "$SUSFS_SRC" rev-parse HEAD)" != "$SUSFS_COMMIT" ]; then
        echo "[*] checking out $SUSFS_COMMIT"
        git -C "$SUSFS_SRC" fetch --depth 1 origin "$SUSFS_COMMIT" || true
        git -C "$SUSFS_SRC" -c advice.detachedHead=false checkout "$SUSFS_COMMIT"
    fi
}

assert_sources_pinned() {
    [ "$(git -C "$SUSFS_SRC" rev-parse HEAD)" = "$SUSFS_COMMIT" ] ||
        die "$SUSFS_SRC is not at $SUSFS_COMMIT"
    [ -f "$SUSFS_SRC/ksu_susfs/jni/main.c" ] ||
        die "CLI sources not found under $SUSFS_SRC/ksu_susfs/jni"
}

build_in_container() {
    docker volume create "$VOLUME" >/dev/null

    echo "[*] building in $IMAGE (volume $VOLUME)"
    docker run --rm \
        -v "$SUSFS_SRC/ksu_susfs:/src:ro" \
        -v "$SCRIPT_DIR/compat:/compat:ro" \
        -v "$SCRIPT_DIR/patches:/patches:ro" \
        -v "$SCRIPT_DIR:/out" \
        -v "$VOLUME:/work" \
        "$IMAGE" bash -euc '
			if ! command -v aarch64-linux-gnu-gcc >/dev/null 2>&1; then
				apt-get update
				DEBIAN_FRONTEND=noninteractive apt-get install -y \
					--no-install-recommends gcc-aarch64-linux-gnu
			fi

			rm -rf /work/src
			cp -a /src /work/src
			cd /work/src/jni

			patch -p1 --batch --forward \
				< /patches/ksu_susfs-2.4.0-glibc.patch

			aarch64-linux-gnu-gcc \
				-static -O2 -s \
				-DPATH_MAX=4096 \
				-fstack-protector-strong -D_FORTIFY_SOURCE=2 \
				-ffunction-sections -fdata-sections -Wl,--gc-sections \
				-I /compat -I includes \
				-o /out/ksu_susfs \
				main.c susfs_utils.c features/*.c

			chmod 0755 /out/ksu_susfs

			readelf -h /out/ksu_susfs | grep -q "Machine:.*AArch64"
			if readelf -d /out/ksu_susfs 2>/dev/null | grep -q NEEDED; then
				echo "error: binary is dynamically linked" >&2
				exit 1
			fi

			rm -rf /work/src
		'
}

report_binary_metadata() {
    local size
    local sha
    local file_output
    [ -f "$OUT_BIN" ] || die "build produced no binary"

    size="$(stat -f%z "$OUT_BIN" 2>/dev/null || stat -c%s "$OUT_BIN")"
    sha="$(shasum -a 256 "$OUT_BIN" 2>/dev/null | awk '{print $1}' ||
        sha256sum "$OUT_BIN" | awk '{print $1}')"

    if command -v file >/dev/null 2>&1; then
        file_output="$(file "$OUT_BIN")"
        case "$file_output" in
            *ELF*64-bit*LSB*aarch64*statically*linked*) ;;
            *) die "unexpected file type: $file_output" ;;
        esac
        echo "[*] $file_output"
    fi

    echo "[+] $OUT_BIN"
    echo "    size:   $size bytes"
    echo "    sha256: $sha"
}

main() {
    require_docker_image
    clone_sources_if_missing
    checkout_pinned_sources
    assert_sources_pinned
    build_in_container
    report_binary_metadata
}

main "$@"
